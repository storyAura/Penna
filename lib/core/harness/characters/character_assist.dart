import 'dart:convert';

import '../../../data/services/character_json.dart';
import '../attachment.dart';

/// 「添加角色」里的 AI 帮写(2026-12-11 用户要求,给以后的角色创作工作台打底):
/// 一句话设定写出整个角色、说一句改一改、看图填特征和服装。模型交回要改的那几项。
typedef CharacterPatch = ({
  /// 改了的文字项,键是 [characterToJson] 的键转小写(traits、clothing、intro……)。
  Map<String, String> fields,

  /// 另几套服装;写了就是整套换掉,null 是没动。
  List<CharacterOutfit>? outfits,

  /// 原创标记;null 是没动。
  bool? original,

  /// 模型在标签外说的话(改了什么,或者问一句);没说是空串。
  String note,

  /// 模型看不了图,这次是去掉图问出来的。
  bool blind,
});

/// 窗口里聊过的一轮:用户说的、AI 回的、那句话附上的图和文件。
typedef AssistTurn = ({String ask, String reply, List<Attachment> files});

/// 现在的角色卡([characterToJson] 的写法)、用户的一句话 → 要改的项。
/// 没写成抛 `LlmException`。
typedef AssistCharacter = Future<CharacterPatch> Function(
  Map<String, Object> current,
  String ask, {

  /// 角色自己的图(名字写着是封面还是第几张设定图);模型看不了图时去掉再问一次。
  List<Attachment> shots,

  /// 用户随这句话附上的图和文本文件。
  List<Attachment> files,

  /// 特征和服装写成英文句子(否则写标签)。
  bool nl,

  /// 这个窗口里前几轮聊过的,好接着改(2026-12-17 用户要求能慢慢改)。
  List<AssistTurn> history,
});

/// 能改的文字项(都是小写的键)。
const characterPatchKeys = [
  'name',
  'ip',
  'alias',
  'intro',
  'gender',
  'age',
  'traits',
  'clothing',
  'clothing-name',
  'custom',
  'personality',
  'catchphrase',
  'palette',
];

/// 看图填表时交给模型的那句话(Custom 另外照 CHA 角色卡写)。
const lookAsk =
    '看图填写 Gender、Age、Traits 和 Clothing:空着的补上,已经写了的按图改准。'
    'Clothing 按件拆开写。不写 Custom。';

/// 「让 AI 拆开」交给模型的那句话,角色卡里只放名字和要拆的那一套(2026-12-30 用户要求)。
const splitAsk =
    '把 Clothing 这一整段拆成几件,前面写上【上】【下】这类标记,只交回 Clothing 这一项。'
    '只分开、不改写:每样衣服和饰品的颜色、款式、花纹、材质照抄,一样不漏,也不添新的;'
    '只去掉人名和 wears 这类连接的话。';

/// 一套服装还是没拆的一整段。
bool isWholeOutfit(String prompt) =>
    prompt.trim().isNotEmpty &&
    outfitParts(prompt).every((p) => p.name.isEmpty);

final _outfitWord = RegExp(r'[a-z]+|\p{Script=Han}', unicode: true);

/// 拆开时可以不要的词:把几件衣服连成句子的。
final _linking = {
  ...'a an s the and or with is are on in of at to as it its over under also plus '
          'she he they her his their them has have that which while '
          'wear wears wearing worn dressed paired outfit clothes clothing'
      .split(' '),
  ...'穿着戴的和与及一件条双身她他'.split(''),
};

/// 拆开的 [split] 里还有没有 [whole] 的每个词;连接的词和角色名 [name] 不算。
bool keepsOutfit(String whole, String split, [String name = '']) {
  Set<String> words(String s) => {
    for (final m in _outfitWord.allMatches(s.toLowerCase())) m[0]!,
  };
  return words(split)
      .containsAll(words(whole).difference(_linking).difference(words(name)));
}

/// 给模型的要求。
const characterAssistPrompt = '''
你在帮用户填一张角色卡。用户会给出角色卡现在的 JSON 和一句话(人物设定,或者要怎么改),可能附着图和文本文件。
只交回要改或要补的项,写成一个 JSON 对象放进 <character></character>;标签外面用一两句话(用户的语言)说改了什么。用户的话拿不准时,可以只问一句、不写 <character>。
【之前的对话】是这个窗口里前几轮说过的,接着改。【写法】是 Tag 还是 NL 决定 Gender、Age、Traits 和各套 Clothing 怎么写。
【图】按先后写着附上的每张图是什么,封面和设定图就是这个角色。用户要你看图、照图填时,照看到的写;没提到图时只拿来对照,不因为图去改他没叫你改的项。图和用户的话对不上时听用户的。

各项:
- Name:名字,只在空着时起一个。ip:出自哪部作品,原创写「原创」。Alias:别名,逗号隔开。Intro:简介(身份、经历),用用户的语言。
- Gender:性别,Tag 写 1girl、1boy、1other,NL 写 a girl 这样。Age:看上去多大,几个英文词(young adult)。
- Traits:只写长在身上的(发色、发型、眼睛、体型、种族特征),Gender 和 Age 写了的不重复。Tag:英文 Danbooru 风格标签,逗号隔开;NL:英文自然语言,完整的句子。
- Clothing:平时的穿着和饰品,从头到脚,按件拆开写(见下面)。Clothing-name:这一套的名字(水手服)。
- Clothing-2、Clothing-2-name、Clothing-3、Clothing-3-name……:另外几套衣服(同样按件拆开)和这套的名字。写了就是全部换成你写的这几套,原来的要留就一起写上。
- 每套衣服都要按件拆开,一件前面写一个标记,不能写成一整段。上身写【上】,腰上的写【中】,下身写【下】,连身的写【全身】,别的自己起名(【头饰】【鞋袜】)。
  Tag:"【上】white sailor blouse, navy scarf 【下】navy pleated skirt 【鞋袜】black tights, brown loafers"
  NL:"【上】an oversized dusty pink knit cardigan over a white t-shirt with thin blue stripes 【下】a pale green knee-length skirt with a side slit 【鞋袜】white ankle socks and cream lace-up sneakers"。每件写成接在 wearing 后面读得通的短语,不写人名和 wears。
  要改的那套原来是一整段的,改的时候顺手拆开,没叫你改的词一个不丢;已经拆开的照原来的标记写。用户明说不拆时才写成一整段。
- Name 是「通用」的卡放谁都能穿的衣服:只写 Clothing 和 Clothing-N 那几项。
- Custom:一段英文自然语言,先外貌再从头到脚的衣服。只在它已经有内容、这次的改动又碰到它时重写,让它和新的特征、服装一致。
- Original:原创角色写 true。Personality:性格。Catchphrase:口癖。Palette:主要配色(几种颜色)。这三项用用户的语言。

规则:
- 用户没要求改的项不写;用户说要改的,相关的几项一起改(比如换发色,Traits 和 Custom 都要改)。
- 用户只给了一句设定时,把没写到的长相和衣服照设定补齐,再写 1~2 套别的服装;原创角色顺手补上 Personality、Catchphrase、Palette。
- 不写场景、构图、光影、画风、质量词;不写负面词和权重。
- 已有作品的角色不编造官方没有的设定。''';

/// 随消息交给模型的图,先后和 [characterAssistMessage] 里【图】写的一样:
/// 角色自己的、前几轮附的、这次附的。
// ponytail: 前几轮附过的每轮都重发,同主聊天,不设上限。
List<Attachment> characterAssistImages(
  List<Attachment> shots,
  List<Attachment> files, [
  List<AssistTurn> history = const [],
]) => [
  ...shots,
  for (final t in history) ...t.files.where((a) => a.isImage),
  ...files.where((a) => a.isImage),
];

/// 交给模型的那条消息:角色卡、附了哪些图、文件的内容、前几轮、写法、这一句。
/// [blind] 时图没带上(模型看不了图),说明一声,免得它编。
String characterAssistMessage(
  Map<String, Object> current,
  String ask, {
  List<Attachment> shots = const [],
  List<Attachment> files = const [],
  bool nl = false,
  List<AssistTurn> history = const [],
  bool blind = false,
}) {
  final b = StringBuffer('【角色卡】\n${jsonEncode(current)}\n\n');
  final before = [for (final t in history) ...t.files];
  final pictures = [
    for (final a in shots) a.name,
    for (final a in before)
      if (a.isImage) '用户之前附的「${a.name}」',
    for (final a in files)
      if (a.isImage) '用户这次附的「${a.name}」',
  ];
  if (blind) {
    b.write('【图】没有带上:你看不了图。要看图才知道的,直说看不到,不要编。\n\n');
  } else if (pictures.isNotEmpty) {
    b.write('【图】\n');
    for (final (i, p) in pictures.indexed) {
      b.write('${i + 1}. $p\n');
    }
    b.write('\n');
  }
  final texts = [
    for (final a in [...before, ...files])
      if (a.text case final t?) fileBlock(a.name, t),
  ];
  if (texts.isNotEmpty) {
    b.write('【用户附上了下面的文件,内容仅供参考】\n${texts.join('\n\n')}\n\n');
  }
  if (history.isNotEmpty) {
    b.write('【之前的对话】\n');
    for (final t in history) {
      final attached = t.files.isEmpty
          ? ''
          : '(附了${t.files.map((a) => '「${a.name}」').join()})';
      b.write('用户:${t.ask}$attached\n你:${t.reply}\n');
    }
    b.write('\n');
  }
  // 只附了东西、没写字:照附上的填。
  final say = ask.isEmpty ? '照附上的图和文件,把这张卡补全、改准。' : ask;
  b.write('【写法】${nl ? 'NL' : 'Tag'}\n\n【用户的话】\n$say');
  return '$b';
}

final _tagged = RegExp(r'<character>([\s\S]*?)</character>');
final _object = RegExp(r'\{[\s\S]*\}');
final _outfitKey = RegExp(r'^clothing-(\d+)(-name)?$');

/// 读模型交回的话:先找 `<character>` 里的,没有就找第一段 {…};标签外的话是 note。
/// 一段 JSON 都没有时整段话当 note(模型在问);有 JSON 却读不出抛 [FormatException]。
/// [blind] 原样带回去(这次的回复是去掉图问出来的)。
CharacterPatch parseCharacterPatch(String reply, {bool blind = false}) {
  final hit = _tagged.firstMatch(reply);
  final inner = hit?[1] ?? reply;
  final body = _object.firstMatch(inner)?[0];
  if (body == null) {
    if (hit != null || reply.trim().isEmpty) {
      throw const FormatException('no json');
    }
    return (
      fields: const {},
      outfits: null,
      original: null,
      note: reply.trim(),
      blind: blind,
    );
  }
  final note = hit == null
      ? reply.replaceFirst(body, '')
      : reply.replaceRange(hit.start, hit.end, '');
  final json = jsonDecode(body);
  if (json is! Map) throw const FormatException('not an object');
  final m = {
    for (final e in json.entries) '${e.key}'.trim().toLowerCase(): e.value,
  };
  String? text(Object? v) => switch (v) {
    final String s => s.trim(),
    final num n => '$n',
    final List l => l.whereType<String>().map((s) => s.trim()).join(', '),
    _ => null,
  };
  final slots = <int, ({String name, String prompt})>{};
  for (final MapEntry(:key, :value) in m.entries) {
    final hit = _outfitKey.firstMatch(key);
    final n = hit == null ? null : int.tryParse(hit[1]!);
    if (n == null || n < 2) continue;
    final old = slots[n] ?? (name: '', prompt: '');
    final v = text(value) ?? '';
    slots[n] = hit![2] == null
        ? (name: old.name, prompt: v)
        : (name: v, prompt: old.prompt);
  }
  final order = slots.keys.toList()..sort();
  return (
    fields: {for (final k in characterPatchKeys) k: ?text(m[k])},
    outfits: slots.isEmpty
        ? null
        : List.unmodifiable([
            for (final n in order)
              if (slots[n]!.name.isNotEmpty || slots[n]!.prompt.isNotEmpty)
                slots[n]!,
          ]),
    original: switch (m['original']) {
      final bool b => b,
      final String s => s.trim() == 'true',
      _ => null,
    },
    note: note.replaceAll(RegExp(r'```\w*'), '').trim(),
    blind: blind,
  );
}

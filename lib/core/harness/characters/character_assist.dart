import 'dart:convert';
import 'dart:typed_data';

import '../../../data/services/character_json.dart';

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
});

/// 窗口里聊过的一轮:用户说的、AI 回的。
typedef AssistTurn = ({String ask, String reply});

/// 现在的角色卡([characterToJson] 的写法)、用户的一句话、可能有的图 → 要改的项。
/// 没写成抛 `LlmException`。
typedef AssistCharacter = Future<CharacterPatch> Function(
  Map<String, Object> current,
  String ask, {
  Uint8List? image,
  String mime,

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
  'traits',
  'clothing',
  'custom',
  'personality',
  'catchphrase',
  'palette',
];

/// 看图填表时交给模型的那句话(Custom 另外照 CHA 角色卡写)。
const lookAsk = '看图填写 Traits 和 Clothing:空着的补上,已经写了的按图改准。不写 Custom。';

/// 给模型的要求。
const characterAssistPrompt = '''
你在帮用户填一张角色卡。用户会给出角色卡现在的 JSON 和一句话(人物设定,或者要怎么改),可能附一张这个角色的图。
只交回要改或要补的项,写成一个 JSON 对象放进 <character></character>;标签外面用一两句话(用户的语言)说改了什么。用户的话拿不准时,可以只问一句、不写 <character>。
【之前的对话】是这个窗口里前几轮说过的,接着改。【写法】是 Tag 还是 NL 决定 Traits 和各套 Clothing 怎么写。

各项:
- Name:名字,只在空着时起一个。ip:出自哪部作品,原创写「原创」。Alias:别名,逗号隔开。Intro:简介(身份、经历),用用户的语言。
- Traits:只写长在身上的(人数如 1girl、发色、发型、眼睛、体型、种族特征)。Tag:英文 Danbooru 风格标签,逗号隔开;NL:英文自然语言,完整的句子。
- Clothing:平时的穿着和饰品,从头到脚,写法同 Traits。
- Clothing-2、Clothing-2-name、Clothing-3、Clothing-3-name……:另外几套衣服(写法同 Traits)和这套的名字。写了就是全部换成你写的这几套,原来的要留就一起写上。
- Custom:一段英文自然语言,先外貌再从头到脚的衣服。只在它已经有内容、这次的改动又碰到它时重写,让它和新的特征、服装一致。
- Original:原创角色写 true。Personality:性格。Catchphrase:口癖。Palette:主要配色(几种颜色)。这三项用用户的语言。

规则:
- 用户没要求改的项不写;用户说要改的,相关的几项一起改(比如换发色,Traits 和 Custom 都要改)。
- 用户只给了一句设定时,把没写到的长相和衣服照设定补齐,再写 1~2 套别的服装;原创角色顺手补上 Personality、Catchphrase、Palette。
- 不写场景、构图、光影、画风、质量词;不写负面词和权重。
- 已有作品的角色不编造官方没有的设定。''';

/// 交给模型的那条消息:角色卡、前几轮、写法、这一句。
String characterAssistMessage(
  Map<String, Object> current,
  String ask, {
  bool nl = false,
  List<AssistTurn> history = const [],
}) {
  final b = StringBuffer('【角色卡】\n${jsonEncode(current)}\n\n');
  if (history.isNotEmpty) {
    b.write('【之前的对话】\n');
    for (final t in history) {
      b.write('用户:${t.ask}\n你:${t.reply}\n');
    }
    b.write('\n');
  }
  b.write('【写法】${nl ? 'NL' : 'Tag'}\n\n【用户的话】\n$ask');
  return '$b';
}

final _tagged = RegExp(r'<character>([\s\S]*?)</character>');
final _object = RegExp(r'\{[\s\S]*\}');
final _outfitKey = RegExp(r'^clothing-(\d+)(-name)?$');

/// 读模型交回的话:先找 `<character>` 里的,没有就找第一段 {…};标签外的话是 note。
/// 一段 JSON 都没有时整段话当 note(模型在问);有 JSON 却读不出抛 [FormatException]。
CharacterPatch parseCharacterPatch(String reply) {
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
  );
}

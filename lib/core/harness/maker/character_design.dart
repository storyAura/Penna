import '../manga/manga_story.dart' show decodeAgentJson;
import 'maker_parts.dart';

/// 一项选了什么:中文、英文、颜色。自己打的字还没有英文时 [en] 是空串。
typedef MakerPick = ({String zh, String en, String hex});

/// 正在搭的一个角色。[picks] 是每一项选了什么(键是 [MakerDim] 的 id);
/// [nl] 是 Agent 写的英文描述,[nlOld] 是写好之后又改过搭配;
/// 其余几项是设定。不可变,改用 [copyWith]。
class CharacterDesign {
  const CharacterDesign({
    required this.id,
    this.picks = const {},
    this.nl = '',
    this.nlOld = false,
    this.texts = const {},
  });

  final String id;
  final Map<String, MakerPick> picks;
  final String nl;
  final bool nlOld;

  /// 设定的几段字,键见 [makerTexts]。
  final Map<String, String> texts;

  String text(String key) => texts[key] ?? '';
  String get name => text('name').trim();

  /// 什么都还没写。
  bool get isBlank =>
      picks.isEmpty && nl.isEmpty && texts.values.every((t) => t.isEmpty);

  CharacterDesign copyWith({
    Map<String, MakerPick>? picks,
    String? nl,
    bool? nlOld,
    Map<String, String>? texts,
  }) => CharacterDesign(
    id: id,
    picks: picks == null ? this.picks : Map.unmodifiable(picks),
    nl: nl ?? this.nl,
    nlOld: nlOld ?? this.nlOld,
    texts: texts == null ? this.texts : Map.unmodifiable(texts),
  );

  /// 换掉几项(null 是清空);搭配变了,写好的英文描述就旧了。画面那几项不算。
  CharacterDesign withPicks(Map<String, MakerPick?> change) {
    final next = {...picks};
    var look = false;
    for (final MapEntry(:key, :value) in change.entries) {
      if (partOfDim(key) == null || next[key] == value) continue;
      value == null ? next.remove(key) : next[key] = value;
      if (!key.startsWith('scene.')) look = true;
    }
    return copyWith(picks: next, nlOld: nlOld || look && nl.isNotEmpty);
  }

  Map<String, Object> toJson() => {
    'id': id,
    'picks': {
      for (final MapEntry(:key, :value) in picks.entries)
        key: [value.zh, value.en, value.hex],
    },
    if (nl.isNotEmpty) 'nl': nl,
    if (nlOld) 'nlOld': true,
    'texts': texts,
  };

  factory CharacterDesign.fromJson(Map<String, dynamic> j) => CharacterDesign(
    id: '${j['id']}',
    picks: Map.unmodifiable({
      for (final MapEntry(:key, :value)
          in (j['picks'] as Map? ?? const {}).entries)
        if (partOfDim('$key') != null && value is List && value.length == 3)
          '$key': (zh: '${value[0]}', en: '${value[1]}', hex: '${value[2]}'),
    }),
    nl: '${j['nl'] ?? ''}',
    nlOld: j['nlOld'] == true,
    texts: Map.unmodifiable({
      for (final key in makerTexts.keys)
        if ((j['texts'] as Map?)?[key] case final String t) key: t,
    }),
  );
}

/// 设定的几段字:键 → 名字(中文原文,显示时 `tr`)。
const makerTexts = {
  'name': '名字',
  'title': '身份',
  'story': '背景故事',
  'personality': '性格',
  'catchphrase': '口癖',
  'palette': '配色',
};

/// 能出的几种图(存进档案的键就是中文名,显示时 `tr`)。
const makerShots = ['白底立绘', '带背景立绘', '半身立绘', '精二立绘', '设定表'];

/// 「设定和背景」一次出的几张。
const makerSetShots = ['白底立绘', '带背景立绘', '设定表'];

/// 角色的一张图:哪一种、提示词、出好的文件。
typedef MakerShot = ({String kind, String prompt, List<String> images});

/// 一格选了什么,连成短短一句(「炭灰毡帽」「银白 · 水母头 · 齐刘海」);没选是空串。
String partSummary(MakerPart part, Map<String, MakerPick> picks) {
  final words = <String>[];
  var color = '';
  for (final d in part.dims) {
    final p = picks[d.id];
    if (p == null) continue;
    final label = makerLabel(p.zh, p.en);
    d.swatch && part.noun.isEmpty ? color = label : words.add(label);
  }
  if (words.isEmpty) return color;
  final gap = RegExp(r'[a-zA-Z]$').hasMatch(color) ? ' ' : '';
  // Agent 爱把颜色也写进款式里(「冷灰加固数据箱」):不写两遍。
  final bare =
      picks[part.dims.first.id]?.en == noWord || words.first.contains(color);
  return [
    '${bare ? '' : '$color$gap'}${words.first}',
    ...words.skip(1),
  ].join(' · ');
}

/// 提词器上的一小段:字、出自哪一格。
typedef MakerChunk = ({String text, String part});

/// 把选好的拼成标签,一格接一格。「画面」那格不算角色,不拼;选了「一套」、还没有任何衣服时
/// 先写那一套的衣服。
List<MakerChunk> tagChunks(CharacterDesign design) {
  final picks = design.picks;
  // 还没翻成英文的(自己打的字)先照原样写,看得见缺哪里。
  String word(String dim) => switch (picks[dim]) {
    null => '',
    (zh: _, en: noWord, hex: _) => '',
    (:final zh, en: '', hex: _) => zh,
    (zh: _, :final en, hex: _) => en,
  };
  final chunks = <MakerChunk>[];
  void add(String part, String text) {
    if (text.trim().isNotEmpty) chunks.add((text: text.trim(), part: part));
  }

  for (final dim in ['base.gender', 'base.age', 'base.build', 'base.mood']) {
    add('base', word(dim));
  }
  for (final part in makerParts) {
    if (part.loose) continue;
    final color = word('${part.id}.color');
    if (part.noun.isNotEmpty) {
      add(part.id, color.isEmpty ? '' : '$color ${part.noun}');
      for (final d in part.dims) {
        if (d.swatch) continue;
        final other = word('${part.id}.dye2');
        add(
          part.id,
          word(d.id).replaceAll('{c}', other.isEmpty ? 'two-tone' : other),
        );
      }
      continue;
    }
    if (!part.wear) {
      for (final d in part.dims) {
        add(part.id, word(d.id));
      }
      continue;
    }
    final kind = word('${part.id}.kind');
    if (kind.isEmpty) continue;
    final item = color.isEmpty || kind.contains(color)
        ? kind
        : kind.startsWith('holding ')
        ? 'holding $color ${kind.substring(8)}'
        : '$color $kind';
    final how = word('${part.id}.wear');
    add(part.id, how.contains('{o}') ? how.replaceAll('{o}', item) : item);
    if (!how.contains('{o}')) add(part.id, how);
  }
  if (!chunks.any((c) => makerPartById[c.part]!.wear)) {
    add('base', word('base.set'));
  }
  return chunks;
}

/// 标签整条;[wear] 给了就只要衣服(true)或只要长相(false)。
String makerTags(CharacterDesign design, {bool? wear}) => [
  for (final c in tagChunks(design))
    if (wear == null || _isWear(c, design) == wear) c.text,
].join(', ');

/// 「一套」代写的衣服挂在「整体」下面,也算衣服。
bool _isWear(MakerChunk c, CharacterDesign design) =>
    makerPartById[c.part]!.wear || c.text == design.picks['base.set']?.en;

/// Agent 交角色设计的标签。
const characterDesignTag = 'character-design';

/// 读 `<character-design>` 里的 JSON:换了哪几项、几张图的提示词、要不要现在就出。
/// 读不了返回 null。[words] 是词库,用来补上没写的颜色。
({CharacterDesign design, List<String> dims, List<MakerShot> shots, bool draw})?
applyDesignReply(
  CharacterDesign design,
  String json, {
  Map<String, List<MakerWord>> words = const {},
}) {
  final j = decodeAgentJson(json);
  if (j is! Map) return null;
  String str(Object? v) => v is String ? v.trim() : '';
  final change = <String, MakerPick?>{};
  if (j['slots'] case final Map slots) {
    for (final MapEntry(:key, :value) in slots.entries) {
      final dim = '$key';
      final part = partOfDim(dim);
      if (part == null) continue;
      if (value == null || value == '') {
        change[dim] = null;
        continue;
      }
      final (zh, en, hex) = value is Map
          ? (str(value['zh']), str(value['en']), str(value['hex']))
          : (str(value), str(value), '');
      if (zh.isEmpty && en.isEmpty) continue;
      final source = part.dims.firstWhere((d) => d.id == dim).words;
      final known = words[source]
          ?.where((w) => w.zh == zh || w.en == en && en.isNotEmpty)
          .firstOrNull;
      change[dim] = (
        zh: zh.isEmpty ? en : zh,
        en: en.isEmpty ? known?.en ?? '' : en,
        hex: RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)
            ? hex
            : known?.hex ?? '',
      );
    }
  }
  var next = design.withPicks(change);
  final nl = str(j['nl']);
  if (nl.isNotEmpty) next = next.copyWith(nl: nl, nlOld: false);
  final texts = {
    for (final key in makerTexts.keys)
      if (str(j[key]) case final t when t.isNotEmpty) key: t,
  };
  if (texts.isNotEmpty) next = next.copyWith(texts: {...next.texts, ...texts});
  final shots = <MakerShot>[
    if (j['shots'] case final List list)
      for (final s in list)
        if (s is Map &&
            makerShots.contains(s['kind']) &&
            str(s['prompt']).isNotEmpty)
          (kind: '${s['kind']}', prompt: str(s['prompt']), images: const []),
  ];
  return (
    design: next,
    dims: [
      for (final d in change.keys)
        if (design.picks[d] != next.picks[d]) d,
    ],
    shots: shots,
    draw: j['draw'] == true,
  );
}

/// 「[kind]」出多大:照 [base](现在的画面大小)的面积,立绘竖着 2:3,设定表横着 16:9。
({int width, int height}) makerSize(
  String kind,
  ({int width, int height}) base,
) {
  final area = base.width * base.height;
  final ratio = kind == '设定表' ? 16 / 9 : 2 / 3;
  int step(double v) => (v / 64).round() * 64;
  var width = 64;
  // 宽从小往大找面积最接近的,不用开方。
  while ((width + 64) * (width + 64) / ratio <= area * 1.04) {
    width += 64;
  }
  return (width: width, height: step(width / ratio));
}

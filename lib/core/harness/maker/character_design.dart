import '../../../data/services/character_json.dart' show joinOutfit;
import '../manga/manga_story.dart' show decodeAgentJson;
import 'maker_parts.dart';

/// 一项选了什么:中文、英文、颜色。自己打的字还没有英文时 [en] 是空串。
typedef MakerPick = ({String zh, String en, String hex});

/// 一件小饰品挪到了哪:往右 [x] 格、往下 [y] 格(小人的脸宽 26 格),放大 [size] 倍,
/// 顺时针转 [turn] 度,[flip] 是换到身子另一边。成对的往两边一起挪。
typedef MakerFit = ({double x, double y, double size, double turn, bool flip});

const makerFit0 = (x: 0.0, y: 0.0, size: 1.0, turn: 0.0, flip: false);

/// 收进合理的范围,不让它跑出画面找不着。
MakerFit clampFit(MakerFit f) => (
  x: f.x.clamp(-60, 60).toDouble(),
  y: f.y.clamp(-80, 80).toDouble(),
  size: f.size.clamp(0.3, 3).toDouble(),
  turn: (f.turn + 180) % 360 - 180,
  flip: f.flip,
);

/// 连衣裙、制服、连体衣这种一件顶全身的,归「全身」那一格:2026-12-24 以前它们放在「内搭」里,
/// Agent 也会写错格。
Map<String, MakerPick?> _whole(Map<String, MakerPick?> picks) {
  final on = picks['inner.kind'];
  if (on == null || picks['dress.kind'] != null) return picks;
  final whole = RegExp(
    r'\b(dress|gown|qipao|cheongsam|kimono|yukata|habit|nurse uniform|'
    r'coveralls|jumpsuit|bodysuit|pilot suit)\b(?! shirt)|连衣裙|连体|旗袍|和服',
  ).hasMatch('${on.en.toLowerCase()} ${on.zh}');
  return !whole
      ? picks
      : {
          for (final MapEntry(:key, :value) in picks.entries)
            key.replaceFirst('inner.', 'dress.'): value,
        };
}

/// 「异色瞳」原来是瞳孔的一种,2026-12-24 起两只眼睛各选各的颜色:换成给右边那只配个对比色。
Map<String, MakerPick?> _twoEyes(
  Map<String, MakerPick?> picks, [
  Map<String, MakerPick> had = const {},
]) {
  final odd = {
    for (final MapEntry(:key, :value) in picks.entries)
      if (makerMix.contains(baseDim(key)) &&
          RegExp('heterochromia|异色').hasMatch('${value?.en} ${value?.zh}'))
        key,
  };
  if (odd.isEmpty) return picks;
  final hex = (picks['eyes.color'] ?? had['eyes.color'])?.hex ?? '';
  final n = hex.length < 7 ? 0 : int.tryParse(hex.substring(1, 7), radix: 16);
  final warm = ((n ?? 0) >> 16) > ((n ?? 0) & 255);
  return {
    for (final MapEntry(:key, :value) in picks.entries)
      if (!odd.contains(key)) key: value,
    if (picks['eyes.color2'] == null && had['eyes.color2'] == null)
      'eyes.color2': warm
          ? (zh: '天蓝', en: 'sky blue', hex: '#38BDF8')
          : (zh: '金色', en: 'golden', hex: '#EAB308'),
  };
}

/// 正在搭的一个角色。[picks] 是每一项选了什么(键是 [MakerDim] 的 id,第二件起带 `#2`);
/// [fits] 是挪过位置的那几件;
/// [nl] 是 Agent 写的英文描述,[nlOld] 是写好之后又改过搭配;
/// 其余几项是设定。不可变,改用 [copyWith]。
class CharacterDesign {
  const CharacterDesign({
    required this.id,
    this.picks = const {},
    this.fits = const {},
    this.nl = '',
    this.nlOld = false,
    this.texts = const {},
    this.aside = const {},
  });

  final String id;
  final Map<String, MakerPick> picks;
  final Map<String, MakerFit> fits;
  final String nl;
  final bool nlOld;

  /// 设定的几段字,键见 [makerTexts]。
  final Map<String, String> texts;

  /// 穿「全身」时换下来的内搭、下装,和选下装时换下来的「全身」:脱掉它就穿回去
  /// (2026-12-24 用户反馈「清空全身后不恢复」)。
  // ponytail: 只记在内存里,重开软件就忘了;要跨次记得再写进 toJson。
  final Map<String, MakerPick> aside;

  String text(String key) => texts[key] ?? '';
  String get name => text('name').trim();

  /// 什么都还没写。
  bool get isBlank =>
      picks.isEmpty && nl.isEmpty && texts.values.every((t) => t.isEmpty);

  /// 一件摆在哪。
  MakerFit fitOf(String item) => fits[item] ?? _rest(item);

  /// 没挪过时在哪:手里拿的双数件拿在另一只手上,别的都在原处。
  static MakerFit _rest(String item) =>
      RegExp(r'^hold\..*#[2468]$').hasMatch(item)
      ? (x: 0, y: 0, size: 1, turn: 0, flip: true)
      : makerFit0;

  CharacterDesign copyWith({
    Map<String, MakerPick>? picks,
    Map<String, MakerFit>? fits,
    String? nl,
    bool? nlOld,
    Map<String, String>? texts,
    Map<String, MakerPick>? aside,
  }) => CharacterDesign(
    id: id,
    picks: picks == null ? this.picks : Map.unmodifiable(picks),
    fits: fits == null ? this.fits : Map.unmodifiable(fits),
    nl: nl ?? this.nl,
    nlOld: nlOld ?? this.nlOld,
    texts: texts == null ? this.texts : Map.unmodifiable(texts),
    aside: aside == null ? this.aside : Map.unmodifiable(aside),
  );

  /// 挪一件;给 null 是放回原处。
  CharacterDesign withFit(String item, MakerFit? fit) => copyWith(
    fits: {
      for (final MapEntry(:key, :value) in fits.entries)
        if (key != item) key: value,
      if (fit != null) item: clampFit(fit),
    },
    nlOld: nlOld || nl.isNotEmpty,
  );

  /// 换掉几项(null 是清空);搭配变了,写好的英文描述就旧了。画面那几项不算。
  /// 换成另一件东西的,挪过的位置作废。穿上「全身」的一件,没一起选的内搭、下装换下来
  /// (没袖子的裙子里面看得见内搭,留着;之后再加的内搭也穿在里面);再选下装,「全身」的换下来。
  /// 换下来的收在 [aside],脱掉顶替它的那件就穿回去。
  CharacterDesign withPicks(Map<String, MakerPick?> change) {
    final next = {...picks}, moved = {...fits};
    var look = false;
    // 去掉中间一件,后面的往前补上,颜色和位置跟着走。
    void closeUp(String dim) {
      for (final (i, from) in wornOf(next, dim).indexed) {
        final to = i == 0 ? dim : '$dim#${i + 1}';
        if (from == to) continue;
        next[to] = next.remove(from)!;
        if (colorKey(from) case final had?) {
          final color = next.remove(had), key = colorKey(to)!;
          color == null ? next.remove(key) : next[key] = color;
        }
        final fit = moved.remove(from) ?? _rest(from);
        fit == _rest(to) ? moved.remove(to) : moved[to] = fit;
      }
    }

    bool puts(String part) =>
        !picks.containsKey('$part.kind') &&
        (change['$part.kind'] ?? _none).en != noWord;
    final dress = change['dress.kind'];
    final off = puts('dress')
        ? [
            if (!_sleeveless.hasMatch('${dress!.en} ${dress.zh}')) 'inner',
            'bottom',
          ]
        : puts('bottom')
        ? const ['dress']
        : const <String>[];
    final all = {
      for (final part in off)
        for (final d in makerPartById[part]!.dims) d.id: null,
      ...change,
    };
    for (final MapEntry(:key, :value) in all.entries) {
      if (partOfDim(key) == null || next[key] == value) continue;
      if (value?.zh != next[key]?.zh) moved.remove(key);
      value == null ? next.remove(key) : next[key] = value;
      if (!key.startsWith('scene.')) look = true;
    }
    makerMany.followedBy(makerMix).forEach(closeUp);
    String partOf(String key) => key.split('.').first;
    // 这次自己选了、或明说不要的格,原来收着的那件不要了。
    final kept = {
      for (final MapEntry(:key, :value) in aside.entries)
        if (!change.containsKey('${partOf(key)}.kind')) key: value,
      for (final MapEntry(:key, :value) in picks.entries)
        if (off.contains(partOf(key)) && !next.containsKey(key)) key: value,
    };
    final done = copyWith(
      picks: next,
      fits: moved,
      nlOld: nlOld || look && nl.isNotEmpty,
      aside: kept,
    );
    bool gone(String part) =>
        picks.containsKey('$part.kind') && !next.containsKey('$part.kind');
    // 脱掉了「全身」的,内搭、下装穿回去;自己脱掉下装的,「全身」的穿回去。
    final back = {
      for (final MapEntry(:key, :value) in kept.entries)
        if (switch (partOf(key)) {
              'dress' => gone('bottom') && !off.contains('bottom'),
              _ => gone('dress'),
            } &&
            !next.containsKey('${partOf(key)}.kind'))
          key: value,
    };
    return back.isEmpty
        ? done
        : done
              .copyWith(
                aside: {
                  for (final MapEntry(:key, :value) in kept.entries)
                    if (!back.containsKey(key)) key: value,
                },
              )
              .withPicks(back);
  }

  /// 没袖子的「全身」:里面的内搭看得见。
  static final _sleeveless = RegExp(
    r'\b(sundress|pinafore|halter|sleeveless|camisole|jumper dress)\b|吊带|背心裙|挂脖|无袖',
  );

  static const MakerPick _none = (zh: '', en: noWord, hex: '');

  Map<String, Object> toJson() => {
    'id': id,
    'picks': {
      for (final MapEntry(:key, :value) in picks.entries)
        key: [value.zh, value.en, value.hex],
    },
    if (fits.isNotEmpty)
      'fits': {
        for (final MapEntry(:key, value: f) in fits.entries) key: fitJson(f),
      },
    if (nl.isNotEmpty) 'nl': nl,
    if (nlOld) 'nlOld': true,
    'texts': texts,
  };

  factory CharacterDesign.fromJson(Map<String, dynamic> j) => CharacterDesign(
    id: '${j['id']}',
    picks: Map.unmodifiable(
      _twoEyes(
        _whole({
          for (final MapEntry(:key, :value)
              in (j['picks'] as Map? ?? const {}).entries)
            if (partOfDim('$key') != null && value is List && value.length == 3)
              '$key': (
                zh: '${value[0]}',
                en: '${value[1]}',
                hex: '${value[2]}',
              ),
        }),
      ).cast<String, MakerPick>(),
    ),
    fits: Map.unmodifiable({
      for (final MapEntry(:key, :value)
          in (j['fits'] as Map? ?? const {}).entries)
        if (makerMany.contains(baseDim('$key')) && partOfDim('$key') != null)
          '$key': ?readFit(value),
    }),
    nl: '${j['nl'] ?? ''}',
    nlOld: j['nlOld'] == true,
    texts: Map.unmodifiable({
      for (final key in makerTexts.keys)
        if ((j['texts'] as Map?)?[key] case final String t) key: t,
    }),
  );
}

/// 位置写成 JSON(存盘和 Agent 写的是同一种)。
Map<String, Object> fitJson(MakerFit f) => {
  'x': f.x,
  'y': f.y,
  'size': f.size,
  'turn': f.turn,
  if (f.flip) 'flip': true,
};

/// 没写的项照 [from];不是对象返回 null。
MakerFit? readFit(Object? json, [MakerFit from = makerFit0]) {
  if (json is! Map) return null;
  double at(String key, double or) =>
      json[key] is num ? (json[key] as num).toDouble() : or;
  return clampFit((
    x: at('x', from.x),
    y: at('y', from.y),
    size: at('size', from.size),
    turn: at('turn', from.turn),
    flip: json['flip'] is bool ? json['flip'] as bool : from.flip,
  ));
}

/// [dim] 这一项选了的几件的键,照号排;只能选一件的项最多一个。
List<String> wornOf(Map<String, MakerPick> picks, String dim) => [
  if (picks.containsKey(dim)) dim,
  if (makerMany.contains(dim) || makerMix.contains(dim))
    for (var n = 2; n <= makerMost; n++)
      if (picks.containsKey('$dim#$n')) '$dim#$n',
];

/// 两只眼睛的 [dim] 各选了什么:[right] 是画面右边那只,没单独选过就和左边一样。
List<MakerPick> eyeOf(
  Map<String, MakerPick> picks,
  String dim, {
  required bool right,
}) {
  final own = right ? wornOf(picks, makerEyes[dim]!) : const <String>[];
  return [
    for (final key in own.isEmpty ? wornOf(picks, dim) : own) picks[key]!,
  ];
}

/// 眼睛的标签:两只一样时一项一条;不一样时一只一条,左右照画面上的。
List<String> _eyeTags(
  Map<String, MakerPick> picks,
  String Function(MakerPick?) word,
) {
  ({String color, List<String> pupils}) eye(bool right) => (
    color: word(eyeOf(picks, 'eyes.color', right: right).firstOrNull),
    pupils: [
      for (final p in eyeOf(picks, 'eyes.pupil', right: right))
        if (word(p) case final w when w.isNotEmpty) w,
    ],
  );
  // 「ringed eyes」放在 eye 前面,「slit pupils」接在后面。
  String one(({String color, List<String> pupils}) e, String side) {
    final look = [
      e.color,
      for (final p in e.pupils)
        if (p.endsWith(' eyes')) p.substring(0, p.length - 5),
      'eye',
    ].where((w) => w.isNotEmpty).join(' ');
    final pupils = [
      for (final p in e.pupils)
        if (!p.endsWith(' eyes')) p.replaceAll('pupils', 'pupil'),
    ].join(' and ');
    return '$look${pupils.isEmpty ? '' : ' with $pupils'} on the $side';
  }

  final left = eye(false), right = eye(true);
  final shape = word(picks['eyes.shape']);
  if (left.color == right.color &&
      left.pupils.join('\n') == right.pupils.join('\n')) {
    return [
      if (left.color.isNotEmpty) '${left.color} eyes',
      shape,
      ...left.pupils,
    ];
  }
  return [
    if (left.color != right.color) 'heterochromia',
    one(left, 'left'),
    one(right, 'right'),
    shape,
  ];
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

/// 角色的一种图:哪一种、从设定里取了什么(给用户看的一句)、提示词、出好的文件。
typedef MakerShot = ({
  String kind,
  String idea,
  String prompt,
  List<String> images,
});

/// 一格选了什么,连成短短一句(「炭灰毡帽 · 红蝴蝶结」「银白 · 水母头 · 齐刘海」);没选是空串。
String partSummary(MakerPart part, Map<String, MakerPick> picks) {
  final words = <String>[];
  var alone = '';
  for (final d in part.dims) {
    // 穿戴的颜色跟着款式写;还没挑款式的只写颜色。
    if (d.swatch && part.wear) {
      final c = picks[d.id];
      if (c != null) alone = makerLabel(c.zh, c.en);
      continue;
    }
    for (final key in wornOf(picks, d.id)) {
      final label = makerLabel(picks[key]!.zh, picks[key]!.en);
      final color = switch (picks[colorKey(key)]) {
        final c? when picks[key]!.en != noWord => makerLabel(c.zh, c.en),
        _ => '',
      };
      // Agent 爱把颜色也写进款式里(「冷灰加固数据箱」):不写两遍。
      final gap = RegExp(r'[a-zA-Z]$').hasMatch(color) ? ' ' : '';
      words.add(label.contains(color) ? label : '$color$gap$label');
    }
  }
  return words.isEmpty ? alone : words.join(' · ');
}

/// 提词器上的一小段:字、出自哪一格。
typedef MakerChunk = ({String text, String part});

/// 一项的英文。还没翻成英文的(自己打的字)先照原样写,看得见缺哪里;明说不要的是空串。
String _said(MakerPick? pick) => switch (pick) {
  null => '',
  (zh: _, en: noWord, hex: _) => '',
  (:final zh, en: '', hex: _) => zh,
  (zh: _, :final en, hex: _) => en,
};

/// 戴着的一件([key] 如 `hat.kind#2`)连颜色的英文。
String wornWords(Map<String, MakerPick> picks, String key) {
  final kind = _said(picks[key]), color = _said(picks[colorKey(key)]);
  return kind.isEmpty || color.isEmpty || kind.contains(color)
      ? kind
      : kind.startsWith('holding ')
      ? 'holding $color ${kind.substring(8)}'
      : '$color $kind';
}

/// 把选好的拼成标签,一格接一格。「画面」那格不算角色,不拼;选了「一套」、还没有任何衣服时
/// 先写那一套的衣服。
List<MakerChunk> tagChunks(CharacterDesign design) {
  final picks = design.picks;
  String word(String dim) => _said(picks[dim]);
  final chunks = <MakerChunk>[];
  void add(String part, String text) {
    if (text.trim().isNotEmpty) chunks.add((text: text.trim(), part: part));
  }

  for (final dim in ['base.gender', 'base.age', 'base.build', 'base.mood']) {
    add('base', word(dim));
  }
  for (final part in makerParts) {
    if (part.loose) continue;
    if (part.id == 'eyes') {
      for (final tag in _eyeTags(picks, _said)) {
        add(part.id, tag);
      }
      continue;
    }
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
        for (final key in wornOf(picks, d.id)) {
          add(part.id, word(key));
        }
      }
      continue;
    }
    for (final key in wornOf(picks, '${part.id}.kind')) {
      final item = wornWords(picks, key);
      if (item.isEmpty) continue;
      final how = word('${part.id}.wear');
      add(part.id, how.contains('{o}') ? how.replaceAll('{o}', item) : item);
      if (!how.contains('{o}')) add(part.id, how);
    }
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

/// 存进角色库的那套服装:照选的是哪一格拆成几件(2026-12-30 用户要求默认拆好)。
/// 「一套」代写的分不出是哪几件,照旧一整段。
String makerOutfit(CharacterDesign design) {
  const names = {
    'hat': '头饰',
    'neck': '上',
    'outer': '上',
    'inner': '上',
    'gloves': '上',
    'dress': '全身',
    'waist': '中',
    'bottom': '下',
    'legs': '下',
    'shoes': '下',
    'hold': '随身',
    'back': '随身',
  };
  final parts = <String, List<String>>{};
  for (final c in tagChunks(design)) {
    if (!_isWear(c, design)) continue;
    (parts[names[c.part] ?? ''] ??= []).add(c.text);
  }
  return joinOutfit([
    for (final MapEntry(:key, :value) in parts.entries)
      (name: key, text: value.join(', ')),
  ]);
}

/// 「一套」代写的衣服挂在「整体」下面,也算衣服。
bool _isWear(MakerChunk c, CharacterDesign design) =>
    makerPartById[c.part]!.wear || c.text == design.picks['base.set']?.en;

/// Agent 交角色设计的标签。
const characterDesignTag = 'character-design';

/// 读 `<character-design>` 里的 JSON:换了哪几项、几张图的提示词、要不要现在就出。
/// 读不了返回 null。[words] 是词库,用来补上没写的颜色。
({
  CharacterDesign design,
  List<String> dims,
  Set<String> moved,
  List<MakerShot> shots,
  bool draw,
})?
applyDesignReply(
  CharacterDesign design,
  String json, {
  Map<String, List<MakerWord>> words = const {},
}) {
  final j = decodeAgentJson(json);
  if (j is! Map) return null;
  String str(Object? v) => v is String ? v.trim() : '';
  var change = <String, MakerPick?>{};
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
      final source = part.dims.firstWhere((d) => d.id == baseDim(dim)).words;
      final known = words[source]
          ?.where((w) => w.zh == zh || w.en == en && en.isNotEmpty)
          .firstOrNull;
      change[dim] = (
        zh: zh.isEmpty ? en : zh,
        en: en.isEmpty ? known?.en ?? '' : en,
        hex: RegExp(r'^#[0-9a-fA-F]{6}(-#[0-9a-fA-F]{6})?$').hasMatch(hex)
            ? hex
            : known?.hex ?? '',
      );
    }
  }
  change = _twoEyes(_whole(change), design.picks);
  var next = design.withPicks(change);
  final moved = <String>{};
  if (j['fits'] case final Map fits) {
    for (final MapEntry(:key, :value) in fits.entries) {
      final item = '$key';
      if (!makerMany.contains(baseDim(item)) || partOfDim(item) == null) {
        continue;
      }
      moved.add(item);
      if (!next.picks.containsKey(item)) continue;
      next = next.withFit(item, readFit(value, next.fitOf(item)));
    }
  }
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
          (
            kind: '${s['kind']}',
            idea: str(s['idea']),
            prompt: str(s['prompt']),
            images: const [],
          ),
  ];
  return (
    design: next,
    dims: [
      for (final d in change.keys)
        if (design.picks[d] != next.picks[d]) d,
      for (final d in moved)
        if (design.fits[d] != next.fits[d]) d,
    ],
    moved: moved,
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

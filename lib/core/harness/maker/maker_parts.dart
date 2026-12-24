import 'dart:math' as math;

import '../../../l10n/l10n.dart';

/// 词库里的一个词:分组、中文、英文、颜色(`#RRGGBB`,从上到下渐变的是 `#RRGGBB-#RRGGBB`,没有是空串)。
/// 英文是 [noWord] 时表示「明说不要」(不戴、空手),不写进提示词;空串时只有中文(给 Agent 看的)。
typedef MakerWord = ({String group, String zh, String en, String hex});

/// 「明说不要」的英文。
const noWord = '-';

/// 一格里的一项。[words] 是它在词库(`assets/maker/words.tsv`)里用的那一类;[swatch] 时画成色点。
typedef MakerDim = ({String id, String name, String words, bool swatch});

/// 一格(清单里一行、人形上一块)。[noun] 不空时颜色写成「颜色 + 它」(silver hair),
/// 空的把颜色加在第一项前面(charcoal fedora)。[wear] 是穿戴的东西,存进角色库的「服装」;
/// 否则是长相,存进「特征」。[loose] 不长在人形上(整体、画面)。
typedef MakerPart = ({
  String id,
  String name,
  String noun,
  bool wear,
  bool loose,
  List<MakerDim> dims,
});

MakerDim _dim(String id, String name, [String? words]) =>
    (id: id, name: name, words: words ?? id, swatch: false);
MakerDim _color(String id, String name, String words) =>
    (id: id, name: name, words: words, swatch: true);

MakerPart _wear(String id, String name, {List<MakerDim> more = const []}) => (
  id: id,
  name: name,
  noun: '',
  wear: true,
  loose: false,
  dims: [_dim('$id.kind', '款式'), _color('$id.color', '颜色', 'cloth'), ...more],
);

/// 全部的格,按清单上的顺序。名字存中文原文,显示时 `tr`。
final makerParts = List<MakerPart>.unmodifiable([
  (
    id: 'base',
    name: '整体',
    noun: '',
    wear: false,
    loose: true,
    dims: [
      _dim('base.set', '一套'),
      _dim('base.job', '身份'),
      _dim('base.gender', '性别'),
      _dim('base.age', '年纪'),
      _dim('base.build', '身形'),
      _dim('base.mood', '气质'),
      _dim('base.mode', '繁简'),
    ],
  ),
  _wear('hat', '帽子和头饰'),
  (
    id: 'hair',
    name: '头发',
    noun: 'hair',
    wear: false,
    loose: false,
    dims: [
      _color('hair.color', '发色', 'hair.color'),
      _dim('hair.length', '长度'),
      _dim('hair.back', '轮廓'),
      _dim('hair.bangs', '刘海'),
      _dim('hair.side', '侧发'),
      _dim('hair.tie', '扎法'),
      _dim('hair.ahoge', '呆毛'),
      _dim('hair.dye', '染法'),
      _color('hair.dye2', '第二种颜色', 'hair.dye2'),
    ],
  ),
  (
    id: 'eyes',
    name: '眼睛',
    noun: 'eyes',
    wear: false,
    loose: false,
    dims: [
      _color('eyes.color', '瞳色', 'eyes.color'),
      _color('eyes.color2', '右边瞳色', 'eyes.color'),
      _dim('eyes.shape', '眼型'),
      _dim('eyes.pupil', '瞳孔'),
      _dim('eyes.pupil2', '右边瞳孔', 'eyes.pupil'),
    ],
  ),
  (
    id: 'face',
    name: '脸和耳饰',
    noun: '',
    wear: false,
    loose: false,
    dims: [
      _dim('face.look', '表情'),
      _dim('face.mark', '妆和痣'),
      _dim('face.glasses', '眼镜'),
      _dim('face.ear', '耳朵'),
    ],
  ),
  _wear('neck', '颈和胸前'),
  _wear('outer', '外套', more: [_dim('outer.wear', '穿法')]),
  _wear('inner', '内搭'),
  _wear('dress', '全身'),
  _wear('gloves', '手'),
  _wear('hold', '手里拿的'),
  _wear('back', '背后'),
  _wear('waist', '腰'),
  _wear('bottom', '下装'),
  _wear('legs', '袜子'),
  _wear('shoes', '鞋'),
  (
    id: 'scene',
    name: '画面',
    noun: '',
    wear: false,
    loose: true,
    dims: [_dim('scene.pose', '姿势'), _dim('scene.gaze', '视线')],
  ),
]);

final Map<String, MakerPart> makerPartById = Map.unmodifiable({
  for (final p in makerParts) p.id: p,
});

/// 能一次戴好几件、位置能自己挪的项(2026-12-24 用户要求)。第二件起的键是「项#2」「项#3」……,
/// 颜色跟同一个号:`hat.kind#2` 的颜色是 `hat.color#2`。
const makerMany = {
  'hat.kind',
  'neck.kind',
  'gloves.kind',
  'hold.kind',
  'back.kind',
  'waist.kind',
  'legs.kind',
  'face.mark',
  'face.glasses',
  'face.ear',
};

/// 两只眼睛能不一样的项 → 画面右边那只自己的项(2026-12-24 用户要求);右边的空着就是两只一样。
const makerEyes = {'eyes.color': 'eyes.color2', 'eyes.pupil': 'eyes.pupil2'};

/// 能几种叠在一起的项:点一个加一个。键和戴好几件的一样带号。
const makerMix = {'eyes.pupil', 'eyes.pupil2'};

/// 一项最多戴几件。
const makerMost = 8;

/// 「hat.kind#2」→「hat.kind」。
String baseDim(String key) => key.split('#').first;

/// 一件的颜色记在哪个键上;脸上的没有颜色,是 null。
String? colorKey(String item) =>
    item.contains('.kind') ? item.replaceFirst('.kind', '.color') : null;

/// 项(或第几件)的键 → 它在哪一格。认不出的是 null。
MakerPart? partOfDim(String key) {
  final dim = baseDim(key);
  final part = makerPartById[dim.split('.').first];
  if (part == null || !part.dims.any((d) => d.id == dim)) return null;
  if (key == dim) return part;
  final n = int.tryParse(key.substring(dim.length + 1)) ?? 0;
  return n >= 2 &&
          n <= makerMost &&
          (makerMix.contains(dim) ||
              makerMany.contains(dim.replaceFirst('.color', '.kind')))
      ? part
      : null;
}

/// 词库:哪一类 → 它的词,照文件里的先后。
Map<String, List<MakerWord>> parseMakerWords(String tsv) {
  final found = <String, List<MakerWord>>{};
  for (final line in tsv.split('\n')) {
    if (line.isEmpty || line.startsWith('#')) continue;
    final r = line.trimRight().split('\t');
    if (r.length < 3) continue;
    String at(int i) => i < r.length ? r[i] : '';
    (found[r[0]] ??= []).add((group: r[1], zh: r[2], en: at(3), hex: at(4)));
  }
  return found;
}

/// 设定里的配色「纯白 60%、薄荷绿 30%、绯红与明黄 10%」读成一段段的颜色,画成色条;
/// 颜色名照词库找,找不到的那段是空的。没写百分比的不算。
List<({double share, List<String> hexes})> readPalette(
  Map<String, List<MakerWord>> words,
  String text,
) {
  final named = [
    for (final dim in const ['cloth', 'hair.color', 'eyes.color'])
      for (final w in words[dim] ?? const <MakerWord>[])
        if (w.hex.length == 7) w,
  ];
  String? find(String raw) {
    final name = raw.trim().toLowerCase();
    if (name.isEmpty) return null;
    MakerWord? best;
    // 名字里带着的词挑最长的;一样长的挑靠后的(「夜蓝紫」是紫)。
    int rank(MakerWord w) {
      final zh = name.lastIndexOf(w.zh), en = name.lastIndexOf(w.en);
      return zh >= 0
          ? w.zh.length * 1000 + zh
          : en >= 0
          ? w.en.length * 1000 + en
          : -1;
    }

    for (final w in named) {
      if (rank(w) > (best == null ? -1 : rank(best))) best = w;
    }
    final tail = name.replaceFirst(RegExp(r'色$'), '');
    best ??= tail.isEmpty
        ? null
        : named.where((w) => w.zh.endsWith(tail[tail.length - 1])).firstOrNull;
    return best?.hex;
  }

  return [
    for (final m in RegExp(r'([^%％]*?)(\d+(?:\.\d+)?)\s*[%％]').allMatches(text))
      (
        share: double.parse(m[2]!),
        hexes: [
          for (final name in m[1]!.split(RegExp(r'[、,，;；/／+&与和及\s]+|\band\b')))
            ?find(name),
        ],
      ),
  ];
}

/// 自己配的渐变 `#上-#下`:名字从词库里找,上下两头各用最接近的那个颜色叫。
({String zh, String en, String hex}) makerGradient(
  Map<String, List<MakerWord>> words,
  String hex,
) {
  // 换算成 OKLab 再比(照人眼看的差别);明暗看轻一点,不然亮绿会叫成黄。
  List<double> lab(String hex) {
    final [r, g, b] = [
      for (final i in const [1, 3, 5])
        math.pow(int.parse(hex.substring(i, i + 2), radix: 16) / 255, 2.2),
    ];
    final l = math.pow(0.4122 * r + 0.5363 * g + 0.0514 * b, 1 / 3);
    final m = math.pow(0.2119 * r + 0.6807 * g + 0.1074 * b, 1 / 3);
    final s = math.pow(0.0883 * r + 0.2817 * g + 0.6300 * b, 1 / 3);
    return [
      (0.2105 * l + 0.7936 * m - 0.0041 * s) * 0.63,
      1.9780 * l - 2.4286 * m + 0.4506 * s,
      0.0259 * l + 0.7828 * m - 0.8087 * s,
    ];
  }

  final named = [
    for (final w in [...?words['eyes.color'], ...?words['cloth']])
      if (w.hex.length == 7) w,
  ];
  MakerWord near(String hex) {
    final c = lab(hex);
    double far(MakerWord w) {
      final o = lab(w.hex);
      return [for (var i = 0; i < 3; i++) math.pow(c[i] - o[i], 2)]
          .fold(0, (sum, d) => sum + d);
    }

    return named.reduce((a, b) => far(b) < far(a) ? b : a);
  }

  final [top, low] = [for (final h in hex.split('-')) near(h)];
  String joined(String en) => en.replaceAll(' ', '-');
  return top.en == low.en
      ? (zh: '${top.zh}渐变', en: '${top.en} gradient', hex: hex)
      : (
          zh: '${top.zh}到${low.zh}',
          en: '${joined(top.en)}-to-${joined(low.en)} gradient',
          hex: hex,
        );
}

/// 词显示成什么:中文界面写中文,别的语言写英文(没有英文的写中文)。
// ponytail: 九百多个词不进译文表;要日文名时给词库加一列。
String makerLabel(String zh, String en) =>
    currentLanguage.startsWith('zh') || en.isEmpty || en == noWord ? zh : en;

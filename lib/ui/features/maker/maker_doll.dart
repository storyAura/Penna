import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../core/theme.dart';
import '../studio/design_card.dart';

part 'maker_pose.dart';

/// 一件素材(`assets/maker/art.tsv` 的一行,`tool/make_maker_art.py` 生成):图、是哪个词、
/// 第几层(数字小的在后面)、摆在哪。[main] 是整件都是固定颜色时换颜色该换的那个色;
/// [split] 的前襟从正中分得开;[cap] 是扣在头上的帽子,高过它的头发不画;[arms] 的袖子
/// 盖得住里面那件的;[loose] 是宽袖垂到哪;[legs] 的裤腿分得开;[near] 不是空的就是左右一对,内沿离正中这么远。
/// [spot] 是右眼的眼珠在哪、放得下多大的圆(眼型),或虎牙长在哪(表情);[on] 是跟着谁放:
/// `mouth` 嘴、`lid` 上眼皮。[file] 是 `-` 的词没有图,由代码画。
typedef DollArt = ({
  String file,
  String dim,
  String zh,
  String en,
  int layer,
  Rect box,
  Color? main,
  bool split,
  bool cap,
  bool arms,
  double? loose,
  bool legs,
  double? near,
  ({Offset at, double r})? spot,
  String on,
});

List<DollArt> parseDollArt(String tsv) => List.unmodifiable([
  for (final line in tsv.split('\n'))
    if (line.isNotEmpty && !line.startsWith('#'))
      if (line.trimRight().split('\t') case final r)
        (
          file: r[0],
          dim: r[1],
          zh: r[2],
          en: r[3],
          layer: int.parse(r[4]),
          box: Rect.fromLTWH(
            double.parse(r[5]),
            double.parse(r[6]),
            double.parse(r[7]),
            double.parse(r[8]),
          ),
          main: r.length > 9 ? makerHex(r[9]) : null,
          split: r.last.contains('split'),
          cap: r.last.contains('cap'),
          arms: r.last.contains('arms'),
          loose: double.tryParse(
            RegExp(r'loose=([\d.]+)').firstMatch(r.last)?.group(1) ?? '',
          ),
          legs: r.last.contains('legs'),
          near: double.tryParse(
            RegExp(r'pair=([\d.]+)').firstMatch(r.last)?.group(1) ?? '',
          ),
          spot: switch (RegExp(r'spot=([\d.]+),([\d.]+),([\d.]+)')
              .firstMatch(r.last)) {
            final m? => (
              at: Offset(double.parse(m[1]!), double.parse(m[2]!)),
              r: double.parse(m[3]!),
            ),
            null => null,
          },
          on: RegExp(r'on=(\w+)').firstMatch(r.last)?.group(1) ?? '',
        ),
]);

const _skin = Color(0xFFFCE8DA), _blush = Color(0xFFF8C6BC);
const _ink = Color(0xFF2B2438);

/// 深色界面里,还没选的地方是浅灰的人台(`card` 那么黑看不清)。
const _blank = Color(0xFFCBD2DC);

/// 选了款式、没选颜色时用的灰。
const _plain = Color(0xFFB9C3D0);

/// 小人占的地方(格子数),连头顶的帽子、脚下的影子;最上面是 [dollTop]。
const dollSize = Size(68, 85), dollTop = -11.0;

/// 手臂的上沿、下沿:名牌按它分上下两截。
const dollArm = (39.0, 46.0);

/// 词库里没有像的时候,这一格先画成哪一件。
const _anyway = {
  'hat.kind': '毡帽',
  'neck.kind': '胸针',
  'outer.kind': '西装外套',
  'inner.kind': '白衬衫',
  'dress.kind': '连衣裙',
  'gloves.kind': '针织手套',
  'hold.kind': '手提箱',
  'back.kind': '双肩包',
  'waist.kind': '皮腰带',
  'bottom.kind': '西裤',
  'legs.kind': '及膝袜',
  'shoes.kind': '系带短靴',
};

final _small = RegExp(r'^(holding|with|and|on|over|in|of|the|a|to|at)$');

/// 一个词拆成能比的小块:英文一个个单词,中文两个字两个字、加上最后一个字。
Set<String> _bits(String zh, String en) {
  final han = zh.replaceAll(RegExp(r'[^\u4e00-\u9fff]'), '');
  return {
    for (final w in en.toLowerCase().split(RegExp('[^a-z]+')))
      if (w.length > 1 && !_small.hasMatch(w))
        w.endsWith('s') && w.length > 3 ? w.substring(0, w.length - 1) : w,
    for (var i = 0; i + 1 < han.length; i++) han.substring(i, i + 2),
    if (han.isNotEmpty) '${han[han.length - 1]}.',
  };
}

/// 选的词是哪一件。词库里的照原样找;自己写的、Agent 写的(「哑光炭灰头盔」)找共同的字词
/// 最多的那件,大家都有的词(「手套」)分量小。一点不像的是 null。
String? closestArt(List<DollArt> all, MakerPick pick) => _closest.putIfAbsent(
  '${all.firstOrNull?.dim} ${pick.zh} ${pick.en}',
  () => _likest(all, pick),
);

/// 找过的记着:拖着饰品走时每一格都要重搭。
final _closest = <String, String?>{};

String? _likest(List<DollArt> all, MakerPick pick) {
  if (pick.en == noWord) return null;
  for (final a in all) {
    if (a.zh == pick.zh || (pick.en.isNotEmpty && a.en == pick.en)) return a.zh;
  }
  // 「低马尾」照字面最像「低双马尾」,其实是束成一把的。
  if (RegExp('低马尾|low ponytail').hasMatch('${pick.zh} ${pick.en}')) {
    return '低束发';
  }
  final arts = {for (final a in all) a.zh: _bits(a.zh, a.en)};
  final mine = _bits(pick.zh, pick.en);
  String? best;
  var most = 0.0;
  for (final MapEntry(:key, :value) in arts.entries) {
    var score = 0.0;
    for (final bit in value.intersection(mine)) {
      score += 1 / arts.values.where((b) => b.contains(bit)).length;
    }
    if (score > most) (best, most) = (key, score);
  }
  return best;
}

/// 小人身上的一块:代码画的身体([path]),或一件素材([art])。
class DollPiece {
  DollPiece({
    required this.part,
    required this.layer,
    required this.box,
    this.path,
    this.art,
    this.item,
    this.fit = makerFit0,
    this.clip,
    this.color,
    this.recolor = false,
    this.flat = false,
    this.bare = false,
    this.fine = false,
    this.gap = 0,
    this.slice,
    this.alt,
    this.altClip,
    this.pose,
  });

  /// 点它打开哪一格。
  final String part;
  final num layer;
  final Rect box;
  final Path? path;
  final DollArt? art;

  /// 能挪的一件的键(`hat.kind#2`)和它挪到了哪。
  final String? item;
  final MakerFit fit;

  /// 只画这里面的(穿了外套时里面那件的袖子不画)。
  final Path? clip;

  /// 染成什么颜色;素材没有时照原样画。
  final Color? color;

  /// 用户选了颜色:整件固定颜色的也要换。
  final bool recolor;

  /// 眼睛不要高光。
  final bool flat;

  /// 还没选的白身子;脸红这种没有厚度的。
  final bool bare, fine;

  /// 前襟从正中往两边拉开多少。
  final double gap;

  /// 拉长时只拉这个高度(0–1)附近的一小段,上下不变形。
  final double? slice;

  /// 第二种颜色,画在 [altClip] 里(挑染、渐变)。
  final Color? alt;
  final Path? altClip;

  /// 摆姿势时整块转到、挪到哪(上面说的位置都还是站直、平举着手时的);没动的是 null。
  final Matrix4? pose;

  /// 小人身上的 [p] 在没摆姿势时是哪里。
  Offset still(Offset p) =>
      pose == null ? p : MatrixUtils.transformPoint(Matrix4.inverted(pose!), p);

  /// 裁出 [only] 这一段,转到 [pose]。
  DollPiece _moved(Matrix4 pose, {Path? only, num? layer}) => DollPiece(
    part: part,
    layer: layer ?? this.layer,
    box: box,
    path: path,
    art: art,
    item: item,
    fit: fit,
    clip: only == null || clip == null
        ? only ?? clip
        : Path.combine(PathOperation.intersect, clip!, only),
    color: color,
    recolor: recolor,
    flat: flat,
    bare: bare,
    fine: fine,
    gap: gap,
    slice: slice,
    alt: alt,
    altClip: altClip,
    pose: pose,
  );

  /// 换衣服时一起换的:一格里的东西,第二件起各算各的。
  String get id => item != null && item!.contains('#') ? item! : part;

  /// 换没换东西看它;只挪了位置不算。
  String get look =>
      '${art?.file} ${color?.toARGB32()} ${alt?.toARGB32()} $box';

  /// 一张图画成几块:从图的 [from] 到 [to](横着,0–1),原来占 [box],再照 [move] 摆过去。
  /// 左右一对、又挪过的,两边各一块,往两边一起挪。
  late final List<({double from, double to, Rect box, Matrix4 move})> stamps =
      fit == makerFit0
      ? [(from: 0, to: 1, box: box, move: Matrix4.identity())]
      : art?.near == null
      ? [(from: 0, to: 1, box: box, move: _move(box.center, fit))]
      : [
          for (final right in [false, true])
            (
              from: right ? 0.5 : 0,
              to: right ? 1 : 0.5,
              box: right
                  ? Rect.fromLTRB(0, box.top, box.right, box.bottom)
                  : Rect.fromLTRB(box.left, box.top, 0, box.bottom),
              move: _move(
                Offset(
                  (right ? 1 : -1) * (art!.near! + box.right) / 2,
                  box.center.dy,
                ),
                right
                    ? fit
                    : (
                        x: -fit.x,
                        y: fit.y,
                        size: fit.size,
                        turn: -fit.turn,
                        flip: false,
                      ),
              ),
            ),
        ];

  /// 绕自己的中心 [c] 放大、转、挪;换到另一边的先照身子正中翻过去。
  static Matrix4 _move(Offset c, MakerFit f) =>
      Matrix4.translationValues((f.flip ? -c.dx : c.dx) + f.x, c.dy + f.y, 0)
        ..rotateZ(f.turn * math.pi / 180)
        ..scaleByDouble(f.flip ? -f.size : f.size, f.size, 1, 1)
        ..translateByDouble(-c.dx, -c.dy, 0, 1);
}

/// 照选好的词搭出小人,从后往前排好。没选的地方是白身子。给了 [poses] 才照「画面」那一格
/// 摆姿势、转视线;不给就平举着手看前面(衣服看得最清楚)。
class Doll {
  Doll(
    this._design,
    List<DollArt> arts, {
    Map<String, DollPose> poses = const {},
  }) {
    for (final a in arts) {
      (_arts[a.dim] ??= []).add(a);
    }
    if (poses.isNotEmpty) {
      _stance = _named('scene.pose');
      _gaze = _named('scene.gaze') ?? (_stance == '回头看' ? '背影回眸' : null);
    }
    _body();
    _hair();
    _face();
    for (final part in makerParts) {
      if (part.wear) _wear(part.id);
    }
    for (final a in _arts['scene.pose'] ?? const <DollArt>[]) {
      // 姿势带的椅子、墙、剑……自己选了手里拿的,就不用它的剑和枪。
      if (a.zh != _stance || a.file == '-') continue;
      if ((a.zh == '拔剑' || a.zh == '举枪') && _picks.containsKey('hold.kind')) {
        continue;
      }
      pieces.add(DollPiece(part: 'scene', layer: a.layer, box: a.box, art: a));
    }
    looks = {
      for (final id in {for (final p in pieces) p.id})
        id: [
          for (final p in pieces)
            if (p.id == id) p.look,
        ].join('|'),
    };
    _strike(poses[_stance]);
    // 同一层的照放的先后(自带的 sort 不保证)。
    mergeSort(pieces, compare: byLayer);
  }

  /// 图还没读好时的空位。
  static final none = Doll._none();
  Doll._none() : _design = const CharacterDesign(id: ''), looks = const {};

  static int byLayer(DollPiece a, DollPiece b) => a.layer.compareTo(b.layer);

  final CharacterDesign _design;
  late final _picks = _design.picks;
  final _arts = <String, List<DollArt>>{};
  final pieces = <DollPiece>[];

  /// 每一格([DollPiece.id])现在的样子:哪些换了东西,比它就知道。
  late final Map<String, String> looks;

  /// 摆的哪个姿势、看哪边(词库里的中文);没摆是 null。
  String? _stance, _gaze;
  String get stance => '$_stance $_gaze';

  String? _named(String dim) => switch (_picks[dim]) {
    final p? => closestArt(_arts[dim] ?? const [], p),
    null => null,
  };

  /// [key] 选中的素材(要分前后两片的有两张);没选、不戴、没有图的是空的。
  List<DollArt> _of(String key, {String? otherwise}) {
    final dim = baseDim(key);
    final all = _arts[dim] ?? const <DollArt>[], pick = _picks[key];
    final zh = pick == null
        ? otherwise
        : pick.en == noWord
        ? null
        : closestArt(all, pick) ?? _anyway[dim] ?? otherwise;
    return [
      for (final a in all)
        if (a.zh == zh && a.file != '-') a,
    ];
  }

  Color? _hex(String dim) => makerHex(_picks[dim]?.hex);
  bool _says(String dim, String words) =>
      RegExp(words).hasMatch('${_picks[dim]?.en} ${_picks[dim]?.zh}');

  static Path _box(double x0, double y0, double x1, double y1, double r) =>
      Path()..addRRect(RRect.fromLTRBR(x0, y0, x1, y1, Radius.circular(r)));

  void _shape(
    String part,
    int layer,
    Path path, {
    Color? color,
    bool fine = false,
    bool mirror = false,
  }) {
    for (final p in [path, if (mirror) path.transform(_mirror)]) {
      pieces.add(
        DollPiece(
          part: part,
          layer: layer,
          box: p.getBounds(),
          path: p,
          color: color ?? (PennaColors.isDark ? _blank : PennaColors.card),
          bare: color == null,
          fine: fine,
        ),
      );
    }
  }

  static final _mirror = Matrix4.diagonal3Values(-1, 1, 1).storage;

  /// 身子:皮肤打底,没选衣服的地方盖一层白的。
  void _body() {
    final inner = [..._of('inner.kind'), ..._of('dress.kind')];
    final long =
        _picks.containsKey('dress.kind') || inner.any((a) => a.box.bottom > 60);
    _shape('legs', 26, _box(-7, 50, -0.7, 69, 2), color: _skin, mirror: true);
    if (!_picks.containsKey('legs.kind')) {
      _shape('legs', 27, _box(-7, 52, -0.7, 69, 2), mirror: true);
    }
    final bare = _says('shoes.kind', 'barefoot|赤脚|光脚');
    if (bare || !_picks.containsKey('shoes.kind')) {
      _shape(
        'shoes',
        40,
        _box(-8.4, 65, -0.4, 71, 2.4),
        color: bare ? _skin : null,
        mirror: true,
      );
    }
    _shape(
      'gloves',
      28,
      _box(-30, 39.6, -7, 45.2, 2.8),
      color: _skin,
      mirror: true,
    );
    _shape('inner', 28, _box(-7.4, 38, 7.4, 53, 3), color: _skin);
    if (inner.isEmpty) {
      _shape('inner', 29, _box(-25, 39, -7, 46, 2.8), mirror: true);
      _shape('inner', 30, _box(-8, 38, 8, 54, 3));
    }
    if (!_picks.containsKey('bottom.kind') && !long) {
      _shape('bottom', 34, _box(-8.4, 51, 8.4, 58, 2.6));
    }
  }

  /// 袖子盖住的地方以外:正中的身子;[skirt] 是连袖子以下的裙摆。
  static Path _torso({required bool skirt}) => Path()
    ..addPolygon([
      const Offset(-10.6, 0),
      const Offset(10.6, 0),
      const Offset(10.6, 47),
      Offset(skirt ? 15 : 10.6, 52),
      Offset(skirt ? 22 : 10.6, 90),
      Offset(skirt ? -22 : -10.6, 90),
      Offset(skirt ? -15 : -10.6, 52),
      const Offset(-10.6, 47),
    ], true);

  /// 只画露在外面的那部分:外套盖住的袖子、塞进长靴的裤腿不画。
  Path? _shows(String part, DollArt a) {
    final body = part == 'inner' || part == 'dress';
    if (body && _of('outer.kind').any((o) => o.arms)) {
      return _torso(skirt: a.loose == null);
    }
    // 上衣的下摆塞进裤腰,不从两边露出来。
    if (part == 'inner' &&
        a.layer < 34 &&
        a.loose == null &&
        _picks.containsKey('bottom.kind')) {
      final end = _of('bottom.kind').any((b) => b.legs) ? 53.0 : 58.0;
      return _rect(-60, 0, 60, 48.6)
        ..addRect(Rect.fromLTRB(-8.9, 48, 8.9, end));
    }
    final trousers =
        (part == 'bottom' || body) && a.layer < 40 && a.box.bottom > 60;
    final boots = _of('shoes.kind').firstOrNull?.box.top ?? 99;
    return trousers && boots < 62
        ? (Path()..addRect(Rect.fromLTRB(-60, 0, 60, boots + 2)))
        : null;
  }

  void _wear(String part) {
    final open = _says('outer.wear', 'open|敞|开');
    for (final key in wornOf(_picks, '$part.kind')) {
      final picked = _hex(colorKey(key)!);
      for (final a in _of(key)) {
        pieces.add(
          DollPiece(
            part: part,
            layer: a.layer,
            box: a.box,
            art: a,
            item: makerMany.contains('$part.kind') ? key : null,
            fit: _design.fitOf(key),
            clip: _shows(part, a),
            color: picked ?? _plain,
            recolor: picked != null,
            gap: a.split ? (open ? 4.2 : 1.6) : 0,
          ),
        );
      }
    }
  }

  /// 头发到哪里。
  static const _down = {
    '耳上': 29.0,
    '齐颈': 36.0,
    '锁骨': 44.0,
    '到腰': 55.0,
    '过膝': 65.0,
  };

  /// 后面那片头发拉长时,从哪里拉开(0–1);没列的整片一起拉。
  static const _stretch = {
    '波波头': 0.55,
    'A 字斜切短发': 0.5,
    '外翘短发': 0.55,
    '水母头': 0.72,
    '瀑布直发': 0.6,
    '左短右长': 0.5,
  };

  void _hair() {
    final color = _hex('hair.color') ?? PennaColors.slate100;
    final alt = _picks.containsKey('hair.dye') ? _hex('hair.dye2') : null;
    final long = switch (_picks['hair.length']) {
      final p? => _down[closestLength(p)],
      null => null,
    };
    void add(DollArt a, {Rect? box, double? slice}) {
      final at = box ?? a.box;
      pieces.add(
        DollPiece(
          part: 'hair',
          layer: a.layer,
          box: at,
          art: a,
          color: color,
          slice: slice,
          alt: alt,
          altClip: alt == null ? null : _dyed(a, at),
        ),
      );
    }

    final straight = long != null && long > 40;
    for (final a in _of('hair.back', otherwise: straight ? '瀑布直发' : '波波头')) {
      final b = a.box;
      add(
        a,
        box: long == null ? b : Rect.fromLTRB(b.left, b.top, b.right, long),
        slice: long != null && long > b.bottom ? _stretch[a.zh] : null,
      );
    }
    for (final a in [
      ..._of('hair.side', otherwise: '公主切'),
      ..._of('hair.bangs', otherwise: '齐刘海'),
      ..._of('hair.tie'),
      ..._of('hair.ahoge'),
    ]) {
      add(a);
    }
  }

  /// 长度的词没有图,照意思找最近的一档。
  static String closestLength(MakerPick p) {
    final said = '${p.zh} ${p.en}'.toLowerCase();
    bool has(String words) => RegExp(words).hasMatch(said);
    if (has('膝|脚|踝|地|absurd|knee|floor|ankle')) return '过膝';
    if (has('锁骨|肩|中|medium|shoulder|collar')) return '锁骨';
    if (has('耳|寸|very short|pixie|ear|buzz')) return '耳上';
    if (has('颈|短|颌|下巴|short|chin|neck|bob')) return '齐颈';
    return '到腰';
  }

  /// 染第二种颜色的地方。
  Path? _dyed(DollArt a, Rect box) {
    final kind = '${_picks['hair.dye']?.en} ${_picks['hair.dye']?.zh}';
    bool has(String words) => RegExp(words).hasMatch(kind);
    const all = Rect.fromLTRB(-60, -60, 60, 90);
    Path rect(Rect r) => Path()..addRect(r);
    final back = a.dim == 'hair.back', bangs = a.dim == 'hair.bangs';
    if (has('inner|内')) return back ? rect(all) : null;
    if (has('split|half|对半|双拼')) {
      return rect(const Rect.fromLTRB(0, -60, 60, 90));
    }
    if (has('tip|end|gradient|梢|尾|渐变')) {
      return bangs
          ? null
          : rect(
              all.intersect(
                Rect.fromLTRB(-60, box.bottom - box.height * 0.32, 60, 90),
              ),
            );
    }
    if (has('halo|ring|光圈')) {
      return bangs || back
          ? rect(const Rect.fromLTRB(-60, 11, 60, 13.4))
          : null;
    }
    // 一缕挑染:斜着的一条。
    return back
        ? null
        : (Path()..addPolygon(const [
            Offset(3.4, -10),
            Offset(6.6, -10),
            Offset(9.4, 60),
            Offset(6.2, 60),
          ], true));
  }

  void _face() {
    _shape('face', 60, _box(-13, 13, 13, 37.4, 6.5), color: _skin);
    _shape(
      'face',
      61,
      _box(-10.8, 31, -7.2, 32.8, 0.9),
      color: _blush,
      fine: true,
      mirror: true,
    );
    final hair = _hex('hair.color') ?? PennaColors.slate400;
    final iris = _hex('eyes.color') ?? PennaColors.slate400;
    void add(
      String part,
      DollArt a,
      Color? color, {
      Path? clip,
      Color? alt,
      String? item,
      Rect? box,
      Path? only,
      int layer = 0,
    }) => pieces.add(
      DollPiece(
        part: part,
        layer: math.max(a.layer, layer),
        box: box ?? a.box,
        clip: only,
        art: a,
        item: item,
        fit: item == null ? makerFit0 : _design.fitOf(item),
        color: color,
        recolor: part == 'eyes' && color != null,
        flat:
            a.dim == 'eyes.shape' &&
            a.layer != 62 &&
            _says('eyes.pupil', 'empty|无高光'),
        alt: alt,
        altClip: clip,
      ),
    );
    final shape = _gaze == '闭眼'
        ? _of('scene.gaze')
        : _of('eyes.shape', otherwise: '杏眼');
    final ball = shape.firstOrNull?.spot;
    // 看着别处:眼珠缩小一点、往那边偏,原来的地方露出眼白。
    final look = _look, away = look != Offset.zero && ball != null;
    Rect turned(Rect b, double side) {
      final c = Offset(side * ball!.at.dx, ball.at.dy);
      // 半睁着、眯着的眼珠本来就小,少缩一点。
      final (kx, ky) = ball.r < 2
          ? (1.0, 1.0)
          : look.dx == 0
          ? (0.86, 0.8)
          : (0.74, 0.96);
      final to =
          c +
          Offset(look.dx.clamp(-1, 1) * 1.1, look.dy * (ball.r < 2 ? 0.3 : 1));
      return Rect.fromLTRB(
        to.dx + (b.left - c.dx) * kx,
        to.dy + (b.top - c.dy) * ky,
        to.dx + (b.right - c.dx) * kx,
        to.dy + (b.bottom - c.dy) * ky,
      );
    }

    // 异色瞳换右眼,渐变瞳换下半截。
    final (Color? second, Path? where) = switch (_picks['eyes.pupil']) {
      _? when _says('eyes.pupil', 'heterochromia|异色') => (
        iris.r > iris.b ? const Color(0xFF38BDF8) : const Color(0xFFEAB308),
        Path()..addRect(const Rect.fromLTRB(0, 0, 40, 60)),
      ),
      _? when _says('eyes.pupil', 'gradient|渐变') => (
        Color.lerp(iris, const Color(0xFFFFFFFF), 0.55),
        Path()
          ..addRect(Rect.fromLTRB(-40, (ball?.at.dy ?? 27.6) + 0.2, 40, 60)),
      ),
      _ => (null, null),
    };
    // 眼珠、眼线和高光是两张,瞳孔夹在中间。
    for (final a in shape) {
      if (a.layer != 62) {
        add('eyes', a, null);
      } else if (!away) {
        add('eyes', a, iris, alt: second, clip: where);
      } else {
        add('eyes', a, const Color(0xFFFFF6EA));
        for (final side in [-1.0, 1.0]) {
          // 只要这一只眼珠里的一块圆,画在一起的眼线不跟着走。
          add(
            'eyes',
            a,
            iris,
            alt: second,
            clip: where,
            box: turned(a.box, side),
            only: Path()
              ..addOval(
                turned(
                  Rect.fromCircle(
                    center: Offset(side * ball.at.dx, ball.at.dy),
                    radius: ball.r,
                  ),
                  side,
                ),
              ),
          );
        }
      }
    }
    // 瞳孔照眼珠的位置和大小放;眯着的眼睛没有眼珠。
    if (ball != null) {
      // 眼珠颜色深的,瞳孔提亮才看得见。
      final light = iris.computeLuminance() < 0.05
          ? Color.lerp(iris, const Color(0xFFFFFFFF), 0.55)
          : null;
      for (final a in _of('eyes.pupil')) {
        for (final side in [-1.0, 1.0]) {
          final still = Rect.fromCenter(
            center: Offset(side * ball.at.dx, ball.at.dy),
            width: a.box.width * ball.r,
            height: a.box.height * ball.r,
          );
          add('eyes', a, light, box: away ? turned(still, side) : still);
        }
      }
    }
    final mood = _of(
      'face.look',
      otherwise: _says('face.mark', 'fang|虎牙') ? '露齿笑' : '微笑',
    );
    for (final a in mood) {
      add('face', a, Color.lerp(hair, _ink, 0.35));
    }
    for (final (dim, color) in [
      ('face.mark', null),
      ('face.glasses', const Color(0xFF7B8794)),
      // 兽耳跟头发一个颜色。
      ('face.ear', _hex('hair.color') ?? PennaColors.slate100),
    ]) {
      for (final key in wornOf(_picks, dim)) {
        for (final a in _of(key)) {
          final mask = a.zh == '口罩';
          add(
            'face',
            a,
            mask ? const Color(0xFFF4F6F9) : color,
            item: key,
            // 虎牙跟着嘴,眼影跟着上眼皮;嘴画在刘海上面的,牙也在上面。
            box: switch (a.on) {
              'mouth' => a.box.shift(
                mood.firstOrNull?.spot?.at ?? const Offset(1.1, 33),
              ),
              'lid' => a.box.translate(0, shape.firstOrNull?.box.top ?? 23.2),
              _ => null,
            },
            layer: a.on == 'mouth' ? mood.firstOrNull?.layer ?? 0 : 0,
          );
        }
      }
    }
  }
}

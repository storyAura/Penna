import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../core/theme.dart';
import '../studio/design_card.dart';

/// 小人身上的一块:属于哪一格、形状、颜色。[fine] 是眼睛嘴巴这种小东西,没有厚度。
/// [bare] 是还没选,画成白的。
typedef DollShape = ({
  String part,
  Path path,
  Color color,
  bool fine,
  bool bare,
});

const _skin = Color(0xFFFCE8DA), _ink = Color(0xFF2B2438);

/// 选了款式、没选颜色时用的灰。
const _plain = Color(0xFFB9C3D0);

/// 小人占的地方(格子数),连头顶的帽子、脚下的影子。
const dollSize = Size(64, 79);

/// 手臂的上沿、下沿:名牌按它分上下两截。
const dollArm = (39.0, 46.0);

/// 照选好的词搭出圆角方块小人,从后往前排好。款式只分几种大样子,由英文里的字认。
// ponytail: 九百多个词共用这十几种形状;要更像就给词库加一列「形状」。
class Doll {
  Doll(CharacterDesign design) : _picks = design.picks {
    _back();
    _hairBack();
    _legs();
    _torso();
    _arms();
    _outer();
    _neck();
    _head();
    _hairFront();
    _earrings();
    _hat();
    _hold();
  }

  final Map<String, MakerPick> _picks;
  final shapes = <DollShape>[];

  String _en(String dim) => _picks[dim]?.en ?? '';
  bool _has(String dim, String words) => RegExp(words).hasMatch(_en(dim));

  /// 选了、又不是「不戴」这类。
  bool _on(String part) {
    final p = _picks['$part.kind'];
    return p != null && p.en != noWord;
  }

  Color? _color(String part) =>
      makerHex(_picks['$part.color']?.hex) ?? (_on(part) ? _plain : null);

  void _add(String part, Path path, Color? color, {bool fine = false}) =>
      shapes.add((
        part: part,
        path: path,
        color: color ?? PennaColors.card,
        fine: fine,
        bare: color == null,
      ));

  static Path _box(double x0, double y0, double x1, double y1, double r) =>
      Path()..addRRect(RRect.fromLTRBR(x0, y0, x1, y1, Radius.circular(r)));

  static Path _oval(double x0, double y0, double x1, double y1) =>
      Path()..addOval(Rect.fromLTRB(x0, y0, x1, y1));

  /// 圆角的多边形。
  static Path _poly(List<(double, double)> points, double r) {
    final p = [for (final (x, y) in points) Offset(x, y)];
    final path = Path();
    for (var i = 0; i < p.length; i++) {
      final at = p[i], a = p[(i - 1) % p.length], b = p[(i + 1) % p.length];
      Offset near(Offset to) =>
          at + (to - at) * math.min(0.5, r / (to - at).distance);
      final from = near(a), to = near(b);
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
    }
    return path..close();
  }

  static Path _join(Iterable<Path> paths) =>
      paths.reduce((a, b) => Path.combine(PathOperation.union, a, b));

  static Path _flip(Path p) =>
      p.transform(Matrix4.diagonal3Values(-1, 1, 1).storage);

  void _back() {
    if (!_on('back')) return;
    final c = _color('back');
    if (_has('back.kind', 'wings')) {
      final wing = _join([
        _box(9, 25, 29, 33, 4),
        _box(9, 31, 26, 38, 3.5),
        _box(9, 36, 22, 52, 4),
      ]);
      _add('back', wing, c);
      _add('back', _flip(wing), c);
    } else if (_has('back.kind', 'tail')) {
      _add(
        'back',
        _join([_box(5, 52, 17, 57, 2.5), _box(13, 44, 18, 57, 2.5)]),
        c,
      );
    } else if (_has('back.kind', 'sword|quiver|weapons|pennants|case')) {
      _add('back', _box(11, 24, 15, 58, 2), c);
      _add('back', _box(8, 32, 18, 35, 1.5), c);
    } else {
      _add('back', _box(-11.5, 40, 11.5, 55, 4), c);
    }
  }

  Color get _hairColor =>
      makerHex(_picks['hair.color']?.hex) ?? PennaColors.slate100;

  void _hairBack() {
    final low = switch (_en('hair.length')) {
      'very short hair' => 32.0,
      'medium hair' => 44.0,
      'long hair' => 55.0,
      'absurdly long hair' => 66.0,
      _ => 38.0,
    };
    _add('hair', _box(-15, 10, 15, low, 6), _hairColor);
    if (_has('hair.tie', 'twintails|twin braids')) {
      final high = _has('hair.tie', 'low|braids') ? 30.0 : 16.0;
      final tail = _box(13, high, 21, high + 32, 4);
      _add('hair', tail, _hairColor);
      _add('hair', _flip(tail), _hairColor);
    } else if (_has('hair.tie', 'ponytail|braid ')) {
      _add('hair', _box(12, 14, 20, 48, 4), _hairColor);
    } else if (_has('hair.tie', 'bun')) {
      final bun = _box(6, 3, 15, 12, 4.5);
      _add('hair', bun, _hairColor);
      _add('hair', _flip(bun), _hairColor);
    }
  }

  void _legs() {
    final boots = _has('shoes.kind', 'knee|riding|combat|rubber|armored');
    final sock = !_on('legs')
        ? 52.0
        : _has('legs.kind', 'ankle|crew|loose|lace')
        ? 62.0
        : _has('legs.kind', 'kneehighs|argyle|warmers|pads')
        ? 58.0
        : 52.0;
    final pants = _on('bottom') && !_has('bottom.kind', 'skirt|shorts|knicker');
    for (final right in const [false, true]) {
      Path side(Path p) => right ? _flip(p) : p;
      _add('legs', side(_box(-7, 50, -0.7, 68, 2)), _skin);
      if (!_has('legs.kind', 'bare')) {
        _add('legs', side(_box(-7, sock, -0.7, 68, 2)), _color('legs'));
      }
      if (pants) {
        _add('bottom', side(_box(-8, 50, -0.4, 66, 2)), _color('bottom'));
      }
      _add(
        'shoes',
        side(_box(-8.4, boots ? 59 : 65, -0.4, 71, 2.4)),
        _has('shoes.kind', 'barefoot') ? _skin : _color('shoes'),
      );
    }
  }

  void _torso() {
    _add('inner', _box(-8, 38, 8, 54, 3), _color('inner'));
    final dress = _has('inner.kind', 'dress|gown|qipao|kimono|habit|kosode');
    if (_has('bottom.kind', 'skirt') || dress && !_on('bottom')) {
      final long = _has('bottom.kind', 'long|mamianqun|hakama') || dress;
      _add(
        _on('bottom') ? 'bottom' : 'inner',
        _poly([
          (-7.5, 50),
          (7.5, 50),
          (long ? 13 : 12, long ? 66 : 60),
          (long ? -13 : -12, long ? 66 : 60),
        ], 2.4),
        _on('bottom') ? _color('bottom') : _color('inner'),
      );
    } else if (!_on('bottom') || _has('bottom.kind', 'shorts|knicker')) {
      _add('bottom', _box(-8.4, 51, 8.4, 58, 2.6), _color('bottom'));
    } else {
      _add('bottom', _box(-8, 50, 8, 55, 2), _color('bottom'));
    }
    if (_on('waist')) {
      _add('waist', _box(-8.8, 49.4, 8.8, 52.8, 1.4), _color('waist'));
    }
  }

  void _arms() {
    final bare = _has('outer.kind', 'vest|capelet|mantle|pauldrons');
    final own = _on('outer') && !bare;
    final sleeve = own ? _color('outer') : _color('inner');
    for (final right in const [false, true]) {
      Path side(Path p) => right ? _flip(p) : p;
      _add(
        'gloves',
        side(_box(-30, 39.6, -22, 45.8, 2.8)),
        _on('gloves') ? _color('gloves') : _skin,
      );
      _add(
        'outer',
        side(_box(-25, own ? 38.4 : 39, -7, own ? 46.8 : 46, 2.8)),
        sleeve,
      );
    }
  }

  void _outer() {
    if (!_on('outer')) return;
    final c = _color('outer');
    if (_has('outer.kind', 'capelet|mantle|pauldrons')) {
      return _add(
        'outer',
        _poly([(-9, 37), (9, 37), (13.5, 48), (-13.5, 48)], 2.6),
        c,
      );
    }
    if (_has('outer.kind', 'vest|armor|hoodie')) {
      return _add('outer', _box(-9, 38, 9, 52, 3), c);
    }
    final long = _has(
      'outer.kind',
      'coat|robe|cloak|haori|beizi|parka|chihaya',
    );
    final panel = _poly([
      (-9.4, 38),
      (-3, 38),
      (-3.6, long ? 63 : 53.5),
      (long ? -12 : -10, long ? 63 : 53.5),
    ], 2.2);
    _add('outer', panel, c);
    _add('outer', _flip(panel), c);
  }

  void _neck() {
    final c = _color('neck');
    if (_has('neck.kind', 'scarf')) {
      _add('neck', _box(-8, 36, 8, 41.5, 2.6), c);
    } else if (_has('neck.kind', 'necktie|aiguillette|stethoscope')) {
      _add(
        'neck',
        _poly([(-1.6, 39), (1.6, 39), (2.2, 49), (0, 51), (-2.2, 49)], 0.8),
        c,
      );
    } else if (_has('neck.kind', 'bow|ribbon|cravat')) {
      _add('neck', _box(-5, 38.6, -0.4, 43, 1.6), c);
      _add('neck', _box(0.4, 38.6, 5, 43, 1.6), c);
    } else if (_on('neck')) {
      _add('neck', _box(-1.9, 39.6, 1.9, 43.4, 1.5), c);
    }
  }

  void _head() {
    final face = _picks['face.ear']?.en ?? '';
    if (face.contains(RegExp('cat|fox|dog|rabbit'))) {
      final ear = _box(5, face.contains('rabbit') ? -3 : 3, 12, 16, 3);
      _add('face', ear, _hairColor);
      _add('face', _flip(ear), _hairColor);
    } else if (face.contains('horn')) {
      final horn = _poly([(7, 11), (10.5, 2), (12, 11)], 1);
      _add('face', horn, _plain);
      _add('face', _flip(horn), _plain);
    }
    _add('face', _box(-13, 13, 13, 37.4, 6.5), _skin);
    void fine(String part, Path p, Color c) => _add(part, p, c, fine: true);
    fine('face', _box(-10.6, 31, -7, 32.8, 0.9), const Color(0xFFF8C6BC));
    fine('face', _box(7, 31, 10.6, 32.8, 0.9), const Color(0xFFF8C6BC));
    final glasses = _picks['face.glasses']?.en ?? noWord;
    final iris = makerHex(_picks['eyes.color']?.hex) ?? PennaColors.slate400;
    for (final right in const [false, true]) {
      Path side(Path p) => right ? _flip(p) : p;
      final shade = glasses.contains('sunglasses');
      if (glasses.contains(RegExp('eyewear|goggles|sunglasses'))) {
        fine('face', side(_box(-10.4, 22.6, -2, 31.4, 2.6)), _ink);
        fine(
          'face',
          side(_box(-9.5, 23.5, -2.9, 30.5, 1.9)),
          shade ? _ink : Colors.white,
        );
      }
      if (shade) continue;
      fine('eyes', side(_box(-8.4, 23.6, -4, 30.4, 1.8)), iris);
      fine('eyes', side(_box(-8.6, 23.4, -3.8, 24.6, 0.6)), _ink);
      fine(
        'eyes',
        _box(right ? 4.6 : -7.8, 25.4, right ? 6.4 : -6, 27.4, 0.8),
        Colors.white,
      );
    }
    if (glasses.contains('mask')) {
      _add('face', _box(-9, 30.4, 9, 37, 2.4), Colors.white);
    } else {
      fine('face', _box(-1.5, 32.8, 1.5, 34, 0.6), const Color(0xFFD98F86));
    }
  }

  void _hairFront() {
    final bangs = _en('hair.bangs');
    const strands = 6, wide = 29.0 / strands;
    final bare = bangs.contains(RegExp('forehead|slicked|pinned'));
    final front = [
      _box(-15, 8, 15, bare ? 17 : 19, 7),
      for (final x in const [-15.0, 10.8])
        _box(
          x,
          12,
          x + 4.2,
          _en('hair.length') == 'very short hair' ? 26 : 35,
          2,
        ),
      if (!bare)
        for (var i = 0; i < strands; i++)
          _box(
            -14.5 + wide * i,
            12,
            -14.5 + wide * (i + 1),
            _drop(bangs, (i + 0.5) / strands, i.isEven),
            1.8,
          ),
    ];
    _add('hair', _join(front), _hairColor);
    // 头发上的一道光。
    if (_picks.containsKey('hair.color')) {
      _add(
        'hair',
        _box(-9, 11.6, 2, 13.2, 0.8),
        Color.lerp(_hairColor, Colors.white, 0.45),
        fine: true,
      );
    }
  }

  /// 耳坠挂在侧发外面才看得见。
  void _earrings() {
    final ear = _en('face.ear');
    if (!ear.contains(RegExp('earring|cuff'))) return;
    for (final x in [-14.2, if (ear.contains('earrings')) 12.0]) {
      _add(
        'face',
        _box(x, 32, x + 2.2, 37, 1),
        const Color(0xFFE0B040),
        fine: true,
      );
    }
  }

  /// 刘海的一缕垂到哪里([t] 从左到右 0–1)。
  static double _drop(String bangs, double t, bool even) {
    final off = (t - 0.5).abs() * 2;
    bool has(String words) => bangs.contains(RegExp(words));
    if (has('blunt|see-through')) return 22;
    if (has('swept|side-parted|wave|asymm')) return 17 + 7 * t;
    if (has('one eye')) return t > 0.5 ? 30 : 21;
    if (has('over eyes')) return 27;
    if (has('between|crossed')) return off < 0.4 ? 27 : 21;
    if (has('parted|curtain|arched')) return 16 + 9 * off;
    return even ? 22.5 : 20.5;
  }

  void _hat() {
    if (!_on('hat')) return;
    final c = _color('hat');
    bool has(String words) => _has('hat.kind', words);
    if (has(r'bow|ribbon|flower$|hairclip|stick|feather|fox mask|mini')) {
      _add('hat', _box(-17, 9, -11.6, 16, 2.2), c);
      _add('hat', _box(-10.4, 9, -5, 16, 2.2), c);
      _add('hat', _box(-12.8, 10.6, -9.2, 14.4, 1.4), c);
    } else if (has('halo')) {
      _add(
        'hat',
        Path.combine(
          PathOperation.difference,
          _oval(-11, 0, 11, 6),
          _oval(-8, 1.6, 8, 4.4),
        ),
        c,
      );
    } else if (has('crown')) {
      _add(
        'hat',
        _poly([
          (-9, 10),
          (-10, 2),
          (-4.5, 6),
          (0, 0.5),
          (4.5, 6),
          (10, 2),
          (9, 10),
        ], 0.8),
        c,
      );
    } else if (has('tiara|circlet|wreath|hairband|headdress|headphones')) {
      _add('hat', _box(-15.8, 10, 15.8, 14.4, 2.2), c);
    } else if (has('witch')) {
      _add('hat', _poly([(-11, 10), (-3, -4.5), (5, -2.5), (11, 10)], 2), c);
      _add('hat', _box(-21, 7.4, 21, 12.4, 2.4), c);
    } else if (has('fedora|brim|straw|top hat|tricorne|sailor|deerstalker')) {
      _add('hat', _box(-11.5, has('top hat') ? -4.5 : -2, 11.5, 11, 3), c);
      _add('hat', _box(-20, 7.4, 20, 12.4, 2.4), c);
    } else {
      _add('hat', _box(-15.8, 4, 15.8, 16, 6.5), c);
      if (has('baseball|peaked|newsboy')) {
        _add('hat', _box(-12, 14, 12, 18, 2), c);
      }
    }
  }

  void _hold() {
    if (!_on('hold')) return;
    final c = _color('hold');
    if (_has(
      'hold.kind',
      'sword|rapier|katana|polearm|scythe|staff|umbrella|bow|rifle|scepter',
    )) {
      _add('hold', _box(25.2, 20, 28, 66, 1.4), c);
      _add('hold', _box(22.4, 16.5, 30.8, 24, 3), c);
    } else {
      _add('hold', _box(21.6, 46.4, 31, 56, 2.6), c);
      _add('hold', _box(24, 43.6, 28.6, 47.4, 1.4), c);
    }
  }
}

/// 小人摆在 [size] 里的哪儿、点到了哪一格。
class DollView {
  DollView(this.doll, Size size)
    : unit = [
        size.width / dollSize.width,
        size.height / dollSize.height,
        // 窄的时候人小一点,两边的名牌才放得下。
        math.max((size.width - 180) / 42, size.width / 90),
      ].reduce(math.min),
      _mid = size.width / 2;

  final Doll doll;
  final double unit, _mid;

  double y(double v) => (v + 5) * unit;
  Offset _to(Offset p) => Offset((p.dx - _mid) / unit, p.dy / unit - 5);

  String? hit(Offset p) => doll.shapes.reversed
      .where((s) => s.path.contains(_to(p)))
      .firstOrNull
      ?.part;
}

/// 软积木的画法(2026-12-23 用户挑的样稿 B):每块底下垫一层深色当厚度,上沿一道高光。
class DollPainter extends CustomPainter {
  const DollPainter(this.view, {this.open, this.hover});

  final DollView view;

  /// 打开的那一格、鼠标底下的那一格:描一圈蓝边。
  final String? open, hover;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(view._mid, view.unit * 5)
      ..scale(view.unit)
      ..drawRRect(
        RRect.fromLTRBR(-15, 69.4, 15, 72.6, const Radius.circular(1.6)),
        Paint()..color = PennaColors.slate500.withValues(alpha: 0.12),
      );
    for (final s in view.doll.shapes) {
      if (!s.fine) {
        canvas.drawPath(
          s.path.shift(const Offset(0, 1.1)),
          Paint()..color = Color.lerp(s.color, _ink, s.bare ? 0.13 : 0.24)!,
        );
      }
      canvas.drawPath(s.path, Paint()..color = s.color);
      if (s.fine) continue;
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          s.path,
          s.path.shift(const Offset(0, 0.9)),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.3),
      );
    }
    if (hover != open) _light(canvas, hover, 0.10, 1.4);
    _light(canvas, open, 0.14, 2.2);
    canvas.restore();
  }

  /// 把一格露在外面的部分整个描一圈蓝边。
  void _light(Canvas canvas, String? part, double fill, double line) {
    if (part == null) return;
    var seen = Path();
    for (final s in view.doll.shapes) {
      seen = Path.combine(
        s.part == part ? PathOperation.union : PathOperation.difference,
        seen,
        s.path,
      );
    }
    canvas
      ..drawPath(
        seen,
        Paint()..color = PennaColors.primary.withValues(alpha: fill),
      )
      ..drawPath(
        seen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = line / view.unit
          ..color = PennaColors.primary,
      );
  }

  @override
  bool shouldRepaint(DollPainter old) =>
      old.view != view || old.open != open || old.hover != hover;
}

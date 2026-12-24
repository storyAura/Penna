import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import 'maker_doll.dart';

const _ink = Color(0xFF2B2438);

/// 染好色的一件:图,和每个点透不透明(点到哪一格靠它);扣在头上的帽子还有 [above]:
/// 帽子以上、不画头发的地方(身子上的格)。
typedef DollImage = ({ui.Image image, Uint8List alpha, Path? above});

/// 帽子每一列从最上面往下几格算进去,再往上全挡掉;帽子没盖到的地方不管。
Path _above(Rect box, Uint8List alpha, int w, int h) {
  final path = Path();
  for (var x = 0; x < w; x += 4) {
    var top = 0;
    while (top < h && alpha[top * w + x] < 128) {
      top++;
    }
    if (top == h) continue;
    var end = top;
    while (end < h && alpha[end * w + x] >= 128) {
      end++;
    }
    path.addRect(
      Rect.fromLTRB(
        box.left + box.width * x / w,
        -80,
        box.left + box.width * (x + 4.3) / w,
        box.top + box.height * (top + (end - top) * 0.5) / h,
      ),
    );
  }
  return path;
}

/// 素材里的灰(200 是主体、162 是厚度、216 是高光、142 是第二块)染成 [c] 以后是什么颜色。
/// 深色的衣服再压深就看不见了,第二块改成提亮。
Color dollTone(Color c, int gray) {
  final dark = c.computeLuminance() < 0.05;
  final stops = [
    (0, _ink),
    (142, dark ? Color.lerp(c, Colors.white, 0.2)! : Color.lerp(c, _ink, 0.3)!),
    (162, Color.lerp(c, _ink, dark ? 0.55 : 0.22)!),
    (200, c),
    (216, Color.lerp(c, Colors.white, 0.28)!),
    (255, Color.lerp(c, Colors.white, 0.8)!),
  ];
  for (var i = 1; i < stops.length; i++) {
    final (from, a) = stops[i - 1];
    final (to, b) = stops[i];
    if (gray <= to) return Color.lerp(a, b, (gray - from) / (to - from))!;
  }
  return stops.last.$2;
}

/// 给一件素材上色([px] 是没有预乘的 RGBA,返回预乘好的):灰色照 [color] 染,有颜色的不动;
/// 给了 [main] 就连这个固定颜色(和它的深浅)一起换;[flat] 时眼睛的高光去掉。
Uint8List dyeDoll(
  Uint8List px,
  Color? color, {
  Color? main,
  bool flat = false,
}) {
  final out = Uint8List(px.length);
  final tone = Uint8List(256 * 3);
  if (color != null) {
    for (var g = 0; g < 256; g++) {
      final c = dollTone(color, g).toARGB32();
      tone[g * 3] = c >> 16 & 255;
      tone[g * 3 + 1] = c >> 8 & 255;
      tone[g * 3 + 2] = c & 255;
    }
  }
  final m = main?.toARGB32() ?? 0;
  final mr = m >> 16 & 255, mg = m >> 8 & 255, mb = m & 255;
  final mMax = math.max(1, math.max(mr, math.max(mg, mb)));
  for (var i = 0; i < px.length; i += 4) {
    final a = px[i + 3];
    if (a == 0) continue;
    var r = px[i], g = px[i + 1], b = px[i + 2];
    if (flat && b > 200) continue;
    if (color != null) {
      final top = math.max(1, math.max(r, math.max(g, b)));
      final vivid = (top - math.min(r, math.min(g, b))) / top;
      // 0.03 以下是灰,0.09 以上是有颜色的,中间是两块交界的边。
      var share = ((0.09 - vivid) / 0.06).clamp(0.0, 1.0);
      var gray = top;
      if (share < 1 && main != null) {
        final off =
            (r / top - mr / mMax).abs() +
            (g / top - mg / mMax).abs() +
            (b / top - mb / mMax).abs();
        if (off < 0.14) (share, gray) = (1.0, 200 * top ~/ mMax);
      }
      if (share > 0) {
        final k = math.min(gray, 255) * 3;
        r = (r + (tone[k] - r) * share).round();
        g = (g + (tone[k + 1] - g) * share).round();
        b = (b + (tone[k + 2] - b) * share).round();
      }
    }
    out[i] = r * a ~/ 255;
    out[i + 1] = g * a ~/ 255;
    out[i + 2] = b * a ~/ 255;
    out[i + 3] = a;
  }
  return out;
}

/// 素材的图:用到哪件读哪件,染好的留着。
class DollImages {
  DollImages._();

  static final shared = DollImages._();

  /// 留多少张染好的;超过了把眼前没用到的扔掉。
  static const _keep = 240;

  Future<List<DollArt>>? _arts;
  final _done = <String, DollImage>{};
  final _coming = <String, Future<void>>{};

  Future<List<DollArt>> arts() => _arts ??= rootBundle
      .loadString('assets/maker/art.tsv')
      .then((tsv) => _all = parseDollArt(tsv));
  List<DollArt> _all = const [];

  /// 已经读好的(打开这一页就读);还没读是空的。
  List<DollArt> get loaded => _all;

  /// 每个姿势的关节;眼前的小人照它摆,给 Agent 看的那张不摆。
  Future<Map<String, DollPose>> poses() => _poses ??= rootBundle
      .loadString('assets/maker/poses.json')
      .then(parseDollPoses);
  Future<Map<String, DollPose>>? _poses;

  /// 左右一对的(耳环、手套),没有「换一边」这回事。
  bool paired(String dim, MakerPick pick) {
    final all = [
      for (final a in _all)
        if (a.dim == dim) a,
    ];
    final zh = closestArt(all, pick);
    return all.any((a) => a.zh == zh && a.near != null);
  }

  static String _key(DollPiece p, Color? color) =>
      '${p.art!.file} ${color?.toARGB32()} ${p.recolor} ${p.flat}';

  DollImage? of(DollPiece p) => _done[_key(p, p.color)];
  DollImage? altOf(DollPiece p) =>
      p.altClip == null ? null : _done[_key(p, p.alt)];

  /// 这个小人要的图都备好。
  Future<void> ready(Doll doll) async {
    final need = <String>{};
    final jobs = <Future<void>>[];
    for (final p in doll.pieces) {
      if (p.art == null) continue;
      for (final color in [p.color, if (p.altClip != null) p.alt]) {
        final key = _key(p, color);
        need.add(key);
        if (_done.containsKey(key)) continue;
        jobs.add(
          _coming[key] ??= _load(key, p, color).whenComplete(() {
            // 写成 => 会把自己返回去,变成自己等自己。
            _coming.remove(key);
          }),
        );
      }
    }
    await Future.wait(jobs);
    if (_done.length > _keep) {
      _done.removeWhere((key, _) => !need.contains(key));
    }
  }

  Future<void> _load(String key, DollPiece p, Color? color) async {
    final data = await rootBundle.load('assets/maker/art/${p.art!.file}.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final raw = (await codec.getNextFrame()).image;
    final px = await raw.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final done = dyeDoll(
      px!.buffer.asUint8List(),
      color,
      main: p.recolor ? p.art!.main : null,
      flat: p.flat,
    );
    final made = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      done,
      raw.width,
      raw.height,
      ui.PixelFormat.rgba8888,
      made.complete,
    );
    final alpha = Uint8List(raw.width * raw.height);
    for (var i = 0; i < alpha.length; i++) {
      alpha[i] = done[i * 4 + 3];
    }
    codec.dispose();
    final art = p.art!;
    _done[key] = (
      image: await made.future,
      alpha: alpha,
      above: art.cap ? _above(art.box, alpha, raw.width, raw.height) : null,
    );
    raw.dispose();
  }
}

/// 小人摆在 [size] 里的哪儿、点到了哪一格。
class DollView {
  /// [alone] 是旁边没有名牌,只画人;[faded] 是画成半透明的那几件([covers])。
  DollView(this.doll, Size size, {bool alone = false, this.faded = const {}})
    : unit = [
        size.width / dollSize.width,
        size.height / dollSize.height,
        // 窄的时候人小一点,两边的名牌才放得下;再窄就让名牌压着人。
        if (!alone) math.max((size.width - 180) / 42, size.width / 90),
      ].reduce(math.min),
      mid = size.width / 2;

  final Doll doll;
  final Set<String> faded;

  static String _key(DollPiece p) => p.item ?? p.part;
  bool veiled(DollPiece p) => p.art != null && faded.contains(_key(p));

  /// 正半透明着(不是正在变回来)。
  bool fades(DollPiece p) => doll.whole != null && veiled(p);

  /// 穿在里面、会被别的衣服盖住的几格。
  static const _under = {
    'inner',
    'dress',
    'bottom',
    'legs',
    'shoes',
    'waist',
    'gloves',
    'neck',
    'face',
  };

  /// 选 [part] 时挡着它的是哪几件:有一件被别的衣服盖住一半以上才算,不然看不见自己在选什么
  /// (2026-12-24 用户反馈「有时候看不到袜子」「内搭这些也是」)。[doll] 要是 `whole: part` 的。
  static Set<String> covers(Doll doll, String part) {
    final mine = [
      for (final p in doll.pieces)
        if (p.part == part && p.art != null) p,
    ];
    if (!_under.contains(part) || mine.isEmpty) return const {};
    final view = DollView(doll, dollSize, alone: true);
    final area = mine
        .map((p) {
          final box = p.stamps
              .map((s) => MatrixUtils.transformRect(s.move, s.box))
              .reduce((a, b) => a.expandToInclude(b));
          return p.pose == null ? box : MatrixUtils.transformRect(p.pose!, box);
        })
        .reduce((a, b) => a.expandToInclude(b));
    final all = <String, int>{}, hidden = <String, int>{};
    final over = <String, Map<String, int>>{};
    for (var y = area.top; y < area.bottom; y += 0.8) {
      for (var x = area.left; x < area.right; x += 0.8) {
        final above = <String>{};
        for (final p in doll.pieces.reversed) {
          if (!view._on(p, Offset(x, y))) continue;
          // 被身子、头发挡着的,别的衣服变透明也看不见。
          if (p.art == null) break;
          final key = _key(p);
          if (p.part == part) {
            all[key] = (all[key] ?? 0) + 1;
            if (above.isEmpty) break;
            hidden[key] = (hidden[key] ?? 0) + 1;
            for (final a in above) {
              (over[key] ??= {}).update(a, (n) => n + 1, ifAbsent: () => 1);
            }
            break;
          }
          if (!makerPartById[p.part]!.wear) break;
          above.add(key);
        }
      }
    }
    return {
      for (final MapEntry(:key, value: n) in all.entries)
        if ((hidden[key] ?? 0) > n * 0.5)
          for (final MapEntry(key: cover, value: m) in over[key]!.entries)
            if (m > n * 0.08) cover,
    };
  }

  /// 一格多少像素;小人正中在哪。
  final double unit, mid;

  double y(double v) => (v - dollTop) * unit;
  Offset _to(Offset p) => Offset((p.dx - mid) / unit, p.dy / unit + dollTop);

  /// 点到了哪一块、哪一格;半透明的底下正是在选的那一格时,算点到底下的。
  DollPiece? at(Offset p) {
    final hits = doll.pieces.reversed.where((s) => _on(s, _to(p)));
    final top = hits.firstOrNull;
    if (top == null || !fades(top)) return top;
    final under = hits.where((s) => !fades(s)).firstOrNull;
    return under?.art != null && under!.part == doll.whole ? under : top;
  }

  String? hit(Offset p) => at(p)?.part;

  bool _on(DollPiece p, Offset seen) {
    final at = p.still(seen);
    if (p.clip?.contains(at) == false) return false;
    if (p.path case final path?) return path.contains(at);
    if (p.part == 'hair' && capOf(doll.pieces).any((c) => c.contains(at))) {
      return false;
    }
    final img = DollImages.shared.of(p);
    if (img == null) return false;
    final w = img.image.width, h = img.image.height;
    return p.stamps.any((s) {
      final v = MatrixUtils.transformPoint(Matrix4.inverted(s.move), at);
      if (!s.box.contains(v)) return false;
      final x = ((v.dx - p.box.left) / p.box.width * w).floor();
      final y = ((v.dy - p.box.top) / p.box.height * h).floor();
      return img.alpha[y.clamp(0, h - 1) * w + x.clamp(0, w - 1)] > 60;
    });
  }

  /// 戴着的帽子各自挡掉头发的地方。
  static List<Path> capOf(List<DollPiece> pieces) => [
    for (final p in pieces)
      if (p.art?.cap ?? false)
        if (DollImages.shared.of(p)?.above case final above?)
          above.transform(p.stamps.first.move.storage),
  ];
}

/// 小人现在的样子画成一张白底 PNG:写英文描述时给 Agent 照着看。
/// [card] 是存进角色卡的那张:透明底,摆着选好的姿势,和中间看到的一样。
Future<Uint8List> dollPicture(
  CharacterDesign design, {
  bool card = false,
}) async {
  const size = Size(816, 1020);
  final images = DollImages.shared;
  final doll = card
      ? Doll(design, await images.arts(), poses: await images.poses())
      : Doll(design, await images.arts());
  await images.ready(doll);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (!card) canvas.drawColor(Colors.white, BlendMode.src);
  DollPainter(DollView(doll, size, alone: true)).paint(canvas, size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return png!.buffer.asUint8List();
}

/// 正在换上的:换之前的小人、换的是哪几格(照这个先后一件件上)。
typedef DollChange = ({Doll before, List<String> parts});

/// 一件换好到下一件开始,隔多久。
Duration dollGap(int parts) =>
    Duration(milliseconds: parts < 2 ? 0 : math.min(90, 700 ~/ (parts - 1)));

/// 全部换好要多久。
Duration dollTime(int parts) => Motion.wear + dollGap(parts) * (parts - 1);

/// 小人:素材一层层贴上去(2026-12-24 用户出的图),身子是代码画的软积木。
/// 换了东西时新的那件弹上去,人跟着轻轻一跳。
class DollPainter extends CustomPainter {
  DollPainter(
    this.view, {
    this.open,
    this.hover,
    this.change,
    this.time,
    this.veil = 1,
  }) : super(repaint: time);

  final DollView view;

  /// 打开的那一格、鼠标底下的那一格:描一圈蓝边。
  final String? open, hover;
  final DollChange? change;
  final Animation<double>? time;

  /// 挡着的那几件淡到了几成(0 是还没淡)。
  final double veil;

  /// 帽子挡掉头发的地方;正在戴帽子时,帽子快落下来才挡。
  List<Path> _cap = const [];

  /// 新的一件显出来(进度到这里)以后,才撤掉旧的。
  static const _shown = 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    final now = change == null || time == null || time!.isCompleted
        ? null
        : time!.value;
    final all = change == null ? Duration.zero : dollTime(change!.parts.length);
    canvas
      ..save()
      ..translate(view.mid, -dollTop * view.unit)
      ..scale(view.unit);
    // 影子不跟着跳,人跳起来时小一点。
    final hop = now == null ? 0.0 : _hop(now * all.inMilliseconds);
    canvas.drawRRect(
      RRect.fromLTRBR(
        -15 + hop,
        69.4,
        15 - hop,
        72.6,
        const Radius.circular(1.6),
      ),
      Paint()..color = PennaColors.slate500.withValues(alpha: 0.12),
    );
    if (now != null) {
      final land = now * all.inMilliseconds - 260;
      final squash = land < 0 || land > 200
          ? 0.0
          : 0.03 * math.sin(math.pi * land / 200);
      canvas
        ..translate(0, 71 - hop)
        ..scale(1 + squash * 0.6, 1 - squash)
        ..translate(0, -71);
    }
    final pieces = <(DollPiece, double)>[];
    if (now == null) {
      pieces.addAll([for (final p in view.doll.pieces) (p, 1)]);
    } else {
      final gap = dollGap(change!.parts.length).inMilliseconds;
      double of(DollPiece p) {
        final i = change!.parts.indexOf(p.id);
        if (i < 0) return 1;
        return ((now * all.inMilliseconds - i * gap) /
                Motion.wear.inMilliseconds)
            .clamp(0.0, 1.0);
      }

      pieces.addAll([
        for (final p in view.doll.pieces)
          if (of(p) case final t when t > 0) (p, t),
        // 还没轮到的先穿着原来那件。
        for (final p in change!.before.pieces)
          if (of(p) < _shown) (p, 1),
      ]);
      mergeSort(pieces, compare: (a, b) => Doll.byLayer(a.$1, b.$1));
    }
    _cap = DollView.capOf([
      for (final (p, t) in pieces)
        if (t >= _shown) p,
    ]);
    for (final (p, t) in pieces) {
      _piece(canvas, p, t);
    }
    if (now == null) {
      if (hover != open) _light(canvas, hover, 0.08, 1.4);
      _light(canvas, open, 0.10, 2.2);
    }
    canvas.restore();
  }

  /// 起跳到落地 260 毫秒。
  static double _hop(double ms) =>
      ms > 260 ? 0 : 1.8 * math.sin(math.pi * ms / 260);

  /// 转到姿势里的位置,只留裁出来的那一段,再画。
  static void _in(Canvas canvas, DollPiece p, VoidCallback draw) {
    canvas.save();
    if (p.pose case final pose?) canvas.transform(pose.storage);
    if (p.clip case final clip?) canvas.clipPath(clip);
    draw();
    canvas.restore();
  }

  void _piece(Canvas canvas, DollPiece p, double t) =>
      _in(canvas, p, () => _put(canvas, p, t));

  void _put(Canvas canvas, DollPiece p, double t) {
    if (p.path case final path?) return _block(canvas, p, path);
    final solid = view.veiled(p) ? 1 - 0.82 * veil : 1.0;
    final ink = Paint()..color = Colors.black.withValues(alpha: solid);
    if (t >= 1) return _art(canvas, p, ink);
    final e = Motion.pop.transform(t), rest = 1 - e, c = p.box.center;
    canvas.save();
    switch (p.part) {
      case 'hat':
        canvas.translate(0, -9 * rest);
      case 'shoes' || 'legs' || 'bottom':
        canvas.translate(0, 5 * rest);
      case 'hold':
        canvas
          ..translate(26.5 + 6 * rest, 43)
          ..rotate(0.5 * rest)
          ..translate(-26.5, -43);
      case 'back':
        canvas
          ..translate(0, 45)
          ..scale(0.6 + 0.4 * e)
          ..translate(0, -45);
      case 'hair':
        canvas
          ..translate(0, 24)
          ..scale(0.9 + 0.1 * e)
          ..translate(0, -24);
      default:
        canvas
          ..translate(c.dx, c.dy)
          ..scale(0.82 + 0.18 * e, 1.1 - 0.1 * e)
          ..translate(-c.dx, -c.dy);
    }
    final seen = (t * 4).clamp(0.0, 1.0);
    ink.color = Colors.black.withValues(alpha: seen * solid);
    _art(canvas, p, ink);
    canvas.restore();
  }

  /// 身子上的一块:底下垫一层深色当厚度,上沿一道高光。
  static void _block(Canvas canvas, DollPiece p, Path path) {
    final color = p.color!;
    if (!p.fine) {
      canvas.drawPath(
        path.shift(const Offset(0, 1.1)),
        Paint()..color = Color.lerp(color, _ink, p.bare ? 0.13 : 0.18)!,
      );
    }
    canvas.drawPath(path, Paint()..color = color);
    if (p.fine) return;
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        path,
        path.shift(const Offset(0, 0.9)),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.3),
    );
  }

  void _art(Canvas canvas, DollPiece p, Paint paint) {
    paint.filterQuality = FilterQuality.medium;
    final main = DollImages.shared.of(p), alt = DollImages.shared.altOf(p);
    canvas.save();
    if (p.part == 'hair') {
      for (final cap in _cap) {
        canvas.clipPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(const Rect.fromLTRB(-90, -90, 90, 120)),
            cap,
          ),
        );
      }
    }
    if (main != null) _stamps(canvas, p, main.image, paint);
    if (alt != null) {
      canvas.clipPath(p.altClip!);
      if (p.fade case final fade?) {
        final mask = ui.Gradient.linear(
          Offset(0, fade.top + fade.height * 0.2),
          Offset(0, fade.bottom),
          const [Color(0x00000000), Color(0xFF000000)],
        );
        canvas.saveLayer(p.box, paint);
        _stamps(
          canvas,
          p,
          alt.image,
          Paint()..filterQuality = paint.filterQuality,
        );
        canvas
          ..drawRect(
            p.box,
            Paint()
              ..shader = mask
              ..blendMode = BlendMode.dstIn,
          )
          ..restore();
      } else {
        _stamps(canvas, p, alt.image, paint);
      }
    }
    canvas.restore();
  }

  static void _stamps(Canvas canvas, DollPiece p, ui.Image img, Paint paint) {
    if (p.fit == makerFit0) return _stamp(canvas, p, img, paint);
    final w = img.width, h = img.height.toDouble();
    for (final s in p.stamps) {
      canvas
        ..save()
        ..transform(s.move.storage)
        ..drawImageRect(
          img,
          Rect.fromLTRB(w * s.from, 0, w * s.to, h),
          s.box,
          paint,
        )
        ..restore();
    }
  }

  static void _stamp(Canvas canvas, DollPiece p, ui.Image img, Paint paint) {
    final w = img.width.toDouble(), h = img.height.toDouble(), b = p.box;
    if (p.gap > 0) {
      canvas
        ..drawImageRect(
          img,
          Rect.fromLTRB(0, 0, w / 2, h),
          Rect.fromLTRB(b.left, b.top, -p.gap, b.bottom),
          paint,
        )
        ..drawImageRect(
          img,
          Rect.fromLTRB(w / 2, 0, w, h),
          Rect.fromLTRB(p.gap, b.top, b.right, b.bottom),
          paint,
        );
    } else if (p.slice case final at?) {
      // 上下两截照原来的大小,中间一小段拉长。
      final own = p.art!.box.height, cut = own * at;
      final low = b.bottom - own * (0.98 - at);
      for (final (from, to, top, bottom) in [
        (0.0, at, b.top, b.top + cut),
        (at, at + 0.02, b.top + cut, low),
        (at + 0.02, 1.0, low, b.bottom),
      ]) {
        canvas.drawImageRect(
          img,
          Rect.fromLTRB(0, h * from, w, h * to),
          Rect.fromLTRB(b.left, top, b.right, bottom + 0.05),
          paint,
        );
      }
    } else {
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, w, h), b, paint);
    }
  }

  /// 把一格(或一件,给的是它的键)露在外面的部分整个描一圈蓝边。
  void _light(Canvas canvas, String? part, double fill, double line) {
    bool lit(DollPiece p) => p.part == part || p.item == part;
    if (part == null || !view.doll.pieces.any(lit)) return;
    const all = Rect.fromLTRB(-60, -20, 60, 90);
    // 这一格露出来的部分,涂成一整块蓝:后面的盖上去,别的格挖掉。
    void mask() {
      for (final p in view.doll.pieces) {
        final mine = lit(p);
        if (!mine && view.fades(p)) continue;
        final paint = Paint()
          ..blendMode = mine ? BlendMode.srcOver : BlendMode.dstOut;
        if (mine && p.path == null) {
          paint.colorFilter = ColorFilter.mode(
            PennaColors.primary,
            BlendMode.srcIn,
          );
        }
        _in(
          canvas,
          p,
          () => p.path == null
              ? _art(canvas, p, paint)
              : canvas.drawPath(p.path!, paint..color = PennaColors.primary),
        );
      }
    }

    final r = line / view.unit;
    canvas.saveLayer(
      all,
      Paint()..color = Colors.black.withValues(alpha: fill),
    );
    mask();
    canvas
      ..restore()
      ..saveLayer(all, Paint())
      ..saveLayer(
        all,
        Paint()..imageFilter = ui.ImageFilter.dilate(radiusX: r, radiusY: r),
      );
    mask();
    canvas
      ..restore()
      ..saveLayer(all, Paint()..blendMode = BlendMode.dstOut);
    mask();
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(DollPainter old) =>
      old.view.doll != view.doll ||
      old.view.unit != view.unit ||
      old.view.mid != view.mid ||
      old.open != open ||
      old.veil != veil ||
      !setEquals(old.view.faded, view.faded) ||
      old.hover != hover ||
      old.change != change;
}

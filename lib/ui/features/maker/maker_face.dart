part of 'maker_doll.dart';

/// 脸:皮肤、两只各选各的眼睛、表情、妆容和耳朵。
extension _DollFace on Doll {
  /// 画面左边([right] 是 false)或右边那只眼睛:眼珠从上到下的两种颜色、要不要高光、
  /// 叠着的几种瞳孔。
  ({Color iris, Color? low, bool flat, List<DollArt> pupils}) _eye({
    required bool right,
  }) {
    final pick = eyeOf(_picks, 'eyes.color', right: right).firstOrNull;
    final pupils = eyeOf(_picks, 'eyes.pupil', right: right);
    bool says(String words) =>
        pupils.any((p) => RegExp(words).hasMatch('${p.en} ${p.zh}'));
    const white = Color(0xFFFFFFFF);
    final iris = makerHex(pick?.hex) ?? PennaColors.slate400;
    final low = makerHexLow(pick?.hex);
    final clear = says('translucent|transparent|透明');
    return (
      iris: clear ? Color.lerp(iris, white, 0.2)! : iris,
      low: clear
          ? Color.lerp(low ?? iris, white, 0.82)
          : low ?? (says('gradient|渐变') ? Color.lerp(iris, white, 0.6) : null),
      flat: says('empty|无高光'),
      pupils: [for (final p in pupils) ..._artOf('eyes.pupil', p)],
    );
  }

  void _face() {
    _shape('face', 60, Doll._box(-13, 13, 13, 37.4, 6.5), color: _skin);
    _shape(
      'face',
      61,
      Doll._box(-10.8, 31, -7.2, 32.8, 0.9),
      color: _blush,
      fine: true,
      mirror: true,
    );
    final shape = _eyes();
    final hair = _hex('hair.color') ?? PennaColors.slate400;
    void add(
      DollArt a,
      Color? color, {
      String? item,
      Rect? box,
      int layer = 0,
    }) => pieces.add(
      DollPiece(
        part: 'face',
        layer: math.max(a.layer, layer),
        box: box ?? a.box,
        art: a,
        item: item,
        fit: item == null ? makerFit0 : _design.fitOf(item),
        color: color,
      ),
    );
    final mood = _of(
      'face.look',
      otherwise: _says('face.mark', 'fang|虎牙') ? '露齿笑' : '微笑',
    );
    for (final a in mood) {
      add(a, Color.lerp(hair, _ink, 0.35));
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

  /// 两只眼睛各画各的:眼珠、瞳孔、眼线和高光。返回用的是哪种眼型。
  List<DollArt> _eyes() {
    final shape = _gaze == '闭眼'
        ? _of('scene.gaze')
        : _of('eyes.shape', otherwise: '杏眼');
    final ball = shape.firstOrNull?.spot;
    // 看着别处:眼珠缩小一点、往那边偏,原来的地方露出眼白。
    final look = _look, away = look != Offset.zero && ball != null;
    for (final side in [-1.0, 1.0]) {
      final eye = _eye(right: side > 0);
      final half = _rect(math.min(0, side * 40), 0, math.max(0, side * 40), 60);
      final c = ball == null
          ? Offset.zero
          : Offset(side * ball.at.dx, ball.at.dy);
      Rect turned(Rect b) {
        if (!away) return b;
        // 半睁着、眯着的眼珠本来就小,少缩一点。
        final (kx, ky) = ball.r < 2
            ? (1.0, 1.0)
            : look.dx == 0
            ? (0.86, 0.8)
            : (0.74, 0.96);
        final to =
            c +
            Offset(
              look.dx.clamp(-1, 1) * 1.1,
              look.dy * (ball.r < 2 ? 0.3 : 1),
            );
        return Rect.fromLTRB(
          to.dx + (b.left - c.dx) * kx,
          to.dy + (b.top - c.dy) * ky,
          to.dx + (b.right - c.dx) * kx,
          to.dy + (b.bottom - c.dy) * ky,
        );
      }

      void add(DollArt a, Color? color, {Rect? box, Path? only, Rect? fade}) =>
          pieces.add(
            DollPiece(
              part: 'eyes',
              layer: a.layer,
              box: box ?? a.box,
              clip: only ?? half,
              art: a,
              color: color,
              recolor: color != null,
              flat: eye.flat && a.dim == 'eyes.shape' && a.layer != 62,
              alt: fade == null ? null : eye.low,
              altClip: fade == null ? null : half,
              fade: fade,
            ),
          );
      // 眼珠、眼线和高光是两张,瞳孔夹在中间。
      for (final a in shape) {
        if (a.layer != 62 || ball == null) {
          add(a, null);
          continue;
        }
        final whole = turned(Rect.fromCircle(center: c, radius: ball.r));
        if (away) add(a, const Color(0xFFFFF6EA));
        add(
          a,
          eye.iris,
          box: turned(a.box),
          // 只要眼珠里的一块圆,画在一起的眼线不跟着走。
          only: away ? (Path()..addOval(whole)) : null,
          fade: eye.low == null ? null : whole,
        );
      }
      // 瞳孔照眼珠的位置和大小放;眯着的眼睛没有眼珠。
      if (ball == null) continue;
      // 眼珠颜色深的,瞳孔提亮才看得见;叠着的一深一浅,里面的小一圈。
      final light = Color.lerp(eye.iris, const Color(0xFFFFFFFF), 0.55);
      final dark = eye.iris.computeLuminance() < 0.05;
      for (final (i, a) in eye.pupils.indexed) {
        final r = ball.r * math.pow(0.58, i);
        add(
          a,
          dark == i.isEven ? light : null,
          box: turned(
            Rect.fromCenter(
              center: c,
              width: a.box.width * r,
              height: a.box.height * r,
            ),
          ),
        );
      }
    }
    return shape;
  }
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'theme.dart';

/// 图去掉透明边后按多宽解码:最宽的那栏是 108,放大、缩放后也够清楚。
const _decodeWidth = 324;

/// 立绘四周透明的那圈(按 0 到 1 算的范围);整张不透明、读不了时是整张。
/// 每张图只算一次,换图时路径就换了。
final _trims = <String, Future<Rect>>{};

const _whole = Rect.fromLTWH(0, 0, 1, 1);

Future<Rect> _trimOf(String path) async {
  const whole = _whole;
  try {
    // 缩到 160 宽再找,够准,大图也快。
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
      targetWidth: 160,
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final w = image.width, h = image.height;
    final data = await image.toByteData();
    image.dispose();
    if (data == null) return whole;
    var (l, t, r, b) = (w, h, -1, -1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (data.getUint8((y * w + x) * 4 + 3) < 8) continue;
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    }
    if (r < 0) return whole;
    return Rect.fromLTRB(l / w, t / h, (r + 1) / w, (b + 1) / h);
  } on Object {
    return whole;
  }
}

/// 角色图(角色库列表、故事设定共用):去掉立绘四周的透明边,整个人站在一块浅底上,脚落在底边。
class StandingArt extends StatelessWidget {
  const StandingArt(this.path, {super.key});

  final String path;

  @override
  Widget build(BuildContext context) {
    final blank = Icon(Icons.person_outline, color: PennaColors.slate400);
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: ColoredBox(
        color: PennaColors.slate100,
        child: path.isEmpty
            ? Center(child: blank)
            : FutureBuilder(
                future: _trims.putIfAbsent(path, () => _trimOf(path)),
                builder: (context, snap) {
                  final r = snap.data;
                  if (r == null) return const SizedBox.expand();
                  final image = Image.file(
                    File(path),
                    // 只按这一栏的大小解码,原图很大也不占内存。
                    cacheWidth: (_decodeWidth / r.width).round(),
                    errorBuilder: (_, _, _) => Center(child: blank),
                  );
                  // 拿 Align 的宽高比例把透明边裁出去,再整个缩进这一栏。
                  double at(double start, double size) =>
                      size >= 1 ? 0 : start * 2 / (1 - size) - 1;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
                    child: FittedBox(
                      // 整张不透明的(白底这种)没有脚可落,放正中。
                      alignment: r == _whole
                          ? Alignment.center
                          : Alignment.bottomCenter,
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment(
                            at(r.left, r.width),
                            at(r.top, r.height),
                          ),
                          widthFactor: r.width,
                          heightFactor: r.height,
                          child: image,
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

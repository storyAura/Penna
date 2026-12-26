import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/ui/features/layout/layout_board.dart';

// 2026-12-26:框的坐标能按像素写,也能按画面比例(0–1000)写。

final _scene = Layout(
  width: 832,
  height: 1216,
  boxes: const [
    LayoutBox(left: 0, top: 0, right: 416, bottom: 1216, name: '左'),
    LayoutBox(
      left: 417,
      top: 611,
      right: 829,
      bottom: 1213,
      name: '右',
      shape: LayoutShape.polygon([(0, 0), (1, 0), (0.5, 1)]),
    ),
  ],
);

List<Object?> _box(Object? items, int i) =>
    ((items as List)[i] as Map)['bbox'] as List;

void main() {
  test('比例写法:交出去是 yxyx 的 0–1000,贴回来还是原来的框', () {
    final text = mossLayoutJson(_scene, ratio: true);
    final out = jsonDecode(text) as Map;
    expect(out['bbox_coord_space'], 'relative_1000');
    expect(out['bbox_format'], 'yxyx');
    expect(_box(out['items'], 0), [0, 0, 1000, 500]);
    final back = parseMossLayout(text, width: 832, height: 1216)!;
    expect(back.boxes.first.right, 416);
    expect(back.boxes.first.bottom, 1216);
    // 默认还是官方的写法。
    expect(mossLayoutJson(_scene), contains('abs_centralized'));
  });

  test('比例写法的草稿:Agent 看到的框和多边形顶点都是 0–1000', () {
    final out =
        jsonDecode(mossLayoutJson(_scene, draft: true, ratio: true)) as Map;
    expect(out['bbox_coord_space'], 'ref1000');
    expect(out['bbox_format'], 'xyxy');
    expect(_box(out['items'], 0), [0, 0, 500, 1000]);
    final shape = (out['items'] as List)[1]['shape'] as List;
    expect(shape.expand((p) => p as List).every((n) => n <= 1000), isTrue);
  });

  test('局部改:比例坐标换成像素,没动的块一个像素都不差', () {
    final done = patchLayout(_scene, [
      {
        'op': 'set',
        'at': '左',
        'bbox': [0, 0, 250, 500],
      },
    ], ratio: true);
    final back = parseMossLayout(done.json, width: 832, height: 1216)!;
    final left = back.boxes.firstWhere((b) => b.name == '左');
    final right = back.boxes.firstWhere((b) => b.name == '右');
    expect((left.right, left.bottom), (208, 608));
    expect(
      (right.left, right.top, right.right, right.bottom),
      (417, 611, 829, 1213),
    );
  });

  test('切到比例时,提示词教 Agent 写 0–1000', () {
    var ratio = false;
    final board = LayoutBoard(ratio: () => ratio)..replace(_scene);
    expect(board.prompt, contains('不要写成 0–1000'));
    expect(board.json, contains('abs_centralized'));
    ratio = true;
    expect(board.prompt, contains('"ref1000"'));
    expect(board.json, contains('relative_1000'));
  });
}

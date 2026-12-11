import 'package:flutter_test/flutter_test.dart';
import 'package:penna/ui/features/plugins/prompt_emphasis.dart';

/// 把每段写成「字@权重」,收尾的 `::` 写成「|」,好对照。
String show(String text) => naiEmphasis(text)
    .map(
      (r) => r.close
          ? '|'
          : '${text.substring(r.start, r.end)}@${r.weight.toStringAsFixed(4)}',
    )
    .join(' ');

void main() {
  test('数字权重:起一段、不带数字的 :: 收尾,负数也认', () {
    expect(
      show('1girl, 1.5::rain ::, -2::hat::, x'),
      '1girl, @1.0000 1.5::rain @1.5000 | , @1.0000 -2::hat@-2.0000 | , x@1.0000',
    );
  });

  test('括号一层乘或除 1.05,括号本身跟着里面上色;:: 顺带关掉没关的括号', () {
    expect(
      show('{{a}} [b]'),
      '{@1.0500 {a}@1.1025 }@1.0500  @1.0000 [b]@0.9524',
    );
    expect(
      show('{{{rain ::, c'),
      '{@1.0500 {@1.1025 {rain @1.1576 | , c@1.0000',
    );
  });

  test('词里的数字不算起头,数字和括号相乘', () {
    expect(show('score_9::'), 'score_9@1.0000 |');
    expect(show('2::{a}::'), '2::@2.0000 {a}@2.1000 |');
  });
}

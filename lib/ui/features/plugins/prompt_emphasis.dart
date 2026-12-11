import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'plugin_backend_panel.dart' show pluginBackends;

/// 成稿里一段权重一样的字:`weight` 是这段的倍数,`close` 是收尾的那个 `::`。
typedef EmphasisRun = ({int start, int end, double weight, bool close});

final _numberOpen = RegExp(r'-?\d+(?:\.\d+)?::');
final _wordChar = RegExp(r'[A-Za-z0-9_.]');

/// 照 NovelAI 的规则算每个字的权重(docs.novelai.net「Strengthening & Weakening」):
/// `{` 乘 1.05、`[` 除 1.05,一层层叠;`1.5::` 起一段乘 1.5(可以是负数),不带数字的 `::`
/// 收尾,顺带关掉没关的括号。相邻权重一样的字并成一段。
List<EmphasisRun> naiEmphasis(String text) {
  final runs = <EmphasisRun>[];
  var level = 0;
  var number = 1.0;
  double weight() => number * math.pow(1.05, level);
  void add(int start, int end, double w, {bool close = false}) {
    final last = runs.lastOrNull;
    if (last != null && !close && !last.close && last.weight == w) {
      runs[runs.length - 1] = (
        start: last.start,
        end: end,
        weight: w,
        close: false,
      );
    } else {
      runs.add((start: start, end: end, weight: w, close: close));
    }
  }

  var i = 0;
  while (i < text.length) {
    final open = _numberOpen.matchAsPrefix(text, i);
    // `score_9::` 这类词里的数字不算起头。
    if (open != null && (i == 0 || !_wordChar.hasMatch(text[i - 1]))) {
      number = double.parse(open[0]!.substring(0, open[0]!.length - 2));
      add(i, open.end, weight());
      i = open.end;
      continue;
    }
    if (text.startsWith('::', i)) {
      add(i, i + 2, 1, close: true);
      number = 1;
      level = 0;
      i += 2;
      continue;
    }
    // 括号本身跟着它括住的字上色。
    final c = text[i];
    if (c == '{') level++;
    if (c == '[') level--;
    add(i, i + 1, weight());
    if (c == '}') level--;
    if (c == ']') level++;
    i++;
  }
  return runs;
}

/// 有在跑的出图插件声明了 `emphasis: nai` 时为真(NovelAI 插件开着)。
bool get naiEmphasisOn =>
    pluginBackends().any((p) => p.manifest.backend?.emphasis == 'nai');

/// 成稿输入框的控制器:NAI 插件开着时按权重给字铺底色(加强橙、减弱和负数蓝、收尾 `::` 绿),
/// 颜色越深权重离 1 越远。
class EmphasisController extends TextEditingController {
  EmphasisController({super.text});

  /// 给了就照它上不上色(侧栏面板里按这个插件自己声明的);没给照 [naiEmphasisOn]。
  bool? highlight;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing = withComposing && value.isComposingRangeValid;
    if (composing || !(highlight ?? naiEmphasisOn)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return TextSpan(
      style: style,
      children: [
        for (final r in naiEmphasis(text))
          TextSpan(text: text.substring(r.start, r.end), style: _look(r)),
      ],
    );
  }

  static TextStyle? _look(EmphasisRun r) {
    if (r.close) {
      return TextStyle(
        backgroundColor: PennaColors.emphasisMark.withValues(alpha: 0.35),
      );
    }
    final w = r.weight;
    if ((w - 1).abs() < 1e-9) return null;
    // 1.05 一层很淡,5 倍或 0 倍以下最深。
    final strength = w > 1
        ? ((w - 1) / 4).clamp(0.15, 1.0)
        : w <= 0
        ? 1.0
        : (1 - w).clamp(0.15, 1.0);
    final color = w > 1 ? PennaColors.emphasisUp : PennaColors.emphasisDown;
    return TextStyle(
      backgroundColor: color.withValues(alpha: 0.12 + 0.33 * strength),
    );
  }
}

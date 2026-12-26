import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// 带标题的输入框。初始值只在创建时读一次,之后由用户输入驱动;
/// 要换成另一条数据时给它一个不同的 key。
class PennaField extends StatefulWidget {
  const PennaField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.obscure = false,
    this.maxLines = 1,
    this.focusNode,
    this.badge,
    this.action,
    this.minLines,
    this.vars,
  });

  /// 空的不留名字那一行(前面已经有别的东西写着它是什么)。
  final String label;

  /// 接在名字后面的小标记(角色窗口里的 Tag / NL)。
  final Widget? badge;

  /// 名字那一行最右边的按钮(复制、从角色库填……)。
  final Widget? action;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final FocusNode? focusNode;

  /// 机密字段:默认打码,可点眼睛查看。
  final bool obscure;

  /// 为 null 时跟着内容长高,不在框里滚,太长的先收着、点「展开全文」看全;
  /// [minLines] 是空着时几行高。
  final int? maxLines;
  final int? minLines;

  /// 能写进去的变量(不为 null 时变量标蓝):框底下一个名字一个小按钮,点了把 `{{名字}}` 插在
  /// 光标那里;后面还列着别的写法(`{凛~特征}`)的,点开挑一个。
  final Map<String, List<String>>? vars;

  @override
  State<PennaField> createState() => _PennaFieldState();
}

class _PennaFieldState extends State<PennaField> {
  late final _controller = widget.vars == null
      ? TextEditingController(text: widget.value)
      : _VarController(text: widget.value);
  bool _hidden = true;

  /// 长的展开着没有;点进去写字也算展开。
  bool _open = false;

  static const _style = TextStyle(fontSize: 13, height: 1.5);

  /// 收着时露几行;多出不到两行的不收,省得只藏一两行。
  static const _folded = 6;

  /// 现在的字在 [width] 宽的框里排出来,最多看 [lines] 行:放不放得下、框要多高。
  ({bool more, double height}) _measure(
    BuildContext context,
    double width, [
    int? lines,
  ]) {
    final text = TextPainter(
      text: TextSpan(
        text: _controller.text,
        style: Theme.of(context).textTheme.bodyLarge?.merge(_style) ?? _style,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: lines,
      // 框里左右各空 10,光标占 3。
    )..layout(maxWidth: math.max(0, width - 23));
    final out = (more: text.didExceedMaxLines, height: text.height + 20);
    text.dispose();
    return out;
  }

  /// 收起后回到这一格的开头,不然一下子滑到很后面的格子去。
  void _fold() {
    FocusScope.of(context).unfocus();
    setState(() => _open = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Scrollable.ensureVisible(
          context,
          duration: Motion.of(context, Motion.base),
          curve: Motion.expand,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  /// 刚打的字正在传出去:外面整理过再传回来的(角色卡「名字：」变「名字: 」)不盖掉正在打的。
  bool _typing = false;

  void _typed(String text) {
    _typing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _typing = false);
    widget.onChanged(text);
  }

  /// 外面换了值(AI 帮写填进来的)时跟着换;自己打字带回来的一样,不动光标。
  @override
  void didUpdateWidget(PennaField old) {
    super.didUpdateWidget(old);
    if (!_typing &&
        widget.value != old.value &&
        widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  /// 点了 [name] 的小按钮([chip] 是它的位置):只有一种写法直接插,有几种的先弹菜单挑。
  Future<void> _pickVar(BuildContext chip, String name) async {
    final all = ['{{$name}}', ...widget.vars![name]!];
    final pick = all.length == 1 ? all.single : await popMenuUnder(chip, all);
    if (pick != null && mounted) _insert(pick);
  }

  /// 把变量插在光标那里(选中了字就换掉);没点过这个框时接在最后。
  void _insert(String variable) {
    final text = _controller.text;
    final at = _controller.selection.isValid
        ? _controller.selection
        : TextSelection.collapsed(offset: text.length);
    final gap = at.start > 0 && !RegExp(r'\s$').hasMatch(at.textBefore(text));
    final piece = '${gap ? ' ' : ''}$variable';
    _controller.value = TextEditingValue(
      text: text.replaceRange(at.start, at.end, piece),
      selection: TextSelection.collapsed(offset: at.start + piece.length),
    );
    _typed(_controller.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _field(InputBorder border, {bool folded = false}) => TextField(
    contextMenuBuilder: pennaTextMenu,
    controller: _controller,
    focusNode: widget.focusNode,
    onChanged: _typed,
    obscureText: widget.obscure && _hidden,
    maxLines: widget.obscure
        ? 1
        : folded
        ? _folded
        : widget.maxLines,
    // 收着时滚轮照样滚外面那一栏,不在框里滚。
    scrollPhysics: folded ? const NeverScrollableScrollPhysics() : null,
    minLines: widget.obscure ? null : widget.minLines,
    style: _style,
    decoration: InputDecoration(
      isDense: true,
      filled: true,
      fillColor: PennaColors.card,
      hintText: widget.hint,
      hintStyle: TextStyle(color: PennaColors.slate400),
      contentPadding: const EdgeInsets.all(10),
      border: border,
      enabledBorder: border,
      suffixIcon: widget.obscure
          ? IconButton(
              tooltip: _hidden ? tr('显示') : tr('隐藏'),
              iconSize: 16,
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            )
          : null,
    ),
  );

  Widget _more() => Align(
    alignment: Alignment.centerRight,
    child: InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: _open ? _fold : () => setState(() => _open = true),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: Motion.of(context, Motion.base),
              curve: Motion.expand,
              child: Icon(
                Icons.expand_more,
                size: 14,
                color: PennaColors.primary,
              ),
            ),
            const SizedBox(width: 2),
            Text(
              _open ? tr('收起') : tr('展开全文'),
              style: TextStyle(fontSize: 11.5, color: PennaColors.primary),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    // 只占自己那么高:放进弹窗时不把弹窗撑满(用户反馈:起名的弹窗空着一大截)。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label.isNotEmpty) ...[
          Row(
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: PennaColors.slate500,
                ),
              ),
              if (widget.badge case final b?) ...[const SizedBox(width: 6), b],
              if (widget.action case final a?) ...[const Spacer(), a],
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (widget.maxLines == null && !widget.obscure)
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final long = _measure(context, width, _folded + 2).more;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onFocusChange: (on) {
                      if (on && !_open) setState(() => _open = true);
                    },
                    // 展开、收起时框子跟着长高、缩回去;停下来就不限高。
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: long && !_open ? 0 : 1),
                      duration: Motion.of(context, Motion.base),
                      curve: Motion.expand,
                      builder: (context, t, _) => ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: t == 0 || t == 1
                              ? double.infinity
                              : lerpDouble(
                                  _measure(context, width, _folded).height,
                                  _measure(context, width).height,
                                  t,
                                )!,
                        ),
                        child: _field(border, folded: t == 0),
                      ),
                    ),
                  ),
                  if (long) _more(),
                ],
              );
            },
          )
        else
          _field(border),
        if (widget.vars case final vars? when vars.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final v in vars.keys)
                  Tooltip(
                    message: tr('插入角色'),
                    child: Builder(
                      builder: (chip) => InkWell(
                        borderRadius: BorderRadius.circular(5),
                        onTap: () => _pickVar(chip, v),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: PennaColors.primaryBg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '{{$v}}',
                            style: TextStyle(
                              fontSize: 11,
                              color: PennaColors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

final _var = RegExp(
  r'\{\{[^{}\n]+\}\}|\{[^{}\n]+?[~～-](?:特征|性别|年龄|服装)[^{}\n]*\}',
);

/// `{{名字}}`、`{凛~服装1~上}` 标成蓝字浅底,一眼看得出是变量。
class _VarController extends TextEditingController {
  _VarController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing && value.isComposingRangeValid || !_var.hasMatch(text)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <TextSpan>[];
    text.splitMapJoin(
      _var,
      onMatch: (m) {
        spans.add(
          TextSpan(
            text: m[0],
            style: TextStyle(
              color: PennaColors.primary,
              backgroundColor: PennaColors.primaryBg,
            ),
          ),
        );
        return '';
      },
      onNonMatch: (s) {
        spans.add(TextSpan(text: s));
        return '';
      },
    );
    return TextSpan(style: style, children: spans);
  }
}

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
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

  /// 为 null 时跟着内容长高,不在框里滚;[minLines] 是空着时几行高。
  final int? maxLines;
  final int? minLines;

  /// 能写进去的变量名(不为 null 时 `{{名字}}` 标蓝),框底下各一个小按钮,点了插在光标那里。
  final List<String>? vars;

  @override
  State<PennaField> createState() => _PennaFieldState();
}

class _PennaFieldState extends State<PennaField> {
  late final _controller = widget.vars == null
      ? TextEditingController(text: widget.value)
      : _VarController(text: widget.value);
  bool _hidden = true;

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

  /// 把 `{{name}}` 插在光标那里(选中了字就换掉);没点过这个框时接在最后。
  void _insert(String name) {
    final text = _controller.text;
    final at = _controller.selection.isValid
        ? _controller.selection
        : TextSelection.collapsed(offset: text.length);
    final gap = at.start > 0 && !RegExp(r'\s$').hasMatch(at.textBefore(text));
    final piece = '${gap ? ' ' : ''}{{$name}}';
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
        TextField(
          contextMenuBuilder: pennaTextMenu,
          controller: _controller,
          focusNode: widget.focusNode,
          onChanged: _typed,
          obscureText: widget.obscure && _hidden,
          maxLines: widget.obscure ? 1 : widget.maxLines,
          minLines: widget.obscure ? null : widget.minLines,
          style: const TextStyle(fontSize: 13, height: 1.5),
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
        ),
        if (widget.vars case final vars? when vars.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final v in vars)
                  Tooltip(
                    message: tr('插入角色'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => _insert(v),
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
              ],
            ),
          ),
      ],
    );
  }
}

final _var = RegExp(r'\{\{[^{}\n]+\}\}');

/// `{{名字}}` 标成蓝字浅底,一眼看得出是变量。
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

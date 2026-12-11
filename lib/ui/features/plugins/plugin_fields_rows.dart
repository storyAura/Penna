part of 'plugin_fields.dart';

// 一行一项的几种:下拉、多行文字、数字(带滑杆)。

/// 一行:左边名字,右边一个带边框的下拉(眼前的值和 ▾),点了弹出选项。
/// 框一样宽、都贴右边,几行排下来是齐的。
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.value,
    required this.options,
    required this.nameOf,
    required this.onChanged,
  });

  final String label, value;
  final List<String> options;

  /// 选项显示出来的名字(清单的 optionLabels);存的还是选项本身。
  final String Function(String option) nameOf;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _labelStyle,
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: _controlWidth,
        child: Material(
          color: PennaColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: PennaColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTapUp: (d) async {
              final names = [for (final o in options) nameOf(o)];
              final picked = await popMenu(context, d.globalPosition, names);
              final i = picked == null ? -1 : names.indexOf(picked);
              if (i >= 0) onChanged(options[i]);
            },
            onTap: () {},
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      nameOf(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle.copyWith(fontSize: 12),
                    ),
                  ),
                  Icon(
                    Icons.expand_more,
                    size: 16,
                    color: PennaColors.slate500,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// 下拉框的宽度;数字框、滑杆那一行的右边也按它对齐。
const _controlWidth = 168.0;

/// 多行文字(提示词这类):名字在上,下面一个够写几行的框,字多了自己长高。
class _TextBox extends StatefulWidget {
  const _TextBox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label, value;
  final ValueChanged<Object?> onChanged;

  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  late final _text = EmphasisController(text: widget.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    _text.highlight = PluginFieldScope.emphasisOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.label, style: _labelStyle),
        const SizedBox(height: 5),
        TextField(
          controller: _text,
          onChanged: widget.onChanged,
          contextMenuBuilder: pennaTextMenu,
          minLines: 3,
          maxLines: 9,
          style: monoStyle.copyWith(fontSize: 12, height: 1.45),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: PennaColors.editorBg,
            contentPadding: const EdgeInsets.all(9),
            border: border,
            enabledBorder: border,
          ),
        ),
      ],
    );
  }
}

/// 数字:左边名字,右边一个小数字框;写了上下限、范围不大的(步数、强度这类)
/// 中间多一条滑杆,拖和填是同一个值。超出 min / max 的取到边上。
class _NumberRow extends StatefulWidget {
  const _NumberRow({
    required this.field,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final PluginField field;
  final String label;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  @override
  State<_NumberRow> createState() => _NumberRowState();
}

class _NumberRowState extends State<_NumberRow> {
  late final _text = TextEditingController(
    text: PluginField.asText(widget.value),
  );

  // 值从外面改了(Agent 写 <comfy-set>)时框里跟着换;和框里眼前的数一样就不动,免得打断正在填的。
  @override
  void didUpdateWidget(_NumberRow old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value &&
        num.tryParse(_text.text.trim()) != widget.value) {
      _text.text = PluginField.asText(widget.value);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  num? get _lo => widget.field.min;
  num? get _hi => widget.field.max;

  /// 滑杆一格多大;没有上下限或范围太大(种子这类)是 null,不画滑杆。
  double? get _step {
    final lo = _lo, hi = _hi;
    if (lo == null || hi == null || hi <= lo) return null;
    final range = hi - lo;
    if (range <= 1) return 0.05;
    if (range <= 10) return 0.1;
    return range <= 200 ? 1 : null;
  }

  num _clamp(num n) {
    final lo = _lo, hi = _hi;
    if (lo != null && n < lo) return lo;
    if (hi != null && n > hi) return hi;
    return n;
  }

  void _typed(String raw) {
    final n = num.tryParse(raw.trim());
    if (n == null) return;
    widget.onChanged(_clamp(n));
    setState(() {});
  }

  void _dragged(double v, double step) {
    // 0.1 一格的拖出来是 4.300000001 这种,取到两位小数。
    final n = step >= 1 ? v.round() : (v * 100).round() / 100;
    _text.text = PluginField.asText(n);
    widget.onChanged(n);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final box = TextField(
      controller: _text,
      onChanged: _typed,
      textAlign: TextAlign.end,
      contextMenuBuilder: pennaTextMenu,
      style: monoStyle.copyWith(fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: PennaColors.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: PennaColors.border),
        ),
      ),
    );
    final label = Text(
      widget.label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: _labelStyle,
    );
    if (step == null) {
      return Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: 8),
          SizedBox(width: 112, child: box),
        ],
      );
    }
    final lo = _lo!.toDouble(), hi = _hi!.toDouble();
    final now =
        (num.tryParse(_text.text.trim()) ??
                (widget.value is num ? widget.value as num : lo))
            .toDouble()
            .clamp(lo, hi);
    return Row(
      children: [
        Expanded(child: label),
        const SizedBox(width: 8),
        SizedBox(
          width: _controlWidth,
          child: Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                    activeTrackColor: PennaColors.primary,
                    inactiveTrackColor: PennaColors.border,
                    thumbColor: PennaColors.primary,
                  ),
                  child: Slider(
                    value: now,
                    min: lo,
                    max: hi,
                    divisions: ((hi - lo) / step).round(),
                    onChanged: (v) => _dragged(v, step),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(width: 52, child: box),
            ],
          ),
        ),
      ],
    );
  }
}

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

// 插件设置项里占地方的几种(规范第 7 节):侧栏面板和设置页共用。
// 选项一行带下拉、数字一行带小框、图片、位置格子、可增删的列表、折叠块。

// 每一项的名字都是同一个颜色:开关、图片、列表的名字不比旁边的下拉、数字更重。
TextStyle get _labelStyle =>
    TextStyle(fontSize: 12, color: PennaColors.slate500);

/// 折叠块收起时标题右边的那一小行:里面改过(和默认值不一样)的几项,
/// 没改过是空的。文字写内容开头,选项写选中的那一项,数字、开关带上名字,
/// 列表写开着的有几个。令牌这类(secret)不写。
String pluginFoldSummary(
  Iterable<PluginField> fields,
  Object? Function(PluginField) valueOf,
  String language,
) {
  final parts = <String>[];
  for (final f in fields) {
    if (f.type == 'secret') continue;
    final v = valueOf(f);
    final label = f.labelIn(language);
    if (f.type == 'list') {
      final on = [
        for (final x in v is List ? v : const [])
          if (x is Map && x['_on'] != false) x,
      ].length;
      if (on > 0) parts.add('$label $on');
      continue;
    }
    if (PluginField.asText(v) == PluginField.asText(f.fallback ?? f.empty)) {
      continue;
    }
    parts.add(switch (f.type) {
      'bool' => '$label ${v == true ? tr('开') : tr('关')}',
      'number' => '$label ${PluginField.asText(v)}',
      'image' => label,
      'choice' => f.optionLabelIn('$v', language),
      // 多行的只看头一行有字的。
      _ => '$v'.trim().split('\n').first.trim(),
    });
  }
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// 侧栏里一项设置的紧凑画法;[field] 是 string / secret 时退回带标题的输入框。
class PluginCompactField extends StatelessWidget {
  const PluginCompactField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    required this.language,
  });

  final PluginField field;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final String language;

  @override
  Widget build(BuildContext context) {
    final label = field.labelIn(language);
    return switch (field.type) {
      'choice' => _ChoiceRow(
        label: label,
        value: '$value',
        options: field.options,
        nameOf: (o) => field.optionLabelIn(o, language),
        onChanged: onChanged,
      ),
      'number' => _NumberRow(
        field: field,
        label: label,
        value: value,
        onChanged: onChanged,
      ),
      'bool' => Row(
        children: [
          Expanded(child: Text(label, style: _labelStyle)),
          SizedBox(
            height: 28,
            child: FittedBox(
              child: Switch(value: value == true, onChanged: onChanged),
            ),
          ),
        ],
      ),
      'string' when field.multiline => _TextBox(
        label: label,
        value: '${value ?? ''}',
        onChanged: onChanged,
      ),
      'image' => PluginImageField(
        label: label,
        path: '${value ?? ''}',
        onChanged: onChanged,
      ),
      'position' => PluginPositionField(
        label: label,
        value: '${value ?? 'auto'}',
        onChanged: onChanged,
      ),
      'list' => PluginListField(
        field: field,
        value: value,
        onChanged: onChanged,
        language: language,
      ),
      _ => PennaField(
        label: label,
        value: '${value ?? ''}',
        obscure: field.type == 'secret',
        maxLines: field.multiline && field.type != 'secret' ? 3 : 1,
        onChanged: (v) => onChanged(field.type == 'secret' ? v.trim() : v),
      ),
    };
  }
}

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
  late final _text = TextEditingController(text: widget.value);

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

/// 选一张本机的图(精准参考这类),值是文件路径;缩略图照「图片模糊」糊住。
class PluginImageField extends StatelessWidget {
  const PluginImageField({
    super.key,
    required this.label,
    required this.path,
    required this.onChanged,
  });

  final String label, path;
  final ValueChanged<Object?> onChanged;

  Future<void> _pick() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: tr('图片'),
          extensions: const ['png', 'jpg', 'jpeg', 'webp'],
        ),
      ],
    );
    if (file != null) onChanged(file.path);
  }

  @override
  Widget build(BuildContext context) {
    final has = path.isNotEmpty && File(path).existsSync();
    return Row(
      children: [
        Expanded(child: Text(label, style: _labelStyle)),
        if (has)
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox.square(
              dimension: 44,
              child: BlurVeil(
                sigma: 8,
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: 88,
                ),
              ),
            ),
          ),
        if (has) const SizedBox(width: 6),
        _SmallButton(
          icon: Icons.image_outlined,
          label: has ? tr('换一张') : tr('选图'),
          onTap: _pick,
        ),
        if (path.isNotEmpty)
          IconButton(
            tooltip: tr('清除'),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            color: PennaColors.slate400,
            icon: const Icon(Icons.close),
            onPressed: () => onChanged(''),
          ),
      ],
    );
  }
}

/// 行尾的小按钮(选图、添加):带边框、图标加字,看得出能点。
class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: PennaColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
      side: BorderSide(color: PennaColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: PennaColors.slate500),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: PennaColors.slate700),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 位置:「AI 决定」,或在 5×5 格子里点一格(列 A–E、行 1–5,值如 `C3`)。
class PluginPositionField extends StatelessWidget {
  const PluginPositionField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label, value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final custom = value != 'auto' && pluginPositionPattern.hasMatch(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: _labelStyle)),
            PennaChip(
              label: tr('AI 决定'),
              selected: !custom,
              onTap: () => onChanged('auto'),
            ),
            const SizedBox(width: 6),
            PennaChip(
              label: tr('自定义'),
              selected: custom,
              onTap: () => onChanged(custom ? value : 'C3'),
            ),
          ],
        ),
        if (custom)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: Column(
                children: [
                  for (var row = 1; row <= 5; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final col in 'ABCDE'.split(''))
                          _Cell(
                            on: value == '$col$row',
                            onTap: () => onChanged('$col$row'),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(1.5),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: on ? PennaColors.primary : PennaColors.slate100,
          border: Border.all(
            color: on ? PennaColors.primary : PennaColors.border,
          ),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    ),
  );
}

/// 可增删的一组(角色提示词这类):每一项一张小卡片,里面是 [PluginField.fields]。
/// 每一项带一个 `_id` 认它(删了中间的一项,后面的输入框不串);插件程序不用管它。
class PluginListField extends StatelessWidget {
  const PluginListField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    required this.language,
  });

  final PluginField field;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final String language;

  List<Map<String, Object?>> get _items => [
    for (final x in value is List ? value as List : const [])
      if (x is Map) x.cast<String, Object?>(),
  ];

  void _add() => onChanged([
    ..._items,
    {
      '_id': '${DateTime.now().microsecondsSinceEpoch}',
      for (final f in field.fields) f.key: f.fallback ?? f.empty,
    },
  ]);

  void _set(int i, String key, Object? v) => onChanged([
    for (final (k, item) in _items.indexed) k == i ? {...item, key: v} : item,
  ]);

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(field.labelIn(language), style: _labelStyle)),
            _SmallButton(icon: Icons.add, label: tr('添加'), onTap: _add),
          ],
        ),
        for (final (i, item) in items.indexed)
          Container(
            key: ValueKey(item['_id'] ?? i),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
            decoration: BoxDecoration(
              color: PennaColors.editorBg,
              border: Border.all(color: PennaColors.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${field.labelIn(language)} ${i + 1}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ),
                    if (field.toggle)
                      Transform.scale(
                        scale: 0.7,
                        child: Switch(
                          value: item['_on'] != false,
                          onChanged: (on) => _set(i, '_on', on),
                        ),
                      ),
                    IconButton(
                      tooltip: tr('删除'),
                      iconSize: 14,
                      visualDensity: VisualDensity.compact,
                      color: PennaColors.slate400,
                      icon: const Icon(Icons.close),
                      onPressed: () => onChanged([
                        for (final (k, x) in items.indexed)
                          if (k != i) x,
                      ]),
                    ),
                  ],
                ),
                for (final f in field.fields)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, bottom: 6),
                    child: PluginCompactField(
                      key: ValueKey('${item['_id'] ?? i}.${f.key}'),
                      field: f,
                      value: item[f.key] ?? f.fallback ?? f.empty,
                      language: language,
                      onChanged: (v) => _set(i, f.key, v),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 默认收起的一块(样子同 ComfyUI 侧栏的折叠块);滚出去再回来不会被重置。
class PluginFoldBox extends StatefulWidget {
  const PluginFoldBox({
    super.key,
    required this.title,
    required this.children,
    this.summary = '',
  });

  final String title;
  final List<Widget> children;

  /// 收起时显示在标题右边的一小行(里面改过的几项,见 [pluginFoldSummary]);展开了不显示。
  final String summary;

  @override
  State<PluginFoldBox> createState() => _PluginFoldState();
}

class _PluginFoldState extends State<PluginFoldBox>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: PennaColors.card,
        border: Border.all(color: PennaColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.slate700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  // 箭头一直贴着右边;这一行长了自己省略,不把箭头挤走。
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: _open ? 0 : 1,
                      duration: Motion.of(context, Motion.fast),
                      child: Text(
                        widget.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: monoStyle.copyWith(
                          fontSize: 11,
                          color: PennaColors.slate400,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.expand,
                    child: Icon(
                      Icons.expand_more,
                      size: 18,
                      color: PennaColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            curve: Motion.expand,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: widget.children,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

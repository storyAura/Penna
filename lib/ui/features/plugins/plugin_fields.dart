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
          Transform.scale(
            scale: 0.8,
            child: Switch(value: value == true, onChanged: onChanged),
          ),
        ],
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

/// 一行:左边名字,右边眼前的值和 ▾,点了弹下拉。
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label, value;
  final List<String> options;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(4),
    onTapUp: (d) async {
      final picked = await popMenu(context, d.globalPosition, options);
      if (picked != null) onChanged(picked);
    },
    onTap: () {},
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: monoStyle.copyWith(fontSize: 11.5),
            ),
          ),
          Icon(Icons.expand_more, size: 14, color: PennaColors.slate400),
        ],
      ),
    ),
  );
}

/// 一行:左边名字,右边一个小数字框;超出 min / max 的取到边上。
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

  void _changed(String raw) {
    final n = num.tryParse(raw.trim());
    if (n == null) return;
    final lo = widget.field.min, hi = widget.field.max;
    widget.onChanged(
      lo != null && n < lo
          ? lo
          : hi != null && n > hi
          ? hi
          : n,
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            widget.label,
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
        ),
        SizedBox(
          width: 96,
          child: TextField(
            controller: _text,
            onChanged: _changed,
            textAlign: TextAlign.end,
            contextMenuBuilder: pennaTextMenu,
            style: monoStyle.copyWith(fontSize: 12),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 7,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ],
    ),
  );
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
        IconButton(
          tooltip: tr('选图'),
          iconSize: 16,
          visualDensity: VisualDensity.compact,
          color: PennaColors.slate500,
          icon: const Icon(Icons.upload_file_outlined),
          onPressed: _pick,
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
            IconButton(
              tooltip: tr('添加'),
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              color: PennaColors.slate500,
              icon: const Icon(Icons.add),
              onPressed: _add,
            ),
          ],
        ),
        for (final (i, item) in items.indexed)
          Container(
            key: ValueKey(item['_id'] ?? i),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
            decoration: BoxDecoration(
              color: PennaColors.card,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Row(
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: PennaColors.slate500,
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
                      style: TextStyle(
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
                    size: 16,
                    color: PennaColors.slate400,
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
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

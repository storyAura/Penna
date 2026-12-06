import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/mcp/mcp_client.dart' show McpException;
import '../../../core/harness/plugins/plugin_host.dart';
import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_agent_sections.dart' show hintStyle;
import '../studio/image_viewer.dart';
import 'plugin_api.dart';
import 'plugin_fields.dart';

typedef PluginSpot = ({InstalledPlugin plugin, PluginButton button});

String _language(PluginHost host) => host.config.config.language;

/// 放在 [where] 的插件按钮;没装插件时是空的。
List<PluginSpot> pluginButtonsAt(String where) =>
    activePlugins?.buttonsAt(where) ?? const [];

/// 按钮上的字(照界面语言)。
String pluginButtonLabel(PluginSpot s) =>
    s.button.labelIn(_language(activePlugins!));

/// 一个设置项或表单字段的输入控件(规范第 7 节)。
class PluginFieldInput extends StatelessWidget {
  const PluginFieldInput({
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
    switch (field.type) {
      case 'image' || 'position' || 'list':
        return PluginCompactField(
          field: field,
          value: value,
          onChanged: onChanged,
          language: language,
        );
      case 'bool':
        return Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Transform.scale(
              scale: 0.8,
              child: Switch(value: value == true, onChanged: onChanged),
            ),
          ],
        );
      case 'choice':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: hintStyle),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in field.options)
                  PennaChip(
                    label: field.optionLabelIn(o, language),
                    selected: '$value' == o,
                    onTap: () => onChanged(o),
                  ),
              ],
            ),
          ],
        );
      case 'number':
        return PennaField(
          label: label,
          value: PluginField.asText(value),
          onChanged: (v) {
            final n = num.tryParse(v.trim());
            if (n == null) return;
            final lo = field.min, hi = field.max;
            onChanged(
              lo != null && n < lo
                  ? lo
                  : hi != null && n > hi
                  ? hi
                  : n,
            );
          },
        );
      default:
        // secret:令牌这类,打码显示,存进加密的 keys.dat。
        return PennaField(
          label: label,
          value: '${value ?? ''}',
          obscure: field.type == 'secret',
          maxLines: field.multiline && field.type != 'secret' ? 4 : 1,
          onChanged: (v) => onChanged(field.type == 'secret' ? v.trim() : v),
        );
    }
  }
}

/// 点了插件按钮:有表单先填表单,再调插件,结果显示在小窗口里(规范第 8 节)。
Future<void> runPluginButton(
  BuildContext context,
  PluginSpot spot,
  Map<String, Object?> args,
) async {
  final host = activePlugins;
  if (host == null) return;
  final (:plugin, :button) = spot;
  var call = args;
  if (button.form.isNotEmpty) {
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _FormDialog(host: host, spot: spot),
    );
    if (values == null) return;
    call = {...args, 'form': values};
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ResultDialog(
      title: button.labelIn(_language(host)),
      run: host.press(plugin, button, call),
    ),
  );
}

class _FormDialog extends StatefulWidget {
  const _FormDialog({required this.host, required this.spot});

  final PluginHost host;
  final PluginSpot spot;

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  late final Map<String, Object?> _values = {
    for (final f in widget.spot.button.form)
      f.key: widget.host.valueOf(
        widget.spot.plugin,
        f,
        button: widget.spot.button.id,
      ),
  };

  void _ok() {
    // 记着这次填的,下次打开还是它。
    for (final f in widget.spot.button.form) {
      widget.host.setValue(
        widget.spot.plugin,
        f,
        _values[f.key],
        button: widget.spot.button.id,
      );
    }
    Navigator.pop(context, _values);
  }

  @override
  Widget build(BuildContext context) {
    final language = _language(widget.host);
    return AlertDialog(
      title: Text(
        widget.spot.button.labelIn(language),
        style: const TextStyle(fontSize: 16),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in widget.spot.button.form) ...[
              PluginFieldInput(
                field: f,
                value: _values[f.key],
                language: language,
                onChanged: (v) => setState(() => _values[f.key] = v),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        TextButton(onPressed: _ok, child: Text(tr('运行'))),
      ],
    );
  }
}

class _ResultDialog extends StatefulWidget {
  const _ResultDialog({required this.title, required this.run});

  final String title;
  final ({void Function() cancel, Future<Map<String, Object?>> result}) run;

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog> {
  Map<String, Object?>? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_wait());
  }

  Future<void> _wait() async {
    try {
      final r = await widget.run.result;
      if (mounted) setState(() => _result = r);
    } on McpException catch (e) {
      if (mounted) setState(() => _error = _clip(e.message));
    } on Object catch (e) {
      if (mounted) setState(() => _error = tr('插件出错({0})', [e.runtimeType]));
    }
  }

  static String _clip(String s) =>
      s.length > 300 ? '${s.substring(0, 300)}…' : s;

  bool get _done => _result != null || _error != null;

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final message = r?['message'] is String ? r!['message'] as String : null;
    final text = r?['text'] is String ? r!['text'] as String : null;
    final images = [
      for (final p in r?['images'] as List? ?? const [])
        if (p is String && File(p).existsSync()) p,
    ];
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_done)
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Text(tr('运行中…'), style: hintStyle),
                  ],
                ),
              if (_error case final e?)
                Text(
                  e,
                  style: TextStyle(
                    fontSize: 13,
                    color: PennaColors.diffDelText,
                  ),
                ),
              if (_done &&
                  _error == null &&
                  message == null &&
                  text == null &&
                  images.isEmpty)
                Text(tr('完成'), style: const TextStyle(fontSize: 13)),
              if (message != null)
                Text(message, style: const TextStyle(fontSize: 13)),
              if (text != null) ...[
                const SizedBox(height: 10),
                PennaCard(
                  child: SelectableText(
                    text,
                    contextMenuBuilder: pennaTextMenu,
                    style: monoStyle,
                  ),
                ),
              ],
              if (images.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in images) _thumb(context, p, images),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (text != null)
          TextButton(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: text)));
              showToast(context, tr('已复制'));
            },
            child: Text(tr('复制')),
          ),
        TextButton(
          onPressed: () {
            if (!_done) widget.run.cancel();
            Navigator.pop(context);
          },
          child: Text(_done ? tr('关闭') : tr('取消')),
        ),
      ],
    );
  }

  Widget _thumb(BuildContext context, String path, List<String> all) {
    Attachment of(String p) =>
        Attachment.saved(name: File(p).uri.pathSegments.last, file: p);
    void open() => showImageViewer(
      context,
      of(path),
      album: [for (final p in all) of(p)],
      shown: true,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 160,
        child: BlurVeil(
          onOpen: open,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: open,
              child: Image.file(File(path), height: 160, cacheHeight: 320),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一排插件按钮的入口:点开列出放在 [where] 的按钮;一个都没有时不占地方。
class PluginMenuButton extends StatelessWidget {
  const PluginMenuButton({super.key, required this.where, required this.args});

  final String where;

  /// 点的时候才取参数(成稿、提示词这类随时在变)。
  final Map<String, Object?> Function() args;

  @override
  Widget build(BuildContext context) {
    final host = activePlugins;
    if (host == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final spots = host.buttonsAt(where);
        if (spots.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Builder(
            builder: (context) => PennaButton(
              label: tr('插件'),
              icon: Icons.extension_outlined,
              background: PennaColors.slate100,
              onPressed: () async {
                final box = context.findRenderObject() as RenderBox?;
                final at = box == null
                    ? Offset.zero
                    : box.localToGlobal(box.size.bottomLeft(Offset.zero));
                final labels = [for (final s in spots) pluginButtonLabel(s)];
                final picked = await popMenu(context, at, labels);
                if (picked == null || !context.mounted) return;
                await runPluginButton(
                  context,
                  spots[labels.indexOf(picked)],
                  args(),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// ComfyUI 侧栏最下面:每个插件按钮一行(规范第 8 节 comfy.panel)。
class PluginPanelButtons extends StatelessWidget {
  const PluginPanelButtons({super.key, required this.args});

  final Map<String, Object?> Function() args;

  @override
  Widget build(BuildContext context) {
    final host = activePlugins;
    if (host == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final spots = host.buttonsAt('comfy.panel');
        if (spots.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(tr('插件'), style: hintStyle),
            ),
            for (final s in spots)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: PennaButton(
                  label: pluginButtonLabel(s),
                  icon: Icons.extension_outlined,
                  background: PennaColors.slate100,
                  tooltip: s.plugin.name,
                  onPressed: () => runPluginButton(context, s, args()),
                ),
              ),
          ],
        );
      },
    );
  }
}

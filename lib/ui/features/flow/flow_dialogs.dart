import 'package:flutter/material.dart';

import '../../../core/harness/comfyui.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// 改一项的小窗口;[multiline] 的能换行。点取消返回 null。
Future<String?> askFlowText(
  BuildContext context,
  String title,
  String initial, {
  bool multiline = false,
}) => showDialog<String>(
  context: context,
  builder: (context) =>
      _TextDialog(title: title, initial: initial, multiline: multiline),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.multiline,
  });

  final String title, initial;
  final bool multiline;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.multiline ? 0 : widget.initial.length,
    );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title, style: const TextStyle(fontSize: 16)),
    content: SizedBox(
      width: widget.multiline ? 560 : 320,
      child: TextField(
        controller: _text,
        autofocus: true,
        contextMenuBuilder: pennaTextMenu,
        minLines: widget.multiline ? 8 : 1,
        maxLines: widget.multiline ? 18 : 1,
        style: const TextStyle(fontSize: 13),
        onSubmitted: widget.multiline ? null : (v) => Navigator.pop(context, v),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('取消')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: Text(tr('确定')),
      ),
    ],
  );
}

/// 挑一种节点:搜名字、类型、分类;只列 [fits] 的。
Future<NodeSpec?> pickNodeSpec(
  BuildContext context,
  NodeSpecs specs,
  bool Function(NodeSpec) fits,
) {
  final usable = {
    for (final MapEntry(:key, :value) in specs.entries)
      if (fits(value)) key: value,
  };
  return showDialog<NodeSpec>(
    context: context,
    builder: (context) => _NodeDialog(specs: usable),
  );
}

class _NodeDialog extends StatefulWidget {
  const _NodeDialog({required this.specs});

  final NodeSpecs specs;

  @override
  State<_NodeDialog> createState() => _NodeDialogState();
}

class _NodeDialogState extends State<_NodeDialog> {
  late List<NodeSpec> _shown = searchNodes(widget.specs, '');

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      '${tr('添加节点')} · ${widget.specs.length}',
      style: const TextStyle(fontSize: 16),
    ),
    contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    content: SizedBox(
      width: 480,
      height: 440,
      child: Column(
        children: [
          TextField(
            autofocus: true,
            contextMenuBuilder: pennaTextMenu,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: tr('搜索'),
            ),
            onChanged: (v) =>
                setState(() => _shown = searchNodes(widget.specs, v)),
            // 回车就要第一个。
            onSubmitted: (_) {
              if (_shown.firstOrNull case final first?) {
                Navigator.pop(context, first);
              }
            },
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: _shown.length,
              itemBuilder: (context, i) => ListTile(
                dense: true,
                title: Text(
                  _shown[i].title,
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  '${_shown[i].category} · ${_shown[i].type}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: PennaColors.slate500),
                ),
                onTap: () => Navigator.pop(context, _shown[i]),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

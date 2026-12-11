import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/services.dart';

import '../../../core/harness/plugins/plugin_host.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import 'plugin_api.dart';

/// 打字时问补全插件(`hook_complete`)要候选,在光标下面弹一列(2026-12-11 用户要求:
/// Tag / 画师补全,只在成稿和 Agent 对话框里)。包在 [TextField] 外面:
/// ↑ ↓ 选、Enter / Tab 写进去、Esc 收起;没有补全插件时什么都不做。
class PluginCompleter extends StatefulWidget {
  const PluginCompleter({
    super.key,
    required this.controller,
    required this.where,
    required this.child,
    this.source,
  });

  final TextEditingController controller;

  /// `draft`(成稿)或 `chat`(对话框),交给插件,它按设置决定管不管。
  final String where;
  final Widget child;

  /// 问谁要候选;不给是装着的补全插件(测试里给假的)。
  final Future<PluginCompletion?> Function(String before, String where)? source;

  @override
  State<PluginCompleter> createState() => _PluginCompleterState();
}

/// 一段只看光标前最后一个逗号、换行之后的字,最多这么长。
const _maxRun = 48;
final _breaks = RegExp(r'[,，、\n;；]');

class _PluginCompleterState extends State<PluginCompleter> {
  final _portal = OverlayPortalController();
  final _list = ScrollController();
  Timer? _wait;
  int _ask = 0;
  PluginCompletion? _shown;
  int _index = 0;

  /// 用 ↑ ↓ 挑过:之后 Enter 才算写入(不然 Enter 照常发送、换行,只有 Tab 写入)。
  bool _moved = false;

  /// 刚写进去的那一段、按 Esc 收起时的那一段:光标前还是它就不再问。
  String? _quiet;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(PluginCompleter old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _wait?.cancel();
    _list.dispose();
    super.dispose();
  }

  /// 光标前要补的那一段;选了一截、输入法正在拼字时是 null。
  String? get _before {
    final v = widget.controller.value;
    final s = v.selection;
    if (!s.isValid || !s.isCollapsed || v.composing.isValid) return null;
    final head = v.text.substring(0, s.baseOffset);
    final cut = head.lastIndexOf(_breaks);
    var run = head.substring(cut + 1).trimLeft();
    if (run.length > _maxRun) run = run.substring(run.length - _maxRun);
    // 「@ 引用 Skill」那个弹出列表在管。
    if (run.isEmpty || run.contains('@')) return null;
    return run;
  }

  void _changed() {
    _wait?.cancel();
    final before = _before;
    final source = widget.source ?? activePlugins?.complete;
    if (before == null || before == _quiet || source == null) {
      _hide();
      return;
    }
    _quiet = null;
    final ask = ++_ask;
    _wait = Timer(const Duration(milliseconds: 120), () async {
      final got = await source(before, widget.where);
      if (!mounted || ask != _ask) return;
      final at = got == null ? null : _anchor();
      if (got == null || at == null) return _hide();
      setState(() {
        _shown = got;
        _at = at;
        _index = 0;
        _moved = false;
      });
      _portal.show();
    });
  }

  void _hide() {
    _ask++;
    if (_shown == null) return;
    setState(() => _shown = null);
    _portal.hide();
  }

  void _pick(PluginCompletionItem item) {
    final shown = _shown;
    if (shown == null) return;
    final v = widget.controller.value;
    final at = v.selection.baseOffset;
    final from = at - shown.replace;
    final text = v.text.replaceRange(from, at, item.text);
    final caret = from + item.text.length;
    _hide();
    final head = text.substring(0, caret);
    _quiet = head.substring(head.lastIndexOf(_breaks) + 1).trimLeft();
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final items = _shown?.items ?? const [];
    if (_shown == null || e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _quiet = _before;
      _hide();
      return KeyEventResult.handled;
    }
    if (items.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() {
        _index = (_index + step) % items.length;
        _moved = true;
      });
      _list.jumpTo(
        (_index * _rowHeight - _rowHeight * 3).clamp(
          0,
          _list.position.maxScrollExtent,
        ),
      );
      return KeyEventResult.handled;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (key == LogicalKeyboardKey.tab || enter && _moved) {
      _pick(items[_index.clamp(0, items.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 光标在浮层里的框和浮层的大小(拿到候选时算好;画的时候不能去翻子部件)。
  ({Rect caret, Size size})? _at;

  /// 界面整体缩放过:屏幕坐标换成浮层里的坐标。找不到输入框时是 null。
  ({Rect caret, Size size})? _anchor() {
    final caret = _caret();
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    if (caret == null || overlay is! RenderBox || !overlay.hasSize) return null;
    return (
      caret: Rect.fromPoints(
        overlay.globalToLocal(caret.topLeft),
        overlay.globalToLocal(caret.bottomRight),
      ),
      size: overlay.size,
    );
  }

  /// 光标在屏幕上的框(全局坐标);找不到输入框时是 null。
  Rect? _caret() {
    RenderEditable? editable;
    void visit(Element e) {
      if (editable != null) return;
      final r = e.renderObject;
      if (r is RenderEditable) {
        editable = r;
      } else {
        e.visitChildren(visit);
      }
    }

    context.visitChildElements(visit);
    final r = editable;
    if (r == null || !r.attached) return null;
    final at = widget.controller.selection.baseOffset;
    final rect = r.getLocalRectForCaret(TextPosition(offset: at));
    return Rect.fromPoints(
      r.localToGlobal(rect.topLeft),
      r.localToGlobal(rect.bottomRight),
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _onKey,
    onFocusChange: (on) {
      if (!on) _hide();
    },
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _popup,
      child: widget.child,
    ),
  );

  Widget _popup(BuildContext context) {
    final shown = _shown;
    final at = _at;
    if (shown == null || at == null) return const SizedBox.shrink();
    final top = at.caret.topLeft;
    final bottom = at.caret.bottomLeft;
    final note = shown.note.isNotEmpty
        ? shown.note
        : tr('Tab 写入 · ↑↓ 选择 · Esc 收起');
    final rows = shown.items.length.clamp(0, _maxRows) + 1;
    final height = rows * _rowHeight + 8;
    final size = at.size;
    final below = bottom.dy + height + 8 < size.height;
    return Positioned(
      left: top.dx.clamp(8, (size.width - _width - 8).clamp(8, size.width)),
      top: below ? bottom.dy + 4 : null,
      bottom: below ? null : size.height - top.dy + 4,
      width: _width,
      child: _CompletionList(
        completion: shown,
        note: note,
        index: _index,
        scroll: _list,
        onPick: _pick,
      ),
    );
  }
}

const _rowHeight = 30.0;
const _maxRows = 8;
const _width = 340.0;

class _CompletionList extends StatelessWidget {
  const _CompletionList({
    required this.completion,
    required this.note,
    required this.index,
    required this.scroll,
    required this.onPick,
  });

  final PluginCompletion completion;

  /// 最底下灰色的一行:插件的提示,没有就是按键说明。
  final String note;
  final int index;
  final ScrollController scroll;
  final ValueChanged<PluginCompletionItem> onPick;

  @override
  Widget build(BuildContext context) {
    final items = completion.items;
    return Material(
      color: PennaColors.card,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items.isNotEmpty)
              SizedBox(
                height: items.length.clamp(0, _maxRows) * _rowHeight,
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: _rowHeight,
                  itemCount: items.length,
                  itemBuilder: (context, i) => _row(items[i], i == index),
                ),
              ),
            SizedBox(
              height: _rowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(PluginCompletionItem item, bool on) => InkWell(
    onTap: () => onPick(item),
    child: Container(
      color: on ? PennaColors.primaryBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Flexible(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: on ? PennaColors.primary : PennaColors.text,
                fontWeight: on ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
          if (item.hint.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: PennaColors.slate500),
              ),
            ),
          ] else
            const Spacer(),
          if (item.count > 0)
            Text(
              _short(item.count),
              style: TextStyle(fontSize: 11, color: PennaColors.slate400),
            ),
        ],
      ),
    ),
  );
}

String _short(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1)}M'
    : n >= 1000
    ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}k'
    : '$n';

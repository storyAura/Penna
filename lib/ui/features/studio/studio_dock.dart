import 'dart:io';
import 'dart:math' as math;

import 'package:fl_panel/model.dart';
import 'package:flutter/gestures.dart'
    show SerialTapGestureRecognizer, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/l10n.dart';
import '../../core/pane_splitter.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'studio_layout.dart';

part 'studio_dock_bar.dart';

const _stripHeight = 36.0;

typedef _Landing = ({LayoutNode tree, Rect rect, bool retract});

extension on PanelRect {
  Rect get rect => Rect.fromLTWH(left, top, width, height);
}

/// 一个工作台只有一个布局。编辑器是平级且按面板 ID 固定的子树，
/// 拖动只改变矩形，合组或临时放大也不创建第二个编辑器。
class StudioDock extends StatefulWidget {
  const StudioDock({
    super.key,
    required this.directory,
    required this.touring,
    required this.panel,
    required this.left,
    required this.right,
    required this.leftWidth,
    required this.rightWidth,
  });

  final Directory directory;
  final bool touring;
  final Widget Function(StudioPanel) panel;
  final Widget Function(StudioDockState) left;
  final Widget Function(StudioDockState) right;
  final double leftWidth;
  final double rightWidth;

  @override
  State<StudioDock> createState() => StudioDockState();
}

class StudioDockState extends State<StudioDock> {
  late final _store = StudioLayoutStore(widget.directory);
  late LayoutNode _arrangement = _store.read();
  // 空间不足时仅显示临时合组。分隔线可改这份视图，不能把临时结构写回偏好。
  LayoutNode? _folded;
  LayoutNode get _root => _folded ?? _arrangement;
  StudioPanel? _selected;
  final _surface = GlobalKey();
  final _landing = ValueNotifier<_Landing?>(null);
  late LayoutResult _layout;
  StudioPanel? _solo;
  StudioPanel? _moving;

  @override
  void didUpdateWidget(StudioDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.touring != widget.touring) {
      _cancelDrag();
      _solo = null;
      _folded = null;
    }
  }

  @override
  void dispose() {
    _cancelDrag();
    _landing.dispose();
    super.dispose();
  }

  void _persist() {
    try {
      _store.write(_arrangement);
    } on FileSystemException {
      showToast(context, tr('无法保存面板布局'), warn: true);
    }
  }

  void _apply(
    LayoutNode root, {
    StudioPanel? selected,
    LayoutNode? folded,
    StudioPanel? solo,
  }) {
    final changed = root != _arrangement;
    setState(() {
      _solo = solo;
      _selected = selected;
      _arrangement = root;
      _folded = folded;
    });
    if (changed) _persist();
  }

  bool contains(StudioPanel panel) => _arrangement.leafOf(panel.name) != null;

  Widget rail(StudioPanel panel, Widget child) =>
      _grip(panel, child, rail: true);

  void reveal(StudioPanel panel) {
    final active = _root.leafOf(panel.name)?.activeTab?.id == panel.name;
    if (!active) {
      _apply(
        LayoutTree.activate(_arrangement, panel.name)!,
        selected: panel,
        folded: _folded == null ? null : LayoutTree.activate(_root, panel.name),
      );
    } else if (_solo != null && _solo != panel) {
      setState(() => _solo = null);
    }
  }

  void _close(StudioPanel panel) {
    if (!panel.tool || !contains(panel)) return;
    _apply(LayoutTree.removeTab(_arrangement, panel.name)!);
  }

  Future<void> _showMenu(
    BuildContext context,
    StudioPanel panel,
    Offset point,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(point) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        if (contains(panel))
          PopupMenuItem(
            value: 'zoom',
            child: Text(tr(_solo == panel ? '还原面板' : '放大面板')),
          ),
        if (panel.tool && contains(panel))
          PopupMenuItem(value: 'close', child: Text(tr('收回侧栏'))),
        PopupMenuItem(value: 'reset', child: Text(tr('恢复默认布局'))),
      ],
    );
    if (!mounted) return;
    if (action == 'reset') _apply(StudioLayout.initial());
    if (action == 'zoom' && contains(panel)) _maximize(panel);
    if (action == 'close') _close(panel);
  }

  void _maximize(StudioPanel panel) {
    if (_root.leafOf(panel.name)?.activeTab?.id != panel.name) reveal(panel);
    setState(() => _solo = _solo == panel ? null : panel);
  }

  bool _escapeDrag(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    _cancelDrag();
    return true;
  }

  void _startDrag(StudioPanel panel, DragStartDetails details) {
    if (_solo != null || _moving != null) return;
    _moving = panel;
    HardwareKeyboard.instance.addHandler(_escapeDrag);
    _preview(details.globalPosition);
  }

  void _cancelDrag() {
    if (_moving == null) return;
    HardwareKeyboard.instance.removeHandler(_escapeDrag);
    _moving = null;
    _landing.value = null;
  }

  void _endDrag() {
    final next = _landing.value?.tree;
    final panel = _moving;
    _cancelDrag();
    if (next == null || panel == null) return;
    _apply(next, selected: panel);
  }

  void _preview(Offset global) {
    final panel = _moving;
    if (panel == null) return;
    final box = _surface.currentContext!.findRenderObject() as RenderBox;
    final point = box.globalToLocal(global);
    _landing.value = _destination(panel, point);
  }

  _Landing? _destination(StudioPanel panel, Offset point) {
    final right = point.dx >= _layout.bounds.rect.right;
    final rail = Rect.fromLTWH(
      right ? _layout.bounds.rect.right : 0,
      0,
      right ? widget.rightWidth : widget.leftWidth,
      _layout.bounds.height,
    );
    if (rail.contains(point)) {
      if (!panel.tool || _root.leafOf(panel.name) == null) return null;
      return (
        tree: LayoutTree.removeTab(_arrangement, panel.name)!,
        rect: rail,
        retract: true,
      );
    }
    if (!_layout.bounds.rect.contains(point)) return null;
    // 分割线的两侧各接管一半命中区，避免在行、列正中留下不能停靠的缝。
    final leaf =
        _layout.leafAt(_root, point.dx, point.dy) ??
        _root.leaves
            .where(
              (l) => _layout
                  .rectOf(l.id)!
                  .rect
                  .inflate(PaneSplitter.width / 2)
                  .contains(point),
            )
            .firstOrNull;
    if (leaf == null) return null;
    final box = _layout.rectOf(leaf.id)!.rect;
    final DockHit hit;
    if (box.contains(point) && point.dy - box.top < _stripHeight) {
      final widths = _tabWidths(leaf, box.width);
      double x = box.left;
      var index = 0;
      for (final width in widths) {
        if (point.dx < x + width / 2) break;
        index++;
        x += width;
      }
      hit = DockStripHit(leaf.id, index);
    } else {
      hit = DockLeafHit(leaf.id, point.dx, point.dy);
    }
    // 压缩显示不改变保存的布局。恢复窗口大小后再调整分栏。
    if (_folded != null) return null;
    final next = StudioLayout.drop(
      root: _root,
      layout: _layout,
      panel: panel,
      hit: hit,
    );
    if (next == null) return null;
    // 画求解后的真实矩形，而不是先画一半再让最小宽高挤走它。
    final projected = StudioLayout.forSpace(next, _layout.bounds, panel);
    final solved = StudioLayout.solver.layout(projected, _layout.bounds);
    final group = projected.leafOf(panel.name)!;
    var region = solved.rectOf(group.id)!.rect;
    if (hit is DockStripHit) {
      final widths = _tabWidths(group, region.width);
      final index = group.tabs.indexWhere((tab) => tab.id == panel.name);
      region = Rect.fromLTWH(
        region.left + widths.take(index).fold<double>(0, (a, b) => a + b),
        region.top,
        widths[index],
        _stripHeight,
      );
    }
    return (tree: next, rect: region, retract: false);
  }

  Widget _grip(
    StudioPanel panel,
    Widget child, {
    bool rail = false,
    VoidCallback? select,
  }) {
    final drag = GestureDetector(
      key: ValueKey('dock-${rail ? 'rail' : 'title'}-${panel.name}'),
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (event) =>
          _showMenu(context, panel, event.globalPosition),
      onPanStart: (d) => _startDrag(panel, d),
      onPanUpdate: (d) => _preview(d.globalPosition),
      onPanEnd: (_) => _endDrag(),
      onPanCancel: _cancelDrag,
      child: rail
          ? child
          : RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                // 第一击就切换标签，不等双击判定超时。只有松手且未拖动才算点击。
                SerialTapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      SerialTapGestureRecognizer
                    >(
                      () => SerialTapGestureRecognizer(
                        allowedButtonsFilter: (b) => b == kPrimaryButton,
                      ),
                      (tap) => tap.onSerialTapUp = (event) {
                        if (event.count.isEven) {
                          _maximize(panel);
                        } else {
                          select?.call();
                        }
                      },
                    ),
              },
              child: Semantics(button: true, onTap: select, child: child),
            ),
    );
    if (rail) return drag;
    return Tooltip(
      message:
          '${tr(panel.title)} · ${_solo == null ? tr('拖动停靠，双击放大') : tr('双击还原')}',
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: drag),
    );
  }

  Rect _bounds(LeafNode leaf) => _solo?.name == leaf.activeTab!.id
      ? _layout.bounds.rect
      : _layout.rectOf(leaf.id)!.rect;

  Widget _content(LeafNode leaf, PanelTab tab) {
    final panel = StudioPanel.of(tab);
    final visible = _solo == null ? leaf.activeTab == tab : _solo == panel;

    return RepaintBoundary(
      child: Offstage(
        offstage: !visible,
        child: TickerMode(
          enabled: visible,
          child: ExcludeFocus(
            excluding: !visible,
            child: ClipRect(
              child: ColoredBox(
                color: PennaColors.slate50,
                child: widget.panel(panel),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _position(LeafNode leaf, PanelTab tab, Widget child) {
    final area = _bounds(leaf);
    return Positioned.fromRect(
      key: ValueKey(StudioPanel.of(tab)),
      rect: Rect.fromLTRB(
        area.left,
        area.top + _stripHeight,
        area.right,
        area.bottom,
      ),
      child: child,
    );
  }

  Widget _divider(DividerGeometry d, StateSetter resize) => Positioned.fromRect(
    key: ValueKey('divider-${d.splitId}-${d.index}'),
    rect: d.rect.rect,
    child: PaneSplitter(
      axis: d.axis == PanelAxis.horizontal ? Axis.horizontal : Axis.vertical,
      onDrag: (delta) => resize(() {
        if (_folded == null) {
          _arrangement = StudioLayout.resize(_root, _layout, d, delta);
        } else {
          _folded = StudioLayout.resize(_root, _layout, d, delta);
        }
      }),
      onEnd: _folded == null ? _persist : null,
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final bounds = PanelRect(
        widget.leftWidth,
        0,
        math.max(0, box.maxWidth - widget.leftWidth - widget.rightWidth),
        box.maxHeight,
      );
      // 教程需同时定位工作区和对话，结束后还原原有排布。
      if (widget.touring) {
        _folded = StudioLayout.initial();
      } else if (_folded == null || _layout.bounds != bounds) {
        _folded = StudioLayout.fits(_arrangement, bounds)
            ? null
            : StudioLayout.forSpace(_arrangement, bounds, _solo ?? _selected);
      }
      // 拖分割线只重算矩形。只在面板组合、窗口或上层数据改变时重建子组件。
      final contents = {
        for (final leaf in _root.leaves)
          for (final tab in leaf.tabs) tab.id: _content(leaf, tab),
      };

      return StatefulBuilder(
        builder: (_, resize) {
          _layout = StudioLayout.solver.layout(_root, bounds);
          return Stack(
            key: _surface,
            fit: StackFit.expand,
            children: [
              for (final leaf in _root.leaves)
                for (final tab in leaf.tabs)
                  _position(leaf, tab, contents[tab.id]!),
              for (final leaf in _root.leaves)
                if (_solo == null || leaf.activeTab?.id == _solo!.name)
                  _strip(leaf),
              if (_solo == null)
                for (final d in _layout.dividers) _divider(d, resize),
              Positioned(left: 0, top: 0, bottom: 0, child: widget.left(this)),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: widget.right(this),
              ),
              ValueListenableBuilder(
                valueListenable: _landing,
                builder: (context, landing, _) => IgnorePointer(
                  child: Stack(
                    children: [
                      if (landing != null)
                        Positioned.fromRect(
                          rect: landing.rect.deflate(2),
                          child: _DropPreview(retract: landing.retract),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

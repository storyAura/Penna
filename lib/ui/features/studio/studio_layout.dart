import 'dart:convert';
import 'dart:io';

import 'package:fl_panel/model.dart';
import 'package:flutter/material.dart';

import '../../core/pane_splitter.dart';

/// 稳定的面板身份。布局里只有这些 ID，不持有编辑器、附件或任务。
enum StudioPanel {
  draft('工作区', Icons.article_outlined, 460, 360),
  chat('对话', Icons.chat_bubble_outline_rounded, 410, 470),
  actions('操作记录', Icons.history, 290, 170),
  queue('出图队列', Icons.burst_mode_outlined, 300, 220),
  history('历史对话', Icons.history, 300, 240),
  comfy('ComfyUI', Icons.brush_outlined, 320, 300);

  const StudioPanel(this.title, this.icon, this.minWidth, this.minHeight);
  final String title;
  final IconData icon;
  final double minWidth;
  final double minHeight;

  bool get tool => this != draft && this != chat;

  PanelTab get tab => PanelTab(
    id: name,
    contentId: name,
    closable: tool,
    minWidth: minWidth,
    minHeight: minHeight,
  );

  static StudioPanel of(PanelTab tab) => values.byName(tab.id);
}

/// 只用 fl_panel 的树、落点和尺寸求解。Penna 自己绘制原生工具条，
/// 侧栏里未展开的工具也能作为 fresh source 直接拖入。
abstract final class StudioLayout {
  static const solver = PanelSolver(dividerThickness: PaneSplitter.width);
  static const _resolver = DockResolver(zones: DockZones(edgeBand: 18));

  static LayoutNode initial() => SplitNode(
    id: 'main',
    axis: PanelAxis.horizontal,
    children: [
      for (final p in [StudioPanel.draft, StudioPanel.chat])
        SinglePanel(id: p.name, tab: p.tab),
    ],
    sizes: const [FlexExtent(.53), FlexExtent(.47)],
  );

  static bool fits(LayoutNode node, PanelRect bounds) =>
      node.minAlong(PanelAxis.horizontal, PaneSplitter.width) <= bounds.width &&
      node.minAlong(PanelAxis.vertical, PaneSplitter.width) <= bounds.height;

  /// 从大屏切到小窗时只临时合组，不把压缩后的排布写回偏好。
  /// 优先合并工具，工作区和聊天尽量保持原位。
  static LayoutNode forSpace(
    LayoutNode root,
    PanelRect bounds,
    StudioPanel? focus,
  ) {
    if (fits(root, bounds)) return root;
    var view = root;
    final tools = root.leaves.where(_toolGroup).toList();
    void join(LeafNode from, LeafNode to) {
      final merged = LayoutTree.dock(
        view,
        DockSource.leaf(from.id),
        DockJoin(to.id),
      )!;
      view = LayoutTree.activate(merged, to.activeTab!.id)!;
    }

    for (final other in tools.skip(1)) {
      join(other, tools.first);
      if (fits(view, bounds)) break;
    }
    final chat = view.leafOf(StudioPanel.chat.name);
    final main = view.leafOf(StudioPanel.draft.name) ?? chat!;
    if (!fits(view, bounds) && tools.isNotEmpty) join(tools.first, main);
    if (!fits(view, bounds) && chat != null && chat.id != main.id) {
      join(chat, main);
    }
    return focus != null && view.leafOf(focus.name) != null
        ? LayoutTree.activate(view, focus.name)!
        : view;
  }

  static bool _toolGroup(LeafNode leaf) =>
      leaf.tabs.every((tab) => StudioPanel.of(tab).tool);

  /// 整个工作台边缘插入的是工具栏，不和成稿、聊天平分整个窗口。
  static LayoutNode _edge(LayoutNode root, StudioPanel panel, DockSide side) {
    final remaining = LayoutTree.removeTab(root, panel.name)!;
    final tool = SinglePanel(id: PanelIds.next(), tab: panel.tab);
    final size = side.axis == PanelAxis.horizontal
        ? const FixedExtent(320)
        : const FlexExtent(.6);
    return LayoutTree.normalise(
      SplitNode(
        id: PanelIds.next(),
        axis: side.axis,
        children: side.before ? [tool, remaining] : [remaining, tool],
        sizes: side.before
            ? [size, const FlexExtent()]
            : [const FlexExtent(), size],
      ),
    )!;
  }

  static LayoutNode? drop({
    required LayoutNode root,
    required LayoutResult layout,
    required StudioPanel panel,
    required DockHit hit,
  }) {
    final source = root.leafOf(panel.name) == null
        ? DockSource.fresh([panel.tab])
        : DockSource.tab(panel.name);
    final candidate = _resolver.resolve(
      root: root,
      layout: layout,
      source: source,
      hit: hit,
      preferredForm: SurfaceForm.single,
    );
    if (candidate == null) return null;
    final target = candidate.target;
    final next = target is DockRoot && panel.tool
        ? _edge(root, panel, target.side)
        : candidate.result;
    // 缩小窗口后总能把面板合回去；仅拦截放不下的新分栏。
    if (target is! DockJoin && !fits(next, layout.bounds)) {
      return null;
    }
    return next;
  }

  static LayoutNode resize(
    LayoutNode root,
    LayoutResult layout,
    DividerGeometry divider,
    double delta,
  ) {
    final split = root.find(divider.splitId) as SplitNode;
    // 一帧内可能收到多次指针位移，不能反复基于上帧的旧宽度计算。
    final available =
        layout.rectOf(split.id)!.along(split.axis) -
        PaneSplitter.width * (split.children.length - 1);
    final sizes = solver.resize(
      split,
      solver.distribute(split, available),
      divider.index,
      delta,
    );
    return LayoutTree.replace(root, split.id, split.copyWith(sizes: sizes))!;
  }
}

/// 布局是本机偏好，与会话和区域控制的 layout.json 分开。
/// 仅在一次操作落定时写入；预览、窗口缩放、临时放大均不写盘。
class StudioLayoutStore {
  StudioLayoutStore(Directory dir)
    : file = File('${dir.path}${Platform.pathSeparator}studio-panels.json');

  final File file;

  LayoutNode read() {
    try {
      if (!file.existsSync()) return StudioLayout.initial();
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final tabs = <StudioPanel>{};
      final root = PanelJson.decodeNode(
        data,
        resolve: (tab) {
          final panel = StudioPanel.of(tab);
          if (!tabs.add(panel)) throw const FormatException('duplicate panel');
          return panel.tab;
        },
      );
      final ids = <String>{};
      bool valid(LayoutNode node) =>
          ids.add(node.id) &&
          switch (node) {
            LeafNode() => node.tabs.isNotEmpty,
            SplitNode() =>
              node.children.every(valid) &&
                  node.sizes.every(
                    (s) => switch (s) {
                      FlexExtent(:final weight) =>
                        weight.isFinite && weight > 0,
                      FixedExtent(:final pixels) =>
                        pixels.isFinite && pixels > 0,
                    },
                  ),
          };
      if (root != null &&
          tabs.containsAll([StudioPanel.draft, StudioPanel.chat]) &&
          valid(root)) {
        return root;
      }
    } catch (_) {
      // 损坏或不兼容的布局不应阻止工作台启动。
    }
    return StudioLayout.initial();
  }

  void write(LayoutNode root) {
    file.parent.createSync(recursive: true);
    File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode(PanelJson.encodeNode(root)))
      ..renameSync(file.path);
  }
}

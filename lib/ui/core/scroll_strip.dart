import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// 把纵向滚轮用于横向的一排,并和外层滚动区域一起选出唯一的处理者:
/// 这一排滚得动才接这次滚轮,滚到头时交还给外层。
void scrollHorizontally(PointerSignalEvent event, ScrollController controller) {
  if (event is! PointerScrollEvent || !controller.hasClients) return;
  final delta = event.scrollDelta.dy != 0
      ? event.scrollDelta.dy
      : event.scrollDelta.dx;
  final target = (controller.offset + delta).clamp(
    controller.position.minScrollExtent,
    controller.position.maxScrollExtent,
  );
  if (target == controller.offset) return;
  GestureBinding.instance.pointerSignalResolver.register(event, (_) {
    controller.jumpTo(target);
    event.respond(allowPlatformDefault: false);
  });
}

/// 横着的一排小按钮、标签:放不下时多出来的藏在后面,两头出箭头一次翻一截
/// (鼠标滚轮也能滚),翻到头的那边箭头变灰;放得下就没有箭头。
/// 给了 [visible] 时最多露出前几个那么宽;不给就占满给它的宽度。
/// 快捷操作、对话标签都用它,样子一致(用户要求:同类的一排统一)。
class ScrollStrip extends StatefulWidget {
  const ScrollStrip({
    super.key,
    required this.children,
    this.visible,
    this.gap = 6,
    this.padding = EdgeInsets.zero,
    this.spaceBetween = false,
  });

  final List<Widget> children;
  final int? visible;
  final double gap;
  final EdgeInsets padding;
  final bool spaceBetween;

  @override
  State<ScrollStrip> createState() => _ScrollStripState();
}

class _ScrollStripState extends State<ScrollStrip> {
  final _scroll = ScrollController();

  /// 左边、右边还有没露出来的。
  bool _back = false;
  bool _forward = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _edges() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    final back = p.pixels > 0.5;
    final forward = p.pixels < p.maxScrollExtent - 0.5;
    if (back == _back && forward == _forward) return;
    setState(() {
      _back = back;
      _forward = forward;
    });
  }

  /// 往 [dir](-1 左、1 右)翻大半截,留一点上一截的边好接上。
  void _page(int dir) {
    final p = _scroll.position;
    final to = (p.pixels + dir * p.viewportDimension * 0.8).clamp(
      0.0,
      p.maxScrollExtent,
    );
    final d = Motion.of(context, Motion.base);
    d == Duration.zero
        ? _scroll.jumpTo(to)
        : _scroll.animateTo(to, duration: d, curve: Motion.swift);
  }

  Widget _row(Iterable<Widget> items) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: widget.spaceBetween
        ? MainAxisAlignment.spaceBetween
        : MainAxisAlignment.start,
    children: [
      for (final (i, w) in items.indexed) ...[
        if (i > 0) SizedBox(width: widget.gap),
        w,
      ],
    ],
  );

  Widget _arrow(IconData icon, bool on, int dir) => SizedBox(
    width: 20,
    child: IconButton(
      padding: EdgeInsets.zero,
      iconSize: 18,
      color: PennaColors.slate500,
      disabledColor: PennaColors.slate400.withValues(alpha: 0.4),
      onPressed: on ? () => _page(dir) : null,
      icon: Icon(icon),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // 第一次排好、条目增减、窗口变宽变窄时都重新看两头还有没有。
    Widget viewport([double minWidth = 0]) => SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth),
        child: _row(widget.children),
      ),
    );
    final scroller = Listener(
      onPointerSignal: (event) => scrollHorizontally(event, _scroll),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _edges();
          return false;
        },
        child: widget.spaceBetween
            ? LayoutBuilder(builder: (_, box) => viewport(box.maxWidth))
            : viewport(),
      ),
    );
    final visible = widget.visible;
    final strip = visible == null
        ? scroller
        : Stack(
            children: [
              // 看不见,只用来量出前 visible 个有多宽多高;整排就是这么大。
              ExcludeSemantics(
                child: ExcludeFocus(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 0,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: widget.padding,
                        child: _row(widget.children.take(visible)),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(child: scroller),
            ],
          );
    // 有箭头时排得下的那一截窄了 40,还是放不下,箭头不会来回闪。
    return LayoutBuilder(
      builder: (_, box) {
        final arrows = (_back || _forward) && box.maxWidth >= 60;
        return Row(
          mainAxisSize: visible == null ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (arrows) _arrow(Icons.chevron_left, _back, -1),
            // 带上 key:箭头出现、消失时这一截不被重建,滚到的位置不丢。
            visible == null
                ? Expanded(key: const ValueKey('strip'), child: strip)
                : Flexible(key: const ValueKey('strip'), child: strip),
            if (arrows) _arrow(Icons.chevron_right, _forward, 1),
          ],
        );
      },
    );
  }
}

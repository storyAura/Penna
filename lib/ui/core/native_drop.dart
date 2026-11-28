import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// desktop_drop 按每个目标的矩形分发。由窗口命中测试选中鼠标下最上面的接收区,
/// 使原生拖放和普通点击同样尊重遮罩、裁剪与隐藏页面。
class PennaDropTarget extends StatefulWidget {
  const PennaDropTarget({
    super.key,
    required this.onHover,
    required this.onDrop,
    required this.child,
  });

  final ValueChanged<bool> onHover;
  final ValueChanged<DropDoneDetails> onDrop;
  final Widget child;

  @override
  State<PennaDropTarget> createState() => _PennaDropTargetState();
}

class _PennaDropTargetState extends State<PennaDropTarget> {
  var _over = false;

  bool _hit(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final hit in result.path) {
      if (hit.target case RenderMetaData(
        metaData: final _PennaDropTargetState target,
      )) {
        return identical(target, this);
      }
    }
    return false;
  }

  void _hover(bool over) {
    if (over == _over) return;
    _over = over;
    widget.onHover(over);
  }

  void _move(DropEventDetails d) => _hover(_hit(d.globalPosition));

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      // Windows 插件先用屏幕 DPR 把物理坐标转成逻辑坐标,界面缩放由命中测试处理。
      data: media.copyWith(devicePixelRatio: View.of(context).devicePixelRatio),
      child: DropTarget(
        onDragEntered: _move,
        onDragUpdated: _move,
        onDragExited: (_) => _hover(false),
        onDragDone: (d) {
          if (_hit(d.globalPosition)) widget.onDrop(d);
        },
        child: MetaData(
          metaData: this,
          child: MediaQuery(data: media, child: widget.child),
        ),
      ),
    );
  }
}

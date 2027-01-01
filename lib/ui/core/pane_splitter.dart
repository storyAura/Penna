import 'package:flutter/material.dart';

import 'theme.dart';

/// 沿分栏方向拖动。工作台可上下分栏，其他页面默认仍是左右两栏。
class PaneSplitter extends StatelessWidget {
  const PaneSplitter({
    super.key,
    required this.onDrag,
    this.onEnd,
    this.axis = Axis.horizontal,
  });

  /// 本次沿分栏方向的增量，向右或向下为正。
  final ValueChanged<double> onDrag;
  final VoidCallback? onEnd;
  final Axis axis;

  static const width = 4.0;

  @override
  Widget build(BuildContext context) {
    final row = axis == Axis.horizontal;
    void update(DragUpdateDetails d) => onDrag(d.primaryDelta!);
    void end(DragEndDetails _) => onEnd?.call();
    return MouseRegion(
      cursor: row
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: row ? update : null,
        onHorizontalDragEnd: row ? end : null,
        onVerticalDragUpdate: row ? null : update,
        onVerticalDragEnd: row ? null : end,
        child: Container(
          width: row ? width : null,
          height: row ? null : width,
          color: PennaColors.border,
          alignment: Alignment.center,
          child: Container(
            width: row ? 2 : 32,
            height: row ? 32 : 2,
            color: PennaColors.slate400,
          ),
        ),
      ),
    );
  }
}

/// 右边对话栏拖动后的宽度:不窄于 [min],不宽于窗口的一半。
double chatPaneWidth(BuildContext context, double width, double min) =>
    width.clamp(min, (MediaQuery.sizeOf(context).width * 0.5).clamp(min, 2000));

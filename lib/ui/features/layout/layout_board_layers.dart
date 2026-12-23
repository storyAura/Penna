part of 'layout_board.dart';

/// 图层面板里每一块的几个开关:画布上看不看得见、锁不锁、写不写进提示词。
extension LayoutBoardLayers on LayoutBoard {
  void _swapBox(
    int i,
    LayoutBox Function(LayoutBox) change, {
    required String action,
  }) => _set(
    _layout.copyWith(
      boxes: [
        for (final (j, x) in _layout.boxes.indexed) j == i ? change(x) : x,
      ],
    ),
    action: action,
  );

  /// 在画布上屏蔽 / 显示第 [i] 块(交出去的 JSON 不受影响)。
  void setHidden(int i, bool hidden) {
    if (i < 0 || i >= _layout.boxes.length) return;
    final name = boxName(_layout.boxes[i], i);
    if (hidden && _selected == i) _selected = null;
    _swapBox(
      i,
      (b) => b.copyWith(hidden: () => hidden),
      action: hidden ? tr('屏蔽「{0}」', [name]) : tr('显示「{0}」', [name]),
    );
  }

  /// 锁住 / 解锁第 [i] 块:锁住的在画布上点不中、拖不动,在它上面拖是画新框。
  void setLocked(int i, bool locked) {
    if (i < 0 || i >= _layout.boxes.length) return;
    final name = boxName(_layout.boxes[i], i);
    if (locked && _selected == i) _selected = null;
    _swapBox(
      i,
      (b) => b.copyWith(locked: locked),
      action: locked ? tr('锁定「{0}」', [name]) : tr('解锁「{0}」', [name]),
    );
  }

  /// 关掉 / 打开第 [i] 块:关掉的留在画板上,但不写进提示词,出图里没有它。
  void setMuted(int i, bool muted) {
    if (i < 0 || i >= _layout.boxes.length) return;
    final name = boxName(_layout.boxes[i], i);
    _swapBox(
      i,
      (b) => b.copyWith(muted: muted),
      action: muted ? tr('「{0}」不写进提示词', [name]) : tr('「{0}」写进提示词', [name]),
    );
  }
}

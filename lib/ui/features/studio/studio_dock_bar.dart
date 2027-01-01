part of 'studio_dock.dart';

extension _StudioDockBar on StudioDockState {
  Widget _icon(IconData icon, String tip, VoidCallback? action) => IconButton(
    tooltip: tip,
    onPressed: action,
    icon: Icon(icon, size: 16),
    color: PennaColors.slate500,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(26),
      fixedSize: const Size.square(26),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );

  /// 和命中计算共用同一组宽度。窄组内优先露出当前标签。
  List<double> _tabWidths(LeafNode leaf, double width) {
    final count = leaf.tabs.length;
    final canFold = StudioPanel.of(leaf.activeTab!).tool;
    final space = math.max(0.0, width - (canFold ? 58 : 32));
    if (count == 1) return [space];
    final normal = math.min(126.0, space / count);
    final selected = math.min(
      126.0,
      math.max(normal, space - 32 * (count - 1)),
    );
    final rest = math.min(126.0, (space - selected) / (count - 1));
    return [for (final t in leaf.tabs) t == leaf.activeTab ? selected : rest];
  }

  Widget _strip(LeafNode leaf) {
    final rect = _bounds(leaf);
    final active = StudioPanel.of(leaf.activeTab!);
    final widths = _tabWidths(leaf, rect.width);
    final sole = leaf.tabs.length == 1;
    return Positioned(
      key: ValueKey('strip-${leaf.id}'),
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: _stripHeight,
      child: Material(
        color: PennaColors.slate50,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: PennaColors.border)),
          ),
          child: Row(
            children: [
              for (final (i, tab) in leaf.tabs.indexed)
                _tab(
                  StudioPanel.of(tab),
                  tab == leaf.activeTab,
                  widths[i],
                  sole,
                ),
              const Spacer(),
              _icon(
                _solo == null
                    ? Icons.open_in_full_rounded
                    : Icons.close_fullscreen_rounded,
                _solo == null ? tr('放大面板') : tr('还原面板'),
                () => _maximize(active),
              ),
              if (active.tool)
                _icon(Icons.close_rounded, tr('收回侧栏'), () => _close(active)),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(StudioPanel panel, bool selected, double width, bool sole) {
    final color = selected ? PennaColors.primary : PennaColors.slate500;
    final showText = width >= 72;
    return _grip(
      panel,
      SizedBox(
        width: width,
        height: _stripHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: !sole && selected ? PennaColors.card : null,
            border: !sole && selected
                ? Border(
                    bottom: BorderSide(width: 2, color: PennaColors.primary),
                  )
                : null,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: showText ? 10 : 0),
            child: Row(
              mainAxisAlignment: showText
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Icon(
                  panel.icon,
                  size: 16,
                  color: color,
                  semanticLabel: tr(panel.title),
                ),
                if (showText) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr(panel.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        fontSize: 12,
                        color: selected ? PennaColors.text : color,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      select: selected ? null : () => reveal(panel),
    );
  }
}

class _DropPreview extends StatelessWidget {
  const _DropPreview({required this.retract});
  final bool retract;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const Key('dock-preview'),
    decoration: BoxDecoration(
      color: PennaColors.primary.withValues(alpha: .12),
      border: Border.all(color: PennaColors.primary, width: 1.5),
      borderRadius: BorderRadius.circular(6),
    ),
    child: retract
        ? Center(
            child: Icon(
              Icons.chevron_left_rounded,
              size: 18,
              color: PennaColors.primary,
            ),
          )
        : null,
  );
}

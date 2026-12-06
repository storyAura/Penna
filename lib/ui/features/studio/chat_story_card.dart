part of 'chat_message_view.dart';

/// SillyTavern 发来的剧情(`story_ask.dart`):紫色标题条写来源,右边是角色,
/// 剧情默认收起几行、能展开。写给模型的要求不显示(2026-12-06 用户从三张样稿里挑的 A)。
class _StoryCard extends StatefulWidget {
  const _StoryCard({
    required this.context,
    required this.ask,
    required this.story,
  });

  final String context;

  /// 剧情前用户自己发的那句话;空的不显示。
  final String ask;
  final String story;

  @override
  State<_StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends State<_StoryCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final who = widget.context.split('\n').first.trim();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: PennaColors.card,
        border: Border.all(color: PennaColors.storyBorder),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            decoration: BoxDecoration(
              color: PennaColors.storyBg,
              border: Border(
                bottom: BorderSide(color: PennaColors.storyBorder),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.sports_bar_rounded,
                  size: 15,
                  color: PennaColors.story,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    tr('SillyTavern · 给这段剧情配图'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.story,
                    ),
                  ),
                ),
                if (who.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  const Spacer(),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: PennaColors.card,
                        border: Border.all(color: PennaColors.storyBorder),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        who,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: PennaColors.story,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.ask.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: PennaColors.story, width: 3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('用户的话'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.story,
                    ),
                  ),
                  SelectableText(
                    widget.ask,
                    contextMenuBuilder: pennaTextMenu,
                    maxLines: _open ? null : 2,
                    style: _bodyStyle.copyWith(
                      fontSize: 13,
                      color: PennaColors.text,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: SelectableText(
              widget.story,
              contextMenuBuilder: pennaTextMenu,
              maxLines: _open ? null : 4,
              style: _bodyStyle.copyWith(
                fontSize: 13,
                color: PennaColors.slate700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 14, 6),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _open = !_open),
                  icon: Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                  ),
                  label: Text(_open ? tr('收起') : tr('展开全文')),
                  style: TextButton.styleFrom(
                    foregroundColor: PennaColors.story,
                    textStyle: const TextStyle(fontSize: 12),
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
                const Spacer(),
                Text(
                  tr('{0} 字', [
                    widget.story.replaceAll(RegExp(r'\s'), '').length,
                  ]),
                  style: TextStyle(fontSize: 11.5, color: PennaColors.slate400),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

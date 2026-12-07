part of 'chat_message_view.dart';

// 只给用户看的提示词卡片(`<show-prompt>`),和成稿卡片共用的分段框。

/// 成稿里的一段:标注、提示词、灰字对照;给了 [onCopy] 时标注那一行右边有复制。
class _SectionBox extends StatelessWidget {
  const _SectionBox({required this.section, this.onCopy});

  final DraftSection section;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final s = section;
    final copy = onCopy == null
        ? null
        : IconButton(
            onPressed: onCopy,
            tooltip: tr('复制这一段'),
            icon: const Icon(Icons.content_copy, size: 13),
            color: PennaColors.slate400,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(22),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          );
    return PennaCard(
      color: PennaColors.slate50,
      borderColor: PennaColors.slate100,
      radius: 6,
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (s.label.isNotEmpty || copy != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.primary,
                    ),
                  ),
                ),
                ?copy,
              ],
            ),
            const SizedBox(height: 2),
          ],
          SelectableText(
            contextMenuBuilder: pennaTextMenu,
            s.text,
            style: monoStyle.copyWith(fontSize: 12),
          ),
          if (s.zh.isNotEmpty)
            Text(
              s.zh,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: PennaColors.slate400,
              ),
            ),
        ],
      ),
    );
  }
}

/// 回复里只给用户看的提示词:不自动放进成稿,能整条复制、逐段复制、出图,
/// 要时点「放到成稿」(和成稿卡片走同一个 placeDraft)。
class _PromptCard extends StatelessWidget {
  const _PromptCard({
    required this.draft,
    required this.writing,
    required this.status,
    required this.onAdopt,
    this.onGenerate,
  });

  final AgentDraft draft;
  final bool writing;
  final DraftStatus status;
  final VoidCallback onAdopt;
  final VoidCallback? onGenerate;

  @override
  Widget build(BuildContext context) {
    final done = !writing && draft.complete;
    final prompt = stripSectionLabels(draft.text);
    final (label, icon) = switch (status) {
      DraftStatus.ready => (tr('放到成稿'), Icons.keyboard_double_arrow_left),
      DraftStatus.pending => (tr('待确认'), Icons.hourglass_empty),
      DraftStatus.applied => (tr('已在成稿'), Icons.check),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PennaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 窄的副聊天里按钮放不下时折到下一行。
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.article_outlined,
                    size: 15,
                    color: PennaColors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    [
                      writing ? tr('正在写提示词') : tr('提示词'),
                      ?draft.name,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.slate700,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PennaButton(
                    label: label,
                    icon: icon,
                    background: Colors.transparent,
                    foreground: PennaColors.slate500,
                    onPressed: done && status == DraftStatus.ready
                        ? onAdopt
                        : null,
                  ),
                  if (onGenerate != null) ...[
                    const SizedBox(width: 6),
                    PennaButton(
                      label: tr('出图'),
                      icon: Icons.brush_outlined,
                      foreground: PennaColors.primary,
                      borderColor: PennaColors.primaryBorder,
                      onPressed: done ? onGenerate : null,
                    ),
                  ],
                  const SizedBox(width: 6),
                  PennaButton(
                    label: tr('复制'),
                    icon: Icons.content_copy,
                    background: PennaColors.primary,
                    foreground: Colors.white,
                    onPressed: done
                        ? () => copyWithToast(context, prompt, tr('已复制'))
                        : null,
                  ),
                ],
              ),
            ],
          ),
          for (final s in draft.sections) ...[
            const SizedBox(height: 8),
            _SectionBox(
              section: s,
              // 只有分了段的才逐段复制;整条只有一段时顶上的复制就够了。
              onCopy: draft.sections.length > 1
                  ? () => copyWithToast(context, s.text, tr('已复制'))
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

part of 'chat_message_view.dart';

// 图片自检测的意见:看图的模型说的话画成一张卡片(2026-11-29 用户要求用部件呈现)。

/// 看的那几张图的缩略图多高。
const _reviewThumb = 76.0;

/// 一行自检:谁看的(另外指定了模型时用它的名字,没指定就还是 Penna Agent),下面是意见卡片。
/// 字的颜色用户自己挑([tint]),默认金色。
class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.message,
    required this.streaming,
    required this.avatar,
    required this.tint,
    this.onReuse,
  });

  final ChatMessage message;
  final bool streaming;
  final String avatar;
  final SeriesTint tint;
  final ValueChanged<Attachment>? onReuse;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final other = m.reviewer == reviewerOther;
    final name = m.by ?? '';
    final small = TextStyle(fontSize: 11, color: PennaColors.slate400);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (other)
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tint.bg,
              shape: BoxShape.circle,
              border: Border.all(color: tint.border),
            ),
            child: Icon(Icons.image_search, size: 16, color: tint.text),
          )
        else
          PennaAvatar(fromUser: false, path: avatar),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      other && name.isNotEmpty ? name : 'Penna Agent',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tint.text,
                      ),
                    ),
                  ),
                  if (!other && name.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(child: _ModelTag(name: name)),
                  ],
                  const SizedBox(width: 8),
                  Text(_clock(m.time), style: small),
                  if (streaming || m.took != null) ...[
                    const SizedBox(width: 8),
                    streaming
                        ? Elapsed(since: m.time)
                        : Text(elapsedLabel(m.took!), style: small),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              _ReviewCard(
                message: m,
                streaming: streaming,
                tint: tint,
                onReuse: onReuse,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 意见卡片:标题一行(结论、几处要改),看的图,一条条问题,最下面是程序记的一句。
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.message,
    required this.streaming,
    required this.tint,
    this.onReuse,
  });

  final ChatMessage message;
  final bool streaming;
  final SeriesTint tint;
  final ValueChanged<Attachment>? onReuse;

  /// 结论:图标、字、颜色。旧的记录没存结论,有问题列出来就算要改。
  (IconData, String, Color) _verdict(bool pass, int count) {
    final m = message;
    if (m.failed) {
      return (Icons.error_outline, tr('没看成'), PennaColors.diffDelText);
    }
    if (streaming) {
      return (Icons.image_search, tr('正在看图'), PennaColors.slate500);
    }
    if (m.stopped) {
      return (Icons.stop_circle_outlined, tr('已停止'), PennaColors.slate500);
    }
    if (pass) {
      return (Icons.check_circle_outline, tr('合格'), PennaColors.diffAddText);
    }
    return (
      Icons.build_circle_outlined,
      count == 0 ? tr('要改') : tr('要改 {0} 处', [count]),
      PennaColors.diffDelText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    final (:pass, :text) = splitVerdict(m.text);
    final (:issues, :note) = parseReview(m.failed ? '' : text);
    final (icon, label, color) = _verdict(
      pass && (m.text.contains('<verdict>') || issues.isEmpty),
      issues.length,
    );
    final said = m.failed ? m.text : note;
    final images = [
      for (final p in m.images)
        if (!isVideoFile(p)) comfyImageAttachment(p),
    ];
    return Container(
      decoration: BoxDecoration(
        color: tint.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_outlined, size: 15, color: tint.text),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('图片自检测'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tint.text,
                  ),
                ),
              ),
              _Pill(icon: icon, label: label, color: color),
            ],
          ),
          if (images.isNotEmpty) ...[
            const SizedBox(height: 10),
            AttachmentStrip(
              attachments: images,
              onReuse: onReuse,
              height: _reviewThumb,
              blur: true,
            ),
          ],
          for (final issue in issues) ...[
            const SizedBox(height: 8),
            PopIn(
              child: _IssueCard(issue: issue, tint: tint),
            ),
          ],
          if (said.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText.rich(
              markdownSpan(
                said,
                _bodyStyle.copyWith(
                  color: m.failed ? PennaColors.diffDelText : tint.text,
                ),
              ),
              contextMenuBuilder: pennaTextMenu,
            ),
          ] else if (streaming && issues.isEmpty) ...[
            const SizedBox(height: 10),
            TypingDots(since: m.time),
          ],
          if (m.toolSummary case final note?) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.info_outline, size: 14, color: tint.text),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(fontSize: 12, color: tint.text),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 卡片里的一条问题:类别,图里 / 应该 / 改法各一行。
class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.issue, required this.tint});

  final ReviewIssue issue;
  final SeriesTint tint;

  Widget _line(IconData icon, Color color, String label, String text) =>
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Icon(icon, size: 13, color: color),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectableText(
                text,
                contextMenuBuilder: pennaTextMenu,
                style: TextStyle(fontSize: 13, height: 1.5, color: tint.text),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: tint.border.withValues(alpha: 0.6)),
    ),
    padding: const EdgeInsets.fromLTRB(10, 5, 10, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (issue.kind.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: _Pill(label: issue.kind, color: tint.text),
          ),
        _line(Icons.close, PennaColors.diffDelText, tr('图里'), issue.seen),
        _line(Icons.check, PennaColors.diffAddText, tr('应该'), issue.want),
        if (issue.fix.isNotEmpty)
          _line(Icons.edit_outlined, PennaColors.primary, tr('改法'), issue.fix),
      ],
    ),
  );
}

/// 带底色的小标签。
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}

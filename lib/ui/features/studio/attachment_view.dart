import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/scroll_strip.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'image_viewer.dart';

const _thumbSize = 18.0;
const _previewHeight = 96.0;

/// 一个附件标签:图片带小缩略图,文件带图标;给了 [onRemove] 就带一个叉。
class AttachmentChip extends StatelessWidget {
  const AttachmentChip({super.key, required this.attachment, this.onRemove});

  final Attachment attachment;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final bytes = attachment.bytes;
    return PennaCard(
      radius: 6,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (bytes == null)
            Icon(
              Icons.description_outlined,
              size: 14,
              color: PennaColors.slate500,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.memory(
                bytes,
                width: _thumbSize,
                height: _thumbSize,
                cacheWidth: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(
                  Icons.broken_image_outlined,
                  size: 14,
                  color: PennaColors.slate500,
                ),
              ),
            ),
          const SizedBox(width: 5),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                attachment.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: PennaColors.slate700,
                ),
              ),
            ),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onRemove,
                child: Icon(Icons.close, size: 12, color: PennaColors.slate500),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 已发出的消息下面的附件:图片显示预览(点了看大图),文件显示标签。
class AttachmentStrip extends StatelessWidget {
  const AttachmentStrip({
    super.key,
    required this.attachments,
    this.onReuse,
    this.height = _previewHeight,
    this.blur = false,
  });

  final List<Attachment> attachments;

  /// 这些是出的图:「图片模糊」开着时先糊着(用户自己附的图不糊)。
  final bool blur;

  /// 图片预览的高度(ComfyUI 出的图显示得大一些)。
  final double height;

  /// 大图里点「附到输入框」时把这张图交回去;为 null 时没有这个按钮。
  final ValueChanged<Attachment>? onReuse;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final a in attachments)
          if (a.bytes == null)
            AttachmentChip(attachment: a)
          else
            Tooltip(message: a.name, child: _preview(context, a)),
      ],
    );
  }

  Widget _preview(BuildContext context, Attachment a) {
    final image = Image.memory(
      a.bytes!,
      height: height,
      cacheHeight: (height * 2).round(),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => AttachmentChip(attachment: a),
    );
    void open() => showImageViewer(
      context,
      a,
      album: [
        for (final x in attachments)
          if (x.bytes != null) x,
      ],
      onReuse: onReuse,
      shown: blur ? true : null,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: blur
          ? BlurVeil(onOpen: open, child: image)
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(onTap: open, child: image),
            ),
    );
  }
}

/// 这次请求带了哪几张图:平时只有一行字,点开才排出缩略图(长对话里每条回复都带着一排图太占地方)。
class RequestImages extends StatefulWidget {
  const RequestImages({super.key, required this.images, this.onReuse});

  final List<Attachment> images;
  final ValueChanged<Attachment>? onReuse;

  @override
  State<RequestImages> createState() => _RequestImagesState();
}

class _RequestImagesState extends State<RequestImages> {
  final _scroll = ScrollController();
  bool _open = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    final head = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.image_outlined, size: 14, color: PennaColors.slate400),
        const SizedBox(width: 5),
        Text(
          tr('请求图片 · {0}', [images.length]),
          style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
        ),
        if (images.isNotEmpty)
          Icon(
            _open ? Icons.expand_less : Icons.expand_more,
            size: 15,
            color: PennaColors.slate400,
          ),
      ],
    );
    if (images.isEmpty) return head;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _open = !_open),
          child: head,
        ),
        Fold(
          open: _open,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SizedBox(
              height: 44,
              child: Listener(
                onPointerSignal: (e) => scrollHorizontally(e, _scroll),
                child: ListView.separated(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  itemCount: images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: _thumb,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _thumb(BuildContext context, int i) {
    final image = widget.images[i];
    return Tooltip(
      message: image.name,
      child: InkWell(
        onTap: () => showImageViewer(
          context,
          image,
          album: widget.images,
          onReuse: widget.onReuse,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            children: [
              Image.memory(
                image.bytes!,
                width: 44,
                height: 44,
                cacheWidth: 96,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.broken_image_outlined, size: 16),
                ),
              ),
              Positioned(
                left: 0,
                bottom: 0,
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.only(
                      topRight: Radius.circular(4),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

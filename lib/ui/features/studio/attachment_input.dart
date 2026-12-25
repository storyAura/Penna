import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/harness/attachment.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'attachment_view.dart';

/// 输入框带的附件:按钮选、拖进来、Ctrl+V 贴。主聊天、副聊天、角色窗口的 AI 帮写各有一份。
mixin AttachmentInput<T extends StatefulWidget> on State<T> {
  /// 下一条消息要带的附件。
  List<Attachment> attachments = const [];

  /// 大图要不要先压缩(`AppConfig.compressImages`)。
  bool get compressAttachments;
  FocusNode get inputFocus;

  /// 放进了一张图(区域控制工作台拿它看横竖)。
  void onImage(Attachment a) {}

  /// 加上一个附件;它是压缩过的图就提醒一句(压缩能在软件设置里关掉)。
  void _add(Attachment attachment) {
    // 多个文件可以同时读完,写入输入框时以当前数量为准。
    if (attachments.length >= maxAttachments) {
      return showToast(context, tr('最多 {0} 个附件', [maxAttachments]), warn: true);
    }
    setState(() {
      attachments = List.unmodifiable([...attachments, attachment]);
    });
    if (attachment.compressed) {
      showToast(context, tr('大图已压缩为 WebP,可在软件设置里关闭'));
    }
    if (attachment.isImage) onImage(attachment);
  }

  /// 对话里以前发过的图(看大图时点「附到输入框」)再附一次。
  void reuseAttachment(Attachment attachment) {
    // 已经附着同一张的不再加。
    if (!attachments.contains(attachment)) _add(attachment);
    inputFocus.requestFocus();
  }

  void removeAttachment(int i) => setState(() {
    attachments = List.unmodifiable([...attachments]..removeAt(i));
  });

  /// 把选中或拖进来的文件加成附件;读不了的逐个提示,不影响其余的。
  Future<void> attachFiles(Iterable<String> paths) async {
    for (final path in paths) {
      if (!mounted) return;
      if (attachments.length >= maxAttachments) {
        return showToast(
          context,
          tr('最多 {0} 个附件', [maxAttachments]),
          warn: true,
        );
      }
      try {
        final attachment = await readAttachment(
          File(path),
          compress: compressAttachments,
        );
        if (mounted) _add(attachment);
      } on AttachmentException catch (e) {
        if (mounted) showToast(context, e.message, warn: true);
      }
    }
  }

  /// 把剪贴板里的图片(截图、网页上复制的图)或文件(资源管理器里复制的)加成附件。
  Future<void> pasteAttachments() async {
    try {
      final files = await Pasteboard.files();
      if (files.isNotEmpty) return await attachFiles(files);
      // 从表格、文档里复制的内容常常同时带着文字和一张图:有文字就只贴文字。
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text != null && text.isNotEmpty) return;
      final image = await Pasteboard.image;
      if (image == null || !mounted) return;
      // Windows 给的是不压缩的 BMP,比原图大好几倍:先转成 WebP(压缩开着)或 PNG。
      final attachment = image.length > maxPastedBytes
          ? null
          : await pastedImage(image, compress: compressAttachments);
      if (!mounted) return;
      if (attachment == null) {
        return showToast(context, tr('读不了这张图'), warn: true);
      }
      if (attachment.bytes!.length > maxImageBytes) {
        return showToast(context, tr('图片超过 {0}', [maxImageLabel]), warn: true);
      }
      _add(attachment);
    } on Object {
      // 剪贴板读不了就当里面没有图,不打扰用户。
    }
  }

  Future<void> pickAttachments() async {
    final picked = await openFiles();
    await attachFiles(picked.map((f) => f.path));
    if (mounted) inputFocus.requestFocus();
  }

  /// Ctrl+V:剪贴板里是图片或文件就加成附件。不拦这次按键,文字照常由输入框粘贴。
  void pasteOn(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyV &&
        HardwareKeyboard.instance.isControlPressed) {
      pasteAttachments();
    }
  }

  /// Enter 发送([send]),Shift+Enter 换行;输入法选字时不拦。Ctrl+V 能贴图片和文件。
  KeyEventResult sendOnEnter(
    KeyEvent event,
    TextEditingController input,
    VoidCallback send,
  ) {
    pasteOn(event);
    final isEnter =
        event is! KeyUpEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter);
    if (!isEnter ||
        HardwareKeyboard.instance.isShiftPressed ||
        input.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    // 按住 Enter 不放时只发一次,也不往输入框里塞换行。
    if (event is KeyDownEvent) send();
    return KeyEventResult.handled;
  }

  /// 输入框里排着的附件标签;没有附件时不占地方。
  Widget attachmentChips() => attachments.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6, right: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, a) in attachments.indexed)
                AttachmentChip(
                  attachment: a,
                  onRemove: () => removeAttachment(i),
                ),
            ],
          ),
        );
}

/// 输入框下面那排小圆钮(附件、发送)的样子。
final composerButton = IconButton.styleFrom(
  minimumSize: const Size.square(28),
  padding: EdgeInsets.zero,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

/// 输入框的外框:平时一层很淡的投影,鼠标移上来、打字时投影和边框各加深一档;
/// 拖文件进来时整个换成主色。
class ComposerFrame extends StatefulWidget {
  const ComposerFrame({
    super.key,
    required this.focus,
    required this.dragging,
    required this.child,
  });

  final FocusNode focus;
  final bool dragging;
  final Widget child;

  @override
  State<ComposerFrame> createState() => _ComposerFrameState();
}

class _ComposerFrameState extends State<ComposerFrame> {
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_changed);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final focused = widget.focus.hasFocus;
    final shadow = Colors.black.withValues(
      alpha: focused
          ? 0.08
          : _hover
          ? 0.06
          : 0.035,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.base),
        curve: Motion.swift,
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
        decoration: BoxDecoration(
          color: widget.dragging ? PennaColors.primaryBg : PennaColors.slate50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: widget.dragging
                ? PennaColors.primary
                : focused
                ? PennaColors.primary.withValues(alpha: 0.45)
                : _hover
                ? PennaColors.slate400.withValues(alpha: 0.6)
                : PennaColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: shadow,
              blurRadius: focused ? 24 : 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: widget.child,
      ),
    );
  }
}

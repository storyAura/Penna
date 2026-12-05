part of 'chat_pane.dart';

/// 输入框带的附件:按钮选、拖进来、Ctrl+V 贴。主聊天和副聊天各有一份。
mixin _Attachments<T extends StatefulWidget> on State<T> {
  /// 下一条消息要带的附件。
  List<Attachment> _attachments = const [];

  ConfigService get _config;
  FocusNode get _inputFocus;

  /// 放进了一张图(区域控制工作台拿它看横竖)。
  void _onImage(Attachment a) {}

  bool get _compress => _config.config.compressImages;

  /// 加上一个附件;它是压缩过的图就提醒一句(压缩能在软件设置里关掉)。
  void _add(Attachment attachment) {
    // 多个文件可以同时读完,写入输入框时以当前数量为准。
    if (_attachments.length >= maxAttachments) {
      return showToast(context, tr('最多 {0} 个附件', [maxAttachments]), warn: true);
    }
    setState(() {
      _attachments = List.unmodifiable([..._attachments, attachment]);
    });
    if (attachment.compressed) {
      showToast(context, tr('大图已压缩为 WebP,可在软件设置里关闭'));
    }
    if (attachment.isImage) _onImage(attachment);
  }

  /// 对话里以前发过的图(看大图时点「附到输入框」)再附一次。
  void _reuse(Attachment attachment) {
    // 已经附着同一张的不再加。
    if (!_attachments.contains(attachment)) _add(attachment);
    _inputFocus.requestFocus();
  }

  void _removeAttachment(int i) => setState(() {
    _attachments = List.unmodifiable([..._attachments]..removeAt(i));
  });

  /// 把选中或拖进来的文件加成附件;读不了的逐个提示,不影响其余的。
  Future<void> _attach(Iterable<String> paths) async {
    for (final path in paths) {
      if (!mounted) return;
      if (_attachments.length >= maxAttachments) {
        return showToast(
          context,
          tr('最多 {0} 个附件', [maxAttachments]),
          warn: true,
        );
      }
      try {
        final attachment = await readAttachment(
          File(path),
          compress: _compress,
        );
        if (mounted) _add(attachment);
      } on AttachmentException catch (e) {
        if (mounted) showToast(context, e.message, warn: true);
      }
    }
  }

  /// 把剪贴板里的图片(截图、网页上复制的图)或文件(资源管理器里复制的)加成附件。
  Future<void> _pasteAttachments() async {
    try {
      final files = await Pasteboard.files();
      if (files.isNotEmpty) return await _attach(files);
      // 从表格、文档里复制的内容常常同时带着文字和一张图:有文字就只贴文字。
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text != null && text.isNotEmpty) return;
      final image = await Pasteboard.image;
      if (image == null || !mounted) return;
      // Windows 给的是不压缩的 BMP,比原图大好几倍:先转成 WebP(压缩开着)或 PNG。
      final attachment = image.length > maxPastedBytes
          ? null
          : await pastedImage(image, compress: _compress);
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

  Future<void> _pickFiles() async {
    final picked = await openFiles();
    await _attach(picked.map((f) => f.path));
    if (mounted) _inputFocus.requestFocus();
  }

  /// Ctrl+V:剪贴板里是图片或文件就加成附件。不拦这次按键,文字照常由输入框粘贴。
  void _pasteOn(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyV &&
        HardwareKeyboard.instance.isControlPressed) {
      _pasteAttachments();
    }
  }
}

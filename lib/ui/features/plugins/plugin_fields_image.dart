part of 'plugin_fields.dart';

// 收图:拖进来、粘贴、选图(侧栏面板和设置页共用)。

const _imageExtensions = ['png', 'jpg', 'jpeg', 'webp'];

bool _isImagePath(String path) =>
    _imageExtensions.contains(path.split('.').last.toLowerCase());

/// 剪贴板里的图变成文件路径:复制的是文件就是它们自己(只要图片),是图(截图、网页上
/// 复制的)就存成 [dir] 下 pasted 里的 PNG。没有图返回空的。
Future<List<String>> _pastedImages(String dir) async {
  final files = [
    for (final f in await Pasteboard.files())
      if (_isImagePath(f)) f,
  ];
  if (files.isNotEmpty) return files;
  final raw = await Pasteboard.image;
  if (raw == null) return const [];
  // Windows 上是不压缩的 BMP,转成 PNG;在另一个线程里做。
  final png = await Isolate.run(() {
    final image = img.decodeImage(raw);
    return image == null ? null : img.encodePng(image);
  });
  if (png == null) return const [];
  final sep = Platform.pathSeparator;
  final folder = Directory('$dir${sep}pasted');
  await folder.create(recursive: true);
  final file = File(
    '${folder.path}$sep${DateTime.now().microsecondsSinceEpoch}.png',
  );
  await file.writeAsBytes(png);
  return [file.path];
}

/// 拖进来的文件变成能长期用的图片路径。从浏览器拖来的图是临时文件夹里的一份(过后会被清掉),
/// 后缀也可能不是常见的(.jfif、.bmp、.gif):临时的抄一份进 [dir] 下 pasted,
/// 后缀不认识的按内容认,是图就转成 PNG 存进去。不是图的不要。
Future<List<String>> _droppedImages(List<String> paths, String dir) async {
  final sep = Platform.pathSeparator;
  final folder = Directory('$dir${sep}pasted');
  final temp = Directory.systemTemp.absolute.path.toLowerCase();
  final out = <String>[];
  var n = 0;
  String fresh(String ext) =>
      '${folder.path}$sep${DateTime.now().microsecondsSinceEpoch}-${n++}.$ext';
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    if (_isImagePath(path)) {
      if (!file.absolute.path.toLowerCase().startsWith(temp)) {
        out.add(path);
        continue;
      }
      await folder.create(recursive: true);
      out.add(
        (await file.copy(fresh(path.split('.').last.toLowerCase()))).path,
      );
      continue;
    }
    final raw = await file.readAsBytes();
    final png = await Isolate.run(() {
      final image = img.decodeImage(raw);
      return image == null ? null : img.encodePng(image);
    });
    if (png == null) continue;
    await folder.create(recursive: true);
    final saved = File(fresh('png'));
    await saved.writeAsBytes(png);
    out.add(saved.path);
  }
  return out;
}

/// 粘贴,读不了、没有图时说一声。
Future<List<String>> _pasteImages(BuildContext context) async {
  final dir = PluginFieldScope.pasteDirOf(context);
  try {
    final paths = await _pastedImages(dir);
    if (paths.isEmpty && context.mounted) {
      showToast(context, tr('剪贴板里没有图片'), warn: true);
    }
    return paths;
  } on Object {
    if (context.mounted) showToast(context, tr('读不了这张图'), warn: true);
    return const [];
  }
}

/// 鼠标在一块能收图的地方上、又没有输入框在打字时,这一块拿到焦点,Ctrl+V 才归它。
void _focusForPaste(FocusNode node) {
  final typing = FocusManager.instance.primaryFocus?.context
      ?.findAncestorStateOfType<EditableTextState>();
  if (typing == null) node.requestFocus();
}

/// 能收图的一块:文件拖在上面时亮起蓝框,松手交给 [onImages](只要图片);
/// 鼠标在上面时 Ctrl+V 调 [onPaste]。
class _ImageTarget extends StatefulWidget {
  const _ImageTarget({
    required this.onImages,
    required this.onPaste,
    required this.child,
    this.inner = false,
  });

  final ValueChanged<List<String>> onImages;
  final VoidCallback onPaste;
  final Widget child;

  /// 套在另一块里面的(列表卡片里的图):鼠标移开就把焦点让回去。
  final bool inner;

  @override
  State<_ImageTarget> createState() => _ImageTargetState();
}

class _ImageTargetState extends State<_ImageTarget> {
  static const _innerLabel = 'PluginImageTarget.inner';
  bool _over = false;
  late final _focus = FocusNode(
    debugLabel: widget.inner ? _innerLabel : 'PluginImageTarget',
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _hover() {
    // 里面那一块正拿着焦点(鼠标在卡片的图上)时不抢。
    final now = FocusManager.instance.primaryFocus;
    if (!widget.inner && now?.debugLabel == _innerLabel) return;
    if (now != _focus) _focusForPaste(_focus);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _hover(),
    onHover: (_) => _hover(),
    onExit: (_) {
      if (widget.inner) _focus.unfocus();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            widget.onPaste,
      },
      child: Focus(
        focusNode: _focus,
        child: PennaDropTarget(
          onHover: (over) => setState(() => _over = over),
          onDrop: (d) async {
            final dir = PluginFieldScope.pasteDirOf(context);
            var paths = const <String>[];
            try {
              paths = await _droppedImages([
                for (final f in d.files) f.path,
              ], dir);
            } on Object {
              // 读不了的当作没拖进图,下面说一声。
            }
            if (!context.mounted) return;
            if (paths.isNotEmpty) return widget.onImages(paths);
            showToast(
              context,
              // 有的浏览器拖出来的不是文件(只是一个网址),收不到。
              d.files.isEmpty
                  ? tr('这张图拖不进来,请在浏览器里复制图片,再到这里按 Ctrl+V')
                  : tr('这不是图片'),
              warn: true,
            );
          },
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.snap),
            foregroundDecoration: BoxDecoration(
              color: _over
                  ? PennaColors.primaryBg.withValues(alpha: 0.5)
                  : null,
              border: Border.all(
                color: _over ? PennaColors.primary : Colors.transparent,
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

/// 选一张本机的图(精准参考这类),值是文件路径;缩略图照「图片模糊」糊住。
/// 点按钮选、把图拖到这一行上、或鼠标在这一行上时 Ctrl+V 粘贴。
class PluginImageField extends StatelessWidget {
  const PluginImageField({
    super.key,
    required this.label,
    required this.path,
    required this.onChanged,
    this.inner = false,
  });

  final String label, path;
  final ValueChanged<Object?> onChanged;

  /// 在列表的卡片里(见 [_ImageTarget.inner])。
  final bool inner;

  Future<void> _pick() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('图片'), extensions: _imageExtensions),
      ],
    );
    if (file != null) onChanged(file.path);
  }

  Future<void> _paste(BuildContext context) async {
    final paths = await _pasteImages(context);
    if (paths.isNotEmpty) onChanged(paths.first);
  }

  @override
  Widget build(BuildContext context) {
    final has = path.isNotEmpty && File(path).existsSync();
    return _ImageTarget(
      inner: inner,
      onImages: (paths) => onChanged(paths.first),
      onPaste: () => _paste(context),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _labelStyle)),
          if (has)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox.square(
                dimension: 44,
                child: BlurVeil(
                  sigma: 8,
                  child: Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    cacheWidth: 88,
                  ),
                ),
              ),
            ),
          if (has) const SizedBox(width: 6),
          Tooltip(
            message: tr('也可以把图拖到这里,或按 Ctrl+V 粘贴'),
            child: _SmallButton(
              icon: Icons.image_outlined,
              label: has ? tr('换一张') : tr('选图'),
              onTap: _pick,
            ),
          ),
          if (path.isNotEmpty)
            IconButton(
              tooltip: tr('清除'),
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              color: PennaColors.slate400,
              icon: const Icon(Icons.close),
              onPressed: () => onChanged(''),
            ),
        ],
      ),
    );
  }
}

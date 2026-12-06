import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pasteboard/pasteboard.dart';

import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/motion.dart';
import '../../core/native_drop.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

// 插件设置项里占地方的几种(规范第 7 节):侧栏面板和设置页共用。
// 选项一行带下拉、数字一行带小框、图片、位置格子、可增删的列表、折叠块。

// 每一项的名字都是同一个颜色:开关、图片、列表的名字不比旁边的下拉、数字更重。
TextStyle get _labelStyle =>
    TextStyle(fontSize: 12, color: PennaColors.slate500);

/// 一个插件的设置项画在它下面:[valueOf] 给出别的设置项眼前的值(`when` 靠它决定
/// 显不显示),[pasteDir] 是粘贴进来的图存的地方(插件自己的数据文件夹)。
class PluginFieldScope extends InheritedWidget {
  const PluginFieldScope({
    super.key,
    required this.valueOf,
    required this.pasteDir,
    required super.child,
  });

  final Object? Function(String key) valueOf;
  final String pasteDir;

  /// [field] 眼前要不要显示;外面没套这一层时都显示。
  static bool shows(BuildContext context, PluginField field) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<PluginFieldScope>();
    return scope == null || field.shownFor(scope.valueOf);
  }

  static String pasteDirOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PluginFieldScope>()?.pasteDir ??
      Directory.systemTemp.path;

  @override
  bool updateShouldNotify(PluginFieldScope old) => true;
}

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

/// 折叠块收起时标题右边的那一小行:里面改过(和默认值不一样)的几项,
/// 没改过是空的。文字写内容开头,选项写选中的那一项,数字、开关带上名字,
/// 列表写开着的有几个。令牌这类(secret)不写。
String pluginFoldSummary(
  Iterable<PluginField> fields,
  Object? Function(PluginField) valueOf,
  String language,
) {
  final parts = <String>[];
  for (final f in fields) {
    if (f.type == 'secret') continue;
    final v = valueOf(f);
    final label = f.labelIn(language);
    if (f.type == 'list') {
      final on = [
        for (final x in v is List ? v : const [])
          if (x is Map && x['_on'] != false) x,
      ].length;
      if (on > 0) parts.add('$label $on');
      continue;
    }
    if (PluginField.asText(v) == PluginField.asText(f.fallback ?? f.empty)) {
      continue;
    }
    parts.add(switch (f.type) {
      'bool' => '$label ${v == true ? tr('开') : tr('关')}',
      'number' => '$label ${PluginField.asText(v)}',
      'image' => label,
      'choice' => f.optionLabelIn('$v', language),
      // 多行的只看头一行有字的。
      _ => '$v'.trim().split('\n').first.trim(),
    });
  }
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// 侧栏里一项设置的紧凑画法;[field] 是 string / secret 时退回带标题的输入框。
class PluginCompactField extends StatelessWidget {
  const PluginCompactField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    required this.language,
    this.inner = false,
  });

  final PluginField field;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final String language;

  /// 画在列表的卡片里。
  final bool inner;

  @override
  Widget build(BuildContext context) {
    final label = field.labelIn(language);
    return switch (field.type) {
      'choice' => _ChoiceRow(
        label: label,
        value: '$value',
        options: field.options,
        nameOf: (o) => field.optionLabelIn(o, language),
        onChanged: onChanged,
      ),
      'number' => _NumberRow(
        field: field,
        label: label,
        value: value,
        onChanged: onChanged,
      ),
      'bool' => Row(
        children: [
          Expanded(child: Text(label, style: _labelStyle)),
          SizedBox(
            height: 28,
            child: FittedBox(
              child: Switch(value: value == true, onChanged: onChanged),
            ),
          ),
        ],
      ),
      'string' when field.multiline => _TextBox(
        label: label,
        value: '${value ?? ''}',
        onChanged: onChanged,
      ),
      'image' => PluginImageField(
        label: label,
        path: '${value ?? ''}',
        onChanged: onChanged,
        inner: inner,
      ),
      'position' => PluginPositionField(
        label: label,
        value: '${value ?? 'auto'}',
        onChanged: onChanged,
      ),
      'list' => PluginListField(
        field: field,
        value: value,
        onChanged: onChanged,
        language: language,
      ),
      _ => PennaField(
        label: label,
        value: '${value ?? ''}',
        obscure: field.type == 'secret',
        maxLines: field.multiline && field.type != 'secret' ? 3 : 1,
        onChanged: (v) => onChanged(field.type == 'secret' ? v.trim() : v),
      ),
    };
  }
}

/// 一行:左边名字,右边一个带边框的下拉(眼前的值和 ▾),点了弹出选项。
/// 框一样宽、都贴右边,几行排下来是齐的。
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.value,
    required this.options,
    required this.nameOf,
    required this.onChanged,
  });

  final String label, value;
  final List<String> options;

  /// 选项显示出来的名字(清单的 optionLabels);存的还是选项本身。
  final String Function(String option) nameOf;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _labelStyle,
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: _controlWidth,
        child: Material(
          color: PennaColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: PennaColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTapUp: (d) async {
              final names = [for (final o in options) nameOf(o)];
              final picked = await popMenu(context, d.globalPosition, names);
              final i = picked == null ? -1 : names.indexOf(picked);
              if (i >= 0) onChanged(options[i]);
            },
            onTap: () {},
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      nameOf(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle.copyWith(fontSize: 12),
                    ),
                  ),
                  Icon(
                    Icons.expand_more,
                    size: 16,
                    color: PennaColors.slate500,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// 下拉框的宽度;数字框、滑杆那一行的右边也按它对齐。
const _controlWidth = 168.0;

/// 多行文字(提示词这类):名字在上,下面一个够写几行的框,字多了自己长高。
class _TextBox extends StatefulWidget {
  const _TextBox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label, value;
  final ValueChanged<Object?> onChanged;

  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.label, style: _labelStyle),
        const SizedBox(height: 5),
        TextField(
          controller: _text,
          onChanged: widget.onChanged,
          contextMenuBuilder: pennaTextMenu,
          minLines: 3,
          maxLines: 9,
          style: monoStyle.copyWith(fontSize: 12, height: 1.45),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: PennaColors.editorBg,
            contentPadding: const EdgeInsets.all(9),
            border: border,
            enabledBorder: border,
          ),
        ),
      ],
    );
  }
}

/// 数字:左边名字,右边一个小数字框;写了上下限、范围不大的(步数、强度这类)
/// 中间多一条滑杆,拖和填是同一个值。超出 min / max 的取到边上。
class _NumberRow extends StatefulWidget {
  const _NumberRow({
    required this.field,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final PluginField field;
  final String label;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  @override
  State<_NumberRow> createState() => _NumberRowState();
}

class _NumberRowState extends State<_NumberRow> {
  late final _text = TextEditingController(
    text: PluginField.asText(widget.value),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  num? get _lo => widget.field.min;
  num? get _hi => widget.field.max;

  /// 滑杆一格多大;没有上下限或范围太大(种子这类)是 null,不画滑杆。
  double? get _step {
    final lo = _lo, hi = _hi;
    if (lo == null || hi == null || hi <= lo) return null;
    final range = hi - lo;
    if (range <= 1) return 0.05;
    if (range <= 10) return 0.1;
    return range <= 200 ? 1 : null;
  }

  num _clamp(num n) {
    final lo = _lo, hi = _hi;
    if (lo != null && n < lo) return lo;
    if (hi != null && n > hi) return hi;
    return n;
  }

  void _typed(String raw) {
    final n = num.tryParse(raw.trim());
    if (n == null) return;
    widget.onChanged(_clamp(n));
    setState(() {});
  }

  void _dragged(double v, double step) {
    // 0.1 一格的拖出来是 4.300000001 这种,取到两位小数。
    final n = step >= 1 ? v.round() : (v * 100).round() / 100;
    _text.text = PluginField.asText(n);
    widget.onChanged(n);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final box = TextField(
      controller: _text,
      onChanged: _typed,
      textAlign: TextAlign.end,
      contextMenuBuilder: pennaTextMenu,
      style: monoStyle.copyWith(fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: PennaColors.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: PennaColors.border),
        ),
      ),
    );
    final label = Text(
      widget.label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: _labelStyle,
    );
    if (step == null) {
      return Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: 8),
          SizedBox(width: 112, child: box),
        ],
      );
    }
    final lo = _lo!.toDouble(), hi = _hi!.toDouble();
    final now =
        (num.tryParse(_text.text.trim()) ??
                (widget.value is num ? widget.value as num : lo))
            .toDouble()
            .clamp(lo, hi);
    return Row(
      children: [
        Expanded(child: label),
        const SizedBox(width: 8),
        SizedBox(
          width: _controlWidth,
          child: Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                    activeTrackColor: PennaColors.primary,
                    inactiveTrackColor: PennaColors.border,
                    thumbColor: PennaColors.primary,
                  ),
                  child: Slider(
                    value: now,
                    min: lo,
                    max: hi,
                    divisions: ((hi - lo) / step).round(),
                    onChanged: (v) => _dragged(v, step),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(width: 52, child: box),
            ],
          ),
        ),
      ],
    );
  }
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

/// 行尾的小按钮(选图、添加):带边框、图标加字,看得出能点。
class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: PennaColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
      side: BorderSide(color: PennaColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: PennaColors.slate500),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: PennaColors.slate700),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 位置:「AI 决定」,或在 5×5 格子里点一格(列 A–E、行 1–5,值如 `C3`)。
class PluginPositionField extends StatelessWidget {
  const PluginPositionField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label, value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final custom = value != 'auto' && pluginPositionPattern.hasMatch(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: _labelStyle)),
            PennaChip(
              label: tr('AI 决定'),
              selected: !custom,
              onTap: () => onChanged('auto'),
            ),
            const SizedBox(width: 6),
            PennaChip(
              label: tr('自定义'),
              selected: custom,
              onTap: () => onChanged(custom ? value : 'C3'),
            ),
          ],
        ),
        if (custom)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: Column(
                children: [
                  for (var row = 1; row <= 5; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final col in 'ABCDE'.split(''))
                          _Cell(
                            on: value == '$col$row',
                            onTap: () => onChanged('$col$row'),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(1.5),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: on ? PennaColors.primary : PennaColors.slate100,
          border: Border.all(
            color: on ? PennaColors.primary : PennaColors.border,
          ),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    ),
  );
}

/// 可增删的一组(角色提示词这类):每一项一张小卡片,里面是 [PluginField.fields]。
/// 每一项带一个 `_id` 认它(删了中间的一项,后面的输入框不串);插件程序不用管它。
class PluginListField extends StatelessWidget {
  const PluginListField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    required this.language,
  });

  final PluginField field;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final String language;

  List<Map<String, Object?>> get _items => [
    for (final x in value is List ? value as List : const [])
      if (x is Map) x.cast<String, Object?>(),
  ];

  void _add() => onChanged([..._items, _blank(0)]);

  Map<String, Object?> _blank(int n) => {
    '_id': '${DateTime.now().microsecondsSinceEpoch + n}',
    for (final f in field.fields) f.key: f.fallback ?? f.empty,
  };

  /// 每一项里的头一个图片字段;有它的列表能直接收图:拖进来、粘贴进来的每张图各加一项。
  PluginField? get _imageField =>
      field.fields.where((f) => f.type == 'image').firstOrNull;

  void _addImages(List<String> paths) => onChanged([
    ..._items,
    for (final (n, path) in paths.indexed)
      {..._blank(n), _imageField!.key: path},
  ]);

  Future<void> _paste(BuildContext context) async {
    final paths = await _pasteImages(context);
    if (paths.isNotEmpty) _addImages(paths);
  }

  void _set(int i, String key, Object? v) => onChanged([
    for (final (k, item) in _items.indexed) k == i ? {...item, key: v} : item,
  ]);

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final takesImages = _imageField != null;
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(field.labelIn(language), style: _labelStyle)),
            if (takesImages)
              IconButton(
                tooltip: tr('粘贴图片(Ctrl+V)'),
                iconSize: 15,
                visualDensity: VisualDensity.compact,
                color: PennaColors.slate500,
                icon: const Icon(Icons.content_paste),
                onPressed: () => _paste(context),
              ),
            _SmallButton(icon: Icons.add, label: tr('添加'), onTap: _add),
          ],
        ),
        if (takesImages && items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(
              tr('把图拖到这里,或按 Ctrl+V 粘贴'),
              style: TextStyle(fontSize: 11.5, color: PennaColors.slate400),
            ),
          ),
        for (final (i, item) in items.indexed)
          Container(
            key: ValueKey(item['_id'] ?? i),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
            decoration: BoxDecoration(
              color: PennaColors.editorBg,
              border: Border.all(color: PennaColors.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${field.labelIn(language)} ${i + 1}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ),
                    if (field.toggle)
                      Transform.scale(
                        scale: 0.7,
                        child: Switch(
                          value: item['_on'] != false,
                          onChanged: (on) => _set(i, '_on', on),
                        ),
                      ),
                    IconButton(
                      tooltip: tr('删除'),
                      iconSize: 14,
                      visualDensity: VisualDensity.compact,
                      color: PennaColors.slate400,
                      icon: const Icon(Icons.close),
                      onPressed: () => onChanged([
                        for (final (k, x) in items.indexed)
                          if (k != i) x,
                      ]),
                    ),
                  ],
                ),
                for (final f in field.fields)
                  if (PluginFieldScope.shows(context, f))
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 6),
                      child: PluginCompactField(
                        key: ValueKey('${item['_id'] ?? i}.${f.key}'),
                        field: f,
                        value: item[f.key] ?? f.fallback ?? f.empty,
                        language: language,
                        inner: true,
                        onChanged: (v) => _set(i, f.key, v),
                      ),
                    ),
              ],
            ),
          ),
      ],
    );
    if (!takesImages) return list;
    return _ImageTarget(
      onImages: _addImages,
      onPaste: () => _paste(context),
      child: list,
    );
  }
}

/// 默认收起的一块(样子同 ComfyUI 侧栏的折叠块);滚出去再回来不会被重置。
class PluginFoldBox extends StatefulWidget {
  const PluginFoldBox({
    super.key,
    required this.title,
    required this.children,
    this.summary = '',
  });

  final String title;
  final List<Widget> children;

  /// 收起时显示在标题右边的一小行(里面改过的几项,见 [pluginFoldSummary]);展开了不显示。
  final String summary;

  @override
  State<PluginFoldBox> createState() => _PluginFoldState();
}

class _PluginFoldState extends State<PluginFoldBox>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: PennaColors.card,
        border: Border.all(color: PennaColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.slate700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  // 箭头一直贴着右边;这一行长了自己省略,不把箭头挤走。
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: _open ? 0 : 1,
                      duration: Motion.of(context, Motion.fast),
                      child: Text(
                        widget.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: monoStyle.copyWith(
                          fontSize: 11,
                          color: PennaColors.slate400,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.expand,
                    child: Icon(
                      Icons.expand_more,
                      size: 18,
                      color: PennaColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            curve: Motion.expand,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: widget.children,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

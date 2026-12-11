import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/mcp/mcp_client.dart' show McpException;
import '../../../core/harness/plugins/plugin_host.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/image_viewer.dart';
import 'plugin_api.dart';
import 'plugin_buttons.dart';

/// 插件的画廊窗口(规范第 8 节 `view: "gallery"`,2026-12-11 用户要求 Nibbles 的画廊):
/// 页签、筛选、缩略图都由插件的工具交来,往下滚到底再要下一页;点一张看大图。
/// 插件说要糊上的(R18 这类)先糊着,点一下才显示。
Future<void> showPluginGallery(BuildContext context, PluginSpot spot) =>
    showDialog<void>(
      context: context,
      builder: (_) => _Gallery(spot: spot),
    );

typedef _Choice = ({String value, String label});

/// 一张缩略图。
class _Item {
  _Item(Map m)
    : id = '${m['id'] ?? ''}',
      thumb = '${m['thumb'] ?? ''}',
      title = '${m['title'] ?? ''}'.trim(),
      subtitle = '${m['subtitle'] ?? ''}'.trim(),
      badge = '${m['badge'] ?? ''}'.trim(),
      prompt = '${m['prompt'] ?? ''}'.trim(),
      blur = m['blur'] == true;

  final String id, thumb, title, subtitle, badge, prompt;
  final bool blur;
}

List<_Choice> _choices(Object? list) => [
  for (final c in list is List ? list : const [])
    if (c is Map)
      (value: '${c['value'] ?? c['id'] ?? ''}', label: '${c['label'] ?? ''}'),
];

class _Gallery extends StatefulWidget {
  const _Gallery({required this.spot});

  final PluginSpot spot;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  static const _columns = 4;
  static const _tileW = 196.0, _gap = 10.0;

  final _scroll = ScrollController();
  var _tabs = <_Choice>[];
  var _filters = <({String key, List<_Choice> options})>[];
  String _tab = '';
  final _values = <String, String>{};
  final _items = <_Item>[];
  final _revealed = <String>{};
  String? _next;
  bool _loading = false, _end = false;
  String? _error, _opening;

  /// 换页签、换筛选后作废还没回来的那一页。
  int _round = 0;
  void Function()? _cancel;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) unawaited(_more());
    });
    unawaited(_more());
  }

  @override
  void dispose() {
    _cancel?.call();
    _scroll.dispose();
    super.dispose();
  }

  Future<Map<String, Object?>> _call(Map<String, Object?> args) {
    final host = activePlugins;
    if (host == null) return Future.error(McpException(tr('插件没有在运行')));
    final run = host.press(widget.spot.plugin, widget.spot.button, args);
    _cancel = run.cancel;
    return run.result;
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    final round = _round;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _call({
        'tab': _tab,
        'filters': {..._values},
        'cursor': _next,
      });
      if (!mounted || round != _round) return;
      setState(() {
        if (_choices(r['tabs']) case final t when t.isNotEmpty) _tabs = t;
        if (_tab.isEmpty && _tabs.isNotEmpty) _tab = _tabs.first.value;
        _filters = [
          for (final f
              in r['filters'] is List ? r['filters'] as List : const [])
            if (f is Map && _choices(f['options']).isNotEmpty)
              (key: '${f['key']}', options: _choices(f['options'])),
        ];
        _items.addAll([
          for (final m in r['items'] is List ? r['items'] as List : const [])
            if (m is Map) _Item(m),
        ]);
        _next = r['next'] is String && (r['next'] as String).isNotEmpty
            ? r['next'] as String
            : null;
        _end = _next == null;
      });
    } on McpException catch (e) {
      if (mounted && round == _round) setState(() => _error = e.message);
    } on Object catch (e) {
      if (mounted && round == _round) {
        setState(() => _error = tr('插件出错({0})', [e.runtimeType]));
      }
    } finally {
      if (mounted && round == _round) setState(() => _loading = false);
    }
    // 一页没铺满窗口时滚不动,接着要下一页。
    if (mounted && round == _round && !_end && _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _scroll.hasClients &&
            _scroll.position.extentAfter < 400) {
          unawaited(_more());
        }
      });
    }
  }

  void _reload({String? tab, String? key, String? value}) {
    _cancel?.call();
    setState(() {
      _round++;
      if (tab != null) _tab = tab;
      if (key != null) _values[key] = value ?? '';
      _items.clear();
      _revealed.clear();
      _next = null;
      _end = false;
      _loading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_more());
  }

  Future<void> _open(_Item item) async {
    if (_opening != null) return;
    setState(() => _opening = item.id);
    try {
      final r = await _call({'open': item.id});
      final path = '${r['image'] ?? ''}';
      if (!mounted) return;
      if (path.isEmpty || !File(path).existsSync()) {
        showToast(context, tr('图片没取到'), warn: true);
        return;
      }
      unawaited(
        showImageViewer(context, imageFileAttachment(path), shown: true),
      );
    } on McpException catch (e) {
      if (mounted) showToast(context, e.message, warn: true);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Widget _filter(({String key, List<_Choice> options}) f) {
    final value = _values[f.key] ?? f.options.first.value;
    final label = f.options
        .firstWhere((o) => o.value == value, orElse: () => f.options.first)
        .label;
    return Builder(
      builder: (context) => PennaButton(
        label: label,
        icon: Icons.expand_more,
        background: PennaColors.card,
        borderColor: PennaColors.border,
        onPressed: () async {
          final box = context.findRenderObject() as RenderBox?;
          final at = box == null
              ? Offset.zero
              : box.localToGlobal(box.size.bottomLeft(Offset.zero));
          final names = [for (final o in f.options) o.label];
          final picked = await popMenu(context, at, names);
          if (picked == null) return;
          final v = f.options[names.indexOf(picked)].value;
          if (v != value) _reload(key: f.key, value: v);
        },
      ),
    );
  }

  Widget _tile(_Item item) {
    final covered = item.blur && !_revealed.contains(item.id);
    final broken = ColoredBox(
      color: PennaColors.slate100,
      child: Icon(Icons.broken_image_outlined, color: PennaColors.slate400),
    );
    final image = item.thumb.isEmpty
        ? broken
        : Image.file(
            File(item.thumb),
            fit: BoxFit.cover,
            cacheWidth: 400,
            errorBuilder: (_, _, _) => broken,
          );
    void open() => unawaited(_open(item));
    final picture = covered
        ? MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => setState(() => _revealed.add(item.id)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                      child: image,
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.visibility_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('显示缩略图'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white,
                            shadows: [Shadow(blurRadius: 4)],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        : BlurVeil(
            onOpen: open,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(onTap: open, child: image),
            ),
          );
    final muted = TextStyle(fontSize: 11.5, color: PennaColors.slate500);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                picture,
                if (item.badge.isNotEmpty)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFB91C1C),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item.badge,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                if (_opening == item.id)
                  const ColoredBox(
                    color: Color(0x66000000),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title.isEmpty ? ' ' : item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
              ),
            ),
            if (item.prompt.isNotEmpty)
              SizedBox.square(
                dimension: 26,
                child: IconButton(
                  tooltip: tr('复制提示词'),
                  iconSize: 15,
                  padding: EdgeInsets.zero,
                  color: PennaColors.slate500,
                  icon: const Icon(Icons.content_copy),
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: item.prompt)),
                    );
                    showToast(context, tr('已复制提示词'));
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 13, color: PennaColors.slate500);
    final Widget body;
    if (_items.isEmpty && _error != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: PennaColors.diffDelText)),
            const SizedBox(height: 8),
            TextButton(onPressed: () => _reload(), child: Text(tr('重试'))),
          ],
        ),
      );
    } else if (_items.isEmpty && !_loading) {
      body = Center(child: Text(tr('没有内容'), style: muted));
    } else {
      body = CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: _gap,
              childAspectRatio: 0.66,
            ),
            itemCount: _items.length,
            itemBuilder: (_, i) => _tile(_items[i]),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: _loading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : _error != null
                    ? TextButton(onPressed: _more, child: Text(tr('重试')))
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
    }
    return AlertDialog(
      title: Text(
        pluginButtonLabel(widget.spot),
        style: const TextStyle(fontSize: 16),
      ),
      content: SizedBox(
        width: _columns * _tileW + (_columns - 1) * _gap,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_tabs.isNotEmpty || _filters.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final t in _tabs)
                      PennaChip(
                        label: t.label,
                        selected: t.value == _tab,
                        onTap: () {
                          if (t.value != _tab) _reload(tab: t.value);
                        },
                      ),
                    if (_tabs.isNotEmpty && _filters.isNotEmpty)
                      const SizedBox(width: 10),
                    for (final f in _filters) _filter(f),
                  ],
                ),
              ),
            Expanded(
              child: _items.isEmpty && _loading
                  ? const Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : body,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('关闭')),
        ),
      ],
    );
  }
}

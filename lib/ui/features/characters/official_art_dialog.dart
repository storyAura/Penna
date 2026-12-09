import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/characters/official_art.dart';
import '../../../core/harness/providers/llm_http.dart' show LlmException;
import '../../../data/models/app_config.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_art_card.dart' show artSourceName;

/// 看图写描述:原图、类型、角色名、作品 → 英文描述(`StudioCharacterArt.describeCharacterArt`)。
typedef DescribeArt = Future<String> Function(
  Uint8List bytes,
  String mime,
  String name,
  String series,
);

/// 挑好的立绘:存进角色库的 WebP、转好的描述(没转是 null)、转描述没成的原因。
typedef ArtPick = ({Uint8List webp, String? custom, String? problem});

/// 找官方立绘的小弹窗(2026-12-10 用户要求):按开着的来源依次查,用户挑一张,
/// 可以顺手转成描述。[zhName] 给萌娘百科查(中文名),[tag] 给两个 booru 查(Danbooru 名),
/// 没有的来源跳过。
Future<ArtPick?> showOfficialArt(
  BuildContext context, {
  required String name,
  required String series,
  required AppConfig config,
  String? zhName,
  String? tag,
  DescribeArt? describe,
}) => showDialog<ArtPick>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _ArtDialog(
    name: name,
    series: series,
    config: config,
    zhName: zhName,
    tag: tag,
    describe: describe,
  ),
);

class _ArtDialog extends StatefulWidget {
  const _ArtDialog({
    required this.name,
    required this.series,
    required this.config,
    this.zhName,
    this.tag,
    this.describe,
  });

  final String name, series;
  final AppConfig config;
  final String? zhName, tag;
  final DescribeArt? describe;

  @override
  State<_ArtDialog> createState() => _ArtDialogState();
}

class _ArtDialogState extends State<_ArtDialog> {
  final _art = OfficialArt();

  /// 查完的来源,按查的先后。
  final _found = <ArtFound>[];

  /// 正在查的来源;都查完是 null。
  String? _looking;
  ArtShot? _picked;
  late var _toNl = widget.describe != null;

  /// 下载、转描述时的那一行字;空闲是 null。
  String? _busy;

  /// 萌百的缩略图由这边一张张下(同时要十几张会被回 429):下好的、没下成的。
  final _thumbs = <String, Uint8List>{};
  final _broken = <String>{};

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _art.close();
    super.dispose();
  }

  Future<void> _search() async {
    final cfg = widget.config;
    for (final source in artSources) {
      if (!cfg.artSources.contains(source)) continue;
      if (!mounted) return;
      setState(() => _looking = source);
      final (shots, note) = await _from(source);
      if (!mounted) return;
      setState(() => _found.add((source: source, shots: shots, note: note)));
      if (source == artMoegirl) unawaited(_moegirlThumbs(shots));
    }
    if (mounted) setState(() => _looking = null);
  }

  /// 萌百的缩略图一张张下,隔 1 秒(萌百的要求);回 429 时多等一会再试一次。
  Future<void> _moegirlThumbs(List<ArtShot> shots) async {
    for (final s in shots) {
      for (final wait in [1, 4]) {
        await Future<void>.delayed(Duration(seconds: wait));
        if (!mounted) return;
        try {
          final bytes = await _art.download(s.thumb);
          if (!mounted) return;
          setState(() => _thumbs[s.thumb] = bytes);
          break;
        } on HttpException catch (e) {
          if (e.message == 'HTTP 429' && wait == 1) continue;
          if (mounted) setState(() => _broken.add(s.thumb));
          break;
        } on Object {
          if (mounted) setState(() => _broken.add(s.thumb));
          break;
        }
      }
    }
  }

  /// 查一个来源:候选图和没查成的原因。
  Future<(List<ArtShot>, String?)> _from(String source) async {
    final tag = widget.tag, zh = widget.zhName;
    final key = widget.config.secrets[gelbooruKeyName] ?? '';
    final user = widget.config.secrets[gelbooruUserName] ?? '';
    try {
      final shots = switch (source) {
        artMoegirl when zh == null => null,
        artMoegirl => await _art.fromMoegirl(zh!),
        _ when tag == null => null,
        artGelbooru when key.isEmpty || user.isEmpty => const <ArtShot>[],
        artGelbooru => await _art.fromGelbooru(tag, key, user),
        _ => await _art.fromDanbooru(
          tag,
          login: widget.config.secrets[danbooruUserName] ?? '',
          key: widget.config.secrets[danbooruKeyName] ?? '',
        ),
      };
      if (shots == null) {
        return (
          const <ArtShot>[],
          source == artMoegirl ? tr('没有中文名') : tr('没有英文名'),
        );
      }
      if (source == artGelbooru && (key.isEmpty || user.isEmpty)) {
        return (shots, tr('没填账号,跳过'));
      }
      return (shots, shots.isEmpty ? tr('没有') : null);
    } on HttpException catch (e) {
      // 带着地址的是 HttpClient 自己报的(Gelbooru 的地址里有 Key),不照抄。
      final why = e.uri == null ? e.message : 'HttpException';
      return (const <ArtShot>[], tr('没查成:{0}', [why]));
    } on Object catch (e) {
      return (const <ArtShot>[], tr('没查成:{0}', ['${e.runtimeType}']));
    }
  }

  Future<void> _use() async {
    final shot = _picked;
    if (shot == null) return;
    setState(() => _busy = tr('正在下载原图'));
    Uint8List bytes;
    Uint8List? webp;
    try {
      try {
        bytes = await _art.download(shot.full);
      } on HttpException catch (e) {
        // 萌百刚下完缩略图时可能嫌太快:等一会再要一次。
        if (e.message != 'HTTP 429') rethrow;
        await Future<void>.delayed(const Duration(seconds: 3));
        bytes = await _art.download(shot.full);
      }
      webp = await toPreviewWebP(bytes);
    } on Object {
      webp = null;
      bytes = Uint8List(0);
    }
    if (!mounted) return;
    if (webp == null) {
      setState(() => _busy = null);
      return showToast(context, tr('这张图下载不了,换一张试试'), warn: true);
    }
    String? custom, problem;
    if (_toNl && widget.describe != null) {
      setState(() => _busy = tr('正在转成描述'));
      final dot = shot.full.split('?').first.split('.').last.toLowerCase();
      try {
        custom = await widget.describe!(
          bytes,
          imageMimes[dot] ?? 'image/png',
          widget.name,
          widget.series,
        );
        if (custom.isEmpty) problem = tr('模型没有返回内容');
      } on LlmException catch (e) {
        problem = e.message;
      }
      if (!mounted) return;
    }
    Navigator.of(context).pop((
      webp: webp,
      custom: custom == null || custom.isEmpty ? null : custom,
      problem: problem,
    ));
  }

  Widget _source(ArtFound f) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: artSourceName(f.source),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            children: [
              TextSpan(
                text: '  ${f.note ?? tr('{0} 张', [f.shots.length])}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  color: PennaColors.slate500,
                ),
              ),
            ],
          ),
        ),
        if (f.shots.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final s in f.shots) _tile(s)],
          ),
        ],
      ],
    ),
  );

  Widget _tile(ArtShot s) {
    final on = identical(s, _picked);
    return GestureDetector(
      onTap: _busy == null ? () => setState(() => _picked = s) : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 104,
          height: 138,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: on ? PennaColors.primary : PennaColors.border,
              width: on ? 2 : 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: _thumb(s),
          ),
        ),
      ),
    );
  }

  Widget _thumb(ArtShot s) {
    final broken = ColoredBox(
      color: PennaColors.slate100,
      child: Icon(Icons.broken_image_outlined, color: PennaColors.slate400),
    );
    if (s.source == artMoegirl) {
      final bytes = _thumbs[s.thumb];
      if (bytes == null) {
        return _broken.contains(s.thumb)
            ? broken
            : ColoredBox(
                color: PennaColors.slate100,
                child: const Center(
                  child: SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
      }
      return BlurVeil(
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          width: 100,
          height: 134,
          cacheWidth: 200,
          errorBuilder: (_, _, _) => broken,
        ),
      );
    }
    return BlurVeil(
      child: Image.network(
        s.thumb,
        fit: BoxFit.cover,
        width: 100,
        height: 134,
        cacheWidth: 200,
        headers: const {'User-Agent': artUserAgent},
        errorBuilder: (_, _, _) => broken,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nothing = _looking == null && _found.every((f) => f.shots.isEmpty);
    return AlertDialog(
      title: Text(
        tr('找官方立绘 · {0}', [widget.name]),
        style: const TextStyle(fontSize: 16),
      ),
      content: SizedBox(
        width: 600,
        height: 460,
        child: ListView(
          children: [
            ..._found.map(_source),
            if (_looking case final s?)
              Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    tr('正在查 {0}', [artSourceName(s)]),
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
                ],
              ),
            if (nothing)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Center(
                  child: Text(
                    tr('没有找到官方立绘'),
                    style: TextStyle(fontSize: 13, color: PennaColors.slate500),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.describe != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: _toNl,
                onChanged: _busy == null
                    ? (v) => setState(() => _toNl = v ?? false)
                    : null,
              ),
              Text(tr('转成描述存进用户自定义'), style: const TextStyle(fontSize: 12.5)),
            ],
          ),
        if (_busy case final b?)
          Text(b, style: TextStyle(fontSize: 12, color: PennaColors.slate500)),
        TextButton(
          onPressed: _busy == null ? () => Navigator.of(context).pop() : null,
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: _picked == null || _busy != null ? null : _use,
          child: Text(tr('用这张')),
        ),
      ],
    );
  }
}

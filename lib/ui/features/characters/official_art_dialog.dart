import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img show findDecoderForData;

import '../../../core/harness/attachment.dart';
import '../../../core/harness/characters/character_card_prompt.dart';
import '../../../core/harness/characters/character_dict.dart';
import '../../../core/harness/characters/official_art.dart';
import '../../../core/harness/providers/llm_http.dart' show LlmException;
import '../../../data/models/app_config.dart';
import '../../../data/services/character_store.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_art_card.dart' show artSourceName;

/// 看图写描述:原图、类型、角色名、作品、第几种侧重 → 英文描述
/// (`StudioCharacterArt.describeCharacterArt`)。
typedef DescribeArt = Future<String> Function(
  Uint8List bytes,
  String mime,
  String name,
  String series, [
  int variant,
]);

/// 挑好的立绘:存进角色库的图、转好的描述(没转是 null)、转描述没成的原因。
typedef ArtPick = ({CharacterImage image, String? custom, String? problem});

/// 立绘超过这么大才问要不要压缩,不然原图直接存(2026-12-11 用户要求)。
const artAskBytes = 15 * 1024 * 1024;

/// 超过 [artAskBytes] 时问一句:压缩(尺寸不变转 WebP)还是存原图。关掉弹窗是 null。
/// 找立绘、添加角色上传的图都走这里;[onCompress] 在开始压缩时调。
Future<CharacterImage?> sizedArt(
  BuildContext context,
  CharacterImage image, {
  VoidCallback? onCompress,
}) async {
  if (image.bytes.length <= artAskBytes) return image;
  final mb = (image.bytes.length / 1024 / 1024).toStringAsFixed(1);
  final small = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('图片有 {0} MB', [mb]), style: const TextStyle(fontSize: 16)),
      content: Text(tr('压缩后再存?'), style: const TextStyle(fontSize: 13)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('存原图')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('压缩')),
        ),
      ],
    ),
  );
  if (small == null || !context.mounted) return null;
  if (!small) return image;
  onCompress?.call();
  final webp = await toStoredWebP(Uint8List.fromList(image.bytes))
      .then<Uint8List?>((w) => w, onError: (Object _) => null);
  return webp == null || webp.length >= image.bytes.length
      ? image
      : (bytes: webp, ext: 'webp');
}

/// 同时写 [n] 版描述,每版换一个侧重;交回写成了的几版,一版都没成时 [why] 是第一版的原因。
Future<({List<String> texts, String? why})> describeArtVersions(
  DescribeArt describe,
  Uint8List bytes,
  String mime,
  String name,
  String series,
  int n,
) async {
  final done = await Future.wait([
    for (var v = 0; v < n; v++)
      describe(bytes, mime, name, series, v).then(
        (t) => (text: t.trim(), why: t.trim().isEmpty ? tr('模型没有返回内容') : null),
        onError: (Object e) =>
            (text: '', why: e is LlmException ? e.message : '${e.runtimeType}'),
      ),
  ]);
  return (
    texts: [
      for (final d in done)
        if (d.text.isNotEmpty) d.text,
    ],
    why: done.first.why,
  );
}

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

  /// 写了几版描述时让用户挑(2026-12-10 用户要求,设置里「描述写几版」):几段描述、挑中的第几段、
  /// 下好的图。只写一版时是 null,直接存。
  List<String>? _variants;
  var _chosen = 0;
  CharacterImage? _image;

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
    } // 没下成的过一会再要一次。
    for (final s in shots.where((s) => _broken.contains(s.thumb)).toList()) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) return;
      try {
        final bytes = await _art.download(s.thumb);
        if (!mounted) return;
        setState(() {
          _broken.remove(s.thumb);
          _thumbs[s.thumb] = bytes;
        });
      } on Object {
        // 还是不行就留着坏图标;点「用这张」时还会再试原图。
      }
    }
  }

  /// 查一个来源:候选图和没查成的原因。
  Future<(List<ArtShot>, String?)> _from(String source) async {
    final tag = widget.tag, zh = widget.zhName;
    final key = widget.config.secrets[gelbooruKeyName] ?? '';
    final user = widget.config.secrets[gelbooruUserName] ?? '';
    // Danbooru 账号没通过、按匿名搜的:列上写一句,结果照样给。
    var danbooruAnon = false;
    try {
      final shots = switch (source) {
        artMoegirl when zh == null => null,
        artMoegirl => await _art.fromMoegirl(zh!),
        _ when tag == null => null,
        artGelbooru when key.isEmpty || user.isEmpty => const <ArtShot>[],
        artGelbooru => await _art.fromGelbooru(tag, key, user),
        _ =>
          await _art
              .fromDanbooru(
                tag,
                login: widget.config.secrets[danbooruUserName] ?? '',
                key: widget.config.secrets[danbooruKeyName] ?? '',
              )
              .then((r) {
                danbooruAnon = r.authFailed;
                return r.shots;
              }),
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
      if (danbooruAnon) {
        return (shots, tr('账号没通过(用户名或 Key 不对),按匿名搜'));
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
    final got = await _fetch(shot);
    if (!mounted) return;
    if (got == null) {
      setState(() => _busy = null);
      return showToast(context, tr('这张图下载不了,换一张试试'), warn: true);
    }
    final (:bytes, :ext, :mime) = got;
    final image = await _sized((bytes: bytes, ext: ext));
    if (!mounted) return;
    if (image == null) return setState(() => _busy = null);
    String? custom, problem;
    if (_toNl && widget.describe != null) {
      final n = widget.config.artVersions.clamp(1, characterCardVariants);
      setState(() => _busy = n == 1 ? tr('正在转成描述') : tr('正在写 {0} 版描述', [n]));
      final (texts: got, :why) = await describeArtVersions(
        widget.describe!,
        bytes,
        mime,
        widget.name,
        widget.series,
        n,
      );
      if (!mounted) return;
      if (got.length > 1) {
        return setState(() {
          _variants = got;
          _chosen = 0;
          _image = image;
          _busy = null;
        });
      }
      custom = got.firstOrNull;
      if (custom == null) problem = why;
    }
    _done(image, custom, problem);
  }

  Future<CharacterImage?> _sized(CharacterImage image) => sizedArt(
    context,
    image,
    onCompress: () => setState(() => _busy = tr('正在压缩')),
  );

  /// 下这张图(2026-12-10 用户反馈:原图下载不了就整张作废,可缩略图明明已经下到了):
  /// 原图不成就隔 2 秒、5 秒再试;还不成,萌百换服务器缩到 1200 宽的,最后用缩略图。
  /// 返回下到的字节、后缀和类型;都不成是 null。
  Future<({Uint8List bytes, String ext, String mime})?> _fetch(
    ArtShot s,
  ) async {
    final tries = [
      (url: s.full, wait: 0),
      (url: s.full, wait: 2),
      (url: s.full, wait: 5),
      if (s.source == artMoegirl) (url: '${s.full}?width=1200', wait: 2),
      (url: s.thumb, wait: 1),
    ];
    for (final (:url, :wait) in tries) {
      if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
      if (!mounted) return null;
      final bytes = url == s.thumb && _thumbs[url] != null
          ? _thumbs[url]!
          : await _art
                .download(url)
                .then<Uint8List?>((b) => b, onError: (Object _) => null);
      if (bytes == null) continue;
      // 只看文件头认不认得是图(下到的可能是报错网页),不整张解开。
      if (img.findDecoderForData(bytes) == null) continue;
      final dot = url.split('?').first.split('.').last.toLowerCase();
      final ext = imageMimes.containsKey(dot) ? dot : 'png';
      return (bytes: bytes, ext: ext, mime: imageMimes[ext]!);
    }
    return null;
  }

  void _done(CharacterImage image, String? custom, String? problem) =>
      Navigator.of(context).pop((
        image: image,
        custom: custom == null || custom.isEmpty ? null : custom,
        problem: problem,
      ));

  /// 挑描述的那一页:每版一张卡片,点哪张用哪张。
  List<Widget> _pickVariant(List<String> variants) => [
    Text(
      tr('写了 {0} 版描述,挑一段存进用户自定义', [variants.length]),
      style: TextStyle(fontSize: 12.5, color: PennaColors.slate500),
    ),
    const SizedBox(height: 8),
    for (final (i, text) in variants.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _chosen = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: i == _chosen ? PennaColors.primary : PennaColors.border,
                width: i == _chosen ? 2 : 1,
              ),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${tr('第 {0} 版', [i + 1])}  ',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.primary,
                    ),
                  ),
                  TextSpan(
                    text: text,
                    style: monoStyle.copyWith(fontSize: 12, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
  ];

  /// 开着的来源,按查的先后;一个来源一列,横着排(2026-12-10 用户要求)。
  List<String> get _sources => [
    for (final s in artSources)
      if (widget.config.artSources.contains(s)) s,
  ];

  static const _tileW = 120.0, _tileH = 160.0, _gap = 8.0;

  /// 一列几张:来源越多每列越窄,整个窗口差不多一样宽。
  int get _perRow => switch (_sources.length) {
    1 => 4,
    2 => 3,
    _ => 2,
  };

  double get _columnWidth => _perRow * _tileW + (_perRow - 1) * _gap;

  /// 一个来源一列:标题一行(张数),下面是能上下滚的缩略图,查不到时写原因。
  Widget _column(String source) {
    final f = _found.where((f) => f.source == source).firstOrNull;
    final muted = TextStyle(fontSize: 11.5, color: PennaColors.slate500);
    final Widget body;
    if (f == null) {
      body = _looking == source
          ? const Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : const SizedBox.shrink();
    } else if (f.shots.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Text(
          f.note ?? tr('没有'),
          textAlign: TextAlign.center,
          style: muted,
        ),
      );
    } else {
      body = SingleChildScrollView(
        child: Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [for (final s in f.shots) _tile(s)],
        ),
      );
    }
    return SizedBox(
      width: _columnWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: artSourceName(source),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              children: [
                if (f != null && f.shots.isNotEmpty)
                  TextSpan(
                    text: '  ${tr('{0} 张', [f.shots.length])}',
                    style: muted,
                  ),
              ],
            ),
          ),
          if (f?.note case final note? when f!.shots.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                note,
                style: muted.copyWith(color: PennaColors.amber),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _tile(ArtShot s) {
    final on = identical(s, _picked);
    return GestureDetector(
      onTap: _busy == null ? () => setState(() => _picked = s) : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: _tileW,
          height: _tileH,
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
          width: _tileW - 4,
          height: _tileH - 4,
          cacheWidth: 240,
          errorBuilder: (_, _, _) => broken,
        ),
      );
    }
    return BlurVeil(
      child: Image.network(
        s.thumb,
        fit: BoxFit.cover,
        width: _tileW - 4,
        height: _tileH - 4,
        cacheWidth: 240,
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
        width: _sources.length < 2
            ? 4 * _tileW + 3 * _gap
            : _sources.length * _columnWidth + (_sources.length - 1) * 33,
        height: 480,
        child: switch (_variants) {
          final v? => ListView(children: _pickVariant(v)),
          _ => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (nothing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    tr('没有找到官方立绘'),
                    style: TextStyle(fontSize: 13, color: PennaColors.slate500),
                  ),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, s) in _sources.indexed) ...[
                      if (i > 0)
                        VerticalDivider(width: 33, color: PennaColors.border),
                      _column(s),
                    ],
                  ],
                ),
              ),
            ],
          ),
        },
      ),
      actions: [
        if (widget.describe != null && _variants == null)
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
        if (_variants case final v?)
          FilledButton(
            onPressed: () => _done(_image!, v[_chosen], null),
            child: Text(tr('用这段')),
          )
        else
          FilledButton(
            onPressed: _picked == null || _busy != null ? null : _use,
            child: Text(tr('用这张')),
          ),
      ],
    );
  }
}

final _han = RegExp(r'[\u4e00-\u9fff]');
final _kana = RegExp(r'[\u3040-\u30ff]');

/// 能当 booru tag 的名字:只有英文字母、数字和几个符号。
final _latin = RegExp(r"^[A-Za-z][A-Za-z0-9 _().'\-:]*$");

/// 对话里 Agent 写的名字 [name] 对上的角色:先找「我的」(名字或别名一字不差),
/// 再找内置的第一个;都没有是 null。
({CharacterCard? card, CharacterHit? hit})? findArtTarget(
  String name,
  CharacterStore? store,
  CharacterDict? dict,
) {
  final key = name.trim().toLowerCase();
  final mine = store?.find(name) ?? const <CharacterCard>[];
  final card = mine
      .where(
        (c) =>
            c.name.trim().toLowerCase() == key ||
            c.tag == key ||
            CharacterStore.aliasesOf(c).any((a) => a.toLowerCase() == key),
      )
      .firstOrNull;
  if (card != null) return (card: card, hit: null);
  final hit = dict?.search(name, limit: 1).firstOrNull;
  if (hit != null) return (card: null, hit: hit);
  return mine.isEmpty ? null : (card: mine.first, hit: null);
}

/// 找官方立绘(2026-12-10 用户要求):角色库卡片上的按钮、对话里 Agent 发起的卡片都走这里。
/// 「我的」[card] 换上挑的图;内置的 [hit] 存进「我的」里挂着它的那一条(没有就新建一条,
/// 特征照内置的),转好的描述写进「用户自定义」。存上了返回 true。
Future<bool> findOfficialArt(
  BuildContext context, {
  required CharacterStore store,
  required ConfigService config,
  DescribeArt? describe,
  CharacterCard? card,
  CharacterHit? hit,
}) async {
  if (card == null && hit == null) return false;
  final name = card?.name ?? hit!.name;
  final names = [
    name,
    for (final a in (card?.alias ?? hit!.alias).split(RegExp('[,，、]')))
      if (a.trim().isNotEmpty) a.trim(),
  ];
  final tag = card == null
      ? hit!.name
      : card.tag.isNotEmpty
      ? card.tag
      : names.where(_latin.hasMatch).firstOrNull;
  final picked = await showOfficialArt(
    context,
    name: name,
    series: card?.ip ?? hit!.series,
    config: config.config,
    zhName: names
        .where((n) => _han.hasMatch(n) && !_kana.hasMatch(n))
        .firstOrNull,
    tag: tag,
    describe: describe,
  );
  if (picked == null || !context.mounted) return false;
  final image = picked.image;
  final key = name.trim().toLowerCase();
  final mine =
      card ??
      store.cards.where((c) => c.tag == hit!.name).firstOrNull ??
      store.cards.where((c) => c.name.trim().toLowerCase() == key).firstOrNull;
  final saved = mine != null
      ? store.put(
          id: mine.id,
          name: mine.name,
          prompt: mine.prompt,
          tag: hit?.name,
          custom: picked.custom,
          image: image,
        )
      : store.put(
          name: hit!.name,
          prompt: [
            characterTrigger(hit),
            hit.looks,
          ].where((s) => s.isNotEmpty).join(', '),
          ip: hit.series,
          alias: hit.alias,
          clothing: hit.outfit,
          tag: hit.name,
          custom: picked.custom,
          image: image,
        );
  if (!context.mounted) return saved != null;
  if (saved == null) {
    showToast(context, tr('保存失败'), warn: true);
    return false;
  }
  if (picked.problem case final p?) {
    showToast(context, tr('图已存好,描述没转成:{0}', [p]), warn: true);
  } else {
    showToast(
      context,
      picked.custom == null ? tr('已存进角色库') : tr('已存进角色库,描述写进了用户自定义'),
    );
  }
  return true;
}

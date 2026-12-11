part of 'plugin_host.dart';

const _saveImagesKey = '@saveImages';

/// 出图插件出图时用的几样:交给插件的缩略图、队列里显示的预计时间。
extension PluginHostBackend on PluginHost {
  /// 出图插件的原图存不存进 Penna_Image(插件卡片上的「出图存到本地」,默认存;
  /// 2026-12-11 用户要求同「云端出图存到本地」那样能在设置里管)。
  bool savesImages(InstalledPlugin p) =>
      _cfg.pluginValues[p.id]?[_saveImagesKey] != false;

  void setSavesImages(InstalledPlugin p, bool on) {
    final values = {..._cfg.pluginValues};
    values[p.id] = Map.unmodifiable({...?values[p.id], _saveImagesKey: on});
    config.update(_cfg.copyWith(pluginValues: Map.unmodifiable(values)));
  }

  /// 读回插件交来的图([paths] 是它回的 images)。插件出的原图本来只在它自己的数据文件夹里,
  /// 用户找不到、档案库也看不到:存进「Penna_Image\<系列名或 yy_mm_dd>_<插件名>」,
  /// 和云端 ComfyUI 的原图放一处(档案库「图片」能看),文件夹带插件名的后缀分得清是谁出的。
  /// 卡片上关了「出图存到本地」就留在插件那边。
  Future<List<ComfyImage>> _keepOriginals(
    InstalledPlugin p,
    Object? paths,
    String? folder,
    String prompt,
  ) async {
    final images = <ComfyImage>[];
    final keep = savesImages(p);
    final root =
        await (originalsRoot?.call() ?? cloudImageDir(_cfg.comfy.cloudDir));
    final own = '${dataDirOf(p).path}${Platform.pathSeparator}';
    final suffix = p.manifest.backend?.nameIn('en') ?? p.id;
    final now = DateTime.now();
    for (final path in paths is List ? paths : const []) {
      final file = File('$path');
      if (!file.existsSync()) continue;
      final name = file.uri.pathSegments.last;
      final bytes = await file.readAsBytes();
      images.add((name: name, bytes: bytes));
      if (!keep) continue;
      try {
        saveCloudCopy(
          root,
          name,
          bytes,
          now,
          folder: folder,
          prompt: prompt,
          suffix: suffix,
        );
        // 存好了,插件数据文件夹里那份就不留了(别处的文件不碰)。
        if (file.absolute.path.startsWith(own)) file.deleteSync();
      } on FileSystemException catch (e) {
        // 没存上:插件那份还在,这张图照常显示。
        _writeLog(p, 'Penna_Image: ${e.message}');
      }
    }
    return images;
  }

  /// 设置里每张图(`image` 项、`list` 里的图)的缩略图:长边 256 的 WebP data URL,键是原图路径
  /// (规范 hook_generate 的 `thumbs`;网站上传参考图要带一张小图这类)。读不了的不给。
  Future<Map<String, String>> _thumbsOf(
    InstalledPlugin p,
    Map<String, Object?> values,
  ) async {
    final paths = <String>{};
    for (final f in p.manifest.settings) {
      final v = values[f.key];
      if (f.type == 'image' && v is String && v.trim().isNotEmpty) paths.add(v);
      final image = f.fields.where((x) => x.type == 'image').firstOrNull;
      if (f.type != 'list' || image == null || v is! List) continue;
      for (final x in v) {
        if (x is Map && x['_on'] != false && x[image.key] is String) {
          final path = x[image.key] as String;
          if (path.trim().isNotEmpty) paths.add(path);
        }
      }
    }
    final out = <String, String>{};
    for (final path in paths) {
      try {
        final file = File(path);
        final changed = file.lastModifiedSync();
        final kept = _thumbs[path];
        if (kept != null && kept.changed == changed) {
          out[path] = kept.url;
          continue;
        }
        final webp = await toThumbWebP(await file.readAsBytes());
        if (webp == null) continue;
        final url = 'data:image/webp;base64,${base64Encode(webp)}';
        _thumbs[path] = (changed: changed, url: url);
        out[path] = url;
      } on FileSystemException {
        // 图没了:插件自己会报「读不了这张图」。
      }
    }
    return out;
  }

  /// 自己一条队列的插件那一单大约还要多久:插件在状态里交的 `eta` 减去问过之后过的时间。
  /// 不知道是 null。
  Duration? laneEta(String lane) {
    final status = _status[lane];
    final eta = status?.eta;
    if (status == null || eta == null) return null;
    final left = eta - DateTime.now().difference(status.at);
    return left.isNegative ? Duration.zero : left;
  }
}

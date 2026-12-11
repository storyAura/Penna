part of 'plugin_host.dart';

/// 出图插件出图时用的几样:交给插件的缩略图、队列里显示的预计时间。
extension PluginHostBackend on PluginHost {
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

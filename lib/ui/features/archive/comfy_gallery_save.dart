part of 'comfy_gallery.dart';

/// [dir] 里不重名的路径:撞了在名字后面加 (1)、(2)…
String _freePath(Directory dir, String name) {
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var path = '${dir.path}${Platform.pathSeparator}$name';
  for (var n = 1; File(path).existsSync(); n++) {
    path = '${dir.path}${Platform.pathSeparator}$stem ($n)$ext';
  }
  return path;
}

/// 存进「下载」文件夹(2026-11-23 用户要求):一张直接存图,几张打成一个 zip
/// (里面按子文件夹放,同名的不会互相盖掉)。[read] 取一张的原图;[onStep] 报取到第几张。
/// 返回存好的路径。
Future<String> saveShots(
  List<ComfyShot> shots,
  Future<Uint8List> Function(ComfyShot) read, {
  void Function(int done)? onStep,
}) async {
  final dir = await downloadsDir();
  await dir.create(recursive: true);
  if (shots.length == 1) {
    final path = _freePath(dir, '${shots.single.file['filename']}');
    await File(path).writeAsBytes(await read(shots.single), flush: true);
    return path;
  }
  final zip = Archive();
  for (final (i, s) in shots.indexed) {
    final folder = shotFolder(s);
    final name = '${folder.isEmpty ? '' : '$folder/'}${s.file['filename']}';
    zip.addFile(ArchiveFile.typedData(name, await read(s)));
    onStep?.call(i + 1);
  }
  final stamp = DateTime.now();
  String two(int n) => '$n'.padLeft(2, '0');
  final path = _freePath(
    dir,
    'Penna-${stamp.year}${two(stamp.month)}${two(stamp.day)}'
    '-${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}.zip',
  );
  await File(path).writeAsBytes(ZipEncoder().encodeBytes(zip), flush: true);
  return path;
}

/// 下载前看云端的图是不是已经存在电脑上了。
extension _SavedCheck on _ComfyGalleryState {
  /// 云端的图里「云端出图存到本地」已经存过的先提醒(2026-11-29 用户要求):
  /// 打开存的位置、只下没存过的、照样全下。返回要下的,空的是不下了。
  Future<List<ComfyShot>> _skipSaved(List<ComfyShot> shots) async {
    final cloud = [
      for (final s in shots)
        if (s.path == null) s,
    ];
    if (cloud.isEmpty) return shots;
    final Map<String, List<File>> saved;
    try {
      saved = await cloudCopies(
        await cloudImageDir(runner.config.config.comfy.cloudDir),
      );
    } on FileSystemException {
      return shots;
    }
    final have = <ComfyShot, File>{
      for (final s in cloud)
        s: ?cloudCopyOf(saved, '${s.file['filename']}', s.time),
    };
    if (have.isEmpty || !mounted) return shots;
    final rest = [
      for (final s in shots)
        if (!have.containsKey(s)) s,
    ];
    final pick = await _askSaved(
      shots.length,
      rest.length,
      have.values.toList(),
    );
    return switch (pick) {
      'all' => shots,
      'rest' => rest,
      _ => const [],
    };
  }

  /// 「已经存到电脑上了」:返回 all / rest,别的是不下了。
  Future<String?> _askSaved(int total, int rest, List<File> have) async {
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('已经存到电脑上了'), style: const TextStyle(fontSize: 16)),
        content: SelectableText(
          total == 1
              ? have.first.path
              : tr('{0} 张里有 {1} 张已经存过,在:\n{2}', [
                  total,
                  have.length,
                  {for (final f in have) f.parent.path}.join('\n'),
                ]),
          style: const TextStyle(fontSize: 13),
          contextMenuBuilder: pennaTextMenu,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          if (Platform.isWindows)
            TextButton(
              onPressed: () => Navigator.pop(context, 'open'),
              child: Text(tr('在文件夹中显示')),
            ),
          if (rest > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, 'rest'),
              child: Text(tr('只下没存过的({0})', [rest])),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'all'),
            child: Text(total == 1 ? tr('仍然下载') : tr('全部下载')),
          ),
        ],
      ),
    );
    if (pick == 'open') {
      unawaited(Process.run('explorer', ['/select,', have.first.path]));
    }
    return pick;
  }
}

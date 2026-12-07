part of 'comfy_gallery.dart';

/// 图存在哪:输出文件夹的选法、存在本机的 Penna_Image(列出、打开、换位置)。
extension _Dirs on _ComfyGalleryState {
  /// 读存在本机的 Penna_Image:只列硬盘上的,不问 ComfyUI(它没开也看得到)。
  Future<void> _loadSaved(int run) async {
    final dir = await cloudImageDir(runner.config.config.comfy.cloudDir);
    var files = const <ComfyShot>[];
    String? error;
    try {
      // 这里的图没有出图历史,提示词记在各文件夹的小文件里。
      final prompts = <String, Map<String, String>>{};
      files = [
        for (final s in await listOutputFolder(dir))
          if (s.path case final path?)
            (
              id: s.id,
              file: s.file,
              prompt:
                  (prompts[File(path).parent.path] ??= readPromptIndex(
                    File(path).parent.path,
                  ))['${s.file['filename']}'] ??
                  '',
              time: s.time,
              path: s.path,
            )
          else
            s,
      ];
    } on FileSystemException catch (e) {
      error = tr('输出文件夹读不了:{0}', [e.message]);
    }
    if (!mounted || run != _run) return;
    _redraw(() {
      _loading = false;
      _dir = dir;
      _shots = files;
      _error = error;
    });
  }

  Widget _iconButton(IconData icon, String tip, VoidCallback? onTap) => Tooltip(
    message: tip,
    child: InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 18, color: PennaColors.slate500),
      ),
    ),
  );

  void _openDir() {
    final dir = _dir;
    if (dir == null) return;
    Directory(dir).createSync(recursive: true);
    Process.run(Platform.isWindows ? 'explorer' : 'xdg-open', [dir]);
  }

  /// 换 Penna_Image 的位置(和设置页里那个是同一项):选一个文件夹,已有的图一起搬过去。
  Future<void> _moveSaved() async {
    final picked = await getDirectoryPath(confirmButtonText: tr('选择'));
    if (picked == null || !mounted) return;
    final config = runner.config;
    final comfy = config.config.comfy;
    _redraw(() => _moving = true);
    try {
      final moved = await moveCloudImages(
        await cloudImageDir(comfy.cloudDir),
        await cloudImageDir(picked),
      );
      config.update(
        config.config.copyWith(comfy: comfy.copyWith(cloudDir: picked)),
      );
      if (mounted) showToast(context, tr('已换位置,搬过去 {0} 张图', [moved]));
    } on FileSystemException catch (e) {
      if (mounted) showToast(context, tr('没搬完:{0}', [e.message]), warn: true);
    } finally {
      if (mounted) _redraw(() => _moving = false);
    }
    await _load();
  }

  /// 选一个输出文件夹记进设置(按眼前这台);[reset] 时去掉,回到自动找。
  Future<void> _pickDir({bool reset = false}) async {
    final config = runner.config;
    final comfy = config.config.comfy;
    String? path;
    if (!reset) {
      path = await getDirectoryPath(
        initialDirectory: _dir,
        confirmButtonText: tr('选择'),
      );
      if (path == null) return;
    }
    final dirs = {...comfy.outputDirs}..remove(_server.id);
    if (path != null) dirs[_server.id] = path;
    config.update(
      config.config.copyWith(comfy: comfy.copyWith(outputDirs: dirs)),
    );
    _redraw(() {
      _folder = null;
      _limit = _page;
    });
    await _load();
  }

  /// 输出文件夹:选一个,或回到自动找(选过时)。
  Widget _dirButton() {
    final comfy = runner.config.config.comfy;
    final picked = comfy.outputDirs.containsKey(_server.id);
    return PopupMenuButton<bool>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: _dir == null ? tr('选择输出文件夹') : tr('输出文件夹:{0}', [_dir]),
      position: PopupMenuPosition.under,
      onSelected: (reset) => _pickDir(reset: reset),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: false,
          height: 34,
          child: Text(tr('选择输出文件夹…'), style: const TextStyle(fontSize: 12.5)),
        ),
        if (picked)
          PopupMenuItem(
            value: true,
            height: 34,
            child: Text(tr('自动查找'), style: const TextStyle(fontSize: 12.5)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          Icons.drive_folder_upload_outlined,
          size: 18,
          color: PennaColors.slate500,
        ),
      ),
    );
  }
}

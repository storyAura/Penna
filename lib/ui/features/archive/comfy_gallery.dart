import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/comfyui.dart';
import '../../../data/models/app_config.dart' show ComfyServer, isLocalComfy;
import '../../../data/services/comfy_images.dart';
import '../../../l10n/l10n.dart';
import '../../core/gallery.dart';
import '../../core/motion.dart';
import '../../core/smooth_scroll.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../plugins/plugin_api.dart' show activePlugins;
import '../settings/settings_sections.dart';
import '../studio/image_viewer.dart';
import '../studio/studio_view_model.dart';

part 'comfy_gallery_save.dart';
part 'comfy_gallery_tiles.dart';

const _tileWidth = 200.0;
const _gap = 10.0;

/// 一次最多读多少单(每单可能出好几张)。
const _maxRuns = 300;

/// 一次显示多少张,「显示更多」再加这么多。
const _page = 300;

/// 文件夹下拉里「全部」的值(文件夹名不会是它)。
const _allFolders = '\u0000';

/// 来源下拉里「存在本机的图」的值(ComfyUI 那几台的 id 不会是它)。
const _savedId = '\u0000saved';

/// 那一项显示的名字:就是文件夹的名字,设置里、资源管理器里都叫这个。
const _savedName = 'Penna_Image';

/// 档案库的「图片」分区:读 ComfyUI 的输出文件夹,再用出图历史(`/history`)补上提示词和时刻,
/// 在 ComfyUI 里跑的也算。本机的 ComfyUI 直接读硬盘(连子文件夹,照启动参数找文件夹,
/// 也能手动选;2026-11-09 用户要求);云端的带 `--enable-assets` 启动时用素材接口连子文件夹列,
/// 没开就只能用 `/internal/files/output` 列最外层(子文件夹里的只有出图历史记着的)。
/// 能多选,存进「下载」文件夹:一张存图,几张打成 zip(2026-11-23 用户要求)。
/// 能按文件夹筛(output 最外层单独一项);点开看原图;右键复制图片、复制当时的提示词、放回成稿。
// ponytail: 云端没开素材接口时读不到子文件夹,历史没记着的也没有时刻(归在「更早」);
// 硬盘上一次最多列 2 万张(新改的在前),界面一次显示 300 张。
String _mimeOf(String name) =>
    imageMimes[name.substring(name.lastIndexOf('.') + 1).toLowerCase()] ??
    'image/png';

class ComfyGallery extends StatefulWidget {
  const ComfyGallery({super.key, required this.vm, required this.onOpenStudio});

  final StudioViewModel vm;

  /// 放回成稿之后回到工作台。
  final VoidCallback onOpenStudio;

  @override
  State<ComfyGallery> createState() => _ComfyGalleryState();
}

class _ComfyGalleryState extends State<ComfyGallery> {
  List<ComfyShot>? _shots;
  String? _error;
  bool _loading = false;

  /// 读的是硬盘上的哪个输出文件夹;读不了硬盘时是 null。
  String? _dir;

  /// 只看哪个文件夹(`''` 是 output 最外层);null 是全部。
  String? _folder;

  /// 眼前最多显示几张。
  int _limit = _page;

  /// 正在打开大图的那张(打开要读原图,大图慢一点,先转个圈)。
  ComfyShot? _opening;

  /// 上次读的时候 Penna 出过几张:又出了新的就重读。
  int _seen = 0;

  /// 大缩略图还是列表(2026-11-08 用户要求两种看法)。
  bool _grid = true;

  /// 收起来的日子(`dayKey`)。
  final _collapsed = <String>{};

  /// 多选时选中的(见 [_keyOf]);null 是没在多选。
  Set<String>? _picked;

  /// 正在存进「下载」文件夹:取到第几张了;没在存是 null。
  int? _saving;

  String _keyOf(ComfyShot s) =>
      '${s.file['type']}/${shotFolder(s)}/${s.file['filename']}';

  ComfyRunner get runner => widget.vm.comfy;

  /// 看的是哪一台(2026-11-29 用户要求能切换后端);null 是跟着出图用的那台。
  String? _serverId;

  ComfyServer get _server {
    final comfy = runner.config.config.comfy;
    return comfy.servers.where((s) => s.id == _serverId).firstOrNull ??
        comfy.server;
  }

  ComfyClient get _client => runner.clientOf(_server);

  /// 看的是不是存在本机的 Penna_Image(出图插件的原图、云端另存的原图),不是哪台 ComfyUI。
  /// 没挑过时:正在用插件出图就看它。
  bool get _saved =>
      _serverId == _savedId ||
      (_serverId == null && runner.config.config.imageBackend.isNotEmpty);

  /// 眼前看的是哪儿:换了就重读。
  String get _source => _saved ? _savedId : _server.url;

  /// 眼前列着的图是从哪个地址读的;换了一台(或改了地址)就重读。
  String? _loadedUrl;

  /// 每读一次加一:读到一半换了一台,之前那次的结果不要。
  int _run = 0;

  @override
  void initState() {
    super.initState();
    runner.addListener(_onRunner);
    unawaited(_load());
  }

  @override
  void dispose() {
    runner.removeListener(_onRunner);
    super.dispose();
  }

  void _onRunner() {
    if (_source != _loadedUrl) return _switched();
    if (runner.images.length != _seen) unawaited(_load());
  }

  /// 输出文件夹:设置里选过的;没选过时本机的 ComfyUI 照启动参数找。找不到是 null。
  Future<String?> _outputDir() async {
    final comfy = runner.config.config.comfy;
    final picked = comfy.outputDirs[_server.id];
    if (picked != null) return picked;
    // 本机的 ComfyUI 才能直接读硬盘上的输出文件夹。
    if (!isLocalComfy(_server.url)) return null;
    try {
      final dir = await _client.outputDir();
      return dir != null && Directory(dir).existsSync() ? dir : null;
    } on Object {
      return null;
    }
  }

  /// 换了一台:先清掉上一台的,从头读。
  void _switched() {
    setState(() {
      _shots = null;
      _error = null;
      _dir = null;
      _folder = null;
      _limit = _page;
      _picked = null;
      _loading = false;
    });
    unawaited(_load());
  }

  /// 换看哪一台的下拉,只有一台时不显示。出图用的那台不跟着换。
  Widget _servers() => PopupMenuButton<String>(
    popUpAnimationStyle: Motion.menu(context),
    tooltip: tr('看哪台 ComfyUI 的图'),
    position: PopupMenuPosition.under,
    enabled: _saving == null,
    onSelected: (id) {
      if (id == (_saved ? _savedId : _server.id)) return;
      _serverId = id;
      _switched();
    },
    itemBuilder: (_) => [
      for (final s in runner.config.config.comfy.servers)
        CheckedPopupMenuItem(
          value: s.id,
          checked: !_saved && s.id == _server.id,
          height: 34,
          child: Text(tr(s.name), style: const TextStyle(fontSize: 12.5)),
        ),
      CheckedPopupMenuItem(
        value: _savedId,
        checked: _saved,
        height: 34,
        child: Text(_savedName, style: const TextStyle(fontSize: 12.5)),
      ),
    ],
    child: PennaChip(
      label: '${_saved ? _savedName : tr(_server.name)} ▾',
      selected: true,
      onTap: null,
    ),
  );

  Future<void> _load() async {
    if (_loading) return;
    final run = ++_run;
    _loadedUrl = _source;
    setState(() => _loading = true);
    _seen = runner.images.length;
    if (_saved) return _loadSaved(run);
    final client = _client;
    var history = const <ComfyShot>[];
    String? error;
    try {
      history = await client.history(max: _maxRuns);
    } on ComfyException catch (e) {
      error = e.message;
    } on Object catch (e) {
      error = tr('读取失败({0})', [e.runtimeType]);
    }
    if (!mounted || run != _run) return;
    final dir = await _outputDir();
    var files = const <ComfyShot>[];
    try {
      if (dir != null) {
        files = await listOutputFolder(dir);
      } else if (error == null) {
        // 开了素材接口的连子文件夹列;老版本没有列文件的接口:那就只有历史里的。
        files =
            await client.outputAssets() ??
            shotsOfFiles(
              await client.outputFiles().catchError(
                (Object _) => const <Map<String, Object?>>[],
              ),
            );
      }
    } on FileSystemException catch (e) {
      error ??= tr('输出文件夹读不了:{0}', [e.message]);
    }
    if (!mounted || run != _run) return;
    final shots = mergeShots(history, files);
    setState(() {
      _loading = false;
      _dir = dir;
      // ComfyUI 没开、硬盘上也没读到时才只报错。
      _shots = shots.isEmpty && error != null ? _shots : shots;
      _error = error;
    });
  }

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
    setState(() {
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

  /// 正在把 Penna_Image 搬去新位置。
  bool _moving = false;

  /// 换 Penna_Image 的位置(和设置页里那个是同一项):选一个文件夹,已有的图一起搬过去。
  Future<void> _moveSaved() async {
    final picked = await getDirectoryPath(confirmButtonText: tr('选择'));
    if (picked == null || !mounted) return;
    final config = runner.config;
    final comfy = config.config.comfy;
    setState(() => _moving = true);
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
      if (mounted) setState(() => _moving = false);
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
    setState(() {
      _folder = null;
      _limit = _page;
    });
    await _load();
  }

  /// 原图,当成图片附件(看大图、复制都用它):硬盘上的直接读,别的从 ComfyUI 下载。
  Future<Attachment?> _full(ComfyShot shot) async {
    final name = '${shot.file['filename']}';
    final mime = _mimeOf(name);
    final path = shot.path;
    if (path != null) {
      if (File(path).existsSync()) {
        return Attachment.saved(name: name, file: path, mime: mime);
      }
      if (mounted) showToast(context, tr('这张图的文件不在了'), warn: true);
      return null;
    }
    try {
      final bytes = await _client.download(shot.file);
      return Attachment.image(name: name, mime: mime, bytes: bytes);
    } on ComfyException catch (e) {
      if (mounted) showToast(context, e.message, warn: true);
    } on Object catch (e) {
      if (mounted) {
        showToast(context, tr('读取失败({0})', [e.runtimeType]), warn: true);
      }
    }
    return null;
  }

  /// 大图里左右翻的:眼前这个文件夹里硬盘上的图。
  // ponytail: 云端的图要一张张下载,翻不了;只看点开的那张。
  List<Attachment> _album() => [
    for (final s in _shots ?? const <ComfyShot>[])
      if (s.path case final path?
          when _folder == null || shotFolder(s) == _folder)
        Attachment.saved(
          name: '${s.file['filename']}',
          file: path,
          mime: _mimeOf('${s.file['filename']}'),
        ),
  ];

  /// [shown]:从看清的缩略图点开的(「图片模糊」开着时大图不再糊一遍)。
  Future<void> _open(ComfyShot shot, {required bool shown}) async {
    if (_opening != null) return;
    setState(() => _opening = shot);
    final image = await _full(shot);
    if (!mounted) return;
    setState(() => _opening = null);
    if (image != null) {
      await showImageViewer(context, image, album: _album(), shown: shown);
    }
  }

  Future<void> _menu(ComfyShot shot, Offset at) async {
    final download = tr('下载'),
        copyPicture = tr('复制图片'),
        copyPrompt = tr('复制提示词'),
        restore = tr('放回成稿'),
        reveal = tr('在文件夹中显示'),
        delete = tr('删除');
    final path = shot.path;
    final picked = await popMenu(context, at, [
      download,
      copyPicture,
      if (shot.prompt.isNotEmpty) ...[copyPrompt, restore],
      if (path != null && Platform.isWindows) reveal,
      // 只在输出文件夹里、历史没记着的没法删(ComfyUI 没有删文件的接口)。
      if (shot.id.isNotEmpty) delete,
    ]);
    if (!mounted) return;
    if (picked == delete) return _delete(shot);
    if (picked == download) return _save([shot]);
    if (picked == reveal) {
      await Process.run('explorer', ['/select,', path!]);
    } else if (picked == copyPicture) {
      final image = await _full(shot);
      if (image == null) return;
      final problem = await copyImage(image);
      if (mounted) {
        showToast(context, problem ?? tr('已复制'), warn: problem != null);
      }
    } else if (picked == copyPrompt) {
      copyWithToast(context, shot.prompt, tr('已复制'));
    } else if (picked == restore) {
      final problem = widget.vm.restorePrompt((
        time: shot.time ?? DateTime.now(),
        text: shot.prompt,
      ), title: tr('档案库'));
      if (problem != null) return showToast(context, problem, warn: true);
      widget.onOpenStudio();
    }
  }

  /// 一张的原图:硬盘上的直接读,云端的下载。
  Future<Uint8List> _read(ComfyShot shot) async {
    final path = shot.path;
    return path != null
        ? await File(path).readAsBytes()
        : await _client.download(shot.file);
  }

  /// 存进「下载」文件夹:一张存图,几张打成 zip;存好退出多选。
  Future<void> _save(List<ComfyShot> shots) async {
    if (shots.isEmpty || _saving != null) return;
    shots = await _skipSaved(shots);
    if (shots.isEmpty || _saving != null || !mounted) return;
    setState(() => _saving = 0);
    String? problem, path;
    try {
      path = await saveShots(
        shots,
        _read,
        onStep: (n) {
          if (mounted) setState(() => _saving = n);
        },
      );
    } on ComfyException catch (e) {
      problem = e.message;
    } on FileSystemException catch (e) {
      problem = tr('没存上:{0}', [e.message]);
    } on Object catch (e) {
      problem = tr('没存上({0})', [e.runtimeType]);
    }
    if (!mounted) return;
    setState(() {
      _saving = null;
      if (problem == null) _picked = null;
    });
    if (problem != null) return showToast(context, problem, warn: true);
    showToast(context, tr('已存到 {0}', [path]));
    if (Platform.isWindows) {
      unawaited(Process.run('explorer', ['/select,', path!]));
    }
  }

  /// 多选时顶上那一排:选了几张、全选(眼前这个文件夹)、下载、退出。
  List<Widget> _pickBar(List<ComfyShot> visible) {
    final picked = _picked!;
    final chosen = [
      for (final s in visible)
        if (picked.contains(_keyOf(s))) s,
    ];
    final all = chosen.length == visible.length && visible.isNotEmpty;
    return [
      Text(
        _saving == null
            ? tr('已选 {0} 张', [chosen.length])
            : tr('正在打包 {0}/{1}', [_saving, chosen.length]),
        style: TextStyle(fontSize: 12, color: PennaColors.slate500),
      ),
      const SizedBox(width: 8),
      PennaButton(
        label: all ? tr('全不选') : tr('全选'),
        borderColor: PennaColors.border,
        onPressed: () => setState(
          () => _picked = all ? {} : {for (final s in visible) _keyOf(s)},
        ),
      ),
      const SizedBox(width: 6),
      PennaButton(
        label: tr('下载'),
        icon: Icons.download_outlined,
        foreground: PennaColors.primary,
        borderColor: PennaColors.border,
        onPressed: chosen.isEmpty || _saving != null
            ? null
            : () => _save(chosen),
      ),
      const SizedBox(width: 6),
      PennaButton(
        label: tr('取消'),
        borderColor: PennaColors.border,
        onPressed: _saving != null
            ? null
            : () => setState(() => _picked = null),
      ),
    ];
  }

  /// 从 ComfyUI 的历史里去掉这一单(同一单出的几张一起去掉),再重读。
  Future<void> _delete(ComfyShot shot) async {
    final same = _shots?.where((s) => s.id == shot.id).length ?? 1;
    if (!await confirmDelete(
      context,
      same > 1 ? tr('删除这一单的 {0} 张图?', [same]) : tr('删除这张图?'),
      tr('从 ComfyUI 的出图历史里去掉;ComfyUI 输出文件夹里的原图不会删。'),
    )) {
      return;
    }
    try {
      await _client.forget([shot.id]);
    } on ComfyException catch (e) {
      if (mounted) showToast(context, e.message, warn: true);
      return;
    }
    // 先从眼前去掉,不等重读。
    if (mounted) {
      setState(() => _shots = [...?_shots?.where((s) => s.id != shot.id)]);
    }
    await _load();
  }

  String _folderName(String? folder) => folder == null
      ? tr('全部文件夹')
      : folder.isEmpty
      ? tr('output 根目录')
      : folder;

  /// 按文件夹筛的下拉:全部、output 最外层、各个子文件夹,后面带张数。
  Widget _folders(List<ComfyShot> shots) {
    final counts = <String, int>{};
    for (final s in shots) {
      counts.update(shotFolder(s), (n) => n + 1, ifAbsent: () => 1);
    }
    final subs = counts.keys.where((f) => f.isNotEmpty).toList()..sort();
    PopupMenuItem<String> item(String? folder, int n) => CheckedPopupMenuItem(
      value: folder ?? _allFolders,
      checked: folder == _folder,
      height: 34,
      child: Text(
        '${_folderName(folder)}  ·  $n',
        style: const TextStyle(fontSize: 12.5),
      ),
    );
    return PopupMenuButton<String>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: tr('按文件夹看'),
      position: PopupMenuPosition.under,
      onSelected: (v) => setState(() {
        _folder = v == _allFolders ? null : v;
        _limit = _page;
      }),
      itemBuilder: (_) => [
        item(null, shots.length),
        item('', counts[''] ?? 0),
        for (final f in subs) item(f, counts[f]!),
      ],
      child: PennaChip(
        label: _folderName(_folder),
        selected: _folder != null,
        onTap: null,
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final shots = _shots;
    final note = TextStyle(fontSize: 12, color: PennaColors.slate400);
    final visible = shots == null || _folder == null
        ? shots
        : [
            for (final s in shots)
              if (shotFolder(s) == _folder) s,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              if (runner.config.config.comfy.servers.length > 1 ||
                  _saved ||
                  (activePlugins?.backends.isNotEmpty ?? false)) ...[
                _servers(),
                const SizedBox(width: 8),
              ],
              if (shots != null && shots.isNotEmpty) ...[
                _folders(shots),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  visible == null
                      ? ''
                      : [
                          tr('{0} 张 · 读自 {1}', [
                            visible.length,
                            _dir ?? _server.url,
                          ]),
                          if (!_saved && _error != null && shots!.isNotEmpty)
                            tr('出图历史读不了,没有提示词'),
                        ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: PennaColors.slate500),
                ),
              ),
              if (_picked != null && visible != null)
                ..._pickBar(visible)
              else ...[
                if (_dir != null)
                  _iconButton(
                    Icons.folder_open_outlined,
                    tr('打开文件夹'),
                    _openDir,
                  ),
                // Penna_Image 换位置是连图一起搬;ComfyUI 的是选它的输出文件夹。
                if (_saved)
                  _iconButton(
                    Icons.drive_file_move_outlined,
                    '${tr('更换位置')} · ${tr('已有的图一起搬过去')}',
                    _moving ? null : _moveSaved,
                  )
                else
                  _dirButton(),
                const SizedBox(width: 4),
                ViewSwitch(
                  grid: _grid,
                  onChanged: (g) => setState(() => _grid = g),
                ),
                const SizedBox(width: 6),
                PennaButton(
                  label: tr('多选'),
                  icon: Icons.checklist,
                  borderColor: PennaColors.border,
                  onPressed: visible == null || visible.isEmpty
                      ? null
                      : () => setState(() => _picked = {}),
                ),
                const SizedBox(width: 6),
                PennaButton(
                  label: tr('刷新'),
                  icon: Icons.refresh,
                  borderColor: PennaColors.border,
                  onPressed: _loading ? null : _load,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: switch ((visible, _error)) {
            (null, null) => const Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            (null, final error?) => Center(child: Text(error, style: note)),
            (final list?, _) when list.isEmpty => Center(
              child: Text(
                _saved ? tr('这里还没有图') : tr('ComfyUI 里还没有出过的图'),
                style: note,
              ),
            ),
            (final list?, _) => _days(list),
          },
        ),
      ],
    );
  }

  /// 按日子分组(新的在前),每组一个能点着收起、展开的标题;多了先显示 [_limit] 张。
  Widget _days(List<ComfyShot> all) {
    final shots = all.take(_limit).toList();
    final more = all.length - shots.length;
    final days = <String, List<ComfyShot>>{};
    for (final s in shots) {
      (days[dayKey(s.time)] ??= []).add(s);
    }
    return SmoothScroller(
      builder: (controller) => LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth - 32;
          final columns = (width / _tileWidth).floor().clamp(2, 8);
          final tile = ((width - _gap * (columns - 1)) / columns)
              .floorToDouble();
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              for (final MapEntry(key: day, value: list) in days.entries) ...[
                _DayHeader(
                  label: dayLabel(day),
                  count: list.length,
                  open: !_collapsed.contains(day),
                  onTap: () => setState(
                    () => _collapsed.contains(day)
                        ? _collapsed.remove(day)
                        : _collapsed.add(day),
                  ),
                ),
                if (!_collapsed.contains(day))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _grid
                        ? Wrap(
                            spacing: _gap,
                            runSpacing: _gap,
                            children: [
                              for (final s in list)
                                SizedBox(width: tile, child: _tile(s)),
                            ],
                          )
                        : Column(
                            children: [
                              for (final s in list)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: _tile(s, row: true),
                                ),
                            ],
                          ),
                  ),
              ],
              if (more > 0)
                Center(
                  child: PennaButton(
                    label: tr('显示更多(还有 {0} 张)', [more]),
                    icon: Icons.expand_more,
                    borderColor: PennaColors.border,
                    onPressed: () => setState(() => _limit += _page),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(ComfyShot s, {bool row = false}) {
    final tile = _Tile(
      shot: s,
      row: row,
      busy: s == _opening,
      url: _client.viewUrl(s.file, preview: true),
      headers: _client.headers,
      onOpen: (shown) => _open(s, shown: shown),
      onMenu: (at) => _menu(s, at),
    );
    final picked = _picked;
    if (picked == null) return tile;
    // 多选时点哪都是选中 / 取消,盖在图上面(模糊罩、点开大图都不理)。
    final on = picked.contains(_keyOf(s));
    return Stack(
      children: [
        tile,
        Positioned.fill(
          child: Material(
            color: on ? PennaColors.primary.withValues(alpha: 0.12) : null,
            type: on ? MaterialType.canvas : MaterialType.transparency,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(
                () => on ? picked.remove(_keyOf(s)) : picked.add(_keyOf(s)),
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(
                    on ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20,
                    color: on ? PennaColors.primary : Colors.white,
                    shadows: const [Shadow(blurRadius: 4)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

part of 'plugin_host.dart';

/// 插件包最大多少、解开最多多少、最多几个文件。
const _maxZip = 50 << 20;
const _maxUnpacked = 200 << 20;
const _maxFiles = 5000;

/// 导出时不打进去的:日志、Python 的缓存。
bool _skipOnExport(String path) =>
    path == 'plugin.log' ||
    path.split('/').any((p) => p == '__pycache__' || p == '.git');

/// 读好、核对过的插件包,等用户确认后再装。
class PluginPackage {
  const PluginPackage(this.manifest, this.files, this.installed, {this.source});

  /// 从 GitHub 取来的:来源地址,装好后记进设置,检查更新用;本地 zip 是 null。
  final String? source;

  final PluginManifest manifest;

  /// 包里的文件:相对插件根目录的路径 → 内容。
  final Map<String, List<int>> files;

  /// 已经装着的同一个插件(这次是更新);新装是 null。
  final InstalledPlugin? installed;

  /// 比装着的那版多要的权限;新装时是全部权限。
  Set<String> get newPermissions => installed == null
      ? manifest.permissions
      : manifest.permissions.difference(installed!.manifest.permissions);
}

/// 装插件时带进来的内容(卸载、更新时删掉它们)。
typedef _Contents = ({
  List<String> skills,
  List<String> presets,
  List<String> flows,
});

extension PluginInstall on PluginHost {
  File _contentsFile(String id) =>
      File('${root.path}${Platform.pathSeparator}.$id.contents.json');

  /// 读一个插件包并核对(规范第 1、2 节),还没动磁盘。不合规时抛 [PluginException]。
  Future<PluginPackage> inspect(File zip) async {
    if (await zip.length() > _maxZip) {
      throw PluginException(tr('插件包太大(上限 50 MB)'));
    }
    return inspectBytes(await zip.readAsBytes());
  }

  /// 从本机的一个文件夹装(2026-12-11 用户要求,复制一份装进去,和装 zip 一样):
  /// 文件夹里的文件打成内存里的 zip 再走 [inspectBytes];日志、缓存、.git 不带。
  Future<PluginPackage> inspectFolder(Directory dir) async {
    if (!File('${dir.path}${Platform.pathSeparator}plugin.json').existsSync()) {
      throw PluginException(tr('这个文件夹里没有 plugin.json'));
    }
    final zip = Archive();
    final base = dir.path.length + 1;
    var size = 0;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      final name = f.path.substring(base).replaceAll('\\', '/');
      if (_skipOnExport(name)) continue;
      size += f.lengthSync();
      if (size > _maxZip) throw PluginException(tr('插件包太大(上限 50 MB)'));
      zip.addFile(ArchiveFile.typedData(name, await f.readAsBytes()));
    }
    return inspectBytes(ZipEncoder().encodeBytes(zip));
  }

  /// 同 [inspect],读的是内存里的 zip。[folder] 是插件在 zip 里的哪个文件夹
  /// (GitHub 下来的整个仓库里的一个文件夹);空的是最外层或唯一的那个文件夹。
  Future<PluginPackage> inspectBytes(
    List<int> bytes, {
    String folder = '',
    String? source,
  }) async {
    if (bytes.length > _maxZip) {
      throw PluginException(tr('插件包太大(上限 50 MB)'));
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw PluginException(tr('不是有效的 ZIP 压缩包'));
    }
    final entries = <String, ArchiveFile>{};
    final seen = <String>{};
    var size = 0;
    for (final entry in archive.files) {
      if (!entry.isFile || entry.isSymbolicLink) continue;
      final path = safeZipPath(entry.name);
      if (path == null) throw PluginException(tr('压缩包里有不安全的路径,已拒绝安装'));
      if (path.isEmpty) continue;
      if (!seen.add(path.toLowerCase())) {
        throw PluginException(tr('压缩包里有重名的文件:{0}', [path]));
      }
      size += entry.size;
      if (size > _maxUnpacked || entries.length >= _maxFiles) {
        throw PluginException(tr('插件包解开后太大'));
      }
      entries[path] = entry;
    }
    // plugin.json 可以在最外层,也可以在唯一的一个文件夹里;给了 [folder] 就在那个文件夹里
    // (GitHub 的 zip 最外层还套着「仓库-分支」一层)。
    var prefix = '';
    final sub = folder.isEmpty ? '' : '/$folder/plugin.json';
    if (sub.isNotEmpty) {
      final hit = entries.keys
          .where((k) => k == sub.substring(1) || k.endsWith(sub))
          .firstOrNull;
      if (hit == null) throw PluginException(tr('压缩包里没有 plugin.json'));
      prefix = hit.substring(0, hit.length - 'plugin.json'.length);
    } else if (!entries.containsKey('plugin.json')) {
      final tops = {for (final p in entries.keys) p.split('/').first};
      if (tops.length == 1 &&
          entries.containsKey('${tops.first}/plugin.json')) {
        prefix = '${tops.first}/';
      } else {
        throw PluginException(tr('压缩包里没有 plugin.json'));
      }
    }
    final files = <String, List<int>>{
      for (final MapEntry(:key, :value) in entries.entries)
        if (key.startsWith(prefix)) key.substring(prefix.length): value.content,
    };
    final PluginManifest manifest;
    try {
      manifest = parseManifest(
        utf8.decode(files['plugin.json']!),
        pennaVersion: PluginHost._pennaVersion,
      );
    } on FormatException {
      throw PluginException(tr('plugin.json 不是 UTF-8 文本'));
    }
    for (final f in manifest.files) {
      final path = safeZipPath(f);
      if (path == null || path.isEmpty || !files.containsKey(path)) {
        throw PluginException(tr('清单里写的文件不在包里:{0}', [f]));
      }
    }
    for (final s in manifest.skills) {
      if (!s.toLowerCase().endsWith('.md')) {
        throw PluginException(tr('Skill 要是 .md 文件:{0}', [s]));
      }
    }
    for (final p in manifest.presets) {
      _presetFrom(manifest.id, p, files[safeZipPath(p)]!);
    }
    return PluginPackage(
      manifest,
      Map.unmodifiable(files),
      plugins.where((p) => p.id == manifest.id).firstOrNull,
      source: source,
    );
  }

  /// 装上(或更新)一个核对过的插件包,带进它的内容,打开并启动它。
  Future<void> install(PluginPackage pkg) async {
    final m = pkg.manifest;
    final sep = Platform.pathSeparator;
    final target = Directory('${root.path}$sep${m.id}');
    final temp = Directory('${root.path}$sep.tmp-${m.id}');
    if (temp.existsSync()) await temp.delete(recursive: true);
    // 先全部写进临时文件夹,写完才替换,写到一半出错不会留下半个插件。
    for (final MapEntry(:key, :value) in pkg.files.entries) {
      final file = File('${temp.path}$sep${key.replaceAll('/', sep)}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(value);
    }
    if (pkg.installed case final old?) await _kill(old);
    await _removeContents(m.id);
    if (target.existsSync()) await target.delete(recursive: true);
    await temp.rename(target.path);
    final skillIds = <String>[];
    for (final s in m.skills) {
      final file = File(
        '${target.path}$sep${safeZipPath(s)!.replaceAll('/', sep)}',
      );
      try {
        skillIds.addAll([for (final k in await skills.import(file)) k.id]);
      } on SkillException catch (e) {
        debugPrint('插件「${m.name}」的 Skill 没加上:${e.message}');
      }
    }
    var next = config.config;
    final presetIds = <String>[];
    for (final p in m.presets) {
      final preset = _presetFrom(m.id, p, pkg.files[safeZipPath(p)]!);
      next = next.presets.any((x) => x.id == preset.id)
          ? next.putPreset(preset)
          : next.copyWith(presets: [...next.presets, preset]);
      presetIds.add(preset.id);
    }
    final flowIds = <String>[];
    var comfy = next.comfy;
    for (final w in m.workflows) {
      final id = 'plugin-${m.id}-${_stem(w)}';
      comfy = comfy.putFlow((
        id: id,
        name: _stem(w),
        text: utf8.decode(pkg.files[safeZipPath(w)]!, allowMalformed: true),
      ));
      flowIds.add(id);
    }
    // 从 GitHub 装的记着地址;换成本地 zip 装就不再检查更新。
    final sources = {...next.pluginSources}..remove(m.id);
    if (pkg.source case final s?) sources[m.id] = s;
    _updates.remove(m.id);
    config.update(
      next.copyWith(
        comfy: comfy,
        disabledPlugins: {...next.disabledPlugins}..remove(m.id),
        pluginSources: sources,
      ),
    );
    await _contentsFile(m.id).writeAsString(
      jsonEncode({'skills': skillIds, 'presets': presetIds, 'flows': flowIds}),
    );
    await _load(changed: m.id);
  }

  /// 卸载:停掉程序,删掉它带进来的内容、文件夹和它自己的数据。
  Future<void> uninstall(InstalledPlugin p) async {
    await _kill(p);
    await _removeContents(p.id);
    await _deleteFolders(p.id);
    final values = {...config.config.pluginValues}..remove(p.id);
    config.update(
      config.config.copyWith(
        pluginValues: values,
        disabledPlugins: {...config.config.disabledPlugins}..remove(p.id),
        pluginSources: {...config.config.pluginSources}..remove(p.id),
      ),
    );
    await _load(changed: p.id);
  }

  // ---- 从 GitHub 装、检查更新 ----

  /// 从 GitHub 地址取最新版的包并核对(还没装,装前照样弹安全提醒)。
  Future<PluginPackage> fetchGithub(String url) async {
    final source = parseGithubSource(url);
    if (source == null) throw PluginException(tr('认不出这个 GitHub 地址'));
    final latest = await github.latest(source);
    return inspectBytes(
      await github.download(latest.zip),
      folder: latest.folder,
      source: githubSourceText(source),
    );
  }

  /// 这个插件是从哪个 GitHub 地址装的;本地 zip 装的是 null。
  String? sourceOf(InstalledPlugin p) => config.config.pluginSources[p.id];

  /// 查到的新版本号(还没检查、或已经是最新是 null)。
  String? updateOf(InstalledPlugin p) => _updates[p.id];

  /// 查一个插件有没有新版:有就记下并返回新版本号。不是从 GitHub 装的返回 null。
  Future<String?> checkUpdate(InstalledPlugin p) async {
    final source = parseGithubSource(sourceOf(p) ?? '');
    if (source == null) return null;
    final latest = await github.latest(source);
    final newer =
        latest.version.isNotEmpty &&
        compareVersions(latest.version, p.manifest.version) > 0;
    newer ? _updates[p.id] = latest.version : _updates.remove(p.id);
    _changed();
    return newer ? latest.version : null;
  }

  /// 查全部从 GitHub 装的插件:有新版的几个、没查成的几个。
  Future<({int updates, int failed})> checkAllUpdates() async {
    var updates = 0, failed = 0;
    for (final p in plugins) {
      if (sourceOf(p) == null) continue;
      try {
        if (await checkUpdate(p) != null) updates++;
      } on PluginException {
        failed++;
      }
    }
    return (updates: updates, failed: failed);
  }

  /// 删掉一个清单读不了的插件文件夹([broken] 里的)。
  Future<void> removeBroken(String folder) async {
    if (!broken.containsKey(folder)) return;
    await _removeContents(folder);
    await _deleteFolders(folder);
    await _load(changed: folder);
  }

  Future<void> _deleteFolders(String id) async {
    final sep = Platform.pathSeparator;
    for (final d in [
      Directory('${root.path}$sep$id'),
      Directory('${dataRoot.path}$sep$id'),
    ]) {
      if (d.existsSync()) await d.delete(recursive: true);
    }
  }

  Future<void> _removeContents(String id) async {
    final file = _contentsFile(id);
    if (!file.existsSync()) return;
    _Contents c;
    try {
      final j = jsonDecode(await file.readAsString()) as Map;
      List<String> list(String k) => [
        for (final x in j[k] as List? ?? []) '$x',
      ];
      c = (
        skills: list('skills'),
        presets: list('presets'),
        flows: list('flows'),
      );
    } on Object {
      c = (skills: const [], presets: const [], flows: const []);
    }
    for (final s in c.skills) {
      await skills.remove(s);
    }
    var next = config.config;
    for (final p in c.presets) {
      if (next.presets.any((x) => x.id == p)) next = next.removePreset(p);
    }
    var comfy = next.comfy;
    for (final f in c.flows) {
      if (comfy.flows.any((x) => x.id == f)) comfy = comfy.removeFlow(f);
    }
    config.update(next.copyWith(comfy: comfy));
    await file.delete();
  }

  /// 把装着的插件重新打成 zip(不带日志和缓存),写到 [path]。
  Future<void> export(InstalledPlugin p, String path) async {
    final zip = Archive();
    final base = p.dir.path.length + 1;
    for (final f in p.dir.listSync(recursive: true).whereType<File>()) {
      final name = f.path.substring(base).replaceAll('\\', '/');
      if (_skipOnExport(name)) continue;
      zip.addFile(ArchiveFile.typedData(name, await f.readAsBytes()));
    }
    await File(path).writeAsBytes(ZipEncoder().encodeBytes(zip), flush: true);
  }
}

String _stem(String path) =>
    path.split('/').last.replaceFirst(RegExp(r'\.[^.]+$'), '');

/// 插件带的 Preset:id 换成插件专用的,没写工具就不给工具。读不了抛 [PluginException]。
AgentPreset _presetFrom(String plugin, String path, List<int> bytes) {
  try {
    final j = (jsonDecode(utf8.decode(bytes)) as Map).cast<String, dynamic>();
    return AgentPreset.fromJson({
      ...j,
      'id': 'plugin-$plugin-${_stem(path)}',
      'tools': j['tools'] ?? const <String>[],
    });
  } on Object {
    throw PluginException(tr('Preset 文件读不了:{0}', [path]));
  }
}

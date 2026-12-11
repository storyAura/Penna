import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/comfy_images.dart';
import '../../../data/services/config_service.dart';
import '../../../data/services/skill_store.dart';
import '../../../l10n/l10n.dart';
import '../comfyui.dart' show ComfyException, ComfyImage;
import '../mcp/mcp_client.dart';
import '../update/updater.dart' show compareVersions;
import 'penna_api_server.dart';
import 'plugin_github.dart';
import 'plugin_manifest.dart';

part 'plugin_install.dart';

/// 插件程序的状态。
enum PluginRun { off, starting, running, failed }

/// 钩子、按钮、Agent 工具各等多久(规范第 4、8 节)。
const _beforeQueueWait = Duration(seconds: 10);
const _afterImageWait = Duration(seconds: 60);
const _buttonWait = Duration(minutes: 10);
const _toolWait = Duration(seconds: 60);

/// 插件替 Penna 出一张图最多等多久。
const _generateWait = Duration(minutes: 5);

/// 出图插件面板顶上那一行(余额、预计花费)最多等多久。
const _statusWait = Duration(seconds: 20);

/// 插件程序意外退出后连着重启几次。
const _maxRestarts = 3;

/// 对外接口的令牌存在 [AppConfig.secrets] 的这个键下。
const pluginApiTokenKey = 'plugin.api.token';

/// 插件 `secret` 类型的设置项存在 [AppConfig.secrets] 的这个键下(keys.dat 加密),不进 config.json。
String pluginSecretKey(String plugin, String key) => 'plugin.$plugin.$key';

/// 装好的一个插件:清单、文件夹,以及它的程序跑得怎么样。
class InstalledPlugin {
  InstalledPlugin(this.manifest, this.dir);

  final PluginManifest manifest;
  final Directory dir;

  PluginRun run = PluginRun.off;

  /// 出错的原因(启动不了、退出了);正常时是 null。
  String? problem;

  /// 程序提供的全部工具(含钩子和按钮的)。
  List<McpTool> tools = const [];

  Process? _process;
  McpSession? _session;
  String _token = '';
  String _lastErr = '';
  int _fails = 0;
  bool _stopping = false;
  Timer? _restart;

  String get id => manifest.id;
  String get name => manifest.name;

  File get log => File('${dir.path}${Platform.pathSeparator}plugin.log');

  bool _has(String tool) => tools.any((t) => t.name == tool);
}

/// 插件管家(规范 docs/plugin-spec.md):装在「文档\Penna\plugins\<id>\」的插件,
/// 启动、停止它们的程序,出图前后调钩子,给界面按钮、给 Agent 工具,开 Penna 接口。
class PluginHost extends ChangeNotifier {
  PluginHost({
    required this.root,
    required this.dataRoot,
    required this.config,
    required this.skills,
  }) {
    _api = PennaApiServer((tool, args, source) {
      final call = onApi;
      if (call == null) throw const PennaApiError('Penna is not ready');
      return call(tool, args, source);
    })..onPair = _pair;
  }

  /// 插件出的原图存进哪个大文件夹;不给就是和云端 ComfyUI 一样的 Penna_Image(测试里换成临时的)。
  Future<String> Function()? originalsRoot;

  /// 有程序来配对时问用户给不给对外接口的令牌(界面在 AppShell 里接上);没接上就不给。
  Future<bool> Function(String origin, String name)? askPair;
  bool _pairing = false;

  /// 只有对外接口开着、用户点了允许才给;同时只问一个,别的直接不给。
  Future<String?> _pair(String origin, String name) async {
    final ask = askPair;
    if (!_cfg.pluginApi || ask == null || _pairing) return null;
    _pairing = true;
    try {
      if (!await ask(origin, name)) return null;
    } finally {
      _pairing = false;
    }
    final token = _cfg.secrets[pluginApiTokenKey] ?? '';
    return token.isEmpty ? null : token;
  }

  /// 插件装在这里(一个插件一个文件夹)。
  final Directory root;

  /// 插件自己的数据(`PENNA_DATA_DIR`),更新插件时不清。
  final Directory dataRoot;
  final ConfigService config;
  final SkillStore skills;

  late final PennaApiServer _api;

  /// 问 GitHub(从 GitHub 装、检查更新);测试里换成连假服务器的。
  GithubPlugins github = GithubPlugins();

  /// 查到有新版的插件:id → 新版本号。
  final _updates = <String, String>{};

  /// 给 part 里的扩展通知界面用(扩展里不能直接调 notifyListeners)。
  void _changed() => notifyListeners();

  /// 替 Penna 接口做事(出图、读写成稿),由界面那层在 main() 里接上。
  PennaApiCall? onApi;

  List<InstalledPlugin> _plugins = const [];

  /// 文件夹里有、但清单读不了的(文件夹名 → 原因),设置页列出来好删掉。
  Map<String, String> _broken = const {};

  /// 对外接口开不了的原因(端口被占用之类);正常时是 null。
  String? apiProblem;

  List<InstalledPlugin> get plugins => _plugins;
  Map<String, String> get broken => _broken;

  /// 对外接口正在听的端口;没开是 null。
  int? get apiPort => _api.port;

  AppConfig get _cfg => config.config;

  bool enabled(InstalledPlugin p) => !_cfg.disabledPlugins.contains(p.id);

  /// 插件功能开没开(实验性功能里的总开关)。
  bool get on => _cfg.pluginsOn;

  /// 打开 / 关掉整个插件功能:关掉时停掉全部插件程序和接口。
  Future<void> setOn(bool value) async {
    config.update(_cfg.copyWith(pluginsOn: value));
    if (value) {
      await refreshApi();
      for (final p in _plugins) {
        p._fails = 0;
        if (enabled(p)) unawaited(_start(p));
      }
    } else {
      await Future.wait([for (final p in _plugins) _stop(p)]);
      await refreshApi();
    }
  }

  /// 读出装好的插件,启动开着的。
  Future<void> load() async {
    if (!root.existsSync()) await root.create(recursive: true);
    final found = <InstalledPlugin>[];
    final broken = <String, String>{};
    for (final entry in root.listSync()) {
      if (entry is! Directory) continue;
      final folder = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (folder.startsWith('.')) continue;
      final file = File('${entry.path}${Platform.pathSeparator}plugin.json');
      try {
        final m = parseManifest(
          await file.readAsString(),
          pennaVersion: _pennaVersion,
        );
        if (m.id != folder) throw PluginException(tr('文件夹名和 id 对不上'));
        found.add(InstalledPlugin(m, entry));
      } on PluginException catch (e) {
        broken[folder] = e.message;
      } on FileSystemException {
        broken[folder] = tr('没有 plugin.json');
      }
    }
    found.sort((a, b) => a.name.compareTo(b.name));
    _plugins = List.unmodifiable(found);
    _broken = Map.unmodifiable(broken);
    notifyListeners();
    await refreshApi();
    if (!on) return;
    for (final p in found) {
      if (enabled(p)) unawaited(_start(p));
    }
  }

  /// 这个 Penna 的版本,由 main() 填上(测试里用默认值)。
  static String _pennaVersion = '1.0.0';
  static set pennaVersion(String v) => _pennaVersion = v;

  // ---- 启动、停止 ----

  Future<void> _start(InstalledPlugin p) async {
    final command = p.manifest.command;
    if (command == null || p.run == PluginRun.starting || !on) return;
    p._restart?.cancel();
    p._stopping = false;
    p.run = PluginRun.starting;
    p.problem = null;
    notifyListeners();
    final sep = Platform.pathSeparator;
    // 写的是包里的文件(server/x.exe)就用它的完整路径,否则当成系统里的命令(python)。
    final local = File('${p.dir.path}$sep${command.replaceAll('/', sep)}');
    final exe = local.existsSync() ? local.path : command;
    p._token = newPennaToken();
    _api.grants[p._token] = (
      tools: pennaToolsFor(p.manifest.permissions),
      source: p.name,
    );
    await refreshApi();
    final data = Directory('${dataRoot.path}$sep${p.id}');
    await data.create(recursive: true);
    final env = {
      'PENNA_API_URL':
          'http://127.0.0.1:${_api.port ?? _cfg.pluginApiPort}/mcp',
      'PENNA_TOKEN': p._token,
      'PENNA_PLUGIN_DIR': p.dir.path,
      'PENNA_DATA_DIR': data.path,
      'PENNA_LANG': pluginLang(_cfg.language),
      // Python 默认按系统编码写 stdout,中文在 Windows 上会乱。
      'PYTHONIOENCODING': 'utf-8',
      for (final f in p.manifest.settings)
        'PENNA_SETTING_${f.key.toUpperCase()}': PluginField.asText(
          valueOf(p, f),
        ),
    };
    final Process process;
    try {
      process = await Process.start(
        exe,
        p.manifest.args,
        workingDirectory: p.dir.path,
        environment: env,
        runInShell: true,
      );
    } on ProcessException {
      return _fail(p, tr('启动不了:{0}', [command]));
    }
    p._process = process;
    p._lastErr = '';
    final log = p.log.openWrite(mode: FileMode.append);
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            log.writeln(line);
            if (line.trim().isNotEmpty) p._lastErr = line.trim();
          },
          onDone: () => unawaited(log.close()),
          onError: (Object _) {},
        );
    unawaited(process.stdin.done.catchError((Object _) {}));
    final session = McpSession(process.stdout, process.stdin);
    p._session = session;
    unawaited(process.exitCode.then((code) => _exited(p, process, code)));
    try {
      p.tools = List.unmodifiable(await session.open());
      if (p._process != process) return;
      p.run = PluginRun.running;
      p._fails = 0;
      notifyListeners();
    } on McpException catch (e) {
      if (p._process != process) return;
      // 程序自己写的最后一行错误最能说明问题(比如缺了 Python 的包)。
      _fail(p, p._lastErr.isEmpty ? e.message : _short(p._lastErr));
      await _kill(p);
    }
  }

  void _exited(InstalledPlugin p, Process process, int code) {
    if (p._process != process || p._stopping) return;
    p._process = null;
    unawaited(p._session?.close());
    p._session = null;
    p._fails++;
    _fail(
      p,
      p._lastErr.isEmpty ? tr('插件程序退出了({0})', [code]) : _short(p._lastErr),
    );
    if (p._fails < _maxRestarts && enabled(p)) {
      p._restart = Timer(const Duration(seconds: 2), () => _start(p));
    }
  }

  void _fail(InstalledPlugin p, String why) {
    p.run = PluginRun.failed;
    p.problem = why;
    p.tools = const [];
    _api.grants.remove(p._token);
    _writeLog(p, why);
    notifyListeners();
  }

  static String _short(String s) =>
      s.length > 200 ? '${s.substring(0, 200)}…' : s;

  Future<void> _kill(InstalledPlugin p) async {
    p._stopping = true;
    p._restart?.cancel();
    final process = p._process;
    p._process = null;
    await p._session?.close();
    p._session = null;
    _api.grants.remove(p._token);
    if (process != null) await stopMcpProcess(process);
  }

  Future<void> _stop(InstalledPlugin p) async {
    await _kill(p);
    p.run = PluginRun.off;
    p.tools = const [];
    p.problem = null;
    notifyListeners();
  }

  /// 重启一个插件(改了设置、点了「重启」)。
  Future<void> restart(InstalledPlugin p) async {
    await _stop(p);
    p._fails = 0;
    if (enabled(p)) await _start(p);
  }

  /// 停掉全部插件程序,关掉接口(关窗时)。
  Future<void> stopAll() async {
    await Future.wait([for (final p in _plugins) _kill(p)]);
    await _api.close();
  }

  void _writeLog(InstalledPlugin p, String line) {
    try {
      p.log.writeAsStringSync(
        '[Penna ${DateTime.now().toIso8601String()}] $line\n',
        mode: FileMode.append,
      );
    } on FileSystemException {
      // 写不了日志不影响别的。
    }
  }

  // ---- 设置 ----

  /// 一个设置项(或按钮 [button] 表单里的一项)现在的值:存过的,或清单里的默认值。
  Object? valueOf(InstalledPlugin p, PluginField f, {String? button}) =>
      f.type == 'secret'
      ? _cfg.secrets[pluginSecretKey(p.id, f.key)] ?? ''
      : _cfg.pluginValues[p.id]?[button == null
                ? f.key
                : '@$button.${f.key}'] ??
            f.fallback ??
            f.empty;

  Timer? _settingsRestart;

  /// 存一个值。设置项改了,停手 1 秒后重启插件(值经环境变量交给它);表单的不重启,
  /// [restart] 为假的也不重启(出图后端面板里改的:出图时设置跟着参数交过去)。
  void setValue(
    InstalledPlugin p,
    PluginField f,
    Object? value, {
    String? button,
    bool restart = true,
  }) {
    if (f.type == 'secret') {
      config.update(
        _cfg.setSecret(pluginSecretKey(p.id, f.key), '${value ?? ''}'),
      );
    } else {
      final key = button == null ? f.key : '@$button.${f.key}';
      final values = {..._cfg.pluginValues};
      values[p.id] = Map.unmodifiable({...?values[p.id], key: value});
      config.update(_cfg.copyWith(pluginValues: Map.unmodifiable(values)));
    }
    if (button != null || !restart) return;
    _settingsRestart?.cancel();
    _settingsRestart = Timer(const Duration(seconds: 1), () => this.restart(p));
  }

  /// 打开 / 关掉一个插件。
  Future<void> setEnabled(InstalledPlugin p, bool on) async {
    final off = {..._cfg.disabledPlugins};
    on ? off.remove(p.id) : off.add(p.id);
    config.update(_cfg.copyWith(disabledPlugins: off));
    if (on) {
      p._fails = 0;
      await _start(p);
    } else {
      await _stop(p);
    }
  }

  // ---- 对外接口(规范第 9 节) ----

  /// 按设置开关接口:对外的开着,或有插件程序在跑,就开在设置的端口上。
  Future<void> refreshApi() async {
    _api.grants.removeWhere((_, g) => g.source == null);
    // 对外接口在「设置 → MCP」里开关,不跟着「插件」总开关走。
    final external = _cfg.pluginApi;
    if (external) {
      var token = _cfg.secrets[pluginApiTokenKey] ?? '';
      if (token.isEmpty) {
        token = newPennaToken();
        config.update(_cfg.setSecret(pluginApiTokenKey, token));
      }
      _api.grants[token] = (
        tools: {for (final t in pennaApiTools) t.name},
        source: null,
      );
    }
    final needed = external || _api.grants.isNotEmpty;
    try {
      if (needed) {
        await _api.open(_cfg.pluginApiPort);
      } else {
        await _api.close();
      }
      apiProblem = null;
    } on SocketException {
      apiProblem = tr('端口 {0} 被占用', [_cfg.pluginApiPort]);
    }
    notifyListeners();
  }

  /// 换一把对外的令牌,旧的立即失效。
  Future<void> newApiToken() async {
    config.update(_cfg.setSecret(pluginApiTokenKey, newPennaToken()));
    await refreshApi();
  }

  // ---- 钩子(规范第 4 节) ----

  Iterable<InstalledPlugin> _hooked(String permission, String tool) =>
      _plugins.where(
        (p) =>
            p.run == PluginRun.running &&
            p.manifest.permissions.contains(permission) &&
            p._has(tool),
      );

  /// 出图前:工作流依次交给声明了的插件改。出错、超时的当没改。
  Future<Map<String, Object?>> beforeQueue(
    Map<String, Object?> workflow,
    String prompt,
  ) async {
    var current = workflow;
    for (final p in _hooked('hook.beforeQueue', 'hook_comfy_before_queue')) {
      try {
        final out = mcpResultJson(
          await p._session!.call('hook_comfy_before_queue', {
            'workflow': current,
            'prompt': prompt,
            'flow': _cfg.comfy.flow?.name ?? '',
            'server': _cfg.comfy.server.url,
          }, timeout: _beforeQueueWait).result,
        );
        if (out['workflow'] is Map) {
          current = (out['workflow'] as Map).cast<String, Object?>();
        }
      } on Object catch (e) {
        _writeLog(p, 'hook_comfy_before_queue: ${_why(e)}');
      }
    }
    return current;
  }

  /// 传回一张图、存盘之前:写成临时文件交给声明了的插件改。出错、超时的当没改。
  Future<ComfyImage> afterImage(
    ComfyImage image,
    String prompt, {
    bool video = false,
  }) async {
    final hooked = _hooked(
      'hook.afterImage',
      'hook_comfy_after_image',
    ).toList();
    if (hooked.isEmpty) return image;
    final temp = await Directory.systemTemp.createTemp('penna-plugin-');
    try {
      var path = '${temp.path}${Platform.pathSeparator}${image.name}';
      await File(path).writeAsBytes(image.bytes);
      for (final p in hooked) {
        try {
          final out = mcpResultJson(
            await p._session!.call('hook_comfy_after_image', {
              'path': path,
              'prompt': prompt,
              'flow': _cfg.comfy.flow?.name ?? '',
              'video': video,
            }, timeout: _afterImageWait).result,
          );
          if (out['path'] case final String next when File(next).existsSync()) {
            path = next;
          }
        } on Object catch (e) {
          _writeLog(p, 'hook_comfy_after_image: ${_why(e)}');
        }
      }
      return (
        name: File(path).uri.pathSegments.last,
        bytes: await File(path).readAsBytes(),
      );
    } on FileSystemException catch (e) {
      debugPrint('插件改过的图读不了,用原图:${e.message}');
      return image;
    } finally {
      unawaited(temp.delete(recursive: true).catchError((Object _) => temp));
    }
  }

  // ---- 出图后端(规范「出图后端」) ----

  /// 能当出图后端的插件(清单里写了 backend、在跑、提供了 hook_generate)。
  List<InstalledPlugin> get backends => [
    for (final p in _hooked('image.backend', 'hook_generate'))
      if (p.manifest.backend != null) p,
  ];

  /// 选用中的出图插件的说明(清单 backend.prompt),接进 Agent 的系统提示;用 ComfyUI 时是空的。
  String get backendNote {
    final id = _cfg.imageBackend;
    if (id.isEmpty || !on) return '';
    final p = backends.where((p) => p.id == id).firstOrNull;
    return p?.manifest.backend?.prompt ?? '';
  }

  /// 这个出图插件眼前带着哪些图在出(参考图、底图这类):面板里设了图的 `image` 项写它的名字,
  /// 带图片的 `list` 写名字和开着的张数(「参考图 2」)。写了 `when`、眼前不显示的不算。
  /// 这些图设一次就一直用到用户拿掉,所以面板收起来时也要看得到(侧栏图标、出图队列)。
  List<String> imagesInUse(InstalledPlugin p, String language) {
    final backend = p.manifest.backend;
    if (backend == null) return const [];
    final fields = {for (final f in p.manifest.settings) f.key: f};
    Object? valueOfKey(String key) =>
        fields[key] == null ? null : valueOf(p, fields[key]!);
    final out = <String>[];
    for (final key in [
      ...backend.settings,
      for (final fold in backend.folds) ...fold.settings,
    ]) {
      final f = fields[key]!;
      if (!f.shownFor(valueOfKey)) continue;
      final v = valueOf(p, f);
      if (f.type == 'image' && '${v ?? ''}'.trim().isNotEmpty) {
        out.add(f.labelIn(language));
      }
      final image = f.fields.where((x) => x.type == 'image').firstOrNull;
      if (f.type != 'list' || image == null) continue;
      final n = [
        for (final x in v is List ? v : const [])
          if (x is Map &&
              x['_on'] != false &&
              '${x[image.key] ?? ''}'.trim().isNotEmpty)
            x,
      ].length;
      if (n > 0) out.add('${f.labelIn(language)} $n');
    }
    return out;
  }

  /// 选用中的出图插件眼前的设置,出图队列排队那一刻记下(交回 [generateVia] 的 settings);
  /// 用 ComfyUI 时是 null。
  Object? get backendSnapshot {
    final id = _cfg.imageBackend;
    if (id.isEmpty || !on) return null;
    final p = backends.where((p) => p.id == id).firstOrNull;
    return p == null ? null : (id: id, settings: _settingsOf(p));
  }

  /// 排队那一刻的设置([backendSnapshot])该进哪条出图队列:清单写了 `"queue": "own"` 的插件
  /// 是它的 id(自己一条),别的(ComfyUI、普通出图插件)是空串,排在 ComfyUI 那条里。
  String laneOf(Object? snapshot) => switch (snapshot) {
    (id: final String id, settings: _)
        when _plugins
                .where((p) => p.id == id)
                .firstOrNull
                ?.manifest
                .backend
                ?.ownQueue ??
            false =>
      id,
    _ => '',
  };

  /// 一条出图队列在界面上叫什么(插件出图面板上的名字);ComfyUI 那条是空串。
  String laneName(String lane) =>
      _plugins
          .where((p) => p.id == lane)
          .firstOrNull
          ?.manifest
          .backend
          ?.nameIn(_cfg.language) ??
      lane;

  /// 选用中的出图插件这一张带着哪些图(见 [imagesInUse]),连成一句记在那一单出图上;
  /// 用 ComfyUI、或没带图时是空的。
  String get backendUsing {
    final id = _cfg.imageBackend;
    if (id.isEmpty || !on) return '';
    final p = backends.where((p) => p.id == id).firstOrNull;
    return p == null ? '' : imagesInUse(p, _cfg.language).join(' · ');
  }

  /// [draft] 是这条提示词带分段标注的样子(找得到时),插件可以按标注拆(NovelAI 拆角色提示词)。
  /// [folder] 是这张图属于哪一套(工作台里那一页的系列名):原图存进 Penna_Image 下以它为名的
  /// 文件夹;不知道是哪一套时不给,按天存。
  /// 设置里选了插件出图时,交给它出;选的是 ComfyUI(或那个插件已经卸了)返回 null。
  /// 选的插件没在跑时报错,不悄悄换回 ComfyUI。
  /// [lane] 是自己一条队列的插件 id([laneOf]):排队后用户换回了 ComfyUI,这一单照旧交给它。
  /// [onCancel] 收到一个撤回的办法:用户停下这一单时调它,插件收到 MCP 的取消通知。
  Future<List<ComfyImage>>? generateVia(
    String prompt, {
    int? width,
    int? height,
    String? draft,
    String? folder,
    Object? settings,
    String lane = '',
    void Function(void Function() cancel)? onCancel,
  }) {
    final id = lane.isEmpty ? _cfg.imageBackend : lane;
    if (id.isEmpty || !on) return null;
    final p = _plugins.where((p) => p.id == id).firstOrNull;
    if (p == null) return null;
    // 排队之后换了别的插件出图的,那份设置不是它的,不用。
    final kept = switch (settings) {
      (id: final String at, settings: final Map<String, Object?> s)
          when at == id =>
        s,
      _ => null,
    };
    if (!backends.contains(p)) {
      return Future.error(ComfyException(tr('「{0}」没有在运行', [p.name])));
    }
    return _generate(p, prompt, width, height, draft, folder, kept, onCancel);
  }

  Future<List<ComfyImage>> _generate(
    InstalledPlugin p,
    String prompt,
    int? width,
    int? height,
    String? draft,
    String? folder,
    Map<String, Object?>? settings,
    void Function(void Function() cancel)? onCancel,
  ) async {
    final Map<String, Object?> out;
    try {
      final session = p._session!;
      final call = session.call('hook_generate', {
        'prompt': prompt,
        'width': ?width,
        'height': ?height,
        'draft': ?draft,
        // 面板里改设置不重启插件,所以每次把眼前的设置一起交过去。
        'settings': settings ?? _settingsOf(p),
      }, timeout: p.manifest.backend?.wait ?? _generateWait);
      onCancel?.call(() => session.cancel(call.id));
      out = mcpResultJson(await call.result);
    } on McpException catch (e) {
      _writeLog(p, 'hook_generate: ${e.message}');
      throw ComfyException(e.message);
    }
    final images = <ComfyImage>[];
    // 插件出的原图本来只在它自己的数据文件夹里,用户找不到、档案库也看不到:
    // 搬进「Penna_Image\<yy_mm_dd>」,和云端 ComfyUI 的原图放一处(档案库「图片」能看)。
    final root =
        await (originalsRoot?.call() ?? cloudImageDir(_cfg.comfy.cloudDir));
    final own = '${dataDirOf(p).path}${Platform.pathSeparator}';
    final now = DateTime.now();
    for (final path
        in out['images'] is List ? out['images'] as List : const []) {
      final file = File('$path');
      if (!file.existsSync()) continue;
      final name = file.uri.pathSegments.last;
      final bytes = await file.readAsBytes();
      images.add((name: name, bytes: bytes));
      try {
        saveCloudCopy(root, name, bytes, now, folder: folder, prompt: prompt);
        // 存好了,插件数据文件夹里那份就不留了(别处的文件不碰)。
        if (file.absolute.path.startsWith(own)) file.deleteSync();
      } on FileSystemException catch (e) {
        // 没存上:插件那份还在,这张图照常显示。
        _writeLog(p, 'Penna_Image: ${e.message}');
      }
    }
    if (images.isEmpty) throw ComfyException(tr('「{0}」没有出图', [p.name]));
    // 出了一张,余额变了。
    refreshStatus(p);
    return images;
  }

  /// 这个插件自己的数据文件夹(`PENNA_DATA_DIR`)。
  Directory dataDirOf(InstalledPlugin p) =>
      Directory('${dataRoot.path}${Platform.pathSeparator}${p.id}');

  Map<String, Object?> _settingsOf(InstalledPlugin p) => {
    for (final f in p.manifest.settings) f.key: valueOf(p, f),
  };

  // 出图插件面板顶上的一行(规范「hook_backend_status」):余额、按眼前设置这张预计花多少。
  final _status = <String, PluginStatus>{};
  final _statusTimers = <String, Timer>{};

  /// 插件交回的那一行;还没问过、或插件不提供是 null。
  PluginStatus? statusOf(InstalledPlugin p) => _status[p.id];

  /// 插件提供 hook_backend_status(面板顶上才有那一行和刷新按钮)。
  bool hasStatus(InstalledPlugin p) =>
      p.run == PluginRun.running && p._has('hook_backend_status');

  /// 过 [delay] 再问一次插件(面板里连着改设置时只问最后一次)。
  void refreshStatus(InstalledPlugin p, {Duration delay = Duration.zero}) {
    if (!hasStatus(p)) return;
    _statusTimers[p.id]?.cancel();
    _statusTimers[p.id] = Timer(delay, () => unawaited(_askStatus(p)));
  }

  Future<void> _askStatus(InstalledPlugin p) async {
    final session = p._session;
    if (session == null) return;
    try {
      final out = mcpResultJson(
        await session.call('hook_backend_status', {
          'settings': _settingsOf(p),
        }, timeout: _statusWait).result,
      );
      _status[p.id] = PluginStatus.parse(out);
    } on McpException catch (e) {
      _status[p.id] = PluginStatus.parse({'text': e.message, 'warn': true});
    }
    notifyListeners();
  }

  static String _why(Object e) =>
      e is McpException ? e.message : '${e.runtimeType}';

  // ---- 按钮(规范第 8 节) ----

  /// 放在 [where] 的按钮(只算程序在跑、提供了那个工具的)。
  List<({InstalledPlugin plugin, PluginButton button})> buttonsAt(
    String where,
  ) => [
    for (final p in _plugins)
      if (p.run == PluginRun.running)
        for (final b in p.manifest.buttons)
          if (b.where == where && p._has(b.tool)) (plugin: p, button: b),
  ];

  /// 点了按钮:调它的工具,返回结果(规范的 message / text / images)和取消的办法。
  ({void Function() cancel, Future<Map<String, Object?>> result}) press(
    InstalledPlugin p,
    PluginButton b,
    Map<String, Object?> args,
  ) {
    final session = p._session;
    if (session == null) {
      return (cancel: () {}, result: Future.error(McpException(tr('插件没有在运行'))));
    }
    final call = session.call(b.tool, args, timeout: _buttonWait);
    return (
      cancel: () => session.cancel(call.id),
      result: call.result.then(mcpResultJson),
    );
  }

  // ---- 给 Agent 的工具 ----

  /// 声明了 agent.tools 的插件的普通工具(不含 hook_、ui_ 开头的)。
  List<({InstalledPlugin plugin, McpTool tool})> get agentTools => [
    for (final p in _plugins)
      if (p.run == PluginRun.running &&
          p.manifest.permissions.contains('agent.tools'))
        for (final t in p.tools)
          if (!t.name.startsWith('hook_') && !t.name.startsWith('ui_'))
            (plugin: p, tool: t),
  ];

  /// 替 Agent 调插件的一个工具,返回结果里的文字;调不成抛 [McpException]。
  Future<String> callTool(
    InstalledPlugin p,
    String tool,
    Map<String, Object?> args,
  ) async {
    final session = p._session;
    if (session == null) throw McpException(tr('插件没有在运行'));
    return mcpResultText(
      await session.call(tool, args, timeout: _toolWait).result,
    );
  }
}

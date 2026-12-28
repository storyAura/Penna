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
import '../attachment.dart' show toThumbWebP;
import '../comfyui.dart' show ComfyException, ComfyImage, NodeSupport;
import '../mcp/mcp_client.dart';
import '../update/updater.dart' show compareVersions;
import 'penna_api_server.dart';
import 'plugin_github.dart';
import 'plugin_manifest.dart';

part 'plugin_install.dart';
part 'plugin_host_calls.dart';
part 'plugin_host_backend.dart';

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

  /// 开着的插件教 Penna 认的节点。
  List<NodeSupport> get nodeSupports => [
    for (final p in _plugins)
      if (enabled(p)) ...p.manifest.nodes,
  ];

  /// 读出装好的插件,启动开着的。
  Future<void> load() {
    _closing = false;
    return _load();
  }

  bool _closing = false;

  // 装卸一个包时只替换它,其余插件保留进程、会话和正在执行的任务。
  Future<void> _load({String? changed}) async {
    final previous = {for (final p in _plugins) p.id: p};
    if (!root.existsSync()) await root.create(recursive: true);
    final found = <InstalledPlugin>[];
    final broken = <String, String>{};
    for (final entry in root.listSync()) {
      if (entry is! Directory) continue;
      final folder = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (folder.startsWith('.')) continue;
      if (changed != null &&
          changed != folder &&
          previous.containsKey(folder)) {
        found.add(previous.remove(folder)!);
        continue;
      }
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
    await Future.wait(previous.values.map(_kill));
    found.sort((a, b) => a.name.compareTo(b.name));
    _plugins = List.unmodifiable(found);
    _broken = Map.unmodifiable(broken);
    notifyListeners();
    await refreshApi();
    for (final p in found) {
      if (enabled(p) && p.run == PluginRun.off) unawaited(_start(p));
    }
  }

  /// 这个 Penna 的版本,由 main() 填上(测试里用默认值)。
  static String _pennaVersion = '1.0.0';
  static set pennaVersion(String v) => _pennaVersion = v;

  // ---- 启动、停止 ----

  Future<void> _start(InstalledPlugin p) async {
    final command = p.manifest.command;
    if (_closing ||
        command == null ||
        p.run == PluginRun.starting ||
        p.run == PluginRun.running ||
        !_plugins.contains(p)) {
      return;
    }
    p._restart?.cancel();
    p._stopping = false;
    p.run = PluginRun.starting;
    p.problem = null;
    final sep = Platform.pathSeparator;
    // 写的是包里的文件(server/x.exe)就用它的完整路径,否则当成系统里的命令(python)。
    final local = File('${p.dir.path}$sep${command.replaceAll('/', sep)}');
    final exe = local.existsSync() ? local.path : command;
    final token = p._token = newPennaToken();
    bool stopped() => p._token != token;
    final tools = pennaToolsFor(p.manifest.permissions);
    _api.grants[token] = (tools: tools, source: p.name);
    notifyListeners();
    await refreshApi();
    if (stopped()) return;
    // 没绑定成功时,不能把另一个程序占用的端口当作本插件的回调地址。
    if (apiProblem != null && tools.isNotEmpty) return _fail(p, apiProblem!);
    final data = Directory('${dataRoot.path}$sep${p.id}');
    try {
      await data.create(recursive: true);
    } on FileSystemException catch (e) {
      if (!stopped()) _fail(p, e.message);
      return;
    }
    if (stopped()) return;
    final env = {
      if (_api.port case final port?)
        'PENNA_API_URL': 'http://127.0.0.1:$port/mcp',
      'PENNA_TOKEN': token,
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
      if (!stopped()) _fail(p, tr('启动不了:{0}', [command]));
      return;
    }
    if (stopped()) return stopMcpProcess(process);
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
      final available = await session.open();
      if (p._process != process) return;
      p.tools = List.unmodifiable(available);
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
    if (!_closing && p._fails < _maxRestarts && enabled(p)) {
      p._restart?.cancel();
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
    final session = p._session;
    p._session = null;
    _api.grants.remove(p._token);
    p._token = '';
    await session?.close();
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
    _closing = true;
    await Future.wait(_plugins.map(_stop));
    await _apiTask;
    _api.grants.clear();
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
    p._restart?.cancel();
    p._restart = Timer(const Duration(seconds: 1), () => this.restart(p));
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
      await refreshApi();
    }
  }

  // ---- 对外接口(规范第 9 节) ----

  /// 按设置开关接口:对外的开着,或有插件程序在跑,就开在设置的端口上。
  Future<void> refreshApi() => _apiTask = _apiTask.then((_) => _refreshApi());

  // 多个插件可以同时启动,同一监听端口的开关必须依次执行。
  Future<void> _apiTask = Future.value();

  Future<void> _refreshApi() async {
    if (_closing) return;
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
    if (id.isEmpty) return '';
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

  /// 出图插件眼前的设置,出图队列排队那一刻记下(交回 [generateVia] 的 settings);
  /// 用 ComfyUI 时是 null。[via] 是按钮点名的:空串是 ComfyUI,插件 id 是那个插件;
  /// null(Agent 出图)跟面板上的开关走(2026-12-11 用户要求出图按钮左边单独一个插件出图)。
  Object? backendSnapshot([String? via]) {
    final id = via ?? _cfg.imageBackend;
    if (id.isEmpty) return null;
    // 选着却没在跑的也记下:出图时报错,不悄悄换回 ComfyUI。卸载了的才当 ComfyUI。
    final p = _plugins.where((p) => p.id == id).firstOrNull;
    if (p == null) return null;
    return (
      id: id,
      settings: backends.contains(p)
          ? _settingsOf(p)
          : const <String, Object?>{},
    );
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
    if (id.isEmpty) return '';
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
    // 哪个插件出,看排队那一刻记下的([backendSnapshot]);没记(那一单走 ComfyUI)就不交给插件。
    final (id, kept) = switch (settings) {
      (id: final String at, settings: final Map<String, Object?> s) => (at, s),
      _ => (lane, null),
    };
    if (id.isEmpty) return null;
    final p = _plugins.where((p) => p.id == id).firstOrNull;
    if (p == null) return null;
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
    // 出图要等很久的(在线排队),等的时候隔一会儿问一次状态,队列里的预计时间跟着变。
    final ticker = Timer.periodic(
      const Duration(seconds: 30),
      (_) => refreshStatus(p),
    );
    try {
      final session = p._session!;
      // 面板里改设置不重启插件,所以每次把眼前的设置一起交过去。
      final values = settings ?? _settingsOf(p);
      final call = session.call('hook_generate', {
        'prompt': prompt,
        'width': ?width,
        'height': ?height,
        'draft': ?draft,
        'settings': values,
        'thumbs': await _thumbsOf(p, values),
      }, timeout: p.manifest.backend?.wait ?? _generateWait);
      onCancel?.call(() => session.cancel(call.id));
      out = mcpResultJson(await call.result);
    } on McpException catch (e) {
      _writeLog(p, 'hook_generate: ${e.message}');
      throw ComfyException(e.message);
    } finally {
      ticker.cancel();
    }
    final images = await _keepOriginals(p, out['images'], folder, prompt);
    if (images.isEmpty) throw ComfyException(tr('「{0}」没有出图', [p.name]));
    // 出了一张,余额变了。
    refreshStatus(p);
    return images;
  }

  // ponytail: 缩略图只记在内存里,不限张数(一张十几 KB,参考图就那么几张);多了再按用的先后清。
  final _thumbs = <String, ({DateTime changed, String url})>{};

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

  /// 「检测」:马上问一次插件,返回它说的(程序没在跑是 null)。面板顶上那一行跟着换。
  Future<PluginStatus?> checkStatus(InstalledPlugin p) async {
    if (!hasStatus(p)) return null;
    _statusTimers[p.id]?.cancel();
    await _askStatus(p);
    return _status[p.id];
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
}

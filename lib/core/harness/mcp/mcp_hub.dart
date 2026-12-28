import 'package:flutter/foundation.dart';

import '../../../data/models/app_config.dart';
import '../plugins/plugin_host.dart';
import '../providers/llm_http.dart' show LlmTool;
import 'mcp_client.dart';
import 'mcp_tools.dart';

/// 问一个服务有哪些工具 / 调它的一个工具(测试里换成假的)。
typedef McpLister = Future<List<McpTool>> Function(
  McpServer server,
  Map<String, String> secrets,
);
typedef McpCaller = Future<String> Function(
  McpServer server,
  Map<String, String> secrets,
  String tool,
  Map<String, Object?> args,
);

/// 一次最多交给模型多少个工具(多了系统提示太长,模型也挑不准)。
const mcpMaxTools = 40;

/// 一个工具的结果最多留多少字交还给模型。
const mcpMaxResult = 20000;

/// 列工具失败的服务隔多久再试。
const _retryAfter = Duration(minutes: 1);

typedef _Endpoint = (
  String id,
  String transport,
  String address,
  String credential,
);

Future<List<McpTool>> _list(McpServer s, Map<String, String> secrets) =>
    s.transport == mcpStdio
    ? listStdioMcpTools(
        s.command,
        environment: parseEnv(secrets[mcpEnvKey(s.id)] ?? ''),
      )
    : listHttpMcpTools(s.url, token: secrets[mcpTokenKey(s.id)] ?? '');

Future<String> _callTool(
  McpServer s,
  Map<String, String> secrets,
  String tool,
  Map<String, Object?> args,
) => s.transport == mcpStdio
    ? callStdioMcpTool(
        s.command,
        tool,
        args,
        environment: parseEnv(secrets[mcpEnvKey(s.id)] ?? ''),
      )
    : callHttpMcpTool(
        s.url,
        tool,
        args,
        token: secrets[mcpTokenKey(s.id)] ?? '',
        timeout: const Duration(seconds: 60),
      );

/// 用户添加并启用的 MCP 服务的工具(2026-11-16 用户要求 Agent 能调):
/// 记着每个服务有哪些工具,翻译成交给模型的 [LlmTool],模型要调时替它调。
/// 启用一个服务就是同意 Agent 用它的工具:调用不再逐次确认,调了哪些记在回复上。
// ponytail: 不分 Preset、不能单独关某个工具;工具有副作用(写文件之类)也照调。
// 要细管时用 Preset 的工具白名单,或按 MCP 的 readOnlyHint 先问用户。
class McpHub {
  McpHub(this._config, {McpLister? list, McpCaller? call})
    : _lister = list ?? _list,
      _caller = call ?? _callTool;

  final AppConfig Function() _config;
  final McpLister _lister;
  final McpCaller _caller;

  /// 插件提供给 Agent 的工具也从这里给(声明了 agent.tools 的,规范第 3 节)。
  PluginHost? plugins;

  /// 令牌和启动环境也决定能看到哪些工具。缓存只在内存里,不能把签名写进日志。
  final _listed = <_Endpoint, List<McpTool>>{};
  final _failedAt = <_Endpoint, DateTime>{};
  final _busy = <_Endpoint>{};

  static _Endpoint _sig(McpServer s, Map<String, String> secrets) =>
      s.transport == mcpStdio
      ? (s.id, s.transport, s.command, secrets[mcpEnvKey(s.id)] ?? '')
      : (s.id, s.transport, s.url, secrets[mcpTokenKey(s.id)] ?? '');

  bool _usable(McpServer s) =>
      s.enabled &&
      (s.transport == mcpStdio
          ? s.command.trim().isNotEmpty
          : s.url.trim().isNotEmpty);

  /// 把还没列过工具的服务列一遍(启动时、每次发消息时调;都列过了什么也不做)。
  /// 连不上的不报错,过一会儿再试。
  Future<void> refresh() async {
    final cfg = _config();
    final active = {
      for (final s in cfg.mcpServers)
        if (_usable(s)) _sig(s, cfg.secrets): s,
    };
    _listed.removeWhere((key, _) => !active.containsKey(key));
    _failedAt.removeWhere((key, _) => !active.containsKey(key));
    await Future.wait([
      for (final MapEntry(:key, :value) in active.entries)
        if (_due(key)) _refreshOne(value, cfg.secrets, key),
    ]);
  }

  bool _due(_Endpoint sig) {
    if (_listed.containsKey(sig) || _busy.contains(sig)) return false;
    final failed = _failedAt[sig];
    return failed == null || DateTime.now().difference(failed) > _retryAfter;
  }

  Future<void> _refreshOne(
    McpServer s,
    Map<String, String> secrets,
    _Endpoint sig,
  ) async {
    _busy.add(sig);
    try {
      _listed[sig] = await _lister(s, secrets);
      _failedAt.remove(sig);
    } on Object catch (e) {
      // 只记类型和认得的原因:原文可能带着令牌。
      _failedAt[sig] = DateTime.now();
      debugPrint(
        'MCP 服务「${s.name}」的工具没列出来:'
        '${e is McpException ? e.message : e.runtimeType}',
      );
    } finally {
      _busy.remove(sig);
    }
  }

  /// 启用着、列过工具的服务的全部工具:交给模型的函数名 → 哪个服务的哪个工具。
  Map<String, ({McpServer? server, InstalledPlugin? plugin, McpTool tool})>
  get _all {
    final out =
        <
          String,
          ({McpServer? server, InstalledPlugin? plugin, McpTool tool})
        >{};
    void add(String name, McpServer? s, InstalledPlugin? p, McpTool t) {
      var key = name;
      // 两个服务起出了同一个名字:后来的带上序号。
      for (var n = 2; out.containsKey(key); n++) {
        key = '${name.length > 61 ? name.substring(0, 61) : name}_$n';
      }
      out[key] = (server: s, plugin: p, tool: t);
    }

    final cfg = _config();
    for (final (i, s) in cfg.mcpServers.indexed) {
      if (!_usable(s)) continue;
      for (final t in _listed[_sig(s, cfg.secrets)] ?? const <McpTool>[]) {
        if (out.length >= mcpMaxTools) return out;
        add(_functionName(s.name, i, t.name), s, null, t);
      }
    }
    for (final (:plugin, :tool) in plugins?.agentTools ?? _noPluginTools) {
      if (out.length >= mcpMaxTools) return out;
      add(
        _functionName(plugin.id, 0, tool.name, prefix: 'plugin'),
        null,
        plugin,
        tool,
      );
    }
    return out;
  }

  /// 交给模型的工具表;一个都没有是空的。
  List<LlmTool> get tools => [
    for (final MapEntry(:key, :value) in _all.entries)
      (
        name: key,
        description: value.tool.description.isEmpty
            ? '${_source(value)}:${value.tool.name}'
            : '${value.tool.description}(来自 ${_source(value)})',
        schema: value.tool.schema,
      ),
  ];

  /// 替模型调一次;调不成的把原因当结果交还,不抛错。
  Future<McpResult> call(McpCall call) async {
    McpResult failed(String why) => (tool: call.tool, text: why, failed: true);
    if (call.problem != null) return failed(call.problem!);
    final found = _all[call.tool];
    if (found == null) return failed('没有叫这个名字的工具');
    try {
      final text = found.plugin != null
          ? await plugins!.callTool(found.plugin!, found.tool.name, call.args)
          : await _caller(
              found.server!,
              _config().secrets,
              found.tool.name,
              call.args,
            );
      return (
        tool: call.tool,
        text: text.length > mcpMaxResult
            ? '${text.substring(0, mcpMaxResult)}\n(太长,后面截掉了)'
            : text,
        failed: false,
      );
    } on McpException catch (e) {
      return failed(e.message);
    } on Object catch (e) {
      // 认不出的错只报类型,原文可能带着令牌。
      return failed('调用失败(${e.runtimeType})');
    }
  }
}

String _source(
  ({McpServer? server, InstalledPlugin? plugin, McpTool tool}) v,
) => v.plugin?.name ?? v.server!.name;

const _noPluginTools = <({InstalledPlugin plugin, McpTool tool})>[];

final _unsafe = RegExp('[^A-Za-z0-9]+');

/// 交给模型的函数名:各家接口只收字母、数字、下划线,最长 64,字母开头。
/// 服务名全是中文时用它排第几个。[room] 是末尾留给序号的位置。
String _functionName(
  String server,
  int index,
  String tool, {
  int room = 0,
  String prefix = 'mcp',
}) {
  String slug(String s) =>
      s.replaceAll(_unsafe, '_').replaceAll(RegExp(r'^_+|_+$'), '');
  final from = slug(server).isEmpty ? 's${index + 1}' : slug(server);
  final name = '${prefix}_${from}_${slug(tool).isEmpty ? 'tool' : slug(tool)}';
  final max = 64 - room;
  return name.length > max ? name.substring(0, max) : name;
}

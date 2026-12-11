part of 'plugin_host.dart';

/// 用户点的按钮、Agent 调的工具:直接调插件程序里的工具(规范第 3、8 节)。
extension PluginHostCalls on PluginHost {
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

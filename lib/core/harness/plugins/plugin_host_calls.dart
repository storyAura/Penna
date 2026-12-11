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

  // ---- 补全(规范第 4 节 hook_complete) ----

  /// 光标前是 [before] 时的补全;[where] 是 `draft`(成稿)或 `chat`(对话框)。
  /// 按顺序问声明了 `prompt.complete` 的插件,第一个给出候选或提示的算数;出错、超时当没有。
  Future<PluginCompletion?> complete(String before, String where) async {
    for (final p in _hooked('prompt.complete', 'hook_complete')) {
      try {
        final out = mcpResultJson(
          await p._session!.call('hook_complete', {
            'text': before,
            'where': where,
            'settings': _settingsOf(p),
          }, timeout: _completeWait).result,
        );
        final c = PluginCompletion.parse(out, before.length);
        if (c != null) return c;
      } on McpException catch (e) {
        _writeLog(p, 'hook_complete: ${e.message}');
      }
    }
    return null;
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

const _completeWait = Duration(seconds: 2);

/// 一条补全候选:[text] 原样写进去,[label] / [hint] 只给人看,[count] 是作品数。
typedef PluginCompletionItem = ({
  String text,
  String label,
  String hint,
  int count,
});

/// 插件交回的补全:换掉光标前 [replace] 个字,候选 [items];[note] 是给人看的一行
/// (「画师表下载中 40%」这类),没有候选时也显示。
class PluginCompletion {
  const PluginCompletion(this.replace, this.items, this.note);

  final int replace;
  final List<PluginCompletionItem> items;
  final String note;

  /// [max] 是光标前一共几个字,[replace] 超过它就截到它。读不出东西是 null。
  static PluginCompletion? parse(Map<String, Object?> j, int max) {
    final items = <PluginCompletionItem>[
      for (final x in j['items'] is List ? j['items'] as List : const [])
        if (x is Map && x['text'] is String && (x['text'] as String).isNotEmpty)
          (
            text: x['text'] as String,
            label: x['label'] is String
                ? x['label'] as String
                : x['text'] as String,
            hint: x['hint'] is String ? x['hint'] as String : '',
            count: x['count'] is num ? (x['count'] as num).toInt() : 0,
          ),
    ];
    final note = j['note'] is String ? (j['note'] as String).trim() : '';
    if (items.isEmpty && note.isEmpty) return null;
    final replace = j['replace'] is num ? (j['replace'] as num).toInt() : 0;
    return PluginCompletion(
      replace.clamp(0, max),
      List.unmodifiable(items),
      note,
    );
  }
}

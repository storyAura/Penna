import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../data/models/app_config.dart'
    show cliDefaultModel, protocolCodex;
import '../../../l10n/l10n.dart';
import 'cli_process.dart';
import 'llm_http.dart' show LlmException;

/// 和对话共用本机的 codex。只握手、读取目录，不创建线程，不读登录文件。
Future<List<String>> listCodexModels({
  Future<Process> Function()? start,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final process =
      await (start?.call() ??
          startCodexProcess(const [
            'app-server',
            '-c',
            'mcp_servers={}',
            '--disable',
            'apps',
            '--disable',
            'plugins',
          ], Directory.systemTemp.path));
  process.stdin.done.ignore();
  process.stderr.drain<void>().ignore();
  final lines = StreamIterator(cliProtocolLines(process.stdout, protocolCodex));
  void send(Map message) =>
      process.stdin.add(utf8.encode('${jsonEncode(message)}\n'));
  var id = 0;
  Future<Map> request(String method, Map params) async {
    send({'id': ++id, 'method': method, 'params': params});
    while (await lines.moveNext()) {
      final reply = jsonDecode(lines.current);
      if (reply is! Map ||
          reply.containsKey('method') && reply.containsKey('id')) {
        throw const FormatException();
      }
      if (reply['id'] != id) continue;
      if (reply['result'] case final Map result) return result;
      // RPC 错误可能含有私有配置，不能直接回显。
      throw const FormatException();
    }
    throw const FormatException();
  }

  Future<List<String>> read() async {
    await request('initialize', {
      'clientInfo': {'name': 'penna', 'title': 'Penna', 'version': '1.0.5'},
      'capabilities': {},
    });
    send({'method': 'initialized'});
    final names = <String>{};
    final cursors = <String>{};
    String? cursor;
    do {
      final page = await request('model/list', {
        'includeHidden': false,
        'cursor': ?cursor,
      });
      if (page['data'] is! List) throw const FormatException();
      for (final row in page['data'] as List) {
        if (row is! Map || row['hidden'] == true) continue;
        if (row['inputModalities'] case final List modes
            when !modes.contains('text')) {
          continue;
        }
        final name = row['model'] ?? row['id'];
        if (name is String && name.trim().isNotEmpty) names.add(name.trim());
      }
      final next = page['nextCursor'];
      if (next == null || next == '') break;
      if (next is! String || !cursors.add(next)) throw const FormatException();
      cursor = next;
    } while (true);
    return names.isEmpty ? [] : {cliDefaultModel, ...names}.toList();
  }

  try {
    return await read().timeout(timeout);
  } on LlmException {
    rethrow;
  } on Exception {
    throw LlmException(tr('未能读取 Codex 模型目录。请检查 CLI 版本或手动填写模型名。'));
  } finally {
    unawaited(lines.cancel());
    process.stdin.close().ignore();
    process.exitCode
        .timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            process.kill();
            return -1;
          },
        )
        .ignore();
  }
}

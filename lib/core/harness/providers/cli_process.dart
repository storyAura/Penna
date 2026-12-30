import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../data/models/app_config.dart';
import '../../../l10n/l10n.dart';
import 'llm_http.dart';

/// 只在创建进程失败时尝试 Windows 的 npm 入口，启动成功后不重复发送。
Future<Process> startCodexProcess(List<String> args, String cwd) async {
  ProcessException? failure;
  for (final exe in [
    'codex',
    if (Platform.isWindows) 'codex.cmd', // npm 安装的独立版
  ]) {
    try {
      return await Process.start(exe, args, workingDirectory: cwd);
    } on ProcessException catch (e) {
      // 后续候选不存在时，仍报告前面真正的启动错误。不要输出带参数的命令行。
      if (e.errorCode != 2 && e.errorCode != 3) failure ??= e;
    }
  }
  if (failure == null) {
    throw LlmException(tr('没找到 codex 命令:先安装 Codex 并登录'));
  }
  throw LlmException(
    cliProblem(
      protocolCodex,
      failure.message.split(' (at ').first,
      local: true,
    ),
  );
}

// 先按换行字节分帧。中文可能跨两次读取，系统报错和 CLI 日志也可能编码不同。
Stream<Uint8List> _byteLines(Stream<List<int>> input) async* {
  final line = BytesBuilder(copy: false);
  await for (final chunk in input) {
    var start = 0;
    while (start < chunk.length) {
      final end = chunk.indexOf(10, start);
      if (end == -1) {
        line.add(start == 0 ? chunk : chunk.sublist(start));
        break;
      }
      line.add(chunk.sublist(start, end));
      yield line.takeBytes();
      start = end + 1;
    }
  }
  if (line.isNotEmpty) yield line.takeBytes();
}

String _systemMessage(List<int> bytes) {
  if (Platform.isWindows) {
    try {
      return systemEncoding.decode(bytes);
    } on FormatException {
      // 既不是 UTF-8 也不是当前系统编码时，保留仍可读的诊断内容。
    }
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// stdout 只接收 UTF-8 协议。启动器写错通道的本地报错不能当作 JSON 或回复。
Stream<String> cliProtocolLines(Stream<List<int>> input, String protocol) =>
    _byteLines(input).map((bytes) {
      try {
        return utf8.decode(bytes);
      } on FormatException {
        final text = _systemMessage(bytes).trim();
        if (text.startsWith('{') || text.startsWith('[')) {
          throw LlmException(tr('返回的不是 JSON'));
        }
        throw LlmException(cliProblem(protocol, text, local: true));
      }
    });

/// 持续排空管道，但只留少量诊断；即使进程提前退出也不让异步错误盖过原始原因。
Future<String> readCliStderr(Stream<List<int>> stream) async {
  var remaining = 8192;
  final prefix = stream.map((chunk) {
    final keep = chunk.length <= remaining
        ? chunk
        : chunk.sublist(0, remaining);
    remaining -= keep.length;
    return keep;
  });
  final lines = <String>[];
  try {
    await for (final bytes in _byteLines(prefix)) {
      try {
        lines.add(utf8.decode(bytes));
      } on FormatException {
        lines.add(_systemMessage(bytes));
      }
    }
  } on IOException {
    // 子进程可能已经关掉管道，保留收到的部分。
  }
  return lines.join('\n').trim();
}

String cliProblem(String protocol, String raw, {bool local = false}) {
  final text = raw.toLowerCase();
  final claude = protocol == protocolClaudeCode;
  final antigravity = protocol == protocolAntigravity;
  if (antigravity &&
      (text.contains('provided but not defined') ||
          text.contains('unknown flag'))) {
    return tr('agy 版本太旧:在终端运行 agy update');
  }
  if (text.contains('log in') ||
      text.contains('login') ||
      text.contains('sign in') ||
      text.contains('authentication required') ||
      text.contains('401')) {
    return claude
        ? tr('Claude Code 没登录:在终端运行 claude 登录')
        : antigravity
        ? tr('Antigravity 没登录:在终端运行 agy login')
        : tr('Codex 没登录或登录过期:在终端运行 codex login');
  }
  final message = raw.trim().replaceAll(
    RegExp(
      r'Bearer\s+\S+|\bsk-[\w-]+|(?:api[_-]?key|access_token)\s*[:=]\s*\S+',
      caseSensitive: false,
    ),
    '***',
  );
  final detail = clipLlmError(message);
  if (local) {
    final name = claude
        ? 'Claude Code'
        : antigravity
        ? 'Antigravity'
        : 'Codex CLI';
    return '$name: $detail';
  }
  return tr('模型返回错误:{0}', [detail]);
}

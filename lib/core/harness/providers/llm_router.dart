import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/app_paths.dart';
import 'cli_provider.dart';
import 'gemini_provider.dart';
import 'openai_provider.dart';
import 'responses_provider.dart';
import '../llm_log.dart';
import '../thinking.dart';
import '../web_search.dart';
import '../../../l10n/l10n.dart';

/// 按请求里的协议选对应的接口。带着外接工具(MCP)时先定工具怎么给:
/// 调本机命令行的两种协议没有函数调用,直接用文字标签;其余先试原生函数调用。
Stream<String> streamChat(LlmRequest request) => request.tools.isEmpty
    ? _dispatch(request)
    : isCliProtocol(request.protocol)
    ? _dispatch(request.asTextTools())
    : toolsFallback(request, _dispatch);

/// 这次运行里试出来不收原生函数调用的「协议|地址|模型」:之后直接用文字标签。
final _textToolsOnly = <String>{};

/// 先按原生函数调用发;接口不收工具表(没出字就报 400 / 422 / 501)时退回文字标签重发,
/// 文字标签那次出了字才记住这个模型不收(是别的原因报错时两次都失败,不记)。
// ponytail: 有的中转站收下工具表却悄悄丢掉,不报错,模型就调不了工具;
// 遇到了给接口加一个「只用文字标签」的开关。
Stream<String> toolsFallback(LlmRequest req, ChatStreamer send) async* {
  final key = '${req.protocol}|${req.baseUrl}|${req.model}';
  if (_textToolsOnly.contains(key)) {
    yield* send(req.asTextTools());
    return;
  }
  var started = false;
  try {
    await for (final delta in send(req.asNativeTools())) {
      started = true;
      yield delta;
    }
    return;
  } on LlmException catch (e) {
    final rejected =
        e.rejectsParameters ||
        (e.status == HttpStatus.notImplemented && e is! LlmBlockedException);
    if (started || !rejected) rethrow;
  }
  var answered = false;
  await for (final delta in send(req.asTextTools())) {
    if (!answered) {
      answered = true;
      _textToolsOnly.add(key);
      llmLog.add(LlmEventKind.retry, req.model, tr('接口不收函数调用,外接工具改用文字标签'));
    }
    yield delta;
  }
}

Stream<String> _dispatch(LlmRequest request) => switch (request.protocol) {
  'google' => streamGeminiChat(request),
  'grok' => streamResponsesChat(request),
  protocolClaudeCode || protocolCodex => streamCliChat(request),
  _ when request.webSearch && searchesByResponses(request.baseUrl) =>
    streamResponsesChat(request),
  _ => streamOpenAiChat(request),
};

/// 问接口有哪些模型可用,按名字排序;出错抛 [LlmException]。
Future<List<String>> listModels({
  required String protocol,
  required String baseUrl,
  required String apiKey,
}) async {
  if (isCliProtocol(protocol)) return cliModels(protocol);
  final models = protocol == 'google'
      ? await listGeminiModels(baseUrl, apiKey)
      : await listOpenAiModels(baseUrl, apiKey);
  return models.toSet().toList()..sort();
}

/// 已经存了几份被拦的请求。
var _dumps = 0;
const _maxDumps = 5;

/// 请求还没出字就失败时,把发出去的请求原样存一份到「文档\Penna\blocked-*.json」,
/// 好弄清接口到底拦了什么。最多存 [_maxDumps] 份;里面没有 Key(请求体本来就没有)。
void _dumpBlocked(String name, LlmRequest request, Object error) {
  final home = pennaHome;
  if (home == null || _dumps >= _maxDumps) return;
  _dumps++;
  try {
    final t = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final stamp =
        '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
    final file = File(
      '${home.path}${Platform.pathSeparator}blocked-$stamp.json',
    );
    file.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'time': t.toIso8601String(),
        'name': name,
        'protocol': request.protocol,
        'baseUrl': request.baseUrl,
        'model': request.model,
        'replyTool': request.replyTool,
        'tools': [for (final tool in request.tools) tool.name],
        'error': _brief(error),
        'messages': request.messages,
      }),
    );
    debugPrint('被拦的请求存到了 ${file.path}');
  } on Object {
    // 存不了就算了,别耽误换下一个模型。
  }
}

/// 给人看的错误:认得的说原因,认不出的只报类型(原文可能带着 Key)。
String _brief(Object error) =>
    error is LlmException ? error.message : '${error.runtimeType}';

/// 按 [chain] 的顺序请求模型:某个模型还没吐出任何内容就失败,换下一家的模型;
/// 已经开始回复后再出错,就地报错,不接着另一个模型的话往下说。
/// [onTrying] 在开始问某个模型时调用,[onAnswering] 在它开始回复时调用,都告知名字。
///
/// [sameVendor] 为真时同一家剩下的模型也挨个试(用户选了只在这个接口里换模型)。
/// [retries] 是没出字就失败时同一个模型再试几次,都不行才换(「API 管理」里设)。
///
/// 取消订阅会立刻停掉正在请求的模型,也不会再去问后面的模型。
Stream<String> streamWithFailover(
  List<(String name, LlmRequest request)> chain,
  ChatStreamer stream, {
  void Function(String name)? onTrying,
  void Function(String name)? onAnswering,
  bool sameVendor = false,
  int retries = 0,
}) {
  StreamSubscription<String>? inner;
  Completer<Object?>? waiting;
  var cancelled = false;
  late final StreamController<String> out;

  /// 跑完一个模型:返回它是否出过字,以及出错时的错误。
  Future<(bool started, Object? error)> runOne(
    String name,
    LlmRequest request,
  ) async {
    var started = false;
    // 只有思考还不算开始回复:想到一半失败了照样换下一个模型。
    String? thinking;
    final done = waiting = Completer<Object?>();
    final call = llmLog.startCall(name, request);
    // 用量顺便记进日志(2026-11-29 用户要求能看到输入、缓存、输出)。
    // 取消或换模型后,底层请求的迟到回调不能再写到当前对话。
    final guarded = request.withUsage(
      (u) {
        // 有的接口在正文结束后才报用量。只接收最后一次成功请求的迟报。
        if (waiting != done || done.isCompleted && !started) return;
        llmLog.reportUsage(call, u);
        request.onUsage?.call(u);
      },
      onCut: request.onCut == null
          ? null
          : (cut) {
              if (!done.isCompleted) request.onCut!(cut);
            },
    );
    try {
      inner = stream(guarded).listen(
        (delta) {
          call.output.write(delta);
          // 标签没有可能闭合时,不必每个字都重扫整段思考。
          if (!started &&
              (thinking == null || thinking!.isEmpty || delta.contains('>'))) {
            final text = call.output.toString();
            thinking = pendingThinkTag(text);
            if (thinking == null &&
                splitThinking(text, done: false).rest.trim().isNotEmpty) {
              started = true;
              onAnswering?.call(name);
            }
          }
          out.add(delta);
        },
        onError: (Object e) {
          if (!done.isCompleted) done.complete(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(null);
        },
        cancelOnError: true,
      );
    } on Object catch (e) {
      // 构造或订阅流时也可能同步失败,照常走重试、后备链。
      if (!done.isCompleted) done.complete(e);
    }
    // 先等它跑完再读 started;写成一行会在等待之前就把 started 读走。
    final error = await done.future;
    llmLog.finishCall(call, error: error == null ? null : _brief(error));
    // 思考写到一半就断了:替它把标签关上,后面模型的话才不会被算进思考里。
    if (!cancelled && thinking == '' && error == null) {
      started = true;
      onAnswering?.call(name);
    }
    if (!cancelled && (thinking?.isNotEmpty ?? false)) {
      out.add('</$thinking>\n\n');
    }
    return (started, error);
  }

  // 同一家(协议、地址、Key 都一样)的一个模型没出字就失败了,这家剩下的模型不再试,
  // 直接换下一家(2026-11-12 用户要求)。
  String vendor(LlmRequest r) => '${r.protocol}|${r.baseUrl}|${r.apiKey}';

  Future<void> run() async {
    final failures = <String>[];
    final failed = <String>{};
    for (final (name, request) in chain) {
      if (cancelled) return;
      if (!sameVendor && failed.contains(vendor(request))) continue;
      onTrying?.call(name);
      var (started, error) = await runOne(name, request);
      // 握手断了这类偶发的错:同一个模型隔一秒再试(2026-11-26 用户要求能设次数)。
      for (var n = 1; !started && n <= retries; n++) {
        if (cancelled) return;
        llmLog.add(
          LlmEventKind.retry,
          name,
          tr('第 {0} 次重试:{1}', [
            n,
            error == null ? tr('模型没有返回内容') : _brief(error),
          ]),
        );
        await Future<void>.delayed(const Duration(seconds: 1));
        if (cancelled) return;
        (started, error) = await runOne(name, request);
      }
      if (cancelled) return;
      if (started) {
        if (error != null) {
          llmLog.add(LlmEventKind.error, name, _brief(error));
          out.addError(
            error is LlmException ? error : LlmException(_brief(error)),
          );
        }
        return out.close();
      }
      failed.add(vendor(request));
      failures.add('$name:${error == null ? '没有返回内容' : _brief(error)}');
      // 还没出字就被打回来:留一份请求,好查是哪里被拦的。
      if (error != null) _dumpBlocked(name, request, error);
      // 后面的模型接上了,这条原因就不会显示在回复上:记进模型日志(左侧栏能看)。
      llmLog.add(
        LlmEventKind.failover,
        name,
        error == null ? tr('模型没有返回内容') : _brief(error),
      );
    }
    out.addError(
      LlmException(failures.isEmpty ? tr('没有可用的模型') : failures.join('\n')),
    );
    return out.close();
  }

  out = StreamController<String>(
    onListen: run,
    onCancel: () {
      cancelled = true;
      final done = waiting;
      if (done != null && !done.isCompleted) {
        waiting = null;
        done.complete(null);
      }
      return inner?.cancel();
    },
  );
  return out.stream;
}

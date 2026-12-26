import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../data/services/usage_store.dart';
import '../../l10n/l10n.dart';
import 'context_meter.dart';
import 'providers/llm_http.dart' show LlmCut, LlmRequest, LlmUsage;

// 模型日志(2026-11-13 用户要求):自动换接口时前一个为什么失败、回复中途出错、
// 写到一半被截断、用户停止、联网搜索换接口,都记一条,左侧栏「模型日志」里看。

enum LlmEventKind {
  /// 还没出字就失败,换下一个。
  failover,

  /// 全部失败,或已经出字后出错。
  error,

  /// 写到一半没写完(到上限、被拦、连接提前结束)。
  cut,

  /// 用户点了停止。
  stopped,

  /// 联网搜索的一个接口没搜成,换下一个。
  search,

  /// 同一个模型、同一个档位等一会儿再试(Google 的 Flex 排不上时)。
  retry,

  /// 接口实际用的用量档位和选的不一样(Google 的 Priority 被降成 Standard)。
  tier,

  /// 回复写在工具调用里:这次回话到底有没有走工具、还是模型照旧写在正文。
  replyTool,
}

typedef LlmEvent = ({
  DateTime time,
  LlmEventKind kind,
  String model,
  String message,
});

/// 一次发给模型的请求:发了什么、回了什么(2026-11-24 用户要求:日志里要看得到
/// 每次请求的输入、输出和思考)。说完后写进 llm_log.jsonl(见 [LlmLog.attach])。
class LlmCall {
  LlmCall({
    required this.time,
    required this.name,
    required this.model,
    required this.messages,
    required this.images,
  });

  factory LlmCall._fromJson(Map<String, dynamic> j) {
    final u = j['usage'];
    return LlmCall(
        time: DateTime.parse(j['time'] as String),
        name: j['name'] as String,
        model: j['model'] as String,
        messages: List.unmodifiable([
          for (final m in j['messages'] as List)
            Map<String, String>.from(m as Map),
        ]),
        images: j['images'] as int,
      )
      ..output.write(j['output'] as String)
      ..usage = u is Map
          ? (
              input: u['input'] as int,
              cached: u['cached'] as int,
              output: u['output'] as int,
            )
          : null
      ..error = j['error'] as String?
      ..took = Duration(milliseconds: j['took'] as int);
  }

  Map<String, dynamic> _toJson() => {
    'call': true,
    'time': time.toIso8601String(),
    'name': name,
    'model': model,
    'messages': messages,
    'images': images,
    'output': '$output',
    if (usage case final u?)
      'usage': {'input': u.input, 'cached': u.cached, 'output': u.output},
    'error': ?error,
    'took': took?.inMilliseconds ?? 0,
  };

  final DateTime time;

  /// 接口的名字(带模型名)和实际请求的模型。
  final String name;
  final String model;

  /// 实际发出去的消息(系统提示、对话),和随消息发的图有几张。
  final List<Map<String, String>> messages;
  final int images;

  /// 模型回的全部文字;接口单独给的思考包在 `<think>` 里。
  final output = StringBuffer();

  /// 接口报的用量(输入、其中命中缓存的、输出);没报是 null。
  LlmUsage? usage;

  /// 出错的原因;没出错是 null。
  String? error;

  /// 从发出到结束用了多久;还没结束是 null。
  Duration? took;
}

/// 最近的模型事件和请求,新的在前。
// 2026-12-04 用户要求留长记录、重开软件还在:事件和说完的请求一条一行追加进
// 「文档\Penna\llm_log.jsonl」,启动时读回最近的。
// ponytail: 全局一份;关软件时还没说完的那次不记;文件只在启动时裁到上限,一次用很久会大一些。
class LlmLog extends ChangeNotifier {
  static const _max = 1000;
  static const maxCalls = 200;

  File? _file;
  Future<void> _write = Future.value();

  /// 接上日志文件:读回上次留下的,之后的都追加进去。测试里不接,只在内存里。
  Future<void> attach(File file) async {
    _file = file;
    final calls = <LlmCall>[];
    final events = <LlmEvent>[];
    var lines = 0;
    try {
      if (await file.exists()) {
        for (final line in await file.readAsLines()) {
          if (line.trim().isEmpty) continue;
          lines++;
          try {
            final j = jsonDecode(line) as Map<String, dynamic>;
            if (j['call'] == true) {
              calls.add(LlmCall._fromJson(j));
            } else {
              events.add((
                time: DateTime.parse(j['time'] as String),
                kind: LlmEventKind.values.byName(j['kind'] as String),
                model: j['model'] as String,
                message: j['message'] as String,
              ));
            }
          } catch (_) {
            // 坏掉的一行(写到一半关了机)跳过。
          }
        }
      }
    } on FileSystemException catch (e) {
      debugPrint('读模型日志失败:$e');
      return;
    }
    // 追加的顺序是说完的先后;界面按开始的时间,新的在前。
    calls.sort((a, b) => b.time.compareTo(a.time));
    _calls = List.unmodifiable([..._calls, ...calls].take(maxCalls));
    _events = List.unmodifiable([..._events, ...events.reversed].take(_max));
    notifyListeners();
    // 超出上限的旧记录丢掉,文件跟着重写成只剩留下的这些。
    if (lines >
        calls.length.clamp(0, maxCalls) + events.length.clamp(0, _max)) {
      _append(rewrite: true);
    }
  }

  /// 排队写文件;[line] 为 null 且 [rewrite] 时把内存里的整份重写进去。
  void _append({Map<String, dynamic>? line, bool rewrite = false}) {
    final file = _file;
    if (file == null) return;
    final text = rewrite
        ? [
            for (final e in _events.reversed) _eventJson(e),
            for (final c in _calls.reversed)
              if (c.took != null) c._toJson(),
          ].map((j) => '${jsonEncode(j)}\n').join()
        : '${jsonEncode(line)}\n';
    _write = _write.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(
          text,
          mode: rewrite ? FileMode.write : FileMode.append,
          flush: true,
        );
      } on FileSystemException catch (e) {
        debugPrint('写模型日志失败:$e');
      }
    });
  }

  static Map<String, dynamic> _eventJson(LlmEvent e) => {
    'time': e.time.toIso8601String(),
    'kind': e.kind.name,
    'model': e.model,
    'message': e.message,
  };

  /// 排着的都写完了(关窗前等它)。
  /// 没接文件时现给一个:[_write] 可能建在测试的假时钟里,在真时钟里等不来。
  Future<void> flushed() => _file == null ? Future.value() : _write;

  /// 最近的请求,新的在前。
  List<LlmCall> _calls = const [];
  List<LlmCall> get calls => _calls;

  /// 记下一次刚发出的请求;结束时调 [finishCall]。
  LlmCall startCall(String name, LlmRequest request) {
    final call = LlmCall(
      time: DateTime.now(),
      name: name,
      model: request.model,
      messages: request.messages,
      images: request.images.values.fold(0, (n, list) => n + list.length),
    );
    _calls = List.unmodifiable([call, ..._calls.take(maxCalls - 1)]);
    notifyListeners();
    return call;
  }

  void finishCall(LlmCall call, {String? error}) {
    call
      ..error = error
      ..took = DateTime.now().difference(call.time);
    _append(line: call._toJson());
    _countUsage(call);
    notifyListeners();
  }

  /// 记进统计页:按接口分,名字后面的模型名去掉。接口没报用量的(点了停止、本来就不报)按字数估;
  /// 一个字没回就失败的不算。
  static void _countUsage(LlmCall call) {
    final said = '${call.output}';
    final used =
        call.usage ??
        (said.isEmpty
            ? null
            : (
                input: call.messages.fold(
                  call.images * imageTokenEstimate,
                  (n, m) => n + estimateTokens(m['content'] ?? ''),
                ),
                cached: 0,
                output: estimateTokens(said),
              ));
    if (used == null) return;
    final model = ' · ${call.model}';
    usageStats.addTokens(
      call.name.endsWith(model)
          ? call.name.substring(0, call.name.length - model.length)
          : call.name,
      used,
    );
  }

  /// 接口报了这次请求的用量。
  void reportUsage(LlmCall call, LlmUsage usage) {
    if (call.usage == usage) return;
    call.usage = usage;
    notifyListeners();
  }

  /// 记着的这些请求一共用了多少;一次都没报过是 null。
  LlmUsage? get totalUsage {
    LlmUsage? sum;
    for (final c in _calls) {
      if (c.usage case final u?) {
        sum = (
          input: (sum?.input ?? 0) + u.input,
          cached: (sum?.cached ?? 0) + u.cached,
          output: (sum?.output ?? 0) + u.output,
        );
      }
    }
    return sum;
  }

  List<LlmEvent> _events = const [];
  List<LlmEvent> get events => _events;

  /// 上次打开面板之后新出的问题(不算停止)。
  int _unseen = 0;
  int get unseen => _unseen;

  void add(LlmEventKind kind, String model, String message) {
    final event = (
      time: DateTime.now(),
      kind: kind,
      model: model,
      message: message,
    );
    _events = List.unmodifiable([event, ..._events.take(_max - 1)]);
    _append(line: _eventJson(event));
    // 停止和「回覆走工具呼叫」不是问题,不点亮左侧栏的提醒。
    if (kind != LlmEventKind.stopped && kind != LlmEventKind.replyTool) {
      _unseen++;
    }
    debugPrint('模型日志 [${kind.name}] $model:$message');
    notifyListeners();
  }

  void markSeen() {
    if (_unseen == 0) return;
    _unseen = 0;
    notifyListeners();
  }

  void clear() {
    _events = const [];
    _calls = const [];
    _unseen = 0;
    _append(rewrite: true);
    notifyListeners();
  }
}

final llmLog = LlmLog();

/// 回复没写完的原因,给人看的一句话(回复下面和模型日志里共用)。
String cutReason(LlmCut cut) => switch (cut) {
  LlmCut.length => tr('没写完:到了输出上限'),
  LlmCut.blocked => tr('没写完:被接口拦下了'),
  LlmCut.broken => tr('没写完:连接提前结束了'),
};

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/llm_log.dart';
import 'package:penna/core/harness/providers/llm_router.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/ui/core/llm_log_view.dart';
import 'package:penna/ui/core/theme.dart';

LlmRequest _req(String key) => LlmRequest(
  baseUrl: 'https://$key.example',
  model: 'm-$key',
  apiKey: key,
  messages: const [
    {'role': 'system', 'content': '你是助手'},
    {'role': 'user', 'content': '画一只猫'},
  ],
);

void main() {
  setUp(llmLog.clear);

  test('每次请求都记下发了什么、回了什么、出没出错', () async {
    final out = await streamWithFailover(
      [('甲', _req('a')), ('乙', _req('b'))],
      (req) => req.apiKey == 'a'
          ? Stream.error(const LlmException('接口返回 500'))
          : Stream.fromIterable(['<think>想一下</think>\n\n', '好的']),
    ).join();

    expect(out, contains('好的'));
    // 新的在前。
    final [second, first] = llmLog.calls;
    expect(first.name, '甲');
    expect(first.error, '接口返回 500');
    expect(first.took, isNotNull);
    expect(second.name, '乙');
    expect(second.model, 'm-b');
    expect(second.error, isNull);
    expect(second.messages.last['content'], '画一只猫');
    expect('${second.output}', '<think>想一下</think>\n\n好的');

    llmLog.clear();
    expect(llmLog.calls, isEmpty);
  });

  test('接口报的用量记在那次请求上,照样交给要它的人;合计只算报过的', () async {
    LlmUsage? told;
    final req = LlmRequest(
      baseUrl: 'https://a.example',
      model: 'm-a',
      apiKey: 'a',
      messages: const [
        {'role': 'user', 'content': '画一只猫'},
      ],
      onUsage: (u) => told = u,
    );
    Stream<String> say(LlmRequest r) {
      r.onUsage?.call((input: 12000, cached: 9000, output: 345));
      return Stream.value('好的');
    }

    await streamWithFailover([('甲', req)], say).join();
    // 没人要用量的请求(润色、反推)也记。
    await streamWithFailover([('乙', _req('b'))], say).join();
    await streamWithFailover([
      ('丙', _req('c')),
    ], (_) => Stream.value('好')).join();
    expect(told, (input: 12000, cached: 9000, output: 345));
    expect(llmLog.calls.map((c) => c.usage?.input), [null, 12000, 12000]);
    expect(llmLog.totalUsage, (input: 24000, cached: 18000, output: 690));
    llmLog.clear();
    expect(llmLog.totalUsage, isNull);
  });

  test('日志写进文件,重开软件读回来;清空连文件一起清', () async {
    final dir = await Directory.systemTemp.createTemp('penna-llmlog');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/llm_log.jsonl');

    final log = LlmLog();
    await log.attach(file);
    log.add(LlmEventKind.failover, 'A', '429');
    final call = log.startCall('甲', _req('a'));
    call.output.write('<think>想</think>好的');
    log.reportUsage(call, (input: 100, cached: 40, output: 7));
    log.finishCall(call);
    // 还没说完的不写。
    log.startCall('乙', _req('b'));
    await log.flushed();

    final again = LlmLog();
    await again.attach(file);
    final c = again.calls.single;
    expect(c.name, '甲');
    expect(c.messages.last['content'], '画一只猫');
    expect('${c.output}', '<think>想</think>好的');
    expect(c.usage, (input: 100, cached: 40, output: 7));
    expect(c.took, isNotNull);
    expect(again.events.single.message, '429');
    expect(again.unseen, 0);

    again.clear();
    await again.flushed();
    final third = LlmLog();
    await third.attach(file);
    expect(third.calls, isEmpty);
    expect(third.events, isEmpty);
  });

  test('损坏的 UTF-8 行不影响前后记录,清空前的请求结束后不会重新写回来', () async {
    final dir = await Directory.systemTemp.createTemp('penna-llmlog');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/llm_log.jsonl');
    final log = LlmLog();
    await log.attach(file);
    log.add(LlmEventKind.failover, 'A', '400');
    await log.flushed();
    await file.writeAsBytes([0xe4, 0xb8, 10], mode: FileMode.append);
    log.add(LlmEventKind.failover, 'B', '500');
    await log.flushed();
    final back = LlmLog();
    await back.attach(file);
    await back.flushed();
    expect(back.events.map((e) => e.message), ['500', '400']);
    final pending = back.startCall('旧请求', _req('a'));
    back.clear();
    back.finishCall(pending);
    back.finishCall(back.startCall('新请求', _req('b')));
    await back.flushed();
    final again = LlmLog();
    await again.attach(file);
    expect(again.calls.single.name, '新请求');
    expect(again.events, isEmpty);
  });

  test('上次关机时少了最后一个换行,追加的新记录不会和上一条粘在一起', () async {
    final dir = Directory.systemTemp.createTempSync('penna-llmlog');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/llm_log.jsonl');
    final log = LlmLog();
    await log.attach(file);
    log.add(LlmEventKind.retry, 'A', '1');
    await log.flushed();
    file.writeAsStringSync(file.readAsStringSync().trimRight());
    final back = LlmLog();
    await back.attach(file);
    back.add(LlmEventKind.retry, 'B', '2');
    await back.flushed();
    final again = LlmLog();
    await again.attach(file);
    await again.flushed();
    expect(again.events.map((e) => e.message), ['2', '1']);
  });

  testWidgets('模型日志的「请求」列出输入、缓存(占比)、输出;没报的是「—」', (tester) async {
    await tester.runAsync(() async {
      await streamWithFailover([('甲', _req('a'))], (r) {
        r.onUsage?.call((input: 12000, cached: 9000, output: 345));
        return Stream.value('好的');
      }).join();
      await streamWithFailover([
        ('乙', _req('b')),
      ], (_) => Stream.value('好')).join();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLlmLog(context),
            child: const Text('开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('请求'));
    await tester.pumpAndSettle();
    expect(find.text('12.0K'), findsOneWidget);
    expect(find.text('9.0K (75%)'), findsOneWidget);
    expect(find.text('0.3K'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(3));
    expect(
      find.text('最近 200 次 · 输入 12.0K · 缓存 9.0K (75%) · 输出 0.3K'),
      findsOneWidget,
    );
  });

  testWidgets('模型日志的「请求」里点一条:看得到发出去的话、思考和回复', (tester) async {
    await tester.runAsync(
      () => streamWithFailover([
        ('甲', _req('a')),
      ], (_) => Stream.fromIterable(['<think>想一下</think>\n\n', '好的'])).join(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLlmLog(context),
            child: const Text('开'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('请求'));
    await tester.pumpAndSettle();
    expect(find.text('甲'), findsOneWidget);

    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();

    expect(find.text('你是助手'), findsOneWidget);
    expect(find.text('画一只猫'), findsOneWidget);
    expect(find.text('想一下'), findsOneWidget);
    expect(find.text('好的'), findsOneWidget);
  });
}

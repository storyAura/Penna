import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/context_meter.dart';
import 'package:penna/core/harness/llm_log.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/services/comfy_images.dart';
import 'package:penna/data/services/usage_store.dart';
import 'package:penna/ui/features/stats/stats_page.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('penna-usage'));
  tearDown(() => dir.deleteSync(recursive: true));

  final noon = DateTime(2026, 12, 26, 12, 30);
  const some = (input: 900, cached: 300, output: 100);

  test('出图、token、使用时间按天记,重开还在', () {
    final file = File('${dir.path}/usage.json');
    final a = UsageStore()..attach(file);
    expect(a.isNew, isTrue);
    a
      ..addImages(3, noon)
      ..addImages(2, noon.add(const Duration(hours: 1)))
      ..addTokens('DeepSeek', some, noon)
      ..addTokens('DeepSeek', some, noon)
      ..addTokens('Gemini', some, noon.subtract(const Duration(days: 1)));

    final b = UsageStore()..attach(file);
    expect(b.isNew, isFalse);
    final day = b.on(noon);
    expect(day.images, 5);
    expect((day.hours[12], day.hours[13]), (3, 2));
    expect(day.tokens, {'DeepSeek': (input: 1800, cached: 600, output: 200)});
    expect(b.total.tokenTotal, 3000);
    expect(b.on(noon.add(const Duration(days: 1))).images, 0);
  });

  test('使用时间:停手 5 分钟以内的都算,离开更久的那段不算;关窗前零头也记下', () {
    final s = UsageStore();
    DateTime at(int seconds) => noon.add(Duration(seconds: seconds));
    s
      ..touch(at(0))
      ..touch(at(40))
      ..touch(at(240))
      ..touch(at(240 + 3600))
      ..touch(at(240 + 3600 + 30));
    expect(s.on(noon).seconds, 240);
    s.flush(at(4000));
    expect(s.on(noon).seconds, 270);
  });

  test('第一次用:以前的图照文件名补上,读不了的存档留底再从空的开始', () {
    for (final name in [
      'Penna-20261106-153012-1.webp',
      'Penna-20261106-153012-2.webp',
      '别的图.png',
    ]) {
      File('${dir.path}/$name').writeAsBytesSync(const [0]);
    }
    final file = File('${dir.path}/usage.json')..writeAsStringSync('{坏的');
    final s = UsageStore()..attach(file);
    expect(s.isNew, isTrue);
    expect(dir.listSync().where((f) => f.path.contains('.bad-')), hasLength(1));
    s.addPast(savedImageTimes(dir.path), [
      (time: DateTime(2026, 11, 6), api: 'DeepSeek', count: some),
    ]);
    expect(s.isNew, isFalse);
    expect(s.on(DateTime(2026, 11, 6)).hours[15], 2);
    expect(s.on(DateTime(2026, 11, 6)).tokenTotal, 1000);
    expect(savedImageTimes('${dir.path}/没有'), isEmpty);
  });

  test('模型调用按接口记,同一接口的几个模型算在一起;没报用量的按字数估,没回话就失败的不算', () {
    LlmRequest request(String model) => LlmRequest(
      baseUrl: '',
      apiKey: '',
      model: model,
      messages: const [
        {'role': 'user', 'content': '八个字的一句问话'},
      ],
    );
    void call(String name, String model, String said, [LlmUsage? used]) {
      final c = llmLog.startCall(name, request(model));
      c.output.write(said);
      if (used != null) llmLog.reportUsage(c, used);
      llmLog.finishCall(c, error: said.isEmpty ? '连不上' : null);
    }

    call('某家 · m1', 'm1', '好', some);
    call('某家 · m2', 'm2', '好', some);
    call('另一家', 'm3', '四个字啊');
    call('坏的', 'm4', '');
    final tokens = usageStats.on(DateTime.now()).tokens;
    expect(tokens.keys, ['某家', '另一家']);
    expect(tokens['某家'], (input: 1800, cached: 600, output: 200));
    expect(tokens['另一家'], (input: 8, cached: 0, output: 4));
  });

  test('累计的数留三位', () {
    expect(formatTokens(950), '950');
    expect(formatTokens(1240), '1.24K');
    expect(formatTokens(386400), '386K');
    expect(formatTokens(41800000), '41.8M');
  });

  testWidgets('统计页:先写今天的,点热力图上的一格换成那天', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final past = DateTime(now.year, now.month, now.day - 14, 10);
    usageStats
      ..addImages(7, now)
      ..addImages(42, past)
      ..addTokens('旧接口', some, past);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StatsPage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('7 张'), findsOneWidget);
    expect(find.text('49 张'), findsOneWidget);
    expect(find.text('旧接口'), findsOneWidget);

    // 两周前的同一天:往左两列、同一行。
    final heat = tester.getRect(
      find
          .byWidgetPredicate(
            (w) => w is CustomPaint && '${w.painter}'.contains('_HeatPainter'),
          )
          .first,
    );
    final cell = (heat.width - 32 + 3) / 53;
    await tester.tapAt(
      heat.topLeft +
          Offset(32 + cell * 50 + 4, 18 + (now.weekday % 7) * 14 + 5),
    );
    await tester.pumpAndSettle();
    expect(find.text('42 张'), findsOneWidget);
    expect(find.text('旧接口'), findsNWidgets(2));
  });
}

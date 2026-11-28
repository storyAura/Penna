import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/onnx_model.dart';
import 'package:penna/l10n/l10n.dart';
import 'package:penna/ui/core/nav_pages.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';
import 'package:penna/ui/shell.dart';

import 'test_app.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('真实窗口中的流式成稿、工作台存盘和全部一级导航', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      final body = jsonDecode(await utf8.decodeStream(request));
      final chat = (body['messages'] as List).last['content']
          .toString()
          .contains('写一只红狐狸');
      if (chat) requests.add(body['model'] as String);
      final answer = chat ? '<draft>【主体】a red fox</draft>' : '花园里的午后\n夜晚的车站';
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': answer},
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    await startTestApp(tester);
    final shell = tester.widget<AppShell>(find.byType(AppShell));
    final config = shell.config;
    expect(config.legacyFile, isNull);
    const id = 'desktop-smoke';
    config.update(
      config.config
          .putLlm(
            LlmProfile(
              id: id,
              name: id,
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
              model: id,
            ),
          )
          .copyWith(activeLlmId: () => id),
    );
    await config.flushed();
    await tester.pumpAndSettle();
    final composer = find
        .byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText ==
                  tr('Enter 发送 · Shift+Enter 换行 · @ 引用 Skill'),
        )
        .hitTestable();
    await tester.enterText(composer, '写一只红狐狸');
    await tester.tap(find.byTooltip(tr('发送')).hitTestable());
    for (
      var i = 0;
      i < 150 && (requests.isEmpty || shell.vm.isStreaming);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(requests, [id]);
    if (shell.vm.pending != null) shell.vm.acceptDiff();
    expect(shell.vm.finalPrompt, 'a red fox');
    shell.vm.flush();
    final restarted = StudioViewModel(
      config: config,
      streamChat: (_) => const Stream.empty(),
      saveFile: shell.vm.saveFile,
    );
    await restarted.load();
    expect(restarted.finalPrompt, 'a red fox');
    expect(restarted.messages.last.fromUser, isFalse);
    restarted.dispose();
    for (final label in [...navPages.map((p) => navName(p.id)), tr('设置')]) {
      await tester.tap(find.byTooltip(label).hitTestable().first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: label);
    }
  });

  testWidgets('打包的 ONNX Runtime 能加载模型、计算并释放会话', (tester) async {
    final dir = Directory.systemTemp.createTempSync('penna_onnx_smoke_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // 单输入单输出的 Identity 图,固定 [1, 3] float32。
    final file = File('${dir.path}/identity.onnx')
      ..writeAsBytesSync(
        base64Decode(
          'CAk6YgoZCgVpbnB1dBIGb3V0cHV0IghJZGVudGl0eRIScGVubmFfbmF0aXZlX3Ntb2tlWhcKBWlucHV0Eg4KDAgBEggKAggBCgIIA2IYCgZvdXRwdXQSDgoMCAESCAoCCAEKAggDQgQKABAR',
        ),
      );
    final model = await OnnxModel.load(file.path);
    try {
      final data = Float32List.fromList([0.25, 0.5, 0.75]);
      expect(
        await model.run({
          'input': (data: data, shape: [1, 3]),
        }),
        data,
      );
    } finally {
      await model.close();
    }
  });
}

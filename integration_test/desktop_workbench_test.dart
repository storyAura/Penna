import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/local/tagger.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/onnx_model.dart';
import 'package:penna/l10n/l10n.dart';
import 'package:penna/ui/core/nav_pages.dart';
import 'package:penna/ui/features/local/local_model.dart';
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

  testWidgets('双输入打标模型先列出掩码时,按像素输入的尺寸推理', (tester) async {
    final dir = Directory.systemTemp.createTempSync('penna_mask_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final folder = Directory('${dir.path}/OppaiOracle/V1_onnx')
      ..createSync(recursive: true);
    // 自制图:先声明 bool 掩码,再声明 [1,3,2,2] 像素。展平后各通道四个值
    // 权重均为 1/8,偏置为 1/2,将归一化的 [-1,1] 转回 [0,1] 均值。
    File('${folder.path}/model.onnx').writeAsBytesSync(
      base64Decode(
        'CAk6lgMKHQoMcGl4ZWxfdmFsdWVzEgRmbGF0IgdGbGF0dGVuChsKBGZsYXQKAVcSCGNoYW5uZWxz'
        'IgZNYXRNdWwKJAoIY2hhbm5lbHMKBGJpYXMSDXByb2JhYmlsaXRpZXMiA0FkZBIMcGVubmFfY29s'
        'b3JzKpwBCAwIAxABQgFXSpABAAAAPgAAAAAAAAAAAAAAPgAAAAAAAAAAAAAAPgAAAAAAAAAAAAAA'
        'PgAAAAAAAAAAAAAAAAAAAD4AAAAAAAAAAAAAAD4AAAAAAAAAAAAAAD4AAAAAAAAAAAAAAD4AAAAA'
        'AAAAAAAAAAAAAAA+AAAAAAAAAAAAAAA+AAAAAAAAAAAAAAA+AAAAAAAAAAAAAAA+KhgIAxABQgRi'
        'aWFzSgwAAAA/AAAAPwAAAD9aIgoMcGFkZGluZ19tYXNrEhIKEAgJEgwKAggBCgIIAgoCCAJaJgoM'
        'cGl4ZWxfdmFsdWVzEhYKFAgBEhAKAggBCgIIAwoCCAIKAggCYh8KDXByb2JhYmlsaXRpZXMSDgoM'
        'CAESCAoCCAEKAggDQgIQEQ==',
      ),
    );
    File('${folder.path}/selected_tags.csv')
        .writeAsStringSync('0,red\n1,green\n2,blue\n');
    final model = LocalModel(dir: dir, streamChat: (_) => const Stream.empty())
      ..modelFolders = [dir.path];
    addTearDown(model.dispose);
    await model.rescan();
    model.pickTagger(
      taggerModels
          .firstWhere(
            (m) =>
                m.kind == TaggerKind.oppai &&
                m.files.first.startsWith('V1_onnx/'),
          )
          .id,
    );
    for (final (color, label) in [
      (img.ColorRgb8(204, 0, 0), 'red'),
      (img.ColorRgb8(0, 0, 204), 'blue'),
    ]) {
      model.setImage(
        Attachment.image(
          name: 'color.png',
          mime: 'image/png',
          bytes: img.encodePng(img.Image(width: 2, height: 2)..clear(color)),
        ),
      );
      expect(await model.runTagger(), isNull);
      final tag = model.tags!.general.single;
      expect(tag.tag, label);
      expect(tag.prob, closeTo(0.8, 1e-5));
      model.setThresholds(general: 0.9);
      expect(model.tags!.general, isEmpty);
      model.setThresholds(general: 0.7);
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

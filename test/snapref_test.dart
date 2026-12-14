import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/comfy_workflow.dart';
import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/core/harness/plugins/plugin_manifest.dart';
import 'package:penna/data/models/comfy_settings.dart';
import 'package:penna/ui/features/studio/comfy_panel.dart';
import 'package:penna/ui/features/studio/comfy_runner.dart';

import 'fixtures.dart';

// 2026-12-14:SnapRef 角色参考插件(清单的 `nodes`):ComfyUI 出图能放角色参考图。
void main() {
  final text = File('test/fixtures/snapref-moss.json').readAsStringSync();
  // 插件 Penna-SnapRef 的清单(那边改了要跟着换这一份)。
  final plugin = parseManifest(
    File('test/fixtures/snapref-plugin.json').readAsStringSync(),
    pennaVersion: '1.0.5',
  );
  setUp(() => nodeSupports = () => plugin.nodes);
  tearDown(() => nodeSupports = () => const []);

  test('没装插件时不认:没有放图的格子,也没有角色参考的参数', () {
    nodeSupports = () => const [];
    final wf = parseApiWorkflow(text);
    expect(uploadSlots(wf), isEmpty);
    expect(supportedNodes(wf), isEmpty);
    expect(fileSlots(wf).map((s) => s.key), isNot(contains('adapter')));
  });

  test('清单写错的不收', () {
    final good = jsonDecode(
      File('test/fixtures/snapref-plugin.json').readAsStringSync(),
    ) as Map<String, Object?>;
    void refuse(Map<String, Object?> node) => expect(
      () => parseManifest(
        jsonEncode({
          ...good,
          'nodes': [
            {'type': 'X', 'label': 'X', ...node},
          ],
        }),
        pennaVersion: '1.0.5',
      ),
      throwsA(isA<PluginException>()),
    );
    refuse({'type': '*'});
    refuse({
      'images': [
        {'label': '没写输入名'},
      ],
    });
    for (final param in [
      {'input': 'a', 'label': 'a', 'min': 1, 'max': 0},
      {'input': 'a', 'label': 'a', 'min': 0, 'max': 1, 'key': 'steps'},
      {'input': 'a', 'label': 'a', 'min': 0, 'max': 1, 'image': '没有这格'},
    ]) {
      refuse({
        'params': [param],
      });
    }
  });

  test('认出节点里的四个参考图格子、参考强度和保真度、适配器文件', () {
    final wf = parseApiWorkflow(text);
    final slots = uploadSlots(wf);
    expect(slots.map((s) => s.id), [
      for (var i = 1; i <= 4; i++) '11/reference_$i',
    ]);
    // 随软件发的工作流里不带谁的图,不放图时就是普通文生图。
    expect(slots.map((s) => s.value).toSet(), {'none'});
    expect(supportedNodes(wf).single.values.keys.take(2).map((p) => p.input), [
      'strength',
      'fidelity',
    ]);
    expect(
      fileSlots(wf).map((s) => s.key),
      containsAll(['unet_name', 'clip_name', 'vae_name', 'adapter']),
    );
  });

  test('Agent 改保真度和参考强度,超出范围的收回来', () {
    final wf = parseApiWorkflow(text);
    final done = applyComfySet(wf, 'fidelity=0.6 ref_strength=9 steps=20');
    expect(done.changed, ['fidelity=0.6', 'ref_strength=2', 'steps=20']);
    final values = {
      for (final MapEntry(:key, :value) in supportedNodes(
        done.workflow,
      ).single.values.entries)
        key.input: value,
    };
    expect((values['fidelity'], values['strength']), (0.6, 2));
    // 没有角色参考节点的工作流不认这两个键。
    expect(
      () => applyComfySet(defaultWorkflow('m'), 'fidelity=0.6'),
      throwsA(isA<ComfyException>()),
    );
  });

  test('对话里附的图填进参考图格子;出图时只换放了图的,没放的留 none', () async {
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        comfy: const ComfySettings()
            .putFlow((id: 's', name: 'SnapRef Moss', text: text))
            .copyWith(flowId: 's'),
      ),
    );
    final runner = ComfyRunner(config);
    expect(runner.nodeNotes, contains('最多 4 张,都要是同一个角色),现在放着 0 张'));
    expect(
      runner.fillUploads([
        Attachment.image(
          name: 'a.png',
          mime: 'image/png',
          bytes: Uint8List.fromList([1]),
        ),
        Attachment.image(
          name: 'b.png',
          mime: 'image/png',
          bytes: Uint8List.fromList([2]),
        ),
      ]),
      2,
    );
    expect(runner.nodeNotes, contains('现在放着 2 张'));
    expect(runner.settingsForAgent, contains('ref_strength=1 fidelity=1'));

    // 这个文件里有 testWidgets,测试框架会把网络请求都换成 400:这一条里放开。
    final blocked = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = blocked);
    Map<String, Object?>? queued;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final body = await req.fold(<int>[], (a, b) => a..addAll(b));
      if (req.uri.path == '/upload/image') {
        req.response.write('{"name":"up.png","subfolder":""}');
      } else if (req.uri.path == '/prompt') {
        queued = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
        req.response.statusCode = 400;
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    // 假服务器收下单子就回错:只看交上去的工作流。
    await expectLater(
      ComfyClient('http://127.0.0.1:${server.port}')
          .run(text, 'rainy street', uploads: runner.uploadFiles),
      throwsA(isA<ComfyException>()),
    );
    final node = (queued!['prompt'] as Map)['11'] as Map;
    expect(
      [for (var i = 1; i <= 4; i++) (node['inputs'] as Map)['reference_$i']],
      ['up.png', 'up.png', 'none', 'none'],
    );
  });

  testWidgets('侧栏:四行角色参考图、强度和保真度;放了两张图才有各张的权重', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        comfy: const ComfySettings()
            .putFlow((id: 's', name: 'SnapRef Moss', text: text))
            .copyWith(flowId: 's'),
      ),
    );
    final runner = ComfyRunner(config);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ListenableBuilder(
              listenable: Listenable.merge([config, runner]),
              builder: (_, _) => ComfyPanel(runner: runner, config: config),
            ),
          ),
        ),
      ),
    );
    expect(find.text('上传素材 · 4'), findsOneWidget);
    expect(find.text('角色参考图 4'), findsOneWidget);
    expect(find.text('可选'), findsNWidgets(4));
    expect(find.text('参考强度'), findsOneWidget);
    expect(find.text('保真度'), findsOneWidget);
    expect(find.text('图 1 权重'), findsNothing);

    runner
      ..setUpload('11/reference_1', 'a.png')
      ..setUpload('11/reference_2', 'b.png');
    await tester.pump();
    expect(find.text('图 1 权重'), findsOneWidget);
    expect(find.text('图 2 权重'), findsOneWidget);
    expect(find.text('图 3 权重'), findsNothing);
    expect(find.text('可选'), findsNWidgets(2));
  });
}

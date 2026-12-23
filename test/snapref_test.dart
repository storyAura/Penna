import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/comfy_canvas.dart';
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
  // 插件 1.0.0 带的工作流:v1 适配器、4 个格子、节点还没有参考模式。
  final oldText = File('test/fixtures/snapref-moss-v1.json').readAsStringSync();
  const v1 = 'snapref_moss_v1_pre1_fp8.safetensors';
  const v4 = 'snapref_moss_v4.safetensors';
  Map<String, Object?> adapter(Map<String, Object?> wf, String file) =>
      setInput(wf, '11', 'adapter', file);
  Map<String, Object?> node(Map<String, Object?> wf) =>
      ((wf['11']! as Map)['inputs'] as Map).cast<String, Object?>();
  Set<String> keysOf(Map<String, Object?> wf) => {
    for (final n in supportedNodes(wf)) ...[
      for (final c in n.picks.keys) c.key,
      for (final p in n.values.keys)
        if (p.key.isNotEmpty) p.key,
    ],
  };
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
      {
        'input': 'a',
        'label': 'a',
        'min': 0,
        'max': 1,
        'when': {'没有这项': 'x'},
      },
    ]) {
      refuse({
        'params': [param],
      });
    }
    const options = [
      {'value': 'A B', 'label': '甲', 'key': 'a'},
      {'value': true, 'label': '乙', 'key': 'b'},
    ];
    for (final choice in <Map<String, Object?>>[
      {'options': options},
      {'options': options, 'default': '没有这项'},
      {'options': options, 'default': true, 'key': 'cfg'},
      {'options': options, 'default': true, 'item': -1},
      {
        // 给 Agent 改的,每个选项都要有 Agent 用的词。
        'key': 'mode',
        'default': 'A B',
        'options': [
          {'value': 'A B', 'label': '甲'},
        ],
      },
    ]) {
      refuse({
        'choices': [
          {'input': 'a', 'label': 'a', ...choice},
        ],
      });
    }
  });

  test('认出节点里的八个参考图格子、参考强度和保真度、适配器文件', () {
    final wf = parseApiWorkflow(text);
    final slots = uploadSlots(wf);
    expect(slots.map((s) => s.id), [
      for (var i = 1; i <= 8; i++) '11/reference_$i',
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

  test('换适配器:v1 只留角色参考能用的,换回 v4 时原来选的还在', () {
    var wf = parseApiWorkflow(text);
    expect(node(wf)['adapter'], v4);
    expect(keysOf(wf), {'ref_mode', 'people', 'ref_strength', 'fidelity'});
    wf = applyComfySet(wf, 'ref_mode=mix role_2=both people=separate').workflow;
    expect(node(wf)['mode'], 'Mix');
    expect(node(wf)['mix_roles'], startsWith('char,cs,style'));
    expect(node(wf)['multi_character'], true);
    expect(
      keysOf(wf),
      containsAll(['role_1', 'role_8', 'char_strength', 'style_strength']),
    );

    final old = adapter(wf, v1);
    expect(keysOf(old), {'ref_strength', 'fidelity'});
    expect(
      () => applyComfySet(old, 'ref_mode=style'),
      throwsA(isA<ComfyException>()),
    );
    // 交给 ComfyUI 的是 v1 认得的;工作流里存着的不动。
    final sent = node(settleNodes(old));
    expect((sent['mode'], sent['multi_character']), ('Character', false));
    expect(node(old)['mode'], 'Mix');
    final back = settleNodes(adapter(old, v4));
    expect(node(back), node(wf));

    // 只参考画风:没有「几个人」,也没有分开的强度。
    expect(keysOf(applyComfySet(wf, 'ref_mode=style').workflow), {
      'ref_mode',
      'ref_strength',
      'fidelity',
    });
  });

  test('旧工作流没写参考模式:换成 v4 也照样参考角色,不会变成参考画风', () {
    final wf = adapter(parseApiWorkflow(oldText), v4);
    expect(node(wf).containsKey('mode'), isFalse);
    final sent = node(settleNodes(wf));
    expect((sent['mode'], sent['multi_character']), ('Character', false));
    // 「自动」遇上 v4 也是参考画风;旧文件把上传按钮的值错存进这一格的也有。
    for (final junk in ['Auto', 'image']) {
      final odd = setInput(wf, '11', 'mode', junk);
      expect(node(settleNodes(odd))['mode'], 'Character');
    }
    // 接了线的(别的节点给的值)不动。
    final linked = setInput(wf, '11', 'mode', ['3', 0]);
    expect(node(settleNodes(linked))['mode'], ['3', 0]);
    expect(keysOf(linked), isNot(contains('ref_mode')));
    // 不是插件教过的节点原样交上去。
    expect(settleNodes(wf)['8'], wf['8']);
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
            .putFlow((id: 'old', name: '旧的', text: oldText))
            .putFlow((id: 's', name: 'SnapRef Moss', text: text))
            .copyWith(flowId: 'old'),
      ),
    );
    final runner = ComfyRunner(config);
    // v1 和 v4 各有各的话。
    expect(runner.nodeNotes, contains('最多 4 张,都要是同一个角色),现在放着 0 张'));
    expect(runner.nodeNotes, isNot(contains('ref_mode')));
    config.update(
      config.config.copyWith(comfy: config.config.comfy.copyWith(flowId: 's')),
    );
    expect(runner.nodeNotes, contains('SnapRef v4,最多 8 张),现在放着 0 张'));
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
    expect(
      runner.settingsForAgent,
      contains('ref_mode=character people=same ref_strength=1 fidelity=1'),
    );
    // 各张的用途只列放了图的。
    expect(runner.applySet('ref_mode=mix').problem, isNull);
    expect(
      runner.settingsForAgent,
      contains('role_1=character role_2=style ref_strength=1'),
    );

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
      ComfyClient('http://127.0.0.1:${server.port}').run(
        config.config.comfy.flow!.text,
        'rainy street',
        uploads: runner.uploadFiles,
      ),
      throwsA(isA<ComfyException>()),
    );
    final sent = node((queued!['prompt'] as Map).cast<String, Object?>());
    expect(
      [for (var i = 1; i <= 8; i++) sent['reference_$i']],
      ['up.png', 'up.png', for (var i = 3; i <= 8; i++) 'none'],
    );
    expect(sent['mode'], 'Mix');
  });

  testWidgets('侧栏:放一张多出一格;参考模式能选,换成 v1 就收起来', (tester) async {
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
    expect(find.text('上传素材 · 0/8'), findsOneWidget);
    expect(find.text('参考图 2'), findsOneWidget);
    expect(find.text('参考图 3'), findsNothing);
    expect(find.text('可选'), findsNWidgets(2));
    expect(find.text('参考强度'), findsOneWidget);
    expect(find.text('保真度'), findsOneWidget);
    expect(find.text('图 1 权重'), findsNothing);

    runner
      ..setUpload('11/reference_1', 'a.png')
      ..setUpload('11/reference_2', 'b.png');
    await tester.pump();
    expect(find.text('上传素材 · 2/8'), findsOneWidget);
    expect(find.text('参考图 3'), findsOneWidget);
    expect(find.text('参考图 4'), findsNothing);
    expect(find.text('图 1 权重'), findsOneWidget);
    expect(find.text('图 2 权重'), findsOneWidget);
    expect(find.text('图 3 权重'), findsNothing);
    expect(find.text('可选'), findsOneWidget);

    // 参考模式的选项一排摆着,选了「每张图单独定」才有各张的用途和分开的强度。
    expect(find.text('图 1 用途'), findsNothing);
    expect(find.text('画风强度'), findsNothing);
    await tester.tap(find.text('每张图单独定'));
    await tester.pumpAndSettle();
    expect(node(runner.workflow!)['mode'], 'Mix');
    expect(find.text('图 1 用途'), findsOneWidget);
    expect(find.text('图 2 用途'), findsOneWidget);
    expect(find.text('图 3 用途'), findsNothing);
    expect(find.text('画风强度'), findsOneWidget);
    // 第二张图的用途换成「角色+画风」(各张卡片里都有这一段,顶上的参考模式也有)。
    await tester.tap(find.text('角色+画风').last);
    await tester.pumpAndSettle();
    expect(node(runner.workflow!)['mix_roles'], startsWith('char,cs,'));
    // 强度拖滑块,松手写回;数字框直接填,超出范围的收回来,已经到头时框里也改回去。
    await tester.drag(find.byType(Slider).first, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(node(runner.workflow!)['strength'], 0);
    for (var i = 0; i < 2; i++) {
      await tester.enterText(find.byType(TextField).first, '9');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(node(runner.workflow!)['strength'], 2);
      expect(find.text('2.00'), findsOneWidget);
    }
    // 改了选项,画布的排版还在。
    expect(
      isCanvasWorkflow(jsonDecode(config.config.comfy.flow!.text)),
      isTrue,
    );

    runner.edit((wf) => adapter(wf, v1));
    await tester.pumpAndSettle();
    for (final gone in ['参考模式', '人物', '图 1 用途', '画风强度']) {
      expect(find.text(gone), findsNothing);
    }
    expect(find.text('参考强度'), findsOneWidget);
    expect(find.text('图 1 权重'), findsOneWidget);
    runner.edit((wf) => adapter(wf, v4));
    await tester.pumpAndSettle();
    expect(node(runner.workflow!)['mode'], 'Mix');
    expect(find.text('图 1 用途'), findsOneWidget);
  });
}

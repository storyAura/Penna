import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/comfy_canvas.dart';
import 'package:penna/core/harness/comfy_workflow.dart';
import 'package:penna/data/models/comfy_settings.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/flow/flow_editor_page.dart';
import 'package:penna/ui/features/studio/comfy_panel.dart';
import 'package:penna/ui/features/studio/comfy_runner.dart';

import 'fixtures.dart';

// 2026-12-14:改参数不丢画布排版;工作流连着 ComfyUI 里的文件,那边存了这边自动更新。

typedef _Json = Map<String, Object?>;

_Json _read(String path) => jsonDecode(File(path).readAsStringSync()) as _Json;

_Json _snap() => _read('test/fixtures/snapref-moss.json');

/// 一份没有 Power Lora Loader 的画布:加 LoRA 要新插节点。
_Json _plain() {
  _Json node(
    int id,
    String type,
    List<(String, String, int?)> inputs,
    List<(String, List<int>)> outputs,
    _Json widgets,
  ) => {
    'id': id,
    'type': type,
    'pos': [id * 300, 100],
    'size': [280, 120],
    'mode': 0,
    'inputs': [
      for (final (name, type, link) in inputs)
        {'name': name, 'type': type, 'link': link},
    ],
    'outputs': [
      for (final (type, links) in outputs)
        {'name': type, 'type': type, 'links': links},
    ],
    'widgets_values': [...widgets.values],
    'widgets_values_named': widgets,
  };
  return {
    'last_node_id': 9,
    'last_link_id': 6,
    'nodes': [
      node(
        1,
        'UNETLoader',
        [],
        [
          ('MODEL', [1]),
        ],
        {'unet_name': 'm.safetensors', 'weight_dtype': 'default'},
      ),
      node(
        2,
        'CLIPTextEncode',
        [],
        [
          ('CONDITIONING', [2]),
        ],
        {'text': '{{prompt}}'},
      ),
      node(
        3,
        'KSampler',
        [
          ('model', 'MODEL', 1),
          ('positive', 'CONDITIONING', 2),
          ('latent_image', 'LATENT', 3),
        ],
        [
          ('LATENT', [4]),
        ],
        {'seed': 1, 'control_after_generate': 'randomize', 'steps': 20},
      ),
      node(
        4,
        'EmptyLatentImage',
        [],
        [
          ('LATENT', [3]),
        ],
        {'width': 1024, 'height': 1024},
      ),
      node(
        5,
        'SaveImage',
        [('images', 'IMAGE', 4)],
        [],
        {'filename_prefix': 'x'},
      ),
      // 画布上的说明,编号正好是加 LoRA 时会取的下一个。
      {
        'id': 6,
        'type': 'MarkdownNote',
        'pos': [0, 900],
        'size': [200, 100],
        'mode': 0,
        'widgets_values': ['说明'],
      },
    ],
    'links': [
      [1, 1, 0, 3, 0, 'MODEL'],
      [2, 2, 0, 3, 1, 'CONDITIONING'],
      [3, 4, 0, 3, 2, 'LATENT'],
      [4, 3, 0, 5, 0, 'IMAGE'],
    ],
    'groups': [
      {
        'title': '我的分组',
        'bounding': [250, 20, 900, 300],
      },
    ],
  };
}

_Json _nodeOf(_Json canvas, int id) =>
    (canvas['nodes']! as List).firstWhere((n) => (n as Map)['id'] == id)
        as _Json;

void main() {
  test('改参数写回画布:排版、分组、说明都在,按先后存的值也跟着变', () {
    final canvas = _snap();
    var want = canvasToApi(canvas);
    want = setInput(want, '8', 'steps', 12);
    want = setLatentSize(want, (width: 1216, height: 832));
    want = addLora(want, 'a.safetensors', 0.6);
    final next = patchCanvas(canvas, want)!;
    expect(next['groups'], canvas['groups']);
    expect((next['nodes']! as List).length, (canvas['nodes']! as List).length);
    // ComfyUI 读的是 widgets_values。
    expect((_nodeOf(next, 8)['widgets_values']! as List)[2], 12);
    expect((_nodeOf(next, 6)['widgets_values']! as List).take(2), [1216, 832]);
    expect(loraSlots(canvasToApi(next)).single.strength, 0.6);
    // 原来的没动。
    expect((_nodeOf(canvas, 8)['widgets_values']! as List)[2], 28);
  });

  test('加 LoRA 新插的节点有位置、有接口,不占说明卡片的编号;去掉后线接回去', () {
    final canvas = _plain();
    final next = patchCanvas(
      canvas,
      addLora(canvasToApi(canvas), 'a.safetensors', 0.5),
    )!;
    final lora = (next['nodes']! as List).cast<Map>().singleWhere(
      (n) => n['type'] == 'LoraLoaderModelOnly',
    );
    expect(lora['id'], 7);
    expect(_nodeOf(next, 6)['type'], 'MarkdownNote');
    expect((lora['outputs'] as List).single, containsPair('type', 'MODEL'));
    // 放在最上面一排和分组的上方。
    expect((lora['pos'] as List)[1] as num, lessThan(20 - 60));
    final back = patchCanvas(
      next,
      removeLora(canvasToApi(next), '7', 'lora_name'),
    )!;
    expect(jsonEncode(canvasToApi(back)), jsonEncode(canvasToApi(canvas)));
  });

  test('丢了排版的照底稿找回来,参数留着;不是同一个工作流的不认', () {
    final api = setInput(canvasToApi(_snap()), '8', 'steps', 9);
    final found = restoreCanvas(_snap(), api)!;
    expect(found['groups'], isNotEmpty);
    expect(samplerSlots(canvasToApi(found)).single.values['steps'], 9);
    expect(restoreCanvas(_plain(), api), isNull);
  });

  test('文件改了:Penna 改过的几处带到新版上,同一处两边都改了听文件的', () {
    final base = canvasToApi(_plain());
    var mine = setInput(base, '3', 'steps', 12);
    mine = setLatentSize(mine, (width: 640, height: 960));
    mine = addLora(mine, 'a.safetensors', 0.5);
    final file = _plain();
    (_nodeOf(file, 3)['widgets_values']! as List)[2] = 30;
    (_nodeOf(file, 3)['widgets_values_named']! as Map)['steps'] = 30;
    _nodeOf(file, 4)['pos'] = [5000, 5000];
    final got = mergeIntoCanvas(file, base, mine)!;
    final api = canvasToApi(got);
    expect(samplerSlots(api).single.values['steps'], 30);
    expect(latentSize(api), (width: 640, height: 960));
    expect(loraSlots(api).single.name, 'a.safetensors');
    expect(_nodeOf(got, 4)['pos'], [5000, 5000]);
  });

  // 2026-12-14 用户反馈:同步之后调好的 LoRA 全没了。
  test('Power Lora 的名单跟着带到新版文件上,不会清空', () {
    final base = canvasToApi(_snap());
    var mine = addLora(base, 'a.safetensors', 0.6);
    mine = addLora(mine, 'b.safetensors', 0.4);
    // 文件只是又存了一次,或者改了别处。
    final file = _snap();
    (_nodeOf(file, 8)['widgets_values']! as List)[2] = 40;
    (_nodeOf(file, 8)['widgets_values_named']! as Map)['steps'] = 40;
    for (final theirs in [_snap(), file]) {
      final api = canvasToApi(mergeIntoCanvas(theirs, base, mine)!);
      expect(loraSlots(api).map((l) => (l.name, l.strength)), [
        ('a.safetensors', 0.6),
        ('b.safetensors', 0.4),
      ]);
    }
  });

  group('连着 ComfyUI 里的文件', () {
    late HttpServer server;
    HttpOverrides? blocked;
    final files = <String, String>{};
    var sent = 0;

    setUp(() async {
      // 这个文件里有 testWidgets,测试框架把网络都换成 400:这一组里放开。
      blocked = HttpOverrides.current;
      HttpOverrides.global = null;
      files.clear();
      sent = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final res = req.response;
        final path = Uri.decodeComponent(req.uri.path);
        const dir = '/userdata/workflows/';
        if (path == '/userdata') {
          res.write(jsonEncode([...files.keys]));
        } else if (path.startsWith(dir) && req.method == 'POST') {
          files[path.substring(dir.length)] = await utf8.decoder
              .bind(req)
              .join();
          res.write('"ok"');
        } else if (files[path.startsWith(dir) ? path.substring(dir.length) : '']
            case final text?) {
          final tag = '"${text.hashCode}"';
          if (req.headers.value('if-none-match') == tag) {
            res.statusCode = 304;
          } else {
            sent++;
            res.headers
              ..set('etag', tag)
              ..contentType = ContentType.json;
            res.write(text);
          }
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() async {
      HttpOverrides.global = blocked;
      await server.close(force: true);
    });

    ComfyRunner runnerWith(String name, String text) {
      final config = tempConfig();
      config.update(
        config.config.copyWith(
          comfy: ComfySettings(
            servers: [
              (
                id: comfyLocalId,
                name: '本机',
                url: 'http://127.0.0.1:${server.port}',
              ),
            ],
          ).putFlow((id: 'f', name: name, text: text)).copyWith(flowId: 'f'),
        ),
      );
      return ComfyRunner(config);
    }

    test('同名的自动连上、找回排版;那边存了这边更新,没变时不再传', () async {
      files['我的/SnapRef.json'] = jsonEncode(_snap());
      // 以前在侧栏改过,只剩 API 格式。
      final runner = runnerWith(
        'SnapRef',
        jsonEncode(setInput(canvasToApi(_snap()), '8', 'steps', 9)),
      );
      await runner.syncFlow();
      expect(runner.flowLink?.path, '我的/SnapRef.json');
      expect(
        isCanvasWorkflow(jsonDecode(runner.config.config.comfy.flow!.text)),
        isTrue,
      );
      expect(files.keys, ['我的/SnapRef.json']);

      final before = sent;
      await runner.syncFlow();
      expect(sent, before);
      expect(runner.flowPulledAt, isNull);

      final edited = _snap();
      (_nodeOf(edited, 8)['widgets_values_named']! as Map)['cfg'] = 2.5;
      (_nodeOf(edited, 8)['widgets_values']! as List)[3] = 2.5;
      files['我的/SnapRef.json'] = jsonEncode(edited);
      await runner.syncFlow();
      final values = samplerSlots(runner.workflow!).single.values;
      expect((values['steps'], values['cfg']), (9, 2.5));
      expect(runner.flowPulledAt, isNotNull);
      // 用户的文件没被 Penna 改过。
      expect(files['我的/SnapRef.json'], jsonEncode(edited));

      // 存进设置、读回来还连着。
      final again = ComfySettings.fromJson(
        jsonDecode(jsonEncode(runner.config.config.comfy.toJson())),
      );
      expect(again.flowLinks, runner.config.config.comfy.flowLinks);
    });

    test('没有同名的存一份再连;文件没了说明原因、工作流留着;断开后不再自动连', () async {
      final runner = runnerWith('新的', jsonEncode(_snap()));
      await runner.syncFlow();
      expect(files.keys, ['Penna/新的.json']);
      expect(runner.flowLink?.path, 'Penna/新的.json');

      files.clear();
      await runner.syncFlow();
      expect(runner.flowLinkProblem, isNotNull);
      expect(runner.workflow, isNotNull);

      runner.unlinkFlow();
      await runner.syncFlow();
      expect(runner.flowLink, isNull);
    });

    test('合不到一起时留着 Penna 里的、说明原因;要换成文件里的由用户点', () async {
      // 这份文件里采样器存的控件个数对不上,往里写不进去。
      _Json file({int height = 1024}) {
        final f = _plain();
        (_nodeOf(f, 3)['widgets_values']! as List).add('多出来的');
        (_nodeOf(f, 4)['widgets_values']! as List)[1] = height;
        (_nodeOf(f, 4)['widgets_values_named']! as Map)['height'] = height;
        return f;
      }

      files['A.json'] = jsonEncode(file());
      final runner = runnerWith('A', jsonEncode(_plain()));
      await runner.syncFlow();
      runner.edit((wf) => setInput(wf, '3', 'steps', 7));
      Object? steps() => samplerSlots(runner.workflow!).single.values['steps'];

      // 只是又存了一次,内容没变:当没事。
      files['A.json'] = '${jsonEncode(file())} ';
      await runner.syncFlow();
      expect((steps(), runner.flowLinkProblem), (7, null));

      files['A.json'] = jsonEncode(file(height: 640));
      await runner.syncFlow();
      expect(steps(), 7);
      expect(latentSize(runner.workflow!)!.height, 1024);
      expect(runner.flowClashes, isTrue);
      expect(runner.flowLinkProblem, isNotNull);
      final before = sent;
      await runner.syncFlow();
      expect(sent, before, reason: '同一版不反复重读');
      expect(runner.flowLinkProblem, isNotNull);

      expect(await runner.linkFlow('A.json', replace: true), isNull);
      expect((steps(), runner.flowClashes), (20, false));
      expect(latentSize(runner.workflow!)!.height, 640);
      expect(runner.flowLinkProblem, isNull);
    });

    test('从 ComfyUI 添加:换过去、连着;只是碰巧同名的不连', () async {
      files['普通.json'] = jsonEncode(_plain());
      final runner = runnerWith('普通', jsonEncode(_snap()));
      await runner.syncFlow();
      expect(runner.flowLink, isNull);

      expect(await runner.addFromComfy('普通.json'), isNull);
      expect(runner.workflow!.keys, canvasToApi(_plain()).keys);
      expect(runner.flowLink?.path, '普通.json');
      expect(await runner.addFromComfy('没有.json'), isNotNull);
    });
  });

  test('画布传回来的:能用的存进工作流;没有存图的节点时不存、说明原因;没见过的加进来', () async {
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        comfy: const ComfySettings()
            .putFlow((id: 'f', name: 'A', text: jsonEncode(_snap())))
            .copyWith(flowId: 'f'),
      ),
    );
    final runner = ComfyRunner(config);
    final edited = jsonEncode(
      patchCanvas(_snap(), setInput(canvasToApi(_snap()), '8', 'steps', 9)),
    );
    expect(runner.putCanvas('f', edited), isNull);
    expect(config.config.comfy.flow!.text, edited);

    final broken = _snap();
    (broken['nodes']! as List).removeWhere((n) => (n as Map)['id'] == 10);
    expect(runner.putCanvas('f', jsonEncode(broken)), isNotNull);
    expect(config.config.comfy.flow!.text, edited);
    expect(runner.putCanvas('没了', edited), isNotNull);

    expect(await runner.adoptCanvas('新的', jsonEncode(_plain())), isNull);
    expect(runner.workflowName, '新的');
    expect(config.config.comfy.flows, hasLength(2));
    expect(await runner.adoptCanvas('坏的', jsonEncode(broken)), isNotNull);
    expect(config.config.comfy.flows, hasLength(2));
  });

  // 2026-12-14 用户反馈:改好工作流重新加进来,LoRA 配置全没了。
  test('同一个工作流再加一次,LoRA 配置跟着过来;不相干的不带', () async {
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        comfy: const ComfySettings()
            .putFlow((id: 'f', name: 'A', text: jsonEncode(_snap())))
            .copyWith(flowId: 'f')
            .putLoraPreset((
              server: 'local',
              flow: 'f',
              name: '柔和',
              loras: const [(name: 'a.safetensors', strength: 0.6, on: true)],
            )),
      ),
    );
    final runner = ComfyRunner(config);
    final edited = setInput(canvasToApi(_snap()), '8', 'steps', 9);
    for (final text in [jsonEncode(_snap()), jsonEncode(edited)]) {
      expect(await runner.adoptCanvas('改过的', text), isNull);
      // 编号按时间取,紧挨着加会撞上。
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(runner.flowId, isNot('f'));
      expect(runner.loraPresets.single.name, '柔和');
      expect(runner.loraPresets.single.loras, hasLength(1));
    }
    expect(config.config.comfy.presetsOf('local', 'f'), hasLength(1));

    expect(await runner.adoptCanvas('别的', jsonEncode(_plain())), isNull);
    expect(runner.loraPresets, isEmpty);
  });

  testWidgets('一条 LoRA 都没有时,存进有内容的配置前先问', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        comfy: const ComfySettings()
            .putFlow((id: 'f', name: 'A', text: jsonEncode(_snap())))
            .copyWith(flowId: 'f'),
      ),
    );
    final runner = ComfyRunner(config);
    runner.edit((wf) => addLora(wf, 'a.safetensors', 0.6));
    expect(runner.saveLoraPreset('柔和'), isNull);
    final slot = loraSlots(runner.workflow!).single;
    runner.edit((wf) => removeLora(wf, slot.node, slot.key, name: slot.name));
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: runner,
            builder: (_, _) => ComfyPanel(runner: runner, config: config),
          ),
        ),
      ),
    );
    await tester.pump();
    Future<void> save() async {
      await tester.tap(find.byIcon(Icons.save_outlined));
      await tester.pumpAndSettle();
    }

    await save();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(runner.loraPreset!.loras, hasLength(1));
    await save();
    await tester.tap(find.text('清空'));
    await tester.pump();
    expect(runner.loraPreset!.loras, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('编辑工作流页:打不开内嵌网页时说明原因,能换工作流、能在浏览器里打开', (tester) async {
    final config = tempConfig();
    config.update(
      config.config.copyWith(
        flowWeb: true,
        comfy: const ComfySettings()
            .putFlow((id: 'a', name: '甲', text: jsonEncode(_snap())))
            .putFlow((id: 'b', name: '乙', text: jsonEncode(_plain())))
            .copyWith(flowId: 'a'),
      ),
    );
    final runner = ComfyRunner(config);
    Widget page(bool active) => MaterialApp(
      home: Scaffold(
        body: FlowEditorPage(active: active, runner: runner, prompt: () => ''),
      ),
    );
    // 当作这台电脑没装 WebView2。
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('io.jns.webview.win'),
      (_) async => throw PlatformException(code: 'environment_creation_failed'),
    );
    // 没切到这一页时不开网页。
    await tester.pumpWidget(page(false));
    await tester.pump();
    expect(find.text('重试'), findsNothing);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('在浏览器里打开'), findsOneWidget);
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙').last);
    await tester.pumpAndSettle();
    expect(runner.flowId, 'b');
  }, skip: !Platform.isWindows);

  testWidgets('侧栏显示连着的文件;没连时是「连到 ComfyUI 里的文件」', (tester) async {
    final config = tempConfig();
    void put(ComfySettings next) =>
        config.update(config.config.copyWith(comfy: next));
    put(
      const ComfySettings()
          .putFlow((id: 'f', name: 'A', text: jsonEncode(_snap())))
          .copyWith(flowId: 'f'),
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
    expect(find.text('连到 ComfyUI 里的文件'), findsOneWidget);
    put(
      config.config.comfy.copyWith(
        flowLinks: {
          'f': (server: comfyLocalId, path: 'x/A.json', tag: 't', base: '{}'),
        },
      ),
    );
    await tester.pump();
    expect(find.text('A.json'), findsOneWidget);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/comfy_canvas.dart';
import 'package:penna/core/harness/comfy_workflow.dart';
import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/config_service.dart';
import 'package:penna/ui/core/nav_pages.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/flow/flow_canvas.dart';
import 'package:penna/ui/features/flow/flow_editor_page.dart';
import 'package:penna/ui/features/studio/chat_flow_card.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-14:模拟画布(不用打开 ComfyUI 改工作流)和 Agent 改工作流。

typedef _Json = Map<String, Object?>;

/// 几种节点的资料,写法同 `/object_info`。
final _Json _info = {
  'UNETLoader': _spec(
    {
      'unet_name': [
        ['m.safetensors', 'sub\\n.safetensors'],
      ],
    },
    ['MODEL'],
    title: 'Load Diffusion Model',
  ),
  'CLIPTextEncode': _spec(
    {
      'text': [
        'STRING',
        {'multiline': true},
      ],
    },
    ['CONDITIONING'],
  ),
  'EmptyLatentImage': _spec(
    {
      'width': [
        'INT',
        {'default': 512, 'min': 16, 'max': 16384},
      ],
      'height': [
        'INT',
        {'default': 512, 'min': 16, 'max': 16384},
      ],
    },
    ['LATENT'],
  ),
  'KSampler': _spec(
    {
      'model': ['MODEL'],
      'positive': ['CONDITIONING'],
      'latent_image': ['LATENT'],
      'seed': [
        'INT',
        {'default': 0, 'control_after_generate': true},
      ],
      'steps': [
        'INT',
        {'default': 20, 'min': 1, 'max': 10000},
      ],
    },
    ['LATENT'],
  ),
  'SaveImage': _spec({
    'images': ['IMAGE'],
    'filename_prefix': [
      'STRING',
      {'default': 'ComfyUI'},
    ],
  }, []),
  'UpscaleModelLoader': _spec(
    {
      'model_name': [
        ['4x.pth'],
      ],
    },
    ['UPSCALE_MODEL'],
    title: 'Load Upscale Model',
  ),
  'ImageUpscaleWithModel': _spec(
    {
      'upscale_model': ['UPSCALE_MODEL'],
      'image': ['IMAGE'],
    },
    ['IMAGE'],
    title: 'Upscale Image (using Model)',
  ),
};

_Json _spec(_Json inputs, List<String> outputs, {String? title}) => {
  'input': {'required': inputs},
  'output': outputs,
  'output_name': outputs,
  'display_name': ?title,
  'category': 'test',
};

final _specs = parseNodeSpecs(_info);

/// 「导出 (API)」格式的一个小工作流:SaveImage 直接接在「IMAGE」来源上,省掉解码。
_Json _api() => {
  '1': {
    'class_type': 'UNETLoader',
    'inputs': {'unet_name': 'm.safetensors'},
  },
  '2': {
    'class_type': 'CLIPTextEncode',
    'inputs': {'text': '{{prompt}}'},
  },
  '3': {
    'class_type': 'EmptyLatentImage',
    'inputs': {'width': 832, 'height': 1216},
  },
  '4': {
    'class_type': 'KSampler',
    'inputs': {
      'model': ['1', 0],
      'positive': ['2', 0],
      'latent_image': ['3', 0],
      'seed': 7,
      'steps': 28,
    },
  },
  '5': {
    'class_type': 'VAEDecodeX',
    'inputs': {
      'samples': ['4', 0],
    },
  },
  '6': {
    'class_type': 'SaveImage',
    'inputs': {
      'images': ['5', 0],
      'filename_prefix': 'Penna',
    },
  },
};

FlowDoc _doc() => FlowDoc.parse(jsonEncode(_api()), specs: _specs)!;

/// 工作流列表里有 [_api]、本机存着节点资料、「编辑工作流」开着。
ConfigService _config({bool on = true}) {
  final config = tempConfig();
  File('${config.dir.path}/comfy_nodes/local.json.gz')
    ..createSync(recursive: true)
    ..writeAsBytesSync(gzip.encode(utf8.encode(jsonEncode(_info))));
  config.update(
    config.config.copyWith(
      flowEditor: on,
      comfy: const ComfySettings()
          .putFlow((id: 'f', name: '小工作流', text: jsonEncode(_doc().json)))
          .copyWith(flowId: 'f'),
    ),
  );
  return config;
}

void main() {
  group('不用界面的', () {
    test('节点资料:读、搜、存在本机的那份读回来', () async {
      final steps = _specs['KSampler']!.input('steps')!;
      expect((steps.start, steps.min, steps.isWidget), (20, 1, true));
      expect(_specs['KSampler']!.input('model')!.isWidget, isFalse);
      expect(
        searchNodes(_specs, 'upscale image').first.type,
        ['ImageUpscaleWithModel'].single,
      );
      final runner = ComfyRunner(_config());
      expect(runner.specs, isEmpty);
      expect((await runner.nodeSpecs()).keys, _info.keys);
      expect(await readNodeCache('没有这个文件'), isNull);
    });

    test('没有排版的排出来:转回去一样,一列列往右', () {
      final doc = _doc();
      expect(jsonEncode(canvasToApi(doc.json)), jsonEncode(_meta(_api())));
      expect(doc.node('4')!.x, greaterThan(doc.node('1')!.x));
      expect(doc.node('6')!.x, greaterThan(doc.node('4')!.x));
      expect(doc.wires, hasLength(5));
    });

    test('一步步改,撤销、重做', () {
      final doc = _doc();
      final before = doc.text;
      expect(doc.setField('4', 'steps', 12), isTrue);
      final id = doc.add('UNETLoader', 0, 900);
      doc.connect(id, 0, '4', 'model');
      expect(samplerSlots(canvasToApi(doc.json)).single.values['steps'], 12);
      expect(modelSlots(canvasToApi(doc.json)).single.node, id);
      doc.disconnect('4', 'model');
      expect(
        doc.wires.where((w) => w.to == '4' && w.input == 'model'),
        isEmpty,
      );
      doc.bypass({'2'}, on: true);
      expect(doc.node('2')!.off, isTrue);
      final copy = doc.duplicate({'4'}).single;
      expect(doc.node(copy)!.inputs.every((p) => p.link == null), isTrue);
      doc.remove({copy, id});
      while (doc.canUndo) {
        doc.undo();
      }
      expect(doc.text, before);
      doc.redo();
      expect(doc.node('4')!.fields.last.value, 12);
    });

    test('Agent 的改动:加两个节点接在中间;去掉节点时前后接上', () {
      final doc = _doc();
      final before = doc.text;
      final done = applyFlowOps(doc, [
        {'op': 'add', 'id': 'm', 'type': 'UpscaleModelLoader'},
        {
          'op': 'add',
          'id': 'up',
          'type': 'ImageUpscaleWithModel',
          'inputs': {
            'upscale_model': ['m', 'UPSCALE_MODEL'],
            'image': ['5', 0],
          },
        },
        {
          'op': 'set',
          'node': '6',
          'inputs': {
            'images': ['up', 0],
          },
        },
        {
          'op': 'set',
          'node': 4,
          'inputs': {'steps': '30'},
        },
      ]);
      expect(done.problems, isEmpty);
      expect(done.changes, hasLength(4));
      final api = canvasToApi(doc.json);
      expect((api['6']! as Map)['inputs']['images'], ['8', 0]);
      expect((api['4']! as Map)['inputs']['steps'], 30);
      // 新节点不压着别的。
      final boxes = [
        for (final n in doc.nodes) Rect.fromLTWH(n.x, n.y - 30, n.w, n.h + 30),
      ];
      for (final (i, a) in boxes.indexed) {
        for (final b in boxes.skip(i + 1)) {
          expect(a.overlaps(b), isFalse);
        }
      }

      expect(
        applyFlowOps(doc, [
          {'op': 'remove', 'node': '8'},
        ]).problems,
        isEmpty,
      );
      expect((canvasToApi(doc.json)['6']! as Map)['inputs']['images'], [
        '5',
        0,
      ]);
      // 一份改动是一步。
      doc
        ..undo()
        ..undo();
      expect(doc.text, before);
    });

    test('Agent 写错的:说清错在哪,一处都不改', () {
      final doc = _doc();
      final before = doc.text;
      String why(Map<String, Object?> op) =>
          applyFlowOps(doc, [op]).problems.join('\n');
      expect(why({'op': 'add', 'type': 'Nope'}), contains('没有「Nope」节点'));
      expect(
        why({
          'op': 'set',
          'node': '4',
          'inputs': {'step': 3},
        }),
        contains('它有:model'),
      );
      expect(
        why({
          'op': 'set',
          'node': '4',
          'inputs': {'steps': 0},
        }),
        contains('1 到 10000'),
      );
      expect(
        why({
          'op': 'set',
          'node': '1',
          'inputs': {'unet_name': 'x'},
        }),
        contains('能选:m.safetensors'),
      );
      expect(
        why({
          'op': 'set',
          'node': '4',
          'inputs': {
            'model': ['3', 0],
          },
        }),
        contains('要接 MODEL'),
      );
      expect(
        why({'op': 'add', 'type': 'ImageUpscaleWithModel'}),
        contains('还没接线'),
      );
      expect(why({'op': 'set', 'node': '99'}), contains('没有 99 号'));
      expect(doc.text, before);
      expect(doc.canUndo, isFalse);
      // 文件夹不同、只有一个同名文件的认得出。
      expect(
        why({
          'op': 'set',
          'node': '1',
          'inputs': {'unet_name': 'n.safetensors'},
        }),
        isEmpty,
      );
      expect(
        modelSlots(canvasToApi(doc.json)).single.value,
        r'sub\n.safetensors',
      );
      expect(
        parseFlowOps('```json\n[{"op":"remove","node":"1"}]\n```'),
        hasLength(1),
      );
      expect(parseFlowOps('不是 JSON'), isNull);
    });
  });

  group('模拟画布', () {
    Future<(FlowDoc, List<int>)> open(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1600, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final doc = _doc();
      final saves = [0];
      await tester.pumpWidget(
        MaterialApp(
          theme: pennaTheme(),
          home: Scaffold(
            body: FlowCanvas(doc: doc, view: 'f', onChanged: () => saves[0]++),
          ),
        ),
      );
      return (doc, saves);
    }

    /// 工作流里的坐标 → 屏幕上(同 `_fit`:整个看得全、放在正中)。
    Offset Function(double, double) at(WidgetTester tester, FlowDoc doc) {
      final state = tester.state(find.byType(FlowCanvas)) as dynamic;
      // ignore: avoid_dynamic_calls
      return (x, y) => state.toScreen(Offset(x, y)) as Offset;
    }

    testWidgets('拖节点、从接口拉线、删掉、撤销', (tester) async {
      final (doc, saves) = await open(tester);
      final to = at(tester, doc);
      Future<void> drag(Offset a, Offset b) async {
        final mouse = await tester.startGesture(
          a,
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveTo(Offset.lerp(a, b, 0.5)!);
        await mouse.moveTo(b);
        await mouse.up();
        await tester.pump();
      }

      final one = doc.node('1')!;
      await drag(
        to(one.x + 40, one.y - 14),
        to(one.x + 40, one.y - 14) + const Offset(0, -60),
      );
      expect(doc.node('1')!.y, lessThan(one.y - 30));
      expect(saves[0], 1);

      // 拖到一半被系统打断:拖到哪算哪,马上存。
      final two = doc.node('2')!;
      final cut = await tester.startGesture(
        to(two.x + 40, two.y - 14),
        kind: PointerDeviceKind.mouse,
      );
      await cut.moveBy(const Offset(-50, 0));
      await cut.cancel();
      await tester.pump();
      expect(doc.node('2')!.x, lessThan(two.x));
      expect(saves[0], 2);

      // 把采样器的 model 从 1 拿下来扔在空白处:断开。
      final four = doc.node('4')!;
      final port = to(four.x, four.y + 6 + 11);
      await drag(port, to(four.x - 60, four.y + 700));
      expect(
        doc.wires.where((w) => w.to == '4' && w.input == 'model'),
        isEmpty,
      );
      // 再从 1 的输出拉回来。
      final out = doc.node('1')!;
      await drag(to(out.x + out.w, out.y + 6 + 11), port);
      expect(
        doc.wires.singleWhere((w) => w.to == '4' && w.input == 'model').from,
        '1',
      );

      await tester.tapAt(to(four.x + 80, four.y - 14));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(doc.node('4'), isNull);
      await tester.tap(find.byIcon(Icons.undo));
      await tester.pump();
      expect(doc.node('4'), isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('点标题左边的箭头收起、展开;双击标题也行', (tester) async {
      final (doc, saves) = await open(tester);
      final to = at(tester, doc);
      final four = doc.node('4')!;
      bool folded() => doc.node('4')!.collapsed;
      final arrow = to(four.x + 15, four.y - 14);
      await tester.tapAt(arrow);
      await tester.pump(const Duration(seconds: 1));
      expect(folded(), isTrue);
      expect(saves[0], 1);
      await tester.tapAt(arrow);
      await tester.pump(const Duration(seconds: 1));
      expect(folded(), isFalse);

      // 单击标题只是选中。
      final title = to(four.x + 100, four.y - 14);
      await tester.tapAt(title);
      await tester.pump();
      expect(folded(), isFalse);
      await tester.tapAt(title);
      await tester.pump();
      expect(folded(), isTrue);
      // 展开后还能改里面的,存下来的和 ComfyUI 的写法一样。
      final flags =
          (doc.json['nodes']! as List).cast<Map>().firstWhere(
                (n) => n['id'] == 4,
              )['flags']
              as Map;
      expect(flags, {'collapsed': true});
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('双击空白处加节点;点一项改数字,超出范围的不收', (tester) async {
      final (doc, _) = await open(tester);
      final to = at(tester, doc);
      const empty = Offset(800, 60);
      await tester.tapAt(empty);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(empty);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'upscale model');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load Upscale Model'));
      await tester.pumpAndSettle();
      expect(doc.node('7')!.type, 'UpscaleModelLoader');

      final four = doc.node('4')!;
      // 三个接口,下面是 seed、steps。
      final steps = to(four.x + 60, four.y + 6 + 3 * 22 + 4 + 27 + 12);
      Future<void> fill(String v) async {
        await tester.tapAt(steps);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), v);
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
      }

      await fill('12');
      expect(doc.node('4')!.fields.last, (name: 'steps', value: 12));
      await fill('0');
      expect(doc.node('4')!.fields.last.value, 12);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  // 2026-12-14 用户要求:改好后要有按钮确认。
  testWidgets('页面默认是模拟画布,不用连上 ComfyUI;点「保存修改」才存,「放弃修改」回到原来', (tester) async {
    tester.view
      ..physicalSize = const Size(1600, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = _config();
    final runner = ComfyRunner(config);
    await tester.runAsync(runner.nodeSpecs);
    Widget page(bool active) => MaterialApp(
      home: Scaffold(
        body: FlowEditorPage(active: active, runner: runner, prompt: () => ''),
      ),
    );
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    FlowCanvas canvas() => tester.widget<FlowCanvas>(find.byType(FlowCanvas));
    Object? saved() => samplerSlots(runner.workflow!).single.values['steps'];
    Object? shown() => canvas().doc.node('4')!.fields.last.value;
    Future<void> change(int steps) async {
      canvas().doc.setField('4', 'steps', steps);
      canvas().onChanged();
      await tester.pumpAndSettle();
    }

    expect(find.text('保存修改'), findsNothing);
    await change(9);
    expect(find.text('有修改没保存'), findsOneWidget);
    expect(saved(), 28);
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect((shown(), saved()), (28, 28));
    expect(find.text('保存修改'), findsNothing);

    // 改着的时候离开再回来、侧栏又改了别的:都留着,存的时候合在一起。
    await change(9);
    await tester.pumpWidget(page(false));
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    runner.edit((wf) => setLatentSize(wf, (width: 640, height: 960)));
    await tester.pumpAndSettle();
    expect((shown(), saved()), (9, 28));
    final doc = canvas().doc;
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(saved(), 9);
    expect(latentSize(runner.workflow!), (width: 640, height: 960));
    expect(find.text('保存修改'), findsNothing);
    expect(canvas().doc, isNot(same(doc)), reason: '侧栏改的尺寸要显示出来');

    // 只有画布改过时不重读,撤销还在。
    await change(11);
    final same_ = canvas().doc;
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(canvas().doc, same(same_));
    expect(canvas().doc.canUndo, isTrue);

    // 还跑不了的不让存。
    canvas().doc.remove({'6'});
    canvas().onChanged();
    await tester.pumpAndSettle();
    expect(canvas().onSave, isNull);
    expect(saved(), 11);
  });

  test('实验性功能关着时图标栏没有这一页,开着才有', () {
    bool shown(AppConfig c) =>
        orderedNav(const [], hide: hiddenNav(c)).any((p) => p.id == 'flow');
    expect(shown(const AppConfig()), isFalse);
    expect(shown(const AppConfig(flowEditor: true)), isTrue);
    final again = AppConfig.fromJson(
      jsonDecode(jsonEncode(const AppConfig(flowEditor: true, flowWeb: true)))
          as Map<String, dynamic>,
    );
    expect((again.flowEditor, again.flowWeb), (true, true));
  });

  group('Agent 改工作流', () {
    const llm = LlmProfile(
      id: 'x',
      name: 'X',
      baseUrl: 'http://127.0.0.1:1/v1',
      model: 'm',
    );
    const good =
        '在最后加一步放大。<edit-workflow>['
        '{"op":"add","id":"m","type":"UpscaleModelLoader"},'
        '{"op":"add","id":"u","type":"ImageUpscaleWithModel",'
        '"inputs":{"upscale_model":["m",0],"image":["5",0]}},'
        '{"op":"set","node":"6","inputs":{"images":["u",0]}}]</edit-workflow>';

    Future<(StudioViewModel, List<LlmRequest>)> ask(
      List<String> replies, {
      bool on = true,
    }) async {
      final config = _config(on: on);
      config.update(config.config.putLlm(llm));
      final seen = <LlmRequest>[];
      final vm = StudioViewModel(
        config: config,
        streamChat: (r) {
          seen.add(r);
          return Stream.value(replies[seen.length - 1]);
        },
      );
      addTearDown(vm.dispose);
      await vm.comfy.nodeSpecs();
      vm.send('出图之后再放大一倍');
      await pumpEventQueue(times: 60);
      return (vm, seen);
    }

    test('先看工作流、找节点,写错的交回去重写;对的等用户同意才改,能撤销', () async {
      final (vm, seen) = await ask([
        '<read-workflow></read-workflow><find-nodes>upscale</find-nodes>',
        '<edit-workflow>[{"op":"add","type":"没有的"}]</edit-workflow>',
        good,
      ]);
      expect(seen, hasLength(3));
      expect(
        '${seen.first.messages.first['content']}',
        contains('<edit-workflow>'),
      );
      final looked = '${seen[1].messages.last['content']}';
      expect(looked, contains('#4 KSampler'));
      expect(looked, contains('ImageUpscaleWithModel'));
      expect('${seen[2].messages.last['content']}', contains('没有「没有的」节点'));

      final before = vm.config.config.comfy.flow!.text;
      var reply = vm.messages.last;
      expect(reply.flowEdit!.state, flowEditAsk);
      expect(reply.flowEdit!.changes, hasLength(3));
      // 存盘读回来还在。
      expect(
        ChatMessage.fromJson(
          jsonDecode(jsonEncode(reply.toJson())) as Map<String, dynamic>,
        ).flowEdit!.changes,
        reply.flowEdit!.changes,
      );

      expect(vm.acceptFlowEdit(reply), isNull);
      reply = vm.messages.last;
      expect(reply.flowEdit!.state, flowEditDone);
      expect(
        vm.comfy.workflow!.values.map((n) => (n! as Map)['class_type']),
        contains('ImageUpscaleWithModel'),
      );
      expect(vm.canUndoFlowEdit(reply), isTrue);
      vm.undoFlowEdit(reply);
      expect(vm.config.config.comfy.flow!.text, before);
      expect(vm.messages.last.flowEdit!.state, flowEditBack);
    });

    test('改完又动过的不让撤销,免得把后来的改动一起丢了', () async {
      final (vm, _) = await ask([good]);
      vm.acceptFlowEdit(vm.messages.last);
      vm.comfy.edit((wf) => setInput(wf, '4', 'steps', 3));
      expect(vm.canUndoFlowEdit(vm.messages.last), isFalse);
    });

    test('实验性功能关着:不教、不理', () async {
      final (vm, seen) = await ask([good], on: false);
      expect(
        '${seen.single.messages.first['content']}',
        isNot(contains('edit-workflow')),
      );
      expect(vm.messages.last.flowEdit, isNull);
    });

    testWidgets('卡片列出改动,点「同意修改」就改', (tester) async {
      final config = _config();
      final runner = ComfyRunner(config);
      await tester.runAsync(runner.nodeSpecs);
      final time = DateTime(2026, 12, 14);
      final vm = StudioViewModel(
        config: config,
        comfy: runner,
        streamChat: (_) => const Stream.empty(),
        messages: [
          ChatMessage(
            fromUser: false,
            text: good,
            time: time,
            flowEdit: (flow: 'f', changes: const ['加上 放大'], state: flowEditAsk),
          ),
        ],
      );
      addTearDown(vm.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: vm,
              builder: (_, _) =>
                  FlowEditCard(vm: vm, message: vm.messages.last),
            ),
          ),
        ),
      );
      expect(find.text('加上 放大'), findsOneWidget);
      await tester.tap(find.text('同意修改'));
      await tester.pumpAndSettle();
      expect(find.text('已修改'), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(find.text('已撤销'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}

/// [canvasToApi] 会带上标题,比的时候补上。
_Json _meta(_Json api) => {
  for (final MapEntry(:key, :value) in api.entries)
    key: {
      'class_type': (value! as Map)['class_type'],
      'inputs': (value as Map)['inputs'],
      '_meta': {'title': value['class_type']},
    },
};

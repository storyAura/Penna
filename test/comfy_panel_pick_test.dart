import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/comfy_workflow.dart';
import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/core/harness/lora_library.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/data/services/config_service.dart';
import 'package:penna/ui/core/standing_art.dart';
import 'package:penna/ui/features/studio/comfy_panel.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-23:参考图能从角色库里带图的角色选;第一次选 LoRA 自动占一套「新配置」,能改名;
// 模型收进一张卡,点一行在旁边弹出名单。

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

ComfyRunner _runner(ConfigService config, ComfyWorkflow wf) {
  config.update(
    config.config.copyWith(
      comfy: const ComfySettings()
          .putFlow((id: 'f', name: 'Edit', text: jsonEncode(wf)))
          .copyWith(flowId: 'f'),
    ),
  );
  return ComfyRunner(config);
}

Future<void> _pump(
  WidgetTester tester,
  ComfyRunner runner,
  ConfigService config, [
  CharacterStore? characters,
]) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Container(
        alignment: Alignment.topRight,
        width: double.infinity,
        child: SizedBox(
          width: 300,
          child: ListenableBuilder(
            listenable: Listenable.merge([config, runner]),
            builder: (_, _) => ComfyPanel(
              runner: runner,
              config: config,
              characters: characters,
            ),
          ),
        ),
      ),
    ),
  ),
);

/// 起一台本机假 ComfyUI,[lists] 是节点类型 → 下拉输入 → 能选的值;让 [runner] 连上读完名单。
Future<void> _connect(
  WidgetTester tester,
  ComfyRunner runner,
  ConfigService config,
  Map<String, Map<String, List<String>>> lists, {
  Map<String, (double, double)> loraTimes = const {},
}) async {
  final blocked = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = blocked);
  await tester.runAsync(() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      req.response.write(
        req.uri.path == '/experiment/models/loras' && loraTimes.isNotEmpty
            ? jsonEncode([
                for (final MapEntry(key: name, value: (created, modified))
                    in loraTimes.entries)
                  {'name': name, 'created': created, 'modified': modified},
              ])
            : req.uri.path == '/object_info'
            ? jsonEncode({
                for (final MapEntry(key: type, value: inputs) in lists.entries)
                  type: {
                    'input': {
                      'required': {
                        for (final MapEntry(:key, :value) in inputs.entries)
                          key: [value],
                      },
                    },
                  },
              })
            : '{}',
      );
      req.response.close();
    });
    final comfy = config.config.comfy;
    config.update(
      config.config.copyWith(
        comfy: comfy.copyWith(
          servers: [
            (
              id: comfy.serverId,
              name: '本机',
              url: 'http://127.0.0.1:${server.port}',
            ),
          ],
        ),
      ),
    );
    await runner.check(full: true);
  });
  HttpOverrides.global = blocked;
}

void main() {
  test('模型文件显示时去掉文件夹和后缀,精度单独拿出来', () {
    expect(modelLabel('moss_image_base_bf16.safetensors'), (
      name: 'moss_image_base',
      precision: 'bf16',
    ));
    expect(modelLabel(r'moss\qwen3.5_9b_fp8_scaled.safetensors'), (
      name: 'qwen3.5_9b_scaled',
      precision: 'fp8',
    ));
    expect(modelLabel('flux1-dev-Q4_K_S.gguf'), (
      name: 'flux1-dev',
      precision: 'Q4_K_S',
    ));
    expect(modelLabel('flux2-vae.safetensors'), (
      name: 'flux2-vae',
      precision: '',
    ));
  });

  testWidgets('点模型那一行弹出这台 ComfyUI 的名单:眼前的排最前,能搜,点了就换', (tester) async {
    final config = tempConfig();
    final runner = _runner(config, defaultWorkflow('m_bf16.safetensors'));
    await _connect(tester, runner, config, {
      'CheckpointLoaderSimple': {
        'ckpt_name': [
          'a_fp8.safetensors',
          r'sub\b.safetensors',
          'm_bf16.safetensors',
        ],
      },
    });
    expect(runner.knownOptions('CheckpointLoaderSimple', 'ckpt_name'), [
      'a_fp8.safetensors',
      r'sub\b.safetensors',
      'm_bf16.safetensors',
    ]);
    await _pump(tester, runner, config);
    await tester.tap(find.text('Checkpoint'));
    await tester.pumpAndSettle();
    expect(find.text('Checkpoint · 3'), findsOneWidget);
    // 眼前用着的排最前。
    expect(
      tester.getTopLeft(find.text('m').last).dy,
      lessThan(tester.getTopLeft(find.text('a')).dy),
    );
    expect(find.text('sub'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '搜索').last, 'sub');
    await tester.pumpAndSettle();
    expect(find.text('a'), findsNothing);
    await tester.tap(find.text('b'));
    await tester.pumpAndSettle();
    expect(modelSlots(runner.workflow!).single.value, r'sub\b.safetensors');
    expect(find.text('Checkpoint · 3'), findsNothing);
    expect(find.text('b'), findsOneWidget);
  });

  testWidgets('添加 LoRA:名单贴在侧栏左边、能按文件夹看,点几个加几个,再点去掉', (tester) async {
    final config = tempConfig();
    final runner = _runner(config, defaultWorkflow('m.safetensors'));
    await _connect(tester, runner, config, {
      'CheckpointLoaderSimple': {
        'ckpt_name': ['m.safetensors'],
      },
      'LoraLoaderModelOnly': {
        'lora_name': [
          r'Moss\猫娘.safetensors',
          r'Moss\水彩_fp16.safetensors',
          r'Flux\线稿.safetensors',
        ],
      },
    });
    await _pump(tester, runner, config);
    await tester.ensureVisible(find.text('添加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('添加 LoRA · 3'), findsOneWidget);
    expect(find.text('水彩'), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('file-list'))).right,
      lessThanOrEqualTo(tester.getRect(find.byType(ComfyPanel)).left),
    );
    await tester.tap(find.text('Flux').first);
    await tester.pumpAndSettle();
    expect(find.text('猫娘'), findsNothing);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('猫娘'));
    await tester.pumpAndSettle();
    // 不关窗,接着加第二个。
    await tester.tap(find.text('线稿').last);
    await tester.pumpAndSettle();
    List<String> now() => [
      for (final l in loraSlots(runner.workflow!)) loraKey(l.name),
    ];
    expect(now(), unorderedEquals(['猫娘', '线稿']));
    expect(runner.loraPreset?.name, '新配置');
    // 名单里和侧栏里各有一个「猫娘」:名单里的再点就去掉。
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('file-list')),
        matching: find.text('猫娘'),
      ),
    );
    await tester.pumpAndSettle();
    expect(now(), ['线稿']);
    expect(find.text('添加 LoRA · 3'), findsOneWidget);
  });

  testWidgets('添加 LoRA 能按名字、按时间排(新的在前),选了哪种记进设置', (tester) async {
    final config = tempConfig();
    final runner = _runner(config, defaultWorkflow('m.safetensors'));
    // 甲是老文件今天才拷进来的(创建时间新、修改时间旧),也算新的。
    await _connect(
      tester,
      runner,
      config,
      {
        'CheckpointLoaderSimple': {
          'ckpt_name': ['m.safetensors'],
        },
        'LoraLoaderModelOnly': {
          'lora_name': [
            r'A\c.safetensors',
            r'B\a.safetensors',
            r'B\b.safetensors',
          ],
        },
      },
      loraTimes: {
        r'A\c.safetensors': (100, 200),
        r'B\a.safetensors': (50, 60),
        r'B\b.safetensors': (900, 10),
      },
    );
    await _pump(tester, runner, config);
    final blocked = HttpOverrides.current;
    HttpOverrides.global = null;
    await tester.ensureVisible(find.text('添加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pump();
    final byTime = find.text('按时间');
    for (var i = 0; i < 100 && byTime.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    HttpOverrides.global = blocked;
    await tester.pumpAndSettle();
    List<String> order() {
      final list = find.byKey(const ValueKey('file-list'));
      double y(String n) => tester
          .getTopLeft(find.descendant(of: list, matching: find.text(n)))
          .dy;
      return ['a', 'b', 'c']..sort((p, q) => y(p).compareTo(y(q)));
    }

    expect(order(), ['a', 'b', 'c']);
    await tester.tap(byTime);
    await tester.pumpAndSettle();
    expect(order(), ['b', 'c', 'a']);
    final saved = AppConfig.fromJson(config.config.toJson());
    expect(saved.comfy.loraByTime, isTrue);
    await tester.tap(find.text('按名字'));
    await tester.pumpAndSettle();
    expect(order(), ['a', 'b', 'c']);
  });

  testWidgets('参考图从角色库选:只列有图的角色,选好后这一行写角色名', (tester) async {
    final config = tempConfig();
    final store = CharacterStore(config.dir)
      ..put(name: '没图的', prompt: 'a')
      ..put(name: '小绿', prompt: 'b', image: (bytes: _png, ext: 'png'))
      ..put(name: '小红', prompt: 'c', image: (bytes: _png, ext: 'png'));
    final runner = _runner(config, {
      ...defaultWorkflow('m.safetensors'),
      '20': {
        'class_type': 'LoadImage',
        'inputs': {'image': ''},
        '_meta': {'title': '参考人物'},
      },
      '21': {
        'class_type': 'PreviewImage',
        'inputs': {
          'images': ['20', 0],
        },
      },
    });
    await _pump(tester, runner, config, store);

    await tester.tap(find.text('参考人物'));
    await tester.pumpAndSettle();
    expect(find.text('从本机选'), findsOneWidget);
    await tester.tap(find.text('从角色库选'));
    await tester.pumpAndSettle();
    expect(find.byType(StandingArt), findsNWidgets(2));
    expect(find.text('没图的'), findsNothing);

    // 能搜。
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '绿',
    );
    await tester.pumpAndSettle();
    expect(find.byType(StandingArt), findsOneWidget);
    await tester.tap(find.byType(StandingArt));
    await tester.pumpAndSettle();
    expect(runner.uploadFiles['20'], store.find('小绿').single.image);
    expect(find.text('小绿'), findsOneWidget);
  });

  test('第一次选 LoRA 占一套「新配置」;已经有配置就不再占;改名不丢正用着的', () {
    final config = tempConfig();
    final runner = _runner(config, defaultWorkflow('m.safetensors'));
    // 还没选 LoRA:不占。
    runner.claimLoraPreset();
    expect(runner.loraPresets, isEmpty);

    runner
      ..edit((wf) => addLora(wf, 'a.safetensors', 1))
      ..claimLoraPreset();
    expect(runner.loraPreset?.name, '新配置');
    expect(runner.loraPreset?.loras.single.name, 'a.safetensors');
    expect(runner.loraPresetChanged, isFalse);

    // 再加一个:还是那一套,提示要保存。
    runner
      ..edit((wf) => addLora(wf, 'b.safetensors', 1))
      ..claimLoraPreset();
    expect(runner.loraPresets, hasLength(1));
    expect(runner.loraPresetChanged, isTrue);

    expect(runner.renameLoraPreset('新配置', ' 柔和 '), isNull);
    expect(runner.loraPreset?.name, '柔和');
    expect(runner.saveLoraPreset('浓'), isNull);
    expect(runner.renameLoraPreset('浓', '柔和'), contains('柔和'));
    expect(runner.renameLoraPreset('浓', ' '), isNotNull);
    expect(runner.loraPresets.map((p) => p.name), ['柔和', '浓']);
  });

  test('写 {{lora}} 的工作流:占的配置里有选的 LoRA,关掉的也存得住、换得回', () {
    final config = tempConfig();
    final wf = defaultWorkflow('m.safetensors');
    final runner = _runner(config, {
      ...wf,
      '30': {
        'class_type': 'PreviewAny',
        'inputs': {'source': '{{lora}}'},
      },
    });
    expect(usesLoraMark(runner.workflow!), isTrue);
    runner
      ..setLoraText('<lora:a:0.8>')
      ..claimLoraPreset();
    expect(runner.loraPreset?.loras, [(name: 'a', strength: 0.8, on: true)]);

    runner.setLoraOff([(name: 'b', strength: 0.5, on: false)]);
    expect(runner.loraPresetChanged, isTrue);
    expect(runner.saveLoraPreset('新配置'), isNull);
    runner
      ..setLoraText('')
      ..setLoraOff(const []);
    expect(runner.applyLoraPreset(runner.loraPreset!), isNull);
    expect(runner.loraText, '<lora:a:0.8>');
    expect(runner.loraOff, [(name: 'b', strength: 0.5, on: false)]);
  });

  testWidgets('下拉里点笔给 LoRA 配置改名', (tester) async {
    final config = tempConfig();
    final runner = _runner(
      config,
      addLora(defaultWorkflow('m.safetensors'), 'a.safetensors', 1),
    )..claimLoraPreset();
    await _pump(tester, runner, config);
    await tester.ensureVisible(find.text('新配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('改名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '日常',
    );
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(runner.loraPreset?.name, '日常');
    expect(find.text('日常'), findsOneWidget);
  });
}

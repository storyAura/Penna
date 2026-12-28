import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/comfy_workflow.dart';
import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/core/harness/comfyui_progress.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/comfy_images.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

Map<String, Object?> _node(String type, Map<String, Object?> inputs) => {
  'class_type': type,
  'inputs': inputs,
};

/// Flux 默认模板的接法:SamplerCustomAdvanced ← BasicGuider ← FluxGuidance ← CLIPTextEncode。
Map<String, Object?> get _flux => {
  '6': _node('CLIPTextEncode', {
    'text': 'old',
    'clip': ['11', 0],
  }),
  '26': _node('FluxGuidance', {
    'guidance': 3.5,
    'conditioning': ['6', 0],
  }),
  '22': _node('BasicGuider', {
    'model': ['12', 0],
    'conditioning': ['26', 0],
  }),
  '25': _node('RandomNoise', {'noise_seed': 7}),
  '13': _node('SamplerCustomAdvanced', {
    'noise': ['25', 0],
    'guider': ['22', 0],
  }),
};

/// 只有一台、连到本机 [port] 的设置。
ComfySettings _at(int port) => ComfySettings(
  servers: [(id: comfyLocalId, name: '本机', url: 'http://127.0.0.1:$port')],
);

void main() {
  group('prepareWorkflow', () {
    test('有 {{prompt}} 记号就换掉它,种子重摇,原来的不动', () {
      final wf = defaultWorkflow('a.safetensors');
      final out = prepareWorkflow(wf, '1girl, smile');
      expect((out['6'] as Map)['inputs']['text'], '1girl, smile');
      expect((wf['6'] as Map)['inputs']['text'], comfyPromptMark);
      // 负面框不动。
      expect((out['7'] as Map)['inputs']['text'], contains('lowres'));
      final seeds = {
        for (var i = 0; i < 5; i++)
          (prepareWorkflow(wf, 'x')['3'] as Map)['inputs']['seed'],
      };
      expect(seeds.length, greaterThan(1));
    });

    test('没有记号时顺着 KSampler 的 positive 找正面框', () {
      final wf = defaultWorkflow('a')
        ..['6'] = _node('CLIPTextEncode', {
          'text': 'old',
          'clip': ['4', 1],
        });
      final out = prepareWorkflow(wf, 'new');
      expect((out['6'] as Map)['inputs']['text'], 'new');
      expect((out['7'] as Map)['inputs']['text'], contains('lowres'));
    });

    test('Flux:穿过 BasicGuider 和 FluxGuidance', () {
      final out = prepareWorkflow(_flux, 'new');
      expect((out['6'] as Map)['inputs']['text'], 'new');
      expect((out['25'] as Map)['inputs']['noise_seed'], isNot(7));
    });

    test('找不到放提示词的地方就报错', () {
      expect(
        () => prepareWorkflow({
          '1': _node('SaveImage', {'filename_prefix': 'x'}),
        }, 'p'),
        throwsA(isA<ComfyException>()),
      );
    });
  });

  test('拆出图标签:空的、自闭合、带提示词,流式时半截的不显示', () {
    expect(splitGenerate('好<generate-image></generate-image>'), (
      prose: '好',
      asked: true,
      prompt: '',
    ));
    expect(splitGenerate('好<generate-image/>').asked, isTrue);
    expect(
      splitGenerate('<generate-image> a cat </generate-image>').prompt,
      'a cat',
    );
    expect(splitGenerate('好<generate-im').prose, '好');
    expect(splitGenerate('好').asked, isFalse);
  });

  test('进度:大半按采样步数,用了缓存的节点算做完', () {
    final t = ComfyProgressTracker(defaultWorkflow('m'));
    expect(t.handle('status', {}), isNull);
    final cached = t.handle('execution_cached', {
      'nodes': ['4', '6', '7'],
    })!;
    expect(cached, closeTo(0.1 * 3 / 7, 1e-9));
    // 只有一步的不算。
    expect(t.handle('progress', {'node': '4', 'value': 1, 'max': 1}), isNull);
    final half = t.handle('progress', {'node': '3', 'value': 5, 'max': 10})!;
    expect(half, closeTo(cached + 0.45, 1e-9));
    expect(t.handle('progress', {'node': '3', 'value': 5, 'max': 10}), isNull);
    expect(t.handle('execution_cached', {'nodes': 'bad'}), isNull);
  });

  test('旧设置(一个地址、一个工作流)读成列表,存回去再读一样', () {
    final old = ComfySettings.fromJson({
      'url': 'http://10.0.0.2:8188',
      'workflow': '{"1":{"class_type":"SaveImage","inputs":{}}}',
      'workflowName': 'Moss',
      'imageDir': 'D:/img',
    });
    expect(old.server.url, 'http://10.0.0.2:8188');
    expect(old.serverId, comfyLocalId);
    expect(old.flow?.name, 'Moss');
    expect(old.imageDir, 'D:/img');
    expect(ComfySettings.fromJson(null).flow, isNull);
    final again = ComfySettings.fromJson(jsonDecode(jsonEncode(old.toJson())));
    expect(again.toJson(), old.toJson());
    // 选中的 id 对不上时用第一个;删掉眼前那个就换到剩下的第一个。
    final two = const ComfySettings(flowId: 'gone')
        .putFlow((id: 'a', name: 'A', text: '{}'))
        .putFlow((id: 'b', name: 'B', text: '{}'));
    expect(two.flow?.id, 'a');
    expect(two.copyWith(flowId: 'b').removeFlow('b').flow?.id, 'a');
    expect(two.removeFlow('a').removeFlow('b').flow, isNull);
    // 本机那台的 Key 沿用旧键名。
    expect(comfyKeyName(comfyLocalId), 'comfy.key');
  });

  test('同一张图每次拿到的是同一个附件:重建界面时不重新读、不闪', () {
    expect(
      identical(
        comfyImageAttachment('a/x.png'),
        comfyImageAttachment('a/x.png'),
      ),
      isTrue,
    );
    expect(comfyImageAttachment('a/x.webp').mime, 'image/webp');
  });

  test('读 ComfyUI 的历史:新的在前,找回当时的提示词,预览图不算', () {
    Map<String, Object?> run(String text, int at, List<Map> images) => {
      'prompt': [
        0,
        'x',
        prepareWorkflow(defaultWorkflow('m'), text),
        {},
        ['9'],
      ],
      'outputs': {
        '9': {'images': images},
      },
      'status': {
        'status_str': 'success',
        'messages': [
          [
            'execution_start',
            {'timestamp': at - 5},
          ],
          [
            'execution_success',
            {'timestamp': at},
          ],
        ],
      },
    };
    final shots = parseHistory({
      'old': run('a fox', 1000, [
        {'filename': 'a.png', 'type': 'output'},
      ]),
      'new': run('a cat', 2000, [
        {'filename': 'b.png', 'type': 'output'},
        {'filename': 'c.png', 'type': 'output'},
        {'filename': 'tmp.png', 'type': 'temp'},
      ]),
    });
    expect(shots.map((s) => s.file['filename']), ['b.png', 'c.png', 'a.png']);
    expect(shots.first.prompt, 'a cat');
    expect(shots.last.time, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(parseHistory('nope'), isEmpty);
    // 缩略图让 ComfyUI 压成 WebP。
    final client = ComfyClient('http://h:1/', key: 'k');
    expect(
      client.viewUrl(shots.first.file, preview: true),
      'http://h:1/view?filename=b.png&subfolder&type=output&preview=webp%3B75',
    );
    expect(client.headers, {'authorization': 'Bearer k'});
  });

  test('只认 API 格式', () {
    expect(
      () => parseApiWorkflow('{"nodes": [], "links": []}'),
      throwsA(isA<ComfyException>()),
    );
    expect(() => parseApiWorkflow('nope'), throwsA(isA<ComfyException>()));
    expect(parseApiWorkflow(jsonEncode(_flux)).length, 5);
  });

  test('出图时连视频一起要:SaveVideo 记在 images、Video Combine 记在 gifs', () {
    final outputs = {
      '9': {
        'images': [
          {'filename': 'a.mp4', 'type': 'output'},
        ],
        'animated': [true],
      },
      '10': {
        'gifs': [
          {'filename': 'b.webm', 'type': 'output', 'format': 'video/webm'},
        ],
      },
    };
    expect(pickOutputImages(outputs, videos: true).map((f) => f['filename']), [
      'a.mp4',
      'b.webm',
    ]);
    // 档案库的图片分区不要 gifs 里的视频。
    expect(pickOutputImages(outputs).map((f) => f['filename']), ['a.mp4']);
    expect(isVideoFile('x/Penna-1.MP4'), isTrue);
    expect(isVideoFile('a.png'), isFalse);
  });

  test('内置的标准工作流都读得出:提示词、画面大小、输出、参考图', () {
    for (final (name, asset) in standardWorkflows) {
      final wf = parseApiWorkflow(File(asset).readAsStringSync());
      expect(jsonEncode(wf), contains(comfyPromptMark), reason: name);
      expect(latentNodeIds(wf), hasLength(1), reason: name);
      expect(modelSlots(wf), isNotEmpty, reason: name);
      expect(samplerSlots(wf), isNotEmpty, reason: name);
      expect(
        prepareWorkflow(wf, 'a cat', size: (width: 832, height: 1216)),
        isNotEmpty,
      );
    }
  });

  test('认出要上传素材的节点:图片、视频、音频,模型加载器不算', () {
    final slots = uploadSlots({
      '1': {
        'class_type': 'LoadImage',
        'inputs': {'image': 'a.png'},
        '_meta': {'title': '人物'},
      },
      '2': {
        'class_type': 'VHS_LoadVideo',
        'inputs': {'video': 'v.mp4', 'frame_load_cap': 0},
      },
      '3': {
        'class_type': 'LoadAudio',
        'inputs': {'audio': 'a.wav'},
      },
      '4': {
        'class_type': 'LoraLoader',
        'inputs': {'lora_name': 'x.safetensors'},
      },
      '5': {
        'class_type': 'LoadImage',
        'inputs': {
          'image': ['9', 0],
        },
      },
    });
    expect(slots.map((s) => (s.node, s.kind)), [
      ('1', 'image'),
      ('2', 'video'),
      ('3', 'audio'),
    ]);
    expect(slots.first.title, '人物');
    expect(slots.first.value, 'a.png');
  });

  test('LoRA 配置按工作流分开;旧设置的每个工作流各拿一份;复制、拖动工作流', () {
    final old = ComfySettings.fromJson({
      'flows': [
        {'id': 'a', 'name': 'A', 'text': '{}'},
        {'id': 'b', 'name': 'B', 'text': '{}'},
      ],
      'flowId': 'b',
      'loraPresets': [
        {
          'name': '柔和',
          'loras': [
            {'name': 'x.safetensors', 'strength': 0.5, 'on': true},
          ],
        },
      ],
      'loraPreset': '柔和',
    });
    // 旧设置不分服务器:算本机那台的。
    expect(old.presetsOf('local', 'a').single.name, '柔和');
    expect(old.presetsOf('local', 'b').single.name, '柔和');
    expect(old.loraPresetOf, {'local|b': '柔和'});
    // 删了 a 的那一套,b 的还在。
    final cut = old.removeLoraPreset('local', 'a', '柔和');
    expect(cut.presetsOf('local', 'a'), isEmpty);
    expect(cut.presetsOf('local', 'b'), hasLength(1));
    // 存盘读回一样。
    final again = ComfySettings.fromJson(jsonDecode(jsonEncode(old.toJson())));
    expect(again.toJson(), old.toJson());
    // 复制 b 放在它下面,配置、用着哪一套、要上传的素材都跟着复制。
    final copied = old
        .putInput('b', '20', 'D:/ref.png')
        .copyFlow('b', newId: 'c', name: 'B 副本');
    expect(copied.flows.map((f) => f.id), ['a', 'b', 'c']);
    expect(copied.presetsOf('local', 'c').single.name, '柔和');
    expect(copied.loraPresetOf['local|c'], '柔和');
    expect(copied.inputs['c'], {'20': 'D:/ref.png'});
    // 拖动换顺序;删掉工作流时它的配置一起删。
    expect(copied.moveFlow(2, 0).flows.map((f) => f.id), ['c', 'a', 'b']);
    final removed = copied.removeFlow('c');
    expect(removed.presetsOf('local', 'c'), isEmpty);
    expect(removed.loraPresetOf.containsKey('local|c'), isFalse);
    expect(removed.inputs.containsKey('c'), isFalse);
    // 拖动同一个工作流的配置换顺序。
    final two = old.putLoraPreset((
      server: 'local',
      flow: 'b',
      name: '浓',
      loras: const [],
    ));
    expect(
      two
          .moveLoraPreset('local', 'b', 1, 0)
          .presetsOf('local', 'b')
          .map((p) => p.name),
      ['浓', '柔和'],
    );
    // 各台各是各的:云端那台存的,本机那台看不到;删掉那台,它的配置一起删。
    final cloud = old
        .putServer((id: 'cloud', name: '云', url: 'https://x'))
        .putLoraPreset((
          server: 'cloud',
          flow: 'b',
          name: '云端',
          loras: const [],
        ))
        .copyWith(loraPresetOf: {...old.loraPresetOf, 'cloud|b': '云端'});
    expect(cloud.presetsOf('cloud', 'b').map((p) => p.name), ['云端']);
    expect(cloud.presetsOf('local', 'b').map((p) => p.name), ['柔和']);
    final gone = cloud.removeServer('cloud');
    expect(gone.presetsOf('cloud', 'b'), isEmpty);
    expect(gone.loraPresetOf.keys, ['local|b']);
  });

  test('拖动 LoRA 换顺序:槽位不动,名字、权重、开关跟着走', () {
    final wf = {
      '1': {
        'class_type': 'Power Lora Loader (rgthree)',
        'inputs': {
          'lora_1': {'on': true, 'lora': 'a.safetensors', 'strength': 1.0},
          'lora_2': {'on': false, 'lora': 'b.safetensors', 'strength': 0.5},
          'lora_3': {'on': true, 'lora': 'c.safetensors', 'strength': 0.8},
        },
      },
    };
    final out = loraSlots(moveLora(wf, 2, 0));
    expect(out.map((l) => l.name), [
      'c.safetensors',
      'a.safetensors',
      'b.safetensors',
    ]);
    expect(out.map((l) => l.on), [true, true, false]);
    expect(out.map((l) => l.strength), [0.8, 1.0, 0.5]);
  });

  test('有存下来的图就不要预览图', () {
    final files = pickOutputImages({
      '9': {
        'images': [
          {'filename': 'a.png', 'type': 'output'},
        ],
      },
      '10': {
        'images': [
          {'filename': 'b.png', 'type': 'temp'},
        ],
      },
    });
    expect(files.map((f) => f['filename']), ['a.png']);
  });

  group('假的 ComfyUI', () {
    late HttpServer server;
    late Map<String, Object?> queued;
    String? uploaded;
    var polls = 0;
    var posted = 0;
    var pages = 0;
    final sockets = <WebSocket>[];
    Object? forgotten;
    // ComfyUI 用户文件夹里 workflows 下的文件,和存进来的。
    var savedFlows = <String>[];
    final savedTo = <String, String>{};

    setUp(() async {
      polls = 0;
      posted = pages = 0;
      sockets.clear();
      savedFlows = [];
      savedTo.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final res = req.response;
        final path = req.uri.path;
        if (path == '/ws') {
          sockets.add(await WebSocketTransformer.upgrade(req));
          return;
        }
        if (path == '/object_info') {
          res.write(
            jsonEncode({
              'CheckpointLoaderSimple': {
                'input': {
                  'required': {
                    'ckpt_name': [
                      'COMBO',
                      {
                        'options': ['m.safetensors', 'sdxl/m2.safetensors'],
                      },
                    ],
                  },
                },
              },
              'LoraLoaderModelOnly': {
                'input': {
                  'required': {
                    'lora_name': [
                      ['style.safetensors'],
                      {},
                    ],
                  },
                },
              },
            }),
          );
        } else if (path == '/object_info/CheckpointLoaderSimple') {
          res.write(
            jsonEncode({
              'CheckpointLoaderSimple': {
                'input': {
                  'required': {
                    'ckpt_name': [
                      'COMBO',
                      {
                        'options': ['m.safetensors', 'sdxl/m2.safetensors'],
                      },
                    ],
                  },
                },
              },
            }),
          );
        } else if (path == '/object_info/LoraLoaderModelOnly') {
          res.write(
            jsonEncode({
              'LoraLoaderModelOnly': {
                'input': {
                  'required': {
                    'lora_name': [
                      ['style.safetensors'],
                      {},
                    ],
                  },
                },
              },
            }),
          );
        } else if (path == '/userdata' && req.method == 'GET') {
          res.write(jsonEncode(savedFlows));
        } else if (path.startsWith('/userdata/') && req.method == 'POST') {
          savedTo[Uri.decodeComponent(path.substring('/userdata/'.length))] =
              await utf8.decoder.bind(req).join();
          res.write('"ok"');
        } else if (path == '/history' && req.method == 'POST') {
          forgotten = jsonDecode(await utf8.decoder.bind(req).join());
          res.write('{}');
        } else if (path == '/system_stats') {
          res.write(
            jsonEncode({
              'system': {'comfyui_version': '9.9'},
            }),
          );
        } else if (path == '/api/assets') {
          res.write(
            jsonEncode({
              'assets': [
                {'display_name': 'output-$pages.png'},
              ],
              if (++pages < 5) 'next_cursor': 'stale',
            }),
          );
        } else if (path == '/prompt') {
          posted++;
          queued = jsonDecode(
            await utf8.decoder.bind(req).join(),
          ) as Map<String, Object?>;
          res.write(jsonEncode({'prompt_id': 'p1'}));
          // 进度:别人的单子不算,采样器走到一半、走完,整单做完。
          for (final m in [
            {
              'type': 'progress',
              'data': {
                'node': '3',
                'value': 9,
                'max': 10,
                'prompt_id': 'other',
              },
            },
            {
              'type': 'executing',
              'data': {'node': '3', 'prompt_id': 'p1'},
            },
            {
              'type': 'progress',
              'data': {'node': '3', 'value': 5, 'max': 10, 'prompt_id': 'p1'},
            },
            {
              'type': 'progress',
              'data': {'node': '3', 'value': 10, 'max': 10, 'prompt_id': 'p1'},
            },
            {
              'type': 'executing',
              'data': {'node': null, 'prompt_id': 'p1'},
            },
          ]) {
            for (final ws in sockets) {
              ws.add(jsonEncode(m));
            }
          }
          // WebSocket 比 HTTP 更快时也应按任务编号过滤进度。
          if (sockets.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } else if (path == '/history/p1') {
          // 第一次问还没做完。
          res.write(
            jsonEncode(
              ++polls < 2
                  ? {}
                  : {
                      'p1': {
                        'status': {'status_str': 'success'},
                        'outputs': {
                          '9': {
                            'images': [
                              {
                                'filename': 'Penna_0001.png',
                                'subfolder': '',
                                'type': 'output',
                              },
                            ],
                          },
                        },
                      },
                    },
            ),
          );
        } else if (path == '/upload/image') {
          uploaded = await utf8.decoder.bind(req).join();
          res.write(
            jsonEncode({
              'name': 'penna-up.png',
              'subfolder': 'pen',
              'type': 'input',
            }),
          );
        } else if (path == '/view') {
          expect(req.uri.queryParameters['filename'], 'Penna_0001.png');
          res.add([1, 2, 3]);
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });

    tearDown(() async {
      for (final ws in sockets) {
        await ws.close();
      }
      await server.close(force: true);
    });

    test('没导入工作流时用内置文生图和第一个模型,出的图下载回来', () async {
      final client = ComfyClient('http://127.0.0.1:${server.port}/')
        ..poll = Duration.zero;
      final seen = <double>[];
      final images = await client.run('', 'a cat', onProgress: seen.add);
      expect(images.single.name, 'Penna_0001.png');
      expect(seen, isNotEmpty);
      expect(seen.last, greaterThan(0.9));
      expect(seen, orderedEquals([...seen]..sort()));
      expect(seen.first, lessThan(seen.last));
      expect(images.single.bytes, [1, 2, 3]);
      final prompt = queued['prompt'] as Map;
      expect((prompt['6'] as Map)['inputs']['text'], 'a cat');
      expect((prompt['4'] as Map)['inputs']['ckpt_name'], 'm.safetensors');
    });

    test('出图前先传选好的图,换掉加载图片的节点', () async {
      final dir = Directory.systemTemp.createTempSync('penna-up');
      final file = File('${dir.path}/ref.png')..writeAsBytesSync([7, 7, 7]);
      final wf = {
        ...defaultWorkflow('m.safetensors'),
        '20': {
          'class_type': 'LoadImage',
          'inputs': {'image': 'example.png'},
        },
        // 接到输出上,不然导入时会被当成没接线的节点去掉。
        '21': {
          'class_type': 'PreviewImage',
          'inputs': {
            'images': ['20', 0],
          },
        },
      };
      final client = ComfyClient('http://127.0.0.1:${server.port}')
        ..poll = Duration.zero;
      await client.run(jsonEncode(wf), 'edit', uploads: {'20': file.path});
      final prompt = queued['prompt'] as Map;
      expect((prompt['20'] as Map)['inputs']['image'], 'pen/penna-up.png');
      expect(uploaded, contains('name="image"'));
      expect(uploaded, contains('name="overwrite"'));
      dir.deleteSync(recursive: true);
    });

    test('文件名留空又没选的参考图算可选:去掉节点和接它的线', () async {
      final wf = {
        ...defaultWorkflow('m.safetensors'),
        '20': {
          'class_type': 'LoadImage',
          'inputs': {'image': ''},
        },
        '22': {
          'class_type': 'LoadImage',
          'inputs': {'image': 'keep.png'},
        },
        '23': {
          'class_type': 'ImageBatch',
          'inputs': {
            'image1': ['22', 0],
            'image2': ['20', 0],
          },
        },
        '21': {
          'class_type': 'PreviewImage',
          'inputs': {
            'images': ['23', 0],
          },
        },
      };
      final client = ComfyClient('http://127.0.0.1:${server.port}')
        ..poll = Duration.zero;
      await client.run(jsonEncode(wf), 'edit');
      final prompt = queued['prompt'] as Map;
      expect(prompt.containsKey('20'), isFalse);
      expect((prompt['22'] as Map)['inputs']['image'], 'keep.png');
      expect((prompt['23'] as Map)['inputs'], {
        'image1': ['22', 0],
      });
    });

    test('Agent 写了出图标签:出图,图贴回那条回复', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) =>
            Stream.value('好的。<generate-image>【主体】a cat</generate-image>'),
      );
      expect(vm.send('画一只猫'), isNull);
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final reply = vm.messages.last;
      expect(reply.images, hasLength(1));
      expect(File(reply.images.single).readAsBytesSync(), [1, 2, 3]);
      // 标注不带进提示词。
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        'a cat',
      );
      expect(vm.comfy.latestFor('a cat'), reply.images.single);
    });

    test('出图插件:带标注的成稿去掉〔译〕行、按提示词找回那一页;插件的写法进系统提示', () async {
      final service = tempConfig();
      service.update(
        service.config.putLlm(
          const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
        ),
      );
      final seen = <LlmRequest>[];
      final vm = StudioViewModel(
        config: service,
        streamChat: (r) {
          seen.add(r);
          return Stream.value('好');
        },
      )..setText(0, '【画面】a park\n〔译〕公园\n【角色·A】1girl');
      expect(vm.finalPrompt, isNot(contains('【')));
      expect(vm.labeledDraftFor(vm.finalPrompt), '【画面】a park\n【角色·A】1girl');
      expect(vm.labeledDraftFor('别的提示词'), isNull);

      vm.comfy.backendNote = () => '人物各写一段';
      vm.send('画');
      await pumpEventQueue();
      expect(seen.last.messages.first['content'], contains('【出图插件】'));
      expect(seen.last.messages.first['content'], contains('人物各写一段'));
    });

    test('给 SillyTavern 的故事配图:走主聊天、写进 SillyTavern 系列的新一页、出图交回', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      var reply = '<draft>【画面】a fox on a desk</draft>';
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) => Stream.value(reply),
      )..setText(0, 'old page');
      // 没写出图标签:程序照这页的提示词出,图贴在那条回复下面。
      final done = await vm.illustrateStory(
        '她伏在桌上。<details><summary>状态栏</summary>服装: 长靴</details>',
        context: '维尔汀',
      );
      expect(done.problem, isNull);
      expect(done.prompt, 'a fox on a desk');
      expect(done.images, hasLength(1));
      expect(vm.seriesName(vm.series), 'SillyTavern');
      expect(vm.pages, hasLength(2));
      final ask = vm.messages.firstWhere((m) => m.fromUser).text;
      expect(ask, contains('服装: 长靴'));
      expect(ask, isNot(contains('<details>')));
      expect(vm.messages.last.images, done.images);

      // 写了出图标签:等它出的那张,不再多出一张;第二次放进同一个系列的下一页。
      reply = '<draft>【画面】a cat</draft><generate-image></generate-image>';
      final before = vm.comfy.jobs.length;
      final again = await vm.illustrateStory('猫');
      expect(again.problem, isNull);
      expect(again.images, hasLength(1));
      expect(vm.comfy.jobs.length, before + 1);
      expect(vm.pages, hasLength(3));
      expect(vm.pageNumber(vm.pageIndex), 2);

      // 只说话、没写成稿:把它的话交回去。
      reply = '这段剧情我不太明白。';
      final none = await vm.illustrateStory('x');
      expect(none.problem, contains('这段剧情我不太明白'));
    });

    test('选了插件出图时,Agent 出图和 SillyTavern 配图不把 ComfyUI 工作流的尺寸交给插件', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(
              comfy: _at(server.port)
                  .putFlow((
                    id: 'f',
                    name: 'F',
                    text: jsonEncode(
                      setLatentSize(defaultWorkflow('a.safetensors'), (
                        width: 832,
                        height: 1216,
                      )),
                    ),
                  ))
                  // 定了只出横图,工作流是竖的:Penna 把它转成横的交出去。
                  .copyWith(flowId: 'f', orientation: orientationLandscape),
            ),
      );
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) => Stream.value('<draft>【画面】a fox</draft>'),
      );
      expect(vm.comfySize, (
        width: 1216,
        height: 832,
      ), reason: '用 ComfyUI 时把工作流转成横的');
      final sizes = <Object?>[];
      vm.comfy.backendSnapshot = ([_]) => 'settings';
      vm.comfy.viaPlugin = (prompt, size, settings, {lane = '', onCancel}) {
        sizes.add(size);
        return Future.value([
          (name: 'a.png', bytes: Uint8List.fromList([1, 2, 3])),
        ]);
      };
      expect(vm.comfySize, isNull, reason: '插件的尺寸在它自己的面板里定');
      final done = await vm.illustrateStory('她伏在桌上。');
      expect(done.problem, isNull);
      expect(sizes, [null]);
    });

    test('每次出几张:Agent 说了就照办,只管这个系列的不影响别的;开新对话调回 1', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      final replies = [
        '好。<comfy-set>series_batch=2</comfy-set>'
            '<generate-image>a cat</generate-image>',
        '<comfy-set>count=3</comfy-set><generate-image>a dog</generate-image>',
      ];
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) => Stream.value(replies.removeAt(0)),
      );
      Future<void> wait(int n) async {
        for (var i = 0; i < 150 && vm.messages.last.images.length < n; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(vm.messages.last.images, hasLength(n));
      }

      vm.send('这个系列每次出两张');
      await wait(2);
      expect(vm.batch, 2);
      expect(vm.messages.last.toolSummary, contains('每次出 2 张'));
      // 只这一次要三张:不改定好的张数。
      vm.send('这次出三张');
      await wait(3);
      expect(vm.batch, 2);

      // 别的系列不跟着变;全部系列共用的数在侧栏改。
      vm.addPage(newSeries: true);
      expect(vm.batch, 1);
      vm.setBatch(99);
      expect(vm.batch, maxBatch);
      final loaded = StudioViewModel(config: service, streamChat: vm.streamChat)
        ..restore(jsonDecode(jsonEncode(vm.toJson())) as Map<String, dynamic>);
      expect(loaded.batch, maxBatch);
      vm.newChat();
      expect(vm.batch, 1);
      vm.openPage(0);
      expect(vm.batch, 1);
    });

    test('图片自检测:不合格的意见写进对话,Agent 改好再出一张;合格就停', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .putLlm(
              const LlmProfile(
                id: 'b',
                name: 'B',
                baseUrl: 'http://b',
                model: 'n',
              ),
            )
            .copyWith(
              comfy: _at(server.port),
              imageCheck: true,
              imageCheckLlmId: () => 'b',
            ),
      );
      final seen = <LlmRequest>[];
      final replies = [
        '<draft>\n【主体】a cat\n</draft><generate-image></generate-image>',
        '<verdict>fix</verdict>\n【主体】是狗 → 是猫 → 加强 (a cat:1.5)',
        // 忘了写出图标签也会再出一张。
        '改了主体。<draft>\n【主体】a small cat\n</draft>',
        '<verdict>pass</verdict>\n是猫。',
      ];
      final vm = StudioViewModel(
        config: service,
        streamChat: (req) {
          seen.add(req);
          return Stream.value(replies.removeAt(0));
        },
      );
      vm.send('画一只猫');
      for (var i = 0; i < 200 && replies.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await pumpEventQueue();
      expect(vm.isStreaming, isFalse);
      final reviews = vm.messages.where((m) => m.reviewer != null).toList();
      expect(reviews.map((m) => m.text), [
        // 结论留在最前面,权重写法去掉。
        '<verdict>fix</verdict>\n【主体】是狗 → 是猫 → 加强 a cat',
        '<verdict>pass</verdict>\n是猫。',
      ]);
      // 意见下面带着看的那张图。
      expect(reviews.first.images, hasLength(1));
      // 看图的模型照这场对话的 Preset 判断,不许建议负面词和权重。
      final system = seen[1].messages.first['content']!;
      expect(system, contains(service.config.activePreset.systemPrompt));
      expect(system, contains('没有负面提示词'));
      expect(system, contains('不用权重'));
      expect(reviews.first.reviewer, reviewerOther);
      expect(reviews.first.by, 'B');
      // 看图的请求发给指定的模型,带着图、需求和提示词。
      expect(seen[1].model, 'n');
      expect(seen[1].images[1], hasLength(1));
      expect(seen[1].messages[1]['content'], contains('画一只猫'));
      expect(seen[1].messages[1]['content'], contains('a cat'));
      // 意见交给对话的模型去改;改好的直接写进成稿。
      expect(seen[2].model, 'm');
      expect(seen[2].messages.last['content'], contains('【图片自检测】'));
      expect(vm.pending, isNull);
      expect(vm.body, '【主体】a small cat');
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        'a small cat',
      );
      // 意见在对话里自己占一行;存盘读得回来。
      expect(foldLookups(vm.messages).map((r) => r.message.reviewer), [
        null,
        null,
        reviewerOther,
        null,
        reviewerOther,
      ]);
      expect(
        ChatMessage.fromJson(
          jsonDecode(jsonEncode(reviews.first.toJson()))
              as Map<String, dynamic>,
        ).reviewer,
        reviewerOther,
      );
    });

    test('图片自检测:一直不合格最多改设置里那么多次;关着不看', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(
              comfy: _at(server.port),
              imageCheck: true,
              imageCheckTries: 2,
            ),
      );
      var n = 0;
      final vm = StudioViewModel(
        config: service,
        streamChat: (req) {
          final review = req.messages.first['content']!.contains('质检员');
          return Stream.value(
            review
                ? '<verdict>fix</verdict>不对'
                : '<draft>\n【主体】a cat ${++n}\n</draft>'
                      '<generate-image></generate-image>',
          );
        },
      );
      vm.send('画一只猫');
      bool done() => vm.messages.last.toolSummary?.contains('已自动改了') ?? false;
      for (var i = 0; i < 250 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
      expect(n, 1 + 2);
      expect(vm.isStreaming, isFalse);

      service.update(service.config.copyWith(imageCheck: false));
      final before = vm.messages.length;
      vm.send('再来');
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await pumpEventQueue();
      expect(vm.messages, hasLength(before + 2));
    });

    test('小修改只写了改的那段:自动出图出并进去之后的整条,不照标签里抄的半截', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      final vm = StudioViewModel(
        config: service,
        blocks: const [(text: '【主体】a cat\n【背景】a park', pinned: false)],
        streamChat: (_) => Stream.value(
          '<draft>\n【背景】a beach\n</draft>'
          '<generate-image>a beach</generate-image>',
        ),
      );
      expect(vm.send('背景换成海边'), isNull);
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // 改动还在等确认,出的已经是改之后的整条。
      expect(vm.pending, isNotNull);
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        'a cat\na beach',
      );
    });

    test('一条回复写了好几页:默认不自动出图;开了系列连续出图就按页的先后都出', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      const reply =
          '<draft page="1">\n【主体】a cat\n</draft>'
          '<draft page="2">\n【主体】a dog\n</draft>'
          '<generate-image></generate-image>';
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) => Stream.value(reply),
      );
      expect(vm.send('画两页'), isNull);
      await pumpEventQueue();
      expect(vm.pages, hasLength(2));
      expect(vm.comfy.jobs, isEmpty);
      expect(vm.messages.last.toolSummary, contains('没有自动出图'));

      service.update(service.config.copyWith(seriesGenerate: true));
      expect(vm.send('再画两页'), isNull);
      await pumpEventQueue();
      expect(
        [for (final j in vm.comfy.jobs.reversed) j.prompt],
        ['a cat', 'a dog'],
      );
      for (var i = 0; i < 100 && vm.messages.last.images.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(vm.messages.last.images, hasLength(2));
    });

    test('区域控制的 Agent 出图:先放布局,用画板交出去的 JSON,和工作台同一条队列', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      final main = StudioViewModel(
        config: service,
        streamChat: (_) => const Stream.empty(),
      );
      final board = LayoutBoard()..setSize(832, 1216);
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) => Stream.value(
          '<layout>{"width": 832, "height": 1216, "summary": {"caption": "cat"}, '
          '"items": [{"name": "猫", "bbox": [0, 0, 200, 200]}], '
          '"bbox_coord_space": "abs", "bbox_format": "xyxy"}</layout>'
          // 标签里写的字不算:区域控制始终用画板上的布局。
          '<generate-image>a dog</generate-image>',
        ),
        layout: board,
        layoutOnly: true,
        comfy: main.comfy,
      );
      expect(vm.send('排一只猫并出图'), isNull);
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(vm.messages.last.images, hasLength(1));
      expect(board.layout.boxes, hasLength(1));
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        board.json,
      );
      // 按画板的画布尺寸出图,不照工作流里写死的(issue #8)。
      final latent = ((queued['prompt'] as Map)['5'] as Map)['inputs'] as Map;
      expect([latent['width'], latent['height']], [832, 1216]);
      expect(identical(vm.comfy, main.comfy), isTrue);
    });

    test('原图按系列存:同一套进一个文件夹,名字里不能用的字符换掉;没有系列时按天', () {
      final root = Directory.systemTemp.createTempSync('penna_img').path;
      final at = DateTime(2026, 12, 7);
      final bytes = Uint8List.fromList([1, 2, 3]);
      final sep = Platform.pathSeparator;
      final a = saveCloudCopy(root, 'x.png', bytes, at, folder: '凜音: 夏/1 ');
      final b = saveCloudCopy(root, 'x.png', bytes, at, folder: '凜音: 夏/1 ');
      expect(a.path, '$root$sep凜音_ 夏_1${sep}x.png');
      expect(b.path, '$root$sep凜音_ 夏_1${sep}x (1).png');
      expect(
        saveCloudCopy(root, 'x.png', bytes, at).path,
        '$root${sep}26_12_07${sep}x.png',
      );
      expect(folderNameOf('CON'), '');
      // 出图插件出的:文件夹名接上插件名,分得清来源。
      expect(
        saveCloudCopy(root, 'x.png', bytes, at, suffix: 'NovelAI').path,
        '$root${sep}26_12_07_NovelAI${sep}x.png',
      );
      expect(
        saveCloudCopy(
          root,
          'x.png',
          bytes,
          at,
          folder: 'set',
          suffix: 'Nib',
        ).path,
        '$root${sep}set_Nib${sep}x.png',
      );
      // 提示词记在同一个文件夹的小文件里,档案库靠它复制提示词、放回成稿。
      final c = saveCloudCopy(
        root,
        'y.png',
        bytes,
        at,
        folder: 'set',
        prompt: '1girl',
      );
      saveCloudCopy(root, 'z.png', bytes, at, folder: 'set', prompt: '2girls');
      expect(readPromptIndex(c.parent.path), {
        'y.png': '1girl',
        'z.png': '2girls',
      });
      expect(readPromptIndex(a.parent.path), isEmpty);
      expect(folderNameOf(' a. '), 'a');
      expect(folderNameOf(r'a\b|c'), 'a_b_c');
    });

    test('出图插件:带着哪些图、用什么设置,都按排队那一刻的记(之后改了不影响排着的)', () async {
      final service = tempConfig();
      service.update(service.config.copyWith(comfy: _at(server.port)));
      final runner = ComfyRunner(service);
      var using = '参考图 2 · 底图';
      Object? now = 'strength 0.4';
      final used = <Object?>[];
      runner.backendUsing = () => using;
      runner.backendSnapshot = ([_]) => now;
      runner.viaPlugin = (prompt, size, settings, {lane = '', onCancel}) {
        used.add(settings);
        return null;
      };
      final first = runner.generate('a cat');
      final second = runner.generate('a dog');
      // 两张都排上了才改:排着的那张还是点下去那一刻的。
      using = '';
      now = 'strength 0.9';
      final third = runner.generate('a fox');
      await first;
      await second;
      await third;
      final [fox, dog, cat] = runner.jobs;
      expect([cat.note, dog.note, fox.note], ['参考图 2 · 底图', '参考图 2 · 底图', '']);
      expect(used, ['strength 0.4', 'strength 0.4', 'strength 0.9']);
      expect(ComfyJob.fromJson(cat.toJson()).note, '参考图 2 · 底图');
      expect(ComfyJob.fromJson({...cat.toJson()}..remove('note')).note, '');
    });

    test('自己一条队列的出图插件:慢的那张不堵 ComfyUI 那条;停下时插件收到取消', () async {
      final service = tempConfig();
      service.update(service.config.copyWith(comfy: _at(server.port)));
      final runner = ComfyRunner(service);
      Object? now = 'nib';
      final slow = Completer<List<ComfyImage>>();
      final lanes = <String>[];
      var canceled = 0;
      runner.backendSnapshot = ([_]) => now;
      runner.laneOf = (s) => s == 'nib' ? 'nibbles' : '';
      runner.laneName = (lane) => 'Nibbles';
      runner.viaPlugin = (prompt, size, settings, {lane = '', onCancel}) {
        lanes.add(lane);
        if (prompt != 'slow') {
          return Future.value([
            (name: 'a.png', bytes: Uint8List.fromList([1, 2, 3])),
          ]);
        }
        onCancel?.call(() {
          canceled++;
          slow.completeError(const ComfyException('已取消'));
        });
        return slow.future;
      };
      final a = runner.generate('slow', owner: 'nib-reply');
      final b = runner.generate('slow too');
      now = null;
      final c = runner.generate('fast', owner: 'comfy-reply');
      // ComfyUI 那条不等 Nibbles:它出完时 Nibbles 那张还在出。
      expect((await c).images, hasLength(1));
      expect(runner.laneJobFor('nib-reply')?.lane, 'nibbles');
      expect(runner.laneState('nibbles'), (waiting: 1, running: true));
      expect(runner.runningCount, 1);
      // 停下正在出的那张:插件收到取消,排着的接着出。
      runner.cancel(runner.laneJobFor('nib-reply')!.id);
      expect(canceled, 1);
      expect((await a).images, isEmpty);
      expect((await b).images, hasLength(1));
      expect(lanes, ['nibbles', '', 'nibbles']);
      expect(ComfyJob.fromJson(runner.jobs.last.toJson()).lane, 'nibbles');
      // 出图队列分页签:「清空记录」只清眼前那一页的队列。
      runner.clearFinished(lane: '');
      expect(runner.jobs.map((j) => j.lane), ['nibbles', 'nibbles']);
    });

    test('正在出图时再要一张:排进队列,前一张出完接着出;撤掉排着的;记录存盘读回', () async {
      final service = tempConfig();
      service.update(service.config.copyWith(comfy: _at(server.port)));
      final runner = ComfyRunner(service);
      final first = runner.generate('a cat');
      final second = runner.generate('a dog', owner: 'reply');
      final third = runner.generate('a fox');
      expect(runner.running, isTrue);
      expect(runner.waiting, 2);
      expect(runner.aheadOf('reply'), 1);
      runner.cancel(runner.jobs.first.id);
      expect((await third).images, isEmpty);

      expect((await first).error, isNull);
      expect((await second).images, hasLength(1));
      final [fox, dog, cat] = runner.jobs;
      expect(fox.state, ComfyJobState.canceled);
      expect([dog.state, cat.state], everyElement(ComfyJobState.done));
      expect(dog.started!.isBefore(cat.finished!), isFalse);
      expect(cat.took, isNotNull);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      final again = ComfyRunner(service);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(again.jobs.map((j) => j.prompt), ['a fox', 'a dog', 'a cat']);
      expect(again.jobs[1].images, dog.images);
      // 「出图」页签的图重启后也在,新的在前。
      expect(again.images.map((i) => i.path), [...dog.images, ...cat.images]);
    });

    test('全部取消:排着的撤掉,正在出的停下,一张都不出', () async {
      final service = tempConfig();
      service.update(service.config.copyWith(comfy: _at(server.port)));
      final runner = ComfyRunner(service);
      final jobs = [
        for (final p in ['a cat', 'a dog', 'a fox']) runner.generate(p),
      ];
      expect(runner.running, isTrue);
      runner.cancelAll();
      expect(runner.running, isFalse);
      expect(runner.waiting, 0);
      for (final j in jobs) {
        expect((await j).images, isEmpty);
      }
      expect(
        runner.jobs.map((j) => j.state),
        everyElement(ComfyJobState.canceled),
      );
    });

    test('连上一台时它的 workflows 里没有眼前的工作流就存一份,有同名的不存,同一台只看一次', () async {
      final service = tempConfig();
      final flow = (id: 'f', name: 'My Flow', text: '{"nodes": []}');
      service.update(
        service.config.copyWith(
          comfy: _at(server.port).putFlow(flow).copyWith(flowId: 'f'),
        ),
      );
      final runner = ComfyRunner(service);
      await runner.check(full: true);
      for (var i = 0; i < 50 && savedTo.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(savedTo, {'workflows/Penna/My Flow.json': '{"nodes": []}'});

      savedTo.clear();
      await runner.check(full: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(savedTo, isEmpty);

      // 换一台(地址不同)、那台已经有同名的(放在别的文件夹里也算)。
      savedFlows = ['old/My Flow.json'];
      final other = ComfyRunner(service);
      await other.check(full: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(savedTo, isEmpty);
    });

    test('测连接、读名单;内置的改过后另存一份;按名字或模型换工作流;LoRA 配置', () async {
      final service = tempConfig();
      service.update(service.config.copyWith(comfy: _at(server.port)));
      final runner = ComfyRunner(service);
      await runner.check(full: true);
      expect(runner.status?.connected, isTrue);
      expect(runner.status?.version, '9.9');
      expect(runner.loraOptions, ['style.safetensors']);
      // 一个都没导入:只有内置文生图。
      expect(runner.flowChoices.map((f) => f.name), ['内置 · 文生图']);

      // 内置的加了 LoRA:另存一份并换过去,名字照旧。
      expect(
        runner.edit((wf) => addLora(wf, 'style.safetensors', 0.7)),
        isNull,
      );
      expect(service.config.comfy.flows, hasLength(1));
      expect(runner.workflowName, '内置 · 文生图');
      expect(loraSlots(runner.workflow!).single.strength, 0.7);

      // 导入了别的:下拉里只有导入的,没有现拼的内置文生图。
      service.update(
        service.config.copyWith(
          comfy: service.config.comfy.putFlow((
            id: 'f2',
            name: 'SDXL 二采',
            text: jsonEncode(defaultWorkflow('sdxl/m2.safetensors')),
          )),
        ),
      );
      expect(runner.flowChoices.map((f) => f.name), ['内置 · 文生图', 'SDXL 二采']);
      // 按它用的模型找:去掉文件夹和后缀也认。
      expect(runner.switchWorkflow('M2').flow, 'SDXL 二采');
      expect(runner.flowId, 'f2');
      expect(runner.switchWorkflow('内置').flow, '内置 · 文生图');
      expect(runner.switchWorkflow('nope').problem, contains('nope'));

      // 存一套,改掉,再用回那一套。
      expect(runner.saveLoraPreset('柔和'), isNull);
      final slot = loraSlots(runner.workflow!).single;
      runner.edit((wf) => setLora(wf, slot.node, slot.key, strength: 0.2));
      expect(loraSlots(runner.workflow!).single.strength, 0.2);
      // 改了没存:保存按钮亮;用回那一套就回到存的样子。
      expect(runner.loraPreset?.name, '柔和');
      expect(runner.loraPresetChanged, isTrue);
      final preset = service.config.comfy.loraPresets.single;
      expect(runner.applyLoraPreset(preset), isNull);
      expect(loraSlots(runner.workflow!).single.strength, 0.7);
      expect(runner.loraPresetChanged, isFalse);

      // 各套各是各的名单:另一套多加的 LoRA,换回「柔和」时去掉,而不是留着关掉。
      runner.edit((wf) => addLora(wf, 'extra.safetensors', 0.5));
      expect(runner.saveLoraPreset('加一个'), isNull);
      expect(loraSlots(runner.workflow!).map((l) => l.name), hasLength(2));
      expect(runner.applyLoraPreset(preset), isNull);
      expect(loraSlots(runner.workflow!).map((l) => l.name), [
        preset.loras.single.name,
      ]);
      // 改了眼前这一套再保存,存回的就是它。
      final again = loraSlots(runner.workflow!).single;
      runner.edit((wf) => setLora(wf, again.node, again.key, strength: 0.3));
      expect(runner.saveLoraPreset(runner.loraPreset!.name), isNull);
      expect(
        service.config.comfy.loraPresets
            .firstWhere((p) => p.name == '柔和')
            .loras
            .single
            .strength,
        0.3,
      );
      expect(runner.loraPresetChanged, isFalse);
      // 删掉正用着的那一套,就不算用着哪一套了。
      runner.removeLoraPreset('柔和');
      expect(runner.loraPreset, isNull);
      // 设置存盘读回,用着哪一套也留着(按服务器和工作流记;旧设置只按工作流记的算本机的)。
      final key = loraPresetKey(comfyLocalId, runner.flowId);
      expect(
        ComfySettings.fromJson(
          service.config.comfy.copyWith(loraPresetOf: {key: '加一个'}).toJson(),
        ).loraPresetOf[key],
        '加一个',
      );
      expect(
        ComfySettings.fromJson(
          service.config.comfy
              .copyWith(loraPresetOf: {runner.flowId: '加一个'})
              .toJson(),
        ).loraPresetOf[key],
        '加一个',
      );
      // 各工作流的配置互不相干:换到另一个工作流,看不到这边的。
      runner.selectFlow('f2');
      expect(runner.loraPresets, isEmpty);
      expect(runner.loraPreset, isNull);
    });

    test('Agent 换成用那个模型的工作流再出图;换不成就不出图', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(
              comfy: _at(server.port)
                  .putFlow((
                    id: 'f1',
                    name: 'Moss',
                    text: jsonEncode(defaultWorkflow('m.safetensors')),
                  ))
                  .putFlow((
                    id: 'f2',
                    name: 'SDXL 二采',
                    text: jsonEncode(defaultWorkflow('sdxl/m2.safetensors')),
                  )),
            ),
      );
      final replies = [
        '<$comfyWorkflowTag>nope</$comfyWorkflowTag><generate-image>a dog</generate-image>',
        '换好了。<$comfyWorkflowTag>SDXL 二采</$comfyWorkflowTag><generate-image>a cat</generate-image>',
      ];
      var turn = 0;
      final seen = <LlmRequest>[];
      final vm = StudioViewModel(
        config: service,
        streamChat: (req) {
          seen.add(req);
          return Stream.value(replies[turn++]);
        },
      );
      await vm.comfy.check(full: true);

      expect(vm.send('换 nope 出图'), isNull);
      await pumpEventQueue();
      // 系统提示里有每个工作流和它用的模型。
      final system = seen.single.messages.first['content']!;
      expect(system, contains('- Moss(眼前用的):m.safetensors'));
      expect(system, contains('- SDXL 二采:sdxl/m2.safetensors'));
      expect(system, isNot(contains('内置 · 文生图')));
      expect(vm.messages.last.toolSummary, contains('没换成工作流'));
      expect(vm.comfy.running, isFalse);

      expect(vm.send('用 m2 出图'), isNull);
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(vm.messages.last.toolSummary, contains('已换工作流:SDXL 二采'));
      expect(vm.messages.last.images, hasLength(1));
      expect(
        ((queued['prompt'] as Map)['4'] as Map)['inputs']['ckpt_name'],
        'sdxl/m2.safetensors',
      );
    });

    test('副聊天也能出图:系统提示里有出图的说明,图贴在副聊天那条回复下面', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port)),
      );
      final seen = <LlmRequest>[];
      final vm = StudioViewModel(
        config: service,
        streamChat: (req) {
          seen.add(req);
          return Stream.value('好的<generate-image>a cat</generate-image>');
        },
      );
      final side = SideChat(vm);
      vm.side = side;
      expect(side.send('跑出来我看看'), isNull);
      for (var i = 0; i < 100 && side.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(seen.single.messages.first['content'], contains('【出图】'));
      expect(side.messages.last.images, hasLength(1));
      // 主聊天不受影响。
      expect(vm.messages, isEmpty);
    });

    test('手动确认:回复说完不出图,点「出图」才出;成稿卡片上的用那份成稿', () async {
      final service = tempConfig();
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'a',
                name: 'A',
                baseUrl: 'http://a',
                model: 'm',
              ),
            )
            .copyWith(comfy: _at(server.port).copyWith(autoGenerate: false)),
      );
      final vm = StudioViewModel(
        config: service,
        streamChat: (_) =>
            Stream.value('好的<generate-image>a cat</generate-image>'),
      );
      expect(vm.send('出图'), isNull);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(vm.comfy.running, isFalse);
      expect(vm.messages.last.images, isEmpty);

      // 回复下面的「出图」:用标签里写的提示词。
      vm.generateReply(vm.messages.last);
      for (var i = 0; i < 100 && vm.messages.last.images.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(vm.messages.last.images, hasLength(1));
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        'a cat',
      );

      // 成稿卡片上的「出图」:用那份成稿,出的图接在同一条回复下面。
      polls = 0;
      vm.generateReply(vm.messages.last, prompt: 'a dog');
      for (var i = 0; i < 100 && vm.messages.last.images.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(vm.messages.last.images, hasLength(2));
      expect(
        ((queued['prompt'] as Map)['6'] as Map)['inputs']['text'],
        'a dog',
      );
    });

    test('从 ComfyUI 的历史里去掉几单', () async {
      await ComfyClient('http://127.0.0.1:${server.port}').forget(['p1', 'p2']);
      expect(forgotten, {
        'delete': ['p1', 'p2'],
      });
    });

    test('图库的下一页游标重复就停止,避免反复请求同一页', () async {
      final client = ComfyClient('http://127.0.0.1:${server.port}');
      final shots = await client.outputAssets();
      expect(pages, 2);
      expect(shots!.map((s) => s.file['filename']), [
        'output-0.png',
        'output-1.png',
      ]);
    });

    test('准备工作流期间停止,不送去排队', () async {
      final client = ComfyClient('http://127.0.0.1:${server.port}')
        ..poll = Duration.zero;
      var stopped = false;
      await expectLater(
        client.run(
          '',
          'a cat',
          canceled: () => stopped,
          beforeQueue: (wf) async {
            stopped = true;
            return wf;
          },
        ),
        throwsA(
          isA<ComfyException>().having((e) => e.canceled, 'canceled', true),
        ),
      );
      expect(posted, 0);
    });

    test('传回最后一块数据时停止也不给调用者返回成图', () async {
      final client = ComfyClient('http://127.0.0.1:${server.port}')
        ..poll = Duration.zero;
      var stopped = false;
      await expectLater(
        client.run(
          '',
          'a cat',
          canceled: () => stopped,
          onDownload: (_) => stopped = true,
        ),
        throwsA(
          isA<ComfyException>().having((e) => e.canceled, 'canceled', true),
        ),
      );
    });

    test('停止时报 canceled', () async {
      final client = ComfyClient('http://127.0.0.1:${server.port}')
        ..poll = Duration.zero;
      await expectLater(
        client.run('', 'a cat', canceled: () => true),
        throwsA(
          isA<ComfyException>().having((e) => e.canceled, 'canceled', true),
        ),
      );
      expect(posted, 0);
    });
  });

  test('连不上时说人话', () async {
    final client = ComfyClient('http://127.0.0.1:1');
    await expectLater(
      client.version(),
      throwsA(
        isA<ComfyException>().having(
          (e) => e.message,
          'message',
          contains('127.0.0.1:1'),
        ),
      ),
    );
  });

  test('存图、换位置只搬 Penna 出的图', () async {
    final root = await Directory.systemTemp.createTemp('penna-comfy');
    addTearDown(() => root.delete(recursive: true));
    final from = '${root.path}${Platform.pathSeparator}a';
    final to = '${root.path}${Platform.pathSeparator}b';
    final time = DateTime(2026, 11, 6, 9, 5, 3);
    final one = saveComfyImage(from, 'x.png', Uint8List(1), time);
    final two = saveComfyImage(from, 'x.webp', Uint8List(1), time);
    expect(one.path, endsWith('Penna-20261106-090503-1.png'));
    expect(two.path, endsWith('Penna-20261106-090503-1.webp'));
    File('$from${Platform.pathSeparator}mine.txt').writeAsStringSync('keep');
    expect(await moveComfyImages(from, to), 2);
    expect(Directory(to).listSync().length, 2);
    expect(Directory(from).listSync().length, 1);
    expect(await moveComfyImages(to, to), 0);
  });

  test('云端的原图另存进 Penna_Image\\<yy_mm_dd>,当天同一个文件夹,换位置连图搬走', () async {
    final root = await Directory.systemTemp.createTemp('penna-dl');
    addTearDown(() => root.delete(recursive: true));
    final sep = Platform.pathSeparator;
    final from = '${root.path}${sep}a';
    final at = DateTime(2026, 11, 26, 9, 5, 3);
    final bytes = Uint8List.fromList([1, 2, 3]);
    final a = saveCloudCopy(from, 'Penna_00001_.png', bytes, at);
    final b = saveCloudCopy(
      from,
      'sub/Penna_00001_.png',
      bytes,
      DateTime(2026, 11, 26, 23, 59),
    );
    expect(a.parent.path, '$from${sep}26_11_26');
    expect(b.path, endsWith('${sep}Penna_00001_ (1).png'));
    expect(a.readAsBytesSync(), bytes);
    expect(await cloudImageDir('D:${sep}x'), 'D:${sep}x${sep}Penna_Image');
    final to = '${root.path}${sep}b';
    expect(await moveCloudImages(from, to), 2);
    expect(Directory('$to${sep}26_11_26').listSync().length, 2);
    expect(Directory(a.parent.path).existsSync(), isFalse);
    expect(isLocalComfy('http://127.0.0.1:8188'), isTrue);
    expect(isLocalComfy('http://[::1]:8188'), isTrue);
    expect(isLocalComfy('https://u.example.com'), isFalse);
  });

  test('输出文件夹:只留图片,去掉 [output],历史里有的不重复', () {
    final files = parseOutputFiles([
      'b.png [output]',
      'a.webp',
      'note.txt [output]',
      7,
    ]);
    expect([for (final f in files) f['filename']], ['b.png', 'a.webp']);
    expect(parseOutputFiles('nope'), isEmpty);
    final history = <ComfyShot>[
      (
        id: '1',
        file: {'filename': 'b.png', 'subfolder': '', 'type': 'output'},
        prompt: 'cat',
        time: DateTime(2026),
        path: null,
      ),
    ];
    final all = mergeShots(history, shotsOfFiles([...files, ...files]));
    expect(all.length, 2);
    expect(all.first.prompt, 'cat');
    expect(all.last.file['filename'], 'a.webp');
    expect(all.last.id, isEmpty);
  });

  test('硬盘上的输出文件夹:连子文件夹列出图片,配上历史的提示词', () async {
    final dir = Directory.systemTemp.createTempSync('penna-out');
    addTearDown(() => dir.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    Directory('${dir.path}${sep}a${sep}b').createSync(recursive: true);
    File('${dir.path}${sep}root.png').writeAsBytesSync([1]);
    File('${dir.path}${sep}a${sep}b${sep}deep.png').writeAsBytesSync([1]);
    File('${dir.path}${sep}a${sep}note.txt').writeAsStringSync('x');
    final disk = await listOutputFolder(dir.path);
    expect(
      {for (final s in disk) shotFolder(s): s.file['filename']},
      {'': 'root.png', 'a/b': 'deep.png'},
    );
    expect(disk.every((s) => s.path != null && s.time != null), isTrue);
    final history = <ComfyShot>[
      (
        id: '9',
        // ComfyUI 的历史里子文件夹可能是反斜杠。
        file: {'filename': 'deep.png', 'subfolder': r'a\b', 'type': 'output'},
        prompt: 'dog',
        time: null,
        path: null,
      ),
    ];
    final all = mergeShots(history, disk);
    expect(all.length, 2);
    final deep = all.firstWhere((s) => s.file['filename'] == 'deep.png');
    expect(deep.prompt, 'dog');
    expect(deep.path, isNotNull);
    expect(deep.time, isNotNull);
    expect(await listOutputFolder('${dir.path}${sep}missing'), isEmpty);
  });

  test('本机 ComfyUI 的输出文件夹照启动参数找', () {
    Map<String, Object?> stats(List<String> argv) => {
      'system': {'argv': argv},
    };
    final sep = Platform.pathSeparator;
    final main = Platform.isWindows
        ? r'D:\ComfyUI\main.py'
        : '/opt/ComfyUI/main.py';
    final base = File(main).parent.path;
    expect(localOutputDir(stats([main])), '$base${sep}output');
    final out = Platform.isWindows ? r'E:\out' : '/data/out';
    expect(localOutputDir(stats([main, '--output-directory', out])), out);
    // 便携版用相对路径启动:找不出来。
    expect(localOutputDir(stats(['ComfyUI/main.py'])), isNull);
    expect(localOutputDir(null), isNull);
  });

  test('API 工作流里没接到输出的节点读的时候去掉,侧栏不列它', () {
    final wf = parseApiWorkflow(
      jsonEncode({
        '1': {
          'class_type': 'CheckpointLoaderSimple',
          'inputs': {'ckpt_name': 'used.safetensors'},
        },
        '2': {
          'class_type': 'VAEDecode',
          'inputs': {
            'vae': ['1', 2],
          },
        },
        '3': {
          'class_type': 'SaveImage',
          'inputs': {
            'images': ['2', 0],
            'missing': ['unavailable', 0], // 失效的连接不能把无关节点也算进来。
          },
        },
        // 放在工作区里、没接线的。
        '9': {
          'class_type': 'CheckpointLoaderSimple',
          'inputs': {'ckpt_name': 'loose.safetensors'},
        },
      }),
    );
    expect(wf.keys, unorderedEquals(['1', '2', '3']));
    expect(modelSlots(wf).map((m) => m.value), ['used.safetensors']);
  });

  test('存图文件名里的 %date:…% 和 %节点.控件% 提交前换掉', () {
    final wf = <String, Object?>{
      '5': {
        'class_type': 'EmptyLatentImage',
        'inputs': {'width': 832},
      },
    };
    final now = DateTime(2026, 11, 6, 9, 5, 3);
    expect(expandComfyText('%date:yy_MM_dd%/Penna', wf, now), '26_11_06/Penna');
    expect(
      expandComfyText(
        '%date:yyyy-M-d hhmmss%_%EmptyLatentImage.width%',
        wf,
        now,
      ),
      '2026-11-6 090503_832',
    );
    expect(expandComfyText('%Nope.x%', wf, now), '%Nope.x%');
  });
}

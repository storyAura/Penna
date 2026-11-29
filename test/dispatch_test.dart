import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/comfy_images.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 主工作区转活给区域控制(2026-11-29 重做):子代理在后台排,一批几页同时排,排好由程序收尾。

String _layout(String name) =>
    '<layout name="$name">{"width": 832, "height": 1216, "items": [{"name": "$name", '
    '"bbox": [100, 100, 500, 1100]}], "bbox_coord_space": "abs", '
    '"bbox_format": "xyxy"}</layout>';

/// 主工作区和区域控制各用一个假模型。
(StudioViewModel, StudioViewModel, LayoutBoard) _pair(
  ChatStreamer main,
  ChatStreamer worker,
) {
  final service = tempConfig();
  service.update(
    service.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  final board = LayoutBoard();
  final agent = StudioViewModel(
    config: service,
    layout: board,
    layoutOnly: true,
    streamChat: worker,
  );
  final vm = StudioViewModel(config: service, streamChat: main)
    ..layoutAgent = agent;
  return (vm, agent, board);
}

void main() {
  test('读 <ask-layout> 的属性:page 把成稿带过去,then 是排完还要接着做事', () {
    final asks = splitAskLayout(
      "好<ask-layout name='海报' page=\"2\" then=\"yes\">左边</ask-layout>"
      '<ask-layout page="1"></ask-layout><ask-layout></ask-layout>',
    ).asks;
    expect(asks, [
      (name: '海报', brief: '左边', page: '2', then: true),
      (name: '', brief: '', page: '1', then: false),
    ]);
  });

  test('一批三页:第 1 页先排,后两页同时排;先后放好,主 Agent 不再多说一轮', () async {
    var mainCalls = 0;
    final briefs = <String>[];
    final gates = <Completer<String>>[];
    final (vm, agent, board) = _pair(
      (_) {
        mainCalls++;
        return Stream.value(
          '<ask-layout name="早餐">中国</ask-layout>'
          '<ask-layout name="早餐">日本</ask-layout>'
          '<ask-layout name="早餐">法国</ask-layout>',
        );
      },
      (req) {
        briefs.add(req.messages[1]['content']!);
        final gate = Completer<String>();
        gates.add(gate);
        return Stream.fromFuture(gate.future);
      },
    );
    vm.send('三国早餐各一张');
    await pumpEventQueue();
    // 第 1 页没排好,后面的不动(要用它定下的画风和角色卡)。
    expect(briefs, hasLength(1));
    gates[0].complete(_layout('中国'));
    await pumpEventQueue();
    expect(briefs, hasLength(3));
    // 后发的先回来也不要紧:放的先后照任务。
    gates[2].complete(_layout('法国'));
    await pumpEventQueue();
    gates[1].complete(_layout('日本'));
    await pumpEventQueue();

    expect(vm.isStreaming, isFalse);
    expect(mainCalls, 1);
    expect(vm.messages.last.text, startsWith('区域控制排好了 3 页'));
    expect(vm.pages.map((p) => p.name), ['中国', '日本', '法国']);
    expect(agent.seriesLength, 3);
    expect(agent.seriesName(agent.series), '早餐');
    expect(board.layout.boxes.single.name, '法国');
    // 活记在区域控制那场对话里,三问三答。
    expect(agent.messages, hasLength(6));
  });

  test('page 写了页码:那页成稿程序带过去;then 写了 yes:排完再叫主 Agent', () async {
    final replies = [
      '<draft>【主体】a red fox\n〔译〕红狐狸</draft>',
      '<ask-layout name="狐" page="1" then="yes">狐狸放左边</ask-layout>',
      '排好了,接着出图。',
    ];
    final briefs = <String>[];
    final (vm, _, _) = _pair((_) => Stream.value(replies.removeAt(0)), (req) {
      briefs.add(req.messages[1]['content']!);
      return Stream.value(_layout('狐狸'));
    });
    vm.send('一只狐狸');
    await pumpEventQueue();
    vm.send('转成布局再出图');
    await pumpEventQueue();
    expect(briefs.single, contains('a red fox'));
    expect(briefs.single, isNot(contains('红狐狸')));
    expect(vm.messages.last.text, '排好了,接着出图。');
  });

  test('子代理不肯排:只补问一次,把它说的原因交给主 Agent,不留空系列', () async {
    final seen = <LlmRequest>[];
    final replies = ['<ask-layout name="海报">一只猫</ask-layout>', '没排成。'];
    var worker = 0;
    final (vm, agent, _) = _pair(
      (req) {
        seen.add(req);
        return Stream.value(replies.removeAt(0));
      },
      (_) {
        worker++;
        return Stream.value('这个我做不了,缺参考图。');
      },
    );
    agent.setText(0, '');
    vm.send('排一张');
    await pumpEventQueue();
    expect(worker, 2);
    expect(seen.last.messages.last['content'], contains('缺参考图'));
    expect(vm.messages.last.text, '没排成。');
    expect(agent.seriesCount, 1);
    expect(agent.messages, isEmpty);
  });

  test('查角色的那轮接着写;写到一半断了也接着写完', () async {
    final replies = [
      '<layout name="猫">{"width": 832, "height": 1216, ',
      '"items": [{"name": "猫", "bbox": [1, 1, 500, 900]}], '
          '"bbox_coord_space": "abs", "bbox_format": "xyxy"}</layout>',
    ];
    final (vm, _, board) = _pair(
      (_) => Stream.value('<ask-layout name="猫">一只猫</ask-layout>'),
      (_) => Stream.value(replies.removeAt(0)),
    );
    vm.send('排一张');
    await pumpEventQueue();
    expect(replies, isEmpty);
    expect(board.layout.boxes.single.name, '猫');
  });

  test('等的时候点停止:不再往工作台上放', () async {
    final gate = Completer<String>();
    final (vm, agent, board) = _pair(
      (_) => Stream.value('<ask-layout name="猫">一只猫</ask-layout>'),
      (_) => Stream.fromFuture(gate.future),
    );
    vm.send('排一张');
    await pumpEventQueue();
    expect(vm.isStreaming, isTrue);
    vm.stop();
    gate.complete(_layout('猫'));
    await pumpEventQueue();
    expect(vm.isStreaming, isFalse);
    expect(board.layout.boxes, isEmpty);
    expect(vm.body, isEmpty);
    expect(agent.messages, isEmpty);
  });

  test('云端的图存没存过:按文件名和日子认,重名加的 (1) 也认', () async {
    final root = Directory.systemTemp.createTempSync('penna_cloud');
    addTearDown(() => root.deleteSync(recursive: true));
    File file(String p) => File('${root.path}/$p')..createSync(recursive: true);
    file('26_11_29/ComfyUI_00001_.png');
    file('26_11_28/ComfyUI_00002_ (1).png');
    final saved = await cloudCopies(root.path);
    final day = DateTime(2026, 11, 29, 0, 10);
    expect(cloudCopyOf(saved, 'ComfyUI_00001_.png', day), isNotNull);
    expect(cloudCopyOf(saved, 'ComfyUI_00002_.png', day), isNotNull);
    expect(cloudCopyOf(saved, 'ComfyUI_00003_.png', day), isNull);
    // 隔了好几天的同名图不是同一张;不知道时刻时只看名字。
    expect(
      cloudCopyOf(saved, 'ComfyUI_00001_.png', DateTime(2026, 11, 20)),
      isNull,
    );
    expect(cloudCopyOf(saved, 'ComfyUI_00001_.png', null), isNotNull);
    expect(await cloudCopies('${root.path}/nope'), isEmpty);
  });

  test('自检的结论:没写结论的算合格,半截标签不显示', () {
    expect(splitVerdict('<verdict>fix</verdict>\n少了帽子'), (
      pass: false,
      text: '少了帽子',
    ));
    expect(splitVerdict('看着不错'), (pass: true, text: '看着不错'));
    expect(splitVerdict('<verd').text, '<verd');
    expect(splitVerdict('<verdict>fi').text, '');
  });

  test('自检的意见拆成一条条:类别、图里、应该、改法;没照格式写的留着', () {
    final r = parseReview('- 【姿势】侧躺 → 仰躺 → 写明胸口朝上\n2. 少了枕头 -> 有枕头\n整体不错。');
    expect(r.issues, [
      (kind: '姿势', seen: '侧躺', want: '仰躺', fix: '写明胸口朝上'),
      (kind: '', seen: '少了枕头', want: '有枕头', fix: ''),
    ]);
    expect(r.note, '整体不错。');
  });

  test('自检的意见里去掉权重写法,比例不动', () {
    expect(
      dropWeights('增强 (bare head:1.5),画面 (3:4),(光着头: 1.2)'),
      '增强 bare head,画面 (3:4),光着头',
    );
  });

  test('自检的设置:默认重试 1 次、金色;填的次数收在范围里', () {
    const cfg = AppConfig();
    expect((cfg.imageCheckTries, cfg.imageCheckTint), (1, 0));
    final back = AppConfig.fromJson(
      cfg.copyWith(imageCheckTries: 7, imageCheckTint: 3).toJson(),
    );
    expect((back.imageCheckTries, back.imageCheckTint), (7, 3));
    expect(
      AppConfig.fromJson({...cfg.toJson(), 'imageCheckTries': 999})
          .imageCheckTries,
      maxImageCheckTries,
    );
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/chat_peek.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/local/local_model.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';
import 'package:penna/ui/shell.dart';

import 'fixtures.dart';

/// 主聊天和副聊天共用一个假模型:按顺序说 [replies],请求记在 [seen] 里。
(StudioViewModel, SideChat) _chats(
  List<String> replies,
  List<LlmRequest> seen, {
  bool sidePiercing = false,
  LayoutBoard? layout,
}) {
  final service = tempConfig();
  service.update(
    service.config
        .putLlm(
          const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
        )
        .putLlm(
          const LlmProfile(id: 'b', name: 'B', baseUrl: 'http://b', model: 'n'),
        )
        .copyWith(
          sideLlmId: () => 'b',
          sidePiercing: sidePiercing,
          piercingPrompt: 'PIERCE',
          piercingSaved: const [(name: '1', text: 'PIERCE')],
          piercingName: '1',
        ),
  );
  final vm = StudioViewModel(
    config: service,
    layout: layout,
    layoutOnly: layout != null,
    streamChat: (req) {
      seen.add(req);
      return Stream.value(replies[seen.length - 1]);
    },
  );
  final side = SideChat(vm);
  vm.side = side;
  return (vm, side);
}

void main() {
  test('拆「看另一边」的标签:成对的、自闭合的都认;没写完的先不显示', () {
    expect(splitPeek('看一下<read-side-chat></read-side-chat>', readSideChat), (
      prose: '看一下',
      asked: true,
    ));
    expect(splitPeek('<read-main-chat/>', readMainChat).asked, isTrue);
    expect(splitPeek('稍等<read-si', readSideChat), (prose: '稍等', asked: false));
    expect(splitPeek('a < b', readSideChat).prose, 'a < b');
  });

  test('按模型单独设的穿甲弹盖过这场对话的设置;没设的模型照旧', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(['副', '主'], seen, sidePiercing: true);
    vm.config.update(
      vm.config.config.copyWith(
        piercing: true,
        piercingToolSaved: const [(name: '酒馆', text: 'TAVERN')],
        piercingRules: const [(model: 'n', mode: piercingModeTool, name: '酒馆')],
      ),
    );

    // 副聊天用的是模型 n:换成工具调用模式、用工具调用那张表里的「酒馆」。
    side.send('这段怎么样');
    await pumpEventQueue();
    expect(seen.single.model, 'n');
    expect(seen.single.messages.first['content'], startsWith('TAVERN'));
    expect(seen.single.replyTool, isTrue);

    // 主聊天用的是模型 m:照它自己的提示词模式。
    vm.send('写一张图');
    await pumpEventQueue();
    expect(seen.last.model, 'm');
    expect(seen.last.messages.first['content'], startsWith('PIERCE'));
    expect(seen.last.replyTool, isFalse);
  });

  test('副聊天记下接口报的用量,上下文圆环用它;没报过时按文字估', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(['好的'], seen);
    final before = side.meter!;
    expect(before.estimated, isTrue);
    expect(before.api, 'B');

    side.send('你好');
    await pumpEventQueue();
    seen.single.onUsage!((input: 900, cached: 0, output: 100));

    final after = side.meter!;
    expect(side.messages.last.usage?.input, 900);
    expect(after.estimated, isFalse);
    expect(after.used, 1000);
  });

  test('副聊天写 <reverse-image> 时程序真去跑本地反推,结果交还给它再接着写', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '<reverse-image kind="tag">[CL] cl_tagger_v2 v2.01a</reverse-image>',
      '好的',
    ], seen);
    final dir = Directory.systemTemp.createTempSync('penna-side-local');
    addTearDown(() => dir.deleteSync(recursive: true));
    vm.local = LocalModel(dir: dir, streamChat: (_) => const Stream.empty());

    side.send('用 cl tagger 反推');
    await pumpEventQueue();
    expect(seen.first.messages.first['content'], contains('【本地反推】'));
    expect(seen, hasLength(2));
    expect(seen.last.messages.last['content'], contains('【本地工具的结果】'));
    expect(side.messages.last.text, '好的');
  });

  test('副聊天用自己指定的模型和穿甲弹开关,读得到工作区;主聊天不受影响', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(['副', '主'], seen, sidePiercing: true);

    side.send('这段怎么样');
    await pumpEventQueue();
    expect(seen.single.baseUrl, 'http://b');
    final system = seen.single.messages.first['content']!;
    expect(system, startsWith('PIERCE'));
    expect(system, contains('【工作区】'));
    expect(side.messages.last.text, '副');
    expect(side.isStreaming, isFalse);

    vm.send('写一张图');
    await pumpEventQueue();
    expect(seen.last.baseUrl, 'http://a');
    expect(seen.last.messages.first['content'], isNot(startsWith('PIERCE')));
    // 副聊天说过话,主聊天的系统提示里讲了怎么去看它。
    expect(seen.last.messages.first['content'], contains('【副聊天】'));
    expect(vm.messages.where((m) => !m.fromUser).single.text, '主');
  });

  test('副聊天写的 <draft> 放进工作区:空页直接填,有内容时是待确认改动', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '写好了。<draft>【主体】a bathroom</draft>',
      '<draft replace>【主体】a garden</draft>',
    ], seen);

    side.send('帮我写一张浴室');
    await pumpEventQueue();
    expect(seen.single.messages.first['content'], contains('<draft>'));
    expect(vm.body, '【主体】a bathroom');

    side.send('整篇换成花园');
    await pumpEventQueue();
    expect(vm.pending?.added, '【主体】a garden');
    vm.acceptDiff();
    expect(vm.body, '【主体】a garden');
  });

  // 2026-12-15 用户反馈:发了参考图换角色,副聊天把已有的一页盖掉了。
  test('副聊天写错页码:发了新参考图、又起了别的名字时放到新的一页', () async {
    String draft(String who) =>
        '【画面】$who in a close portrait, turning her head over her shoulder toward the camera\n'
        '【人物】$who has long hair, jellyfish earrings and a white lace collar\n'
        '【光影】warm light from the left, blurred dark background';
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '<draft name="梵儿">${draft('femme soule')}</draft>',
      '<draft replace page="1" name="小海湾">${draft('super creek')}</draft>',
      // 眼前是第 2 页、说的是改一处,它却没看第 1 页就整页重写:把原文给它,再写一遍才放。
      for (var i = 0; i < 2; i++)
        '<draft replace page="1" name="梵儿">${draft('a smiling femme soule')}</draft>',
    ], seen);
    side.send('写梵儿');
    await pumpEventQueue();
    side.send(
      '参考这个角色换成超级小海湾',
      attachments: [
        Attachment.image(
          name: 'a.png',
          mime: 'image/png',
          bytes: Uint8List.fromList(const [1]),
        ),
      ],
    );
    await pumpEventQueue();
    expect(seen.last.messages.first['content'], contains('【一页一张画】'));
    expect(vm.seriesLength, 2);
    expect(vm.pageIndex, 1);
    expect(vm.body, contains('super creek'));
    expect(vm.pages.first.blocks.single.text, contains('femme soule'));
    expect(side.messages.last.toolSummary, contains('新的一页'));

    // 名字没变、只是改了几个词:还是改那一页。
    side.send('笑一点');
    await pumpEventQueue();
    expect(vm.seriesLength, 2);
    expect(seen.last.messages.last['content'], contains('没有放进成稿'));
  });

  test('换页不换副聊天;主聊天开新对话时副聊天从头开始', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '<draft>【主体】a</draft>',
      '<draft page="2">【主体】b</draft>',
      '好',
    ], seen);

    side.send('第一页怎么样');
    await pumpEventQueue();
    expect(side.messages, hasLength(2));
    // 副聊天自己往第 2 页写成稿:工作区换到那页给用户看,副聊天不算换了页。
    side.send('第二页写个 b');
    await pumpEventQueue();
    expect(vm.seriesLength, 2);
    expect(vm.pageIndex, 1);
    expect(vm.body, '【主体】b');
    expect(side.messages, hasLength(4));

    expect(vm.openPage(0), isNull);
    vm.addPage(newSeries: true);
    await pumpEventQueue();
    expect(side.messages, hasLength(4));

    side.send('这页呢');
    await pumpEventQueue();
    expect(side.messages, hasLength(6));
    vm.newChat();
    await pumpEventQueue();
    expect(side.messages, isEmpty);
  });

  test('副聊天有历史:新对话时收进历史,能接着聊、能删;跟着工作台存盘读回', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(['第一场', '第二场'], seen);

    side.send('一');
    await pumpEventQueue();
    side.newChat();
    expect(side.messages, isEmpty);
    expect(side.pastChats.single.messages.last.text, '第一场');

    side.send('二');
    await pumpEventQueue();
    final first = side.pastChats.single.id;
    expect(side.openChat(first), isTrue);
    expect(side.messages.last.text, '第一场');
    expect(side.pastChats.single.messages.last.text, '第二场');

    // 存下来再读回:眼前这场和历史都在。
    final copy = StudioViewModel(config: vm.config, streamChat: vm.streamChat)
      ..restore(vm.toJson());
    final again = SideChat(copy);
    copy.side = again;
    expect(again.messages.last.text, '第一场');
    expect(again.pastChats.single.messages.last.text, '第二场');

    again.deleteChat(again.pastChats.single.id);
    expect(again.pastChats, isEmpty);
    expect(copy.toJson()['sideChats'], isEmpty);
  });

  test('副聊天能带图和文本文件:图随请求发出,文件包进那条消息', () async {
    final seen = <LlmRequest>[];
    final (_, side) = _chats(['看到了'], seen);

    side.send(
      '照这张图',
      attachments: [
        Attachment.image(
          name: 'a.png',
          mime: 'image/png',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        const Attachment.text(name: 'b.txt', text: 'NOTE'),
      ],
    );
    await pumpEventQueue();
    final req = seen.single;
    expect(
      req.messages[1]['content'],
      allOf(contains('照这张图'), contains('NOTE')),
    );
    expect(req.images[1]!.single.mime, 'image/png');
    expect(side.messages.first.attachments, hasLength(2));
  });

  test('副聊天也能查角色:提到的先查好附在消息后面,写了 <search-character> 时查完接着写', () async {
    final seen = <LlmRequest>[];
    final replies = [
      '<search-character>hikari (arcaea)</search-character>',
      '改好了',
    ];
    final service = tempConfig();
    service.update(
      service.config.putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
      ),
    );
    final vm = StudioViewModel(
      config: service,
      characterDict: CharacterDict.parse(
        'tairitsu (arcaea)\tarcaea\t1girl, black hair\tblack dress\t对立\n'
        'hikari (arcaea)\tarcaea\t1girl, white hair\twhite dress\t光\n',
      ),
      streamChat: (req) {
        seen.add(req);
        return Stream.value(replies[seen.length - 1]);
      },
    );
    final side = SideChat(vm);
    vm.side = side;

    side.send('光和对立的特征错了');
    await pumpEventQueue(times: 50);
    expect(seen, hasLength(2));
    expect(seen.first.messages.first['content'], contains('【先查再写】'));
    // 「对立」认得出来(「光」只有一个字,不认),先查好接在消息后面。
    final asked = seen.first.messages.last['content']!;
    expect(asked, contains('【程序已按用户这句话里的名字查了角色库】'));
    expect(asked, contains('触发词:tairitsu (arcaea), arcaea'));
    expect(side.messages[1].toolSummary, '已按名字查了角色库:tairitsu (arcaea)');
    // 模型自己要查的也查了,结果交回去,它接着写完。
    expect(
      seen.last.messages.last['content'],
      contains('触发词:hikari (arcaea), arcaea'),
    );
    expect(side.messages.firstWhere((m) => m.tool).toolSummary, '查了角色库 · 1 个');
    expect(side.messages.last.text, '改好了');
    expect(side.isStreaming, isFalse);
  });

  test('副聊天写 <ask-layout> 时交给区域控制,排好由程序收尾', () async {
    const json =
        '{"width": 832, "height": 1216, "items": [{"name": "左", '
        '"bbox": [100, 100, 500, 1100]}], "bbox_coord_space": "abs", '
        '"bbox_format": "xyxy"}';
    final board = LayoutBoard();
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '<ask-layout name="海报">左边一个人</ask-layout>',
      '<layout>$json</layout>',
      '排好了。',
    ], seen);
    vm.layoutAgent = StudioViewModel(
      config: vm.config,
      layout: board,
      layoutOnly: true,
      streamChat: (req) {
        seen.add(req);
        return Stream.value(seen.length == 2 ? '<layout>$json</layout>' : '');
      },
    );

    side.send('排个布局');
    await pumpEventQueue(times: 50);
    expect(seen.first.messages.first['content'], contains('<ask-layout'));
    expect(board.layout.boxes.single.name, '左');
    // JSON 放进主工作区新开的一页(眼前空着就用它),程序写一句收尾,不再多请求一次。
    expect(seen, hasLength(2));
    expect(vm.body, board.json);
    expect(
      side.messages.firstWhere((m) => m.tool).toolSummary,
      contains('区域控制排好了'),
    );
    expect(side.messages.last.text, startsWith('区域控制排好了 1 页'));
    expect(side.isStreaming, isFalse);
  });

  test('副聊天的 Preset:没设跟主聊天,设了用自己的', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(['好', '好', '好'], seen);
    side.send('一');
    await pumpEventQueue();
    final main = vm.config.config.activePreset;
    expect(seen.last.messages.first['content'], contains(main.systemPrompt));
    vm.config.update(
      vm.config.config
          .addPreset(
            const AgentPreset(
              id: 'mine',
              name: '副的',
              systemPrompt: 'SIDE-PRESET',
              tools: {},
              temperature: 0.3,
            ),
          )
          .copyWith(activePresetId: main.id, sidePresetId: 'mine'),
    );
    side.send('二');
    await pumpEventQueue();
    expect(seen.last.messages.first['content'], contains('SIDE-PRESET'));
    expect(seen.last.temperature, 0.3);
    vm.send('主');
    await pumpEventQueue();
    expect(seen.last.messages.first['content'], isNot(contains('SIDE-PRESET')));
    // 删了就跟回主聊天。
    vm.config.update(vm.config.config.removePreset('mine'));
    expect(vm.config.config.sidePreset.id, main.id);
  });

  test('区域控制的副聊天照排布局的要求写,<layout> 放到画板上;那边的主聊天也读得到它', () async {
    const json =
        '{"width": 832, "height": 1216, "summary": {"canvas": "single", '
        '"caption": "Scene."}, "items": [{"name": "凛·1", "label": "character", '
        '"caption": "Waves.", "bbox": [100, 100, 500, 1100]}], '
        '"bbox_coord_space": "abs", "bbox_format": "xyxy"}';
    final board = LayoutBoard();
    final seen = <LlmRequest>[];
    final (vm, side) = _chats(
      ['挪好了。<layout>$json</layout>', '<read-side-chat/>', '照副聊天的看过了'],
      seen,
      layout: board,
    );

    side.send('把凛放左边');
    await pumpEventQueue();
    final system = seen.single.messages.first['content']!;
    expect(system, contains('区域控制工作台的副聊天助手'));
    expect(system, contains('<layout>'));
    expect(board.layout.boxes.single.name, '凛·1');

    vm.send('看看副聊天');
    await pumpEventQueue();
    expect(seen, hasLength(3));
    expect(seen.last.messages.last['content'], contains('【副聊天的记录】'));
    expect(vm.messages.last.text, '照副聊天的看过了');
  });

  test('主聊天写 <read-side-chat> 时读到副聊天的记录,再接着写', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '光影那段太暗了',
      '<read-side-chat></read-side-chat>',
      '照副聊天说的改亮了',
    ], seen);

    side.send('看看光影');
    await pumpEventQueue();
    vm.send('参考一下副聊天');
    await pumpEventQueue();

    expect(seen, hasLength(3));
    final handed = seen.last.messages.last['content']!;
    expect(handed, contains('【副聊天的记录】'));
    expect(handed, contains('副聊天:光影那段太暗了'));
    expect(vm.messages.last.text, '照副聊天说的改亮了');
    expect(vm.messages.any((m) => m.toolSummary == '读了副聊天'), isTrue);
  });

  testWidgets('点「副聊天」弹出浮窗,发一句收到回复;再点一下关掉,记录还在', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seen = <LlmRequest>[];
    final (vm, _) = _chats(['副聊天的回答'], seen);
    vm.side = null; // AppShell 自己接上一个。
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(vm: vm, config: vm.config, skills: tempSkills()),
      ),
    );
    // 区域控制页(也常驻在 Stack 里)也有一个,找工作台的。
    final toggle = find.descendant(
      of: find.byType(StudioPage),
      matching: find.widgetWithText(PennaButton, '副聊天'),
    );
    expect(toggle, findsOneWidget);
    expect(vm.side, isNotNull);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final box = find.widgetWithText(TextField, '问问工作区里的提示词');
    expect(box, findsOneWidget);
    await tester.enterText(box, '这段怎么样');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(seen.single.baseUrl, 'http://b');
    expect(find.text('副聊天的回答', findRichText: true), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(box, findsNothing);
    expect(vm.side!.messages, hasLength(2));
  });

  test('副聊天写 <read-main-chat> 时读到主聊天的记录,再接着写', () async {
    final seen = <LlmRequest>[];
    final (vm, side) = _chats([
      '画好了一张海边',
      '<read-main-chat/>',
      'Agent 画的是海边',
    ], seen);

    vm.send('画海边');
    await pumpEventQueue();
    side.send('主聊天画了什么');
    await pumpEventQueue();

    expect(seen, hasLength(3));
    expect(seen.last.baseUrl, 'http://b');
    final handed = seen.last.messages.last['content']!;
    expect(handed, contains('【主聊天的记录】'));
    expect(handed, contains('用户:画海边'));
    expect(handed, contains('Agent:画好了一张海边'));
    expect(side.messages.last.text, 'Agent 画的是海边');
    expect(side.messages.any((m) => m.toolSummary == '读了主聊天'), isTrue);
    // 主聊天的对话没多出东西。
    expect(vm.messages, hasLength(2));
  });

  test('副聊天也能重新回复、翻回去、编辑消息', () async {
    final seen = <LlmRequest>[];
    final (_, side) = _chats(['第一份', '第二份', '改后的'], seen);

    side.send('看看这段');
    await pumpEventQueue();
    expect(side.regenerate(), isNull);
    await pumpEventQueue();
    expect(side.messages.last.text, '第二份');
    expect(replyPager(side.messages), (at: 1, total: 2));

    side.showReplyAt(0);
    expect(side.messages.last.text, '第一份');

    expect(side.editMessage(1, '回复不能改'), isNotNull);
    expect(side.editMessage(0, '换个问题'), isNull);
    await pumpEventQueue();
    expect(side.messages.map((m) => m.text), ['换个问题', '改后的']);
    expect(seen.last.messages.last['content'], contains('换个问题'));
    expect(replyPager(side.messages), isNull);
  });
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/manga/manga.dart';
import 'package:penna/core/harness/manga/manga_geometry.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/manga/manga_board.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/manga/manga_page.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _storyboard =
    '好的,排了一页。<storyboard>{"characters": [{"name": "阿禾", "look": "黑色短发"}], '
    '"pages": [{"page": 1, "panels": ['
    '{"framing": "全景", "cast": ["阿禾"], "action": "推门", "emphasis": 80},'
    '{"framing": "近景", "lines": [{"speaker": "阿禾", "text": "走吧"}]},'
    '{"framing": "特写", "action": "手"}]}]}</storyboard>';

StudioViewModel _mangaChat(
  MangaBoard board,
  ChatStreamer stream, {
  CharacterStore? characters,
}) {
  final config = tempConfig();
  config.update(
    config.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  final vm = StudioViewModel(
    config: config,
    manga: board,
    saveFile: board.dir == null
        ? null
        : File('${board.dir!.path}/manga_chat.json'),
    characters: characters,
    streamChat: stream,
  );
  addTearDown(vm.dispose);
  return vm;
}

void main() {
  test('撤销重做;连着打字合成一步', () {
    final board = MangaBoard();
    board.setTitle('门');
    board.setTitle('门口');
    expect(board.project.title, '门口');
    board.undo();
    expect(board.project.title, '');
    board.redo();
    expect(board.project.title, '门口');
    board.select(board.page.panels.keys.single);
    expect(board.splitSelected(MangaAxis.y), isNull);
    expect(board.page.panels, hasLength(2));
    board.undo();
    expect(board.page.panels, hasLength(1));
  });

  test('抽分格:看候选不改作品,用了才换,能撤销', () {
    final board = MangaBoard();
    final before = board.page;
    board.drawLayout();
    expect(board.draw!.found, isNotEmpty);
    expect(board.previewing, 0);
    expect(identical(board.page, before), isTrue);
    expect(readingOrder(board.shown).length, board.draw!.found.first.count);
    board.applyPreview();
    expect(board.draw, isNull);
    expect(readingOrder(board.page).length, inInclusiveRange(1, 12));
    board.undo();
    expect(identical(board.page, before), isTrue);
  });

  test('拖格线:松手才算一步,Esc 取消', () {
    final board = MangaBoard();
    board.select(board.page.panels.keys.single);
    board.splitSelected(MangaAxis.x);
    final ratio = (board.page.root as MangaSplit).ratio;
    board.dragTo('', 40000);
    expect((board.page.root as MangaSplit).ratio, ratio);
    expect((board.canvasPage.root as MangaSplit).ratio, isNot(ratio));
    board.cancelDrag();
    expect((board.canvasPage.root as MangaSplit).ratio, ratio);
    board.dragTo('', 40000);
    board.endDrag();
    expect((board.page.root as MangaSplit).ratio, isNot(ratio));
  });

  test('存盘读回;读不了的改名留底', () async {
    final dir = Directory.systemTemp.createTempSync('penna_manga');
    addTearDown(() => dir.deleteSync(recursive: true));
    final board = MangaBoard(dir: dir)..setTitle('门口');
    board.addPage();
    board.flush();
    final again = MangaBoard(dir: dir);
    await again.load();
    expect(again.project.title, '门口');
    expect(again.project.pages, hasLength(2));
    expect(again.pageIndex, 1);
    File('${dir.path}/manga.json').writeAsStringSync('{坏的');
    final broken = MangaBoard(dir: dir);
    await broken.load();
    expect(broken.project.pages, hasLength(1));
    expect(
      dir.listSync().where((f) => f.path.contains('manga.json.bad-')),
      hasLength(1),
    );
  });

  test('主副聊天等分镜时换了系列,迟到的回复仍可读但不改另一部作品', () async {
    for (final secondary in [false, true]) {
      final board = MangaBoard()..setTitle('原作');
      final vm = _mangaChat(board, (_) => Stream.value(_storyboard));
      final side = SideChat(vm);
      addTearDown(side.dispose);
      secondary ? side.send('排第一页') : vm.send('排第一页');
      board.addSeries();
      final blank = board.project;
      await pumpEventQueue();
      expect(board.project, same(blank));
      final reply = (secondary ? side.messages : vm.messages).last;
      expect(reply.text, contains('排了一页'));
      expect(reply.toolSummary, contains('未写入'));
    }
  });

  group('分镜中断后接着写', () {
    final split = _storyboard.indexOf('推门');
    final tail = _storyboard.substring(split);
    late MangaBoard board;
    late StudioViewModel vm;
    late StreamController<String> reply;

    Future<void> interrupt(String text) async {
      reply.add(text);
      await pumpEventQueue();
      vm.stop();
      await reply.close();
    }

    setUp(() async {
      final dir = Directory.systemTemp.createTempSync('penna_manga');
      addTearDown(() => dir.deleteSync(recursive: true));
      board = MangaBoard(dir: dir)..setTitle('原作');
      board.setStory(
        board.story.copyWith(
          cast: [(name: '阿禾', role: ' hero ', want: '回家')],
          parts: [(title: ' 起', text: '推门看看。\n')],
        ),
      );
      addTearDown(board.dispose);
      vm = _mangaChat(board, (_) {
        reply = StreamController<String>();
        return reply.stream;
      });
      expect(vm.send('排第一页'), isNull);
      await interrupt(_storyboard.substring(0, split));
    });

    Future<StudioViewModel> restart({bool newerBoard = false}) async {
      vm.flush();
      if (newerBoard) board.setNote('新存档');
      board.flush();
      final loaded = MangaBoard(dir: board.dir);
      addTearDown(loaded.dispose);
      await loaded.load();
      final chat = _mangaChat(loaded, (_) => Stream.value(tail));
      await chat.load();
      return chat;
    }

    Future<void> resume(StudioViewModel chat, {required bool write}) async {
      final board = chat.manga!;
      final before = board.project;
      expect(chat.continueReply(), isNull);
      await pumpEventQueue();
      expect(chat.messages.last.text, _storyboard);
      if (write) {
        expect(board.page.panels.values.map((p) => p.action), contains('推门'));
      } else {
        expect(board.project, same(before));
        expect(chat.messages.last.toolSummary, contains('未写入'));
      }
    }

    test('读档去掉角色和故事段落的首尾空白后,仍能接着写入分镜', () async {
      final chat = await restart();
      expect(board.story.cast.single.role, ' hero ');
      expect(chat.manga!.story.cast.single.role, 'hero');
      expect(chat.manga!.story.parts.single.text, '推门看看。');
      await resume(chat, write: true);
    });

    test('读档后仅对话再次保存,仍能匹配整理过空白的作品', () async {
      final chat = await restart();
      chat.flush();
      await chat.load();
      await resume(chat, write: true);
    });

    for (final changed in [false, true]) {
      test('两版都中断,重启后翻回第一版续写 · ${changed ? '换了作品' : '原作'}', () async {
        if (changed) board.addSeries();
        expect(vm.regenerate(), isNull);
        await interrupt('第二版');
        final chat = await restart();
        expect(chat.partialLast, '第二版');
        chat.showReplyAt(0);
        await resume(chat, write: !changed);
      });
    }

    test('旧存档的当前对话也能继续', () async {
      final chat = _mangaChat(board, (_) => Stream.value(tail))
        ..restore(vm.toJson()..remove('mangaTarget'));
      await resume(chat, write: true);
    });

    test('关窗前换了作品,重启后仍然不能写入', () async {
      board.addSeries();
      await resume(await restart(), write: false);
    });

    test('分镜存档比对话新,不覆盖后来的改动', () async {
      await resume(await restart(newerBoard: true), write: false);
    });

    test('读回后手改了同一页,不覆盖手改内容', () async {
      final chat = await restart();
      chat.manga!.setNote('手改');
      await resume(chat, write: false);
    });

    test('切回中断的对话收到迟报用量,不能借用另一场对话的分镜目标', () async {
      late LlmRequest firstRequest;
      var calls = 0;
      final chat = _mangaChat(board, (req) {
        if (++calls == 1) {
          firstRequest = req;
          req.onCut!(LlmCut.blocked);
          return Stream.value(tail[0]);
        }
        return Stream.value(calls == 2 ? '你好' : tail.substring(1));
      })..restore(vm.toJson());
      final first = chat.chatId;
      expect(chat.continueReply(), isNull);
      await pumpEventQueue();
      board.addSeries();
      expect(chat.newChat(), isTrue);
      expect(chat.send('你好'), isNull);
      await pumpEventQueue();
      expect(chat.openChat(first), isTrue);
      firstRequest.onUsage!((input: 12, cached: 0, output: 34));
      expect(chat.messages.last.usage?.output, 34);
      await resume(chat, write: false);
    });
  });

  for (final secondary in [false, true]) {
    test('${secondary ? '副' : '主'}聊天查过角色后重新回复,复用查询结果并写入当前分镜', () async {
      final board = MangaBoard();
      const lookup = '<search-character>阿禾</search-character>';
      final replies = [
        lookup,
        _storyboard,
        _storyboard.replaceFirst('推门', '敲门'),
        lookup,
        _storyboard,
      ];
      final seen = <LlmRequest>[];
      final vm = _mangaChat(
        board,
        (req) {
          seen.add(req);
          return Stream.value(replies[seen.length - 1]);
        },
        characters: CharacterStore()
          ..put(name: '阿禾', prompt: 'short black hair'),
      );
      final side = SideChat(vm);
      addTearDown(side.dispose);
      String? retry() => secondary ? side.regenerate() : vm.regenerate();

      expect(secondary ? side.send('排第一页') : vm.send('排第一页'), isNull);
      await pumpEventQueue();
      expect(board.page.panels.values.map((p) => p.action), contains('推门'));
      expect(retry(), isNull);
      await pumpEventQueue();
      expect(seen, hasLength(3));
      expect(seen.last.messages.last['content'], contains('short black hair'));
      expect(board.page.panels.values.map((p) => p.action), contains('敲门'));

      // 重新回复中又查了一次角色。工具返回后仍不能写进刚切换到的作品。
      expect(retry(), isNull);
      board.addSeries();
      final blank = board.project;
      await pumpEventQueue();
      expect(seen, hasLength(5));
      expect(board.project, same(blank));
      expect(
        (secondary ? side.messages : vm.messages).last.toolSummary,
        contains('未写入'),
      );
    });
  }

  test('分镜 Agent:系统提示带着作品,回复里的分镜放上画板,不碰成稿', () async {
    final board = MangaBoard()..setTitle('门口');
    final seen = <LlmRequest>[];
    final vm = _mangaChat(board, (req) {
      seen.add(req);
      return Stream.value(_storyboard);
    });
    expect(vm.send('排第一页'), isNull);
    await pumpEventQueue();
    final system = seen.single.messages.first['content'] as String;
    expect(system, contains('漫画分镜工作台'));
    expect(system, contains('【作品】门口'));
    expect(system, isNot(contains('〔译〕')));
    expect(system, isNot(contains('【故事创作】')));
    expect(readingOrder(board.page), hasLength(3));
    expect(board.project.characters.single.name, '阿禾');
    expect(vm.messages.last.toolSummary, contains('第 1 页 · 3 格'));
    expect(vm.body, isEmpty);
  });

  test('交给区域控制:另起一个系列放上去,原来的页不动', () {
    final service = tempConfig();
    final layout = LayoutBoard();
    final chat = StudioViewModel(
      config: service,
      streamChat: (_) => const Stream.empty(),
      layout: layout,
      layoutOnly: true,
    );
    layout.replace(
      const Layout(boxes: [LayoutBox(left: 0, top: 0, right: 99, bottom: 99)]),
    );
    final mine = chat.body;
    expect(mine, isNotEmpty);
    final l = const Layout(
      width: 864,
      height: 1216,
      boxes: [LayoutBox(left: 1, top: 1, right: 400, bottom: 600, name: '第1格')],
    );
    expect(chat.receiveLayouts([l], name: '门口 第 1 页'), isNull);
    expect(chat.seriesName(chat.series), '门口 第 1 页');
    expect(layout.layout.boxes.single.name, '第1格');
    expect(chat.pages.first.blocks.map((b) => b.text).join(), mine);
  });

  test('交给区域控制:两页放进同一个系列,停在指定的那页', () {
    final layout = LayoutBoard();
    final chat = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
      layout: layout,
      layoutOnly: true,
    );
    Layout page(String name) => Layout(
      width: 864,
      height: 1216,
      boxes: [LayoutBox(left: 1, top: 1, right: 400, bottom: 600, name: name)],
    );
    expect(
      chat.receiveLayouts([page('一'), page('二')], name: '箱中', open: 1),
      isNull,
    );
    expect(chat.pages.length, 2);
    expect(chat.pages.map((p) => p.series).toSet().length, 1);
    expect(chat.seriesName(chat.series), '箱中');
    expect(chat.pageIndex, 1);
    expect(layout.layout.boxes.single.name, '二');
    expect(chat.pages.first.blocks.single.text, contains('"一"'));
  });

  testWidgets('分镜工作台能画出来:点一格看本格,抽分格出候选', (tester) async {
    tester.view.physicalSize = const Size(1900, 1100);
    tester.view.devicePixelRatio = 1;
    // 测试字体比真字体宽,对话栏顶栏放不下:缩小一点。
    tester.platformDispatcher.textScaleFactorTestValue = 0.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final board = MangaBoard();
    final chat = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
      manga: board,
    );
    final handed = <List<MangaAsk>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MangaWorkbench(
            board: board,
            chat: chat,
            config: chat.config,
            archive: ArchiveStore(),
            onToLayout: (_, _, _, asks) {
              handed.add(asks);
              return null;
            },
            onToStudio: (_, _) => null,
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    // 顶栏「出图」:交给区域控制,请那边排好就出图。
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(PennaButton, '出图'));
      for (var i = 0; i < 50 && handed.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(handed.single.single.request, contains('<generate-image>'));
    // 默认版式也可能抽到两格。指定格数,核对应用候选后的实际结果。
    board.setDrawOptions(fixed: true, min: 4, max: 4);
    await tester.tap(find.text('抽分格'));
    await tester.pump();
    expect(find.text('用这张'), findsOneWidget);
    await tester.tap(find.text('用这张'));
    await tester.pump();
    expect(board.draw, isNull);
    expect(readingOrder(board.page), hasLength(4));
    board.select(readingOrder(board.page).first);
    await tester.pump();
    expect(find.text('第 1 格'), findsOneWidget);
    await tester.tap(find.text('中景'));
    await tester.pump();
    expect(board.selectedPanel!.framing, '中景');
  });

  test('区域控制各页记着自己的画布尺寸,新开的页用默认尺寸', () {
    final layout = LayoutBoard();
    final chat = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
      layout: layout,
      layoutOnly: true,
    );
    layout.setSize(1216, 832);
    layout.setDefaultSize();
    // 第一页:画了东西,竖版。
    layout.setSize(832, 1216);
    layout.addBox(const LayoutBox(left: 0, top: 0, right: 99, bottom: 99));
    expect(chat.addPage(), isNull);
    // 新页用默认的横版。
    expect([layout.layout.width, layout.layout.height], [1216, 832]);
    // 第二页什么都没画,只换了尺寸:也记着。
    layout.setSize(1024, 1024);
    expect(chat.openPage(0), isNull);
    expect([layout.layout.width, layout.layout.height], [832, 1216]);
    expect(chat.openPage(1), isNull);
    expect([layout.layout.width, layout.layout.height], [1024, 1024]);
    // 默认尺寸的空白页还是空白页。
    layout.setSize(1216, 832);
    expect(chat.body, isEmpty);
  });

  test('漫画分镜:新页和新系列用默认纸张,各页记着自己的纸张', () {
    final board = MangaBoard();
    board.setPaper(mmToUm(182), mmToUm(257));
    board.setDefaultPaper();
    board.setPaper(mmToUm(210), mmToUm(297));
    board.addPage();
    expect([board.page.width, board.page.height], [mmToUm(182), mmToUm(257)]);
    board.showPage(0);
    expect(board.page.width, mmToUm(210));
  });
}

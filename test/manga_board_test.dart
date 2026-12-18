import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/manga/manga.dart';
import 'package:penna/core/harness/manga/manga_geometry.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/manga/manga_board.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/manga/manga_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _storyboard =
    '好的,排了一页。<storyboard>{"characters": [{"name": "阿禾", "look": "黑色短发"}], '
    '"pages": [{"page": 1, "panels": ['
    '{"framing": "全景", "cast": ["阿禾"], "action": "推门", "emphasis": 80},'
    '{"framing": "近景", "lines": [{"speaker": "阿禾", "text": "走吧"}]},'
    '{"framing": "特写", "action": "手"}]}]}</storyboard>';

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

  test('分镜 Agent:系统提示带着作品,回复里的分镜放上画板,不碰成稿', () async {
    final service = tempConfig();
    service.update(
      service.config.putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
      ),
    );
    final board = MangaBoard()..setTitle('门口');
    final seen = <LlmRequest>[];
    final vm = StudioViewModel(
      config: service,
      streamChat: (req) {
        seen.add(req);
        return Stream.value(_storyboard);
      },
      manga: board,
    );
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
    await tester.tap(find.text('抽分格'));
    await tester.pump();
    expect(find.text('用这张'), findsOneWidget);
    await tester.tap(find.text('用这张'));
    await tester.pump();
    expect(board.draw, isNull);
    expect(readingOrder(board.page).length, greaterThanOrEqualTo(3));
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

  test('故事:设定、流程放进作品,存盘读回;写好分镜就切回分镜', () {
    final board = MangaBoard()..setStoryMode(true);
    board.setStory(board.story.copyWith(idea: '天台的信', length: 4));
    expect(board.storyView, 0);
    expect(
      board.applyReply(
        '<manga-story>{"step": 1, "title": "无名信", "theme": "勇气", '
        '"characters": "阿禾 · 高中生", "conflict": "不敢回信", "ending": "回信"}'
        '</manga-story>',
      ),
      '写好了故事设定',
    );
    expect(board.project.title, '无名信');
    expect(board.story.step, 1);
    expect(board.storyView, 1);
    expect(board.agentView, contains('勇气'));
    // 读不了的不放,作品不变。
    expect(board.applyReply('<manga-story>{坏的</manga-story>'), '故事读不了,没放上');
    expect(board.story.step, 1);
    board.applyReply(
      '<manga-story>{"step": 2, "structure": "起承转合", "scenes": ['
      '{"beat": "起", "title": "捡到信", "from": 1, "to": 1},'
      '{"beat": "转", "title": "对质", "from": 2, "to": 3, "climax": true}]}'
      '</manga-story>',
    );
    expect(board.story.scenes, hasLength(2));
    expect(board.story.scenes.last.climax, isTrue);
    expect(board.story.pageCount, 3);
    final back = MangaProject.fromJson(board.project.toJson())!;
    expect(back.story.scenes.last.title, '对质');
    expect(back.story.idea, '天台的信');
    // 第 3 步:写进分镜,切回分镜看。
    board.applyReply(_storyboard);
    expect(board.storyMode, isFalse);
    expect(board.story.step, 3);
    expect(board.page.panels, hasLength(3));
    board.undo();
    expect(board.story.step, 2);
  });

  testWidgets('创意生成开着:顶栏切到「故事」,写个想法点开始就发进对话', (tester) async {
    tester.view.physicalSize = const Size(1900, 1100);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 0.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final service = tempConfig();
    service.update(
      service.config.putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
      ),
    );
    final board = MangaBoard();
    final seen = <LlmRequest>[];
    final chat = StudioViewModel(
      config: service,
      streamChat: (req) {
        seen.add(req);
        return const Stream.empty();
      },
      manga: board,
    );
    Widget app() => MaterialApp(
      home: Scaffold(
        body: MangaWorkbench(
          board: board,
          chat: chat,
          config: chat.config,
          archive: ArchiveStore(),
          onToLayout: (_, _, _, _) => null,
          onToStudio: (_, _) => null,
          onOpenSettings: () {},
        ),
      ),
    );
    await tester.pumpWidget(app());
    expect(find.text('故事'), findsNothing);
    chat.config.update(chat.config.config.copyWith(mangaStory: true));
    await tester.pump();
    await tester.tap(find.text('故事'));
    await tester.pump();
    expect(find.text('从一个想法开始'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '天台的信');
    await tester.pump();
    expect(board.story.idea, '天台的信');
    await tester.tap(find.widgetWithText(PennaButton, '开始'));
    await tester.pump();
    expect(chat.messages.first.text, contains('第 1 步'));
    expect(chat.messages.first.text, contains('天台的信'));
    // 开着才教 Agent 写 <manga-story>。
    final system = seen.single.messages.first['content'] as String;
    expect(system, contains('【故事创作】'));
    await tester.tap(find.text('分镜'));
    await tester.pump();
    expect(find.text('从一个想法开始'), findsNothing);
  });
}

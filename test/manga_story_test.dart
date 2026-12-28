import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/manga/manga.dart';
import 'package:penna/core/harness/manga/manga_story_guide.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/core/standing_art.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/manga/manga_board.dart';
import 'package:penna/ui/features/manga/manga_page.dart';
import 'package:penna/ui/features/manga/manga_story_library.dart';
import 'package:penna/ui/features/manga/manga_story_view.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _setting =
    '<manga-story>{"step": 1, "title": "无名信", '
    '"cast": [{"name": "阿禾", "role": "高中生", "want": "想知道是谁"}], '
    '"blocks": [{"name": "主题", "text": "勇气"}, {"name": "结局", "tags": ["温暖"], "text": "回信"}, '
    '{"name": "节奏", "level": 38}]}</manga-story>';

// 正文里直接换行(模型常这么写),也要读得了。
const _full =
    '<manga-story>{"step": 2, "parts": [{"title": "起", "text": "捡到信。\n她拆开。"}, '
    '{"title": "转", "text": "对质。"}]}</manga-story>';

const _flow =
    '<manga-story>{"step": 3, "scenes": ['
    '{"beat": "起", "title": "捡到信", "part": 1, "cast": "阿禾", "pages": ["天台"]},'
    '{"beat": "转", "title": "对质", "part": 2, "pages": ["楼梯间", "低头"], "climax": true}]}'
    '</manga-story>';

const _storyboard =
    '<storyboard>{"pages": [{"page": 1, "note": "天台", "panels": ['
    '{"framing": "全景", "cast": ["阿禾"], "action": "推门"}, {"framing": "特写"}]}, '
    '{"page": 2, "panels": [{"framing": "近景"}]}]}</storyboard>';

MangaBoard _written() => MangaBoard()
  ..setStoryMode(true)
  ..applyReply(_setting)
  ..applyReply(_full)
  ..applyReply(_flow);

MangaBlock _block(MangaStory s, String name) =>
    s.blocks.firstWhere((b) => b.name == name);

void main() {
  test('四步:设定、大故事、流程放进作品,存盘读回一样;写好分镜切回分镜,能撤销', () {
    final board = MangaBoard()..setStoryMode(true);
    expect(board.applyReply(_setting), '写好了故事设定');
    expect(board.project.title, '无名信');
    expect(board.storyView, 1);
    expect(_block(board.story, '结局').tags, ['温暖']);
    expect(_block(board.story, '节奏').level, 38);
    // 没写到的块还在,空着。
    expect(board.story.blanks, ['冲突', '基调', '时代与地点']);
    expect(board.applyReply(_full), contains('2 段'));
    expect(board.story.parts.first.text, '捡到信。\n她拆开。');
    board.applyReply(_flow);
    expect(board.storyView, 3);
    expect(board.story.pageCount, 3);
    expect(board.story.pagesOf(1), (from: 2, to: 3));
    expect(board.story.sceneAt(3), 1);
    expect(board.story.sceneAt(4), isNull);
    expect(board.agentView, contains('第 3 页:低头'));
    final back = MangaProject.fromJson(board.project.toJson())!;
    expect(back.story.toJson(), board.story.toJson());
    // 读不了的不放,作品不变。
    expect(board.applyReply('<manga-story>{坏的</manga-story>'), '故事读不了,没放上');
    expect(board.story.step, 3);
    board.applyReply(_storyboard);
    expect(board.storyMode, isFalse);
    expect(board.story.step, 4);
    // 之后在故事里改某一页的分镜:留在故事里,不跳走。
    board
      ..setStoryMode(true)
      ..applyReply(_storyboard);
    expect(board.storyMode, isTrue);
    board
      ..undo()
      ..undo();
    expect(board.story.step, 3);
  });

  test('只改一块、一段、一场:别的不动,后面写好的还在;对不上的不放', () {
    final board = _written();
    board.applyReply(
      '<manga-story>{"step": 1, "blocks": [{"name": "反派与阻力", "text": "转学"}]}'
      '</manga-story>',
    );
    expect(_block(board.story, '主题').text, '勇气');
    expect(_block(board.story, '反派与阻力').text, '转学');
    expect(board.story.cast.single.name, '阿禾');
    expect(board.story.step, 3);
    expect(
      board.applyReply(
        '<manga-story>{"step": 2, "at": 2, "parts": [{"title": "转", "text": "雨里对质。"}]}'
        '</manga-story>',
      ),
      '改好了大故事第 2 段',
    );
    expect(board.story.parts.map((p) => p.text), ['捡到信。\n她拆开。', '雨里对质。']);
    board.applyReply(
      '<manga-story>{"step": 3, "at": 1, "scenes": [{"title": "拆信", "pages": ["a", "b"]}]}'
      '</manga-story>',
    );
    expect(board.story.scenes.map((s) => s.title), ['拆信', '对质']);
    expect(board.story.pageCount, 4);
    expect(
      board.applyReply(
        '<manga-story>{"step": 3, "at": 9, "scenes": [{"title": "x"}]}</manga-story>',
      ),
      '故事读不了,没放上',
    );
  });

  test('流程里加页、挪页:页码跟着排,篇幅跟着走;到头了挪进隔壁那场,不留空场', () {
    final s = _written().story;
    final more = s.withScene(
      0,
      s.scenes[0].copyWith(pages: [...s.scenes[0].pages, '拆信']),
    );
    expect(more.length, 4);
    expect(more.pagesOf(1), (from: 3, to: 4));
    // 第二场的第一页往前挪,进了第一场。
    final moved = s.movePage(1, 0, -1)!;
    expect(moved.scenes.map((x) => x.pages), [
      ['天台', '楼梯间'],
      ['低头'],
    ]);
    expect(moved.movePage(1, 0, -1), isNull);
    expect(s.movePage(0, 0, -1), isNull);
    expect(s.movePage(1, 0, 1)!.scenes[1].pages, ['低头', '楼梯间']);
  });

  test('第一版的故事照读:三项设定搬成积木,页数照旧,步数往后挪一步', () {
    final s = MangaStory.fromJson({
      'idea': '浴室',
      'length': 4,
      'theme': '疲惫',
      'characters': '维尔汀 · 司辰,冷静\n十四行诗 · 助手',
      'conflict': '敲门声',
      'ending': '走出去',
      'scenes': [
        {'title': '水汽', 'from': 1, 'to': 2},
        {'title': '隔门', 'from': 3, 'to': 4},
      ],
      'step': 3,
    });
    expect(_block(s, '主题').text, '疲惫');
    expect(_block(s, '结局').text, '走出去');
    expect(s.cast.map((c) => c.name), ['维尔汀', '十四行诗']);
    expect(s.scenes.map((x) => x.pages.length), [2, 2]);
    expect(s.step, 4);
    expect(s.canWrite(4), isTrue);
  });

  test('两个系列或两页连续改同一栏,撤销只撤最后一次', () {
    final board = MangaBoard()..addSeries();
    board.setTitle('前篇');
    board.showSeries(0);
    board.setTitle('序章');
    board.undo();
    expect(board.shelf.last.title, '前篇');
    board.addPage();
    board.setNote('第二页');
    board.showPage(0);
    board.setNote('第一页');
    board.undo();
    expect(board.project.pages.last.note, '第二页');
  });

  test('只改了篇幅、设定项或还没有名字的角色,存盘仍保留草稿', () {
    const draft = MangaStory(
      length: 12,
      cast: [(name: '', role: '店主', want: '打烊')],
      parts: [(title: '尾声', text: '')],
    );
    final saved = MangaProject.blank().copyWith(story: draft);
    final restored = MangaProject.fromJson(saved.toJson())!.story;
    expect(restored.length, 12);
    expect(restored.cast.single.role, '店主');
    expect(restored.parts.single.title, '尾声');
    expect(restored.hasSeed, isFalse);
    final onlyLength = saved.copyWith(story: const MangaStory(length: 0));
    expect(MangaProject.fromJson(onlyLength.toJson())!.story.length, 0);
  });

  test('打开或续写故事不会盖掉只有世界观、角色、页注或版式的分镜', () {
    final saved = _written().storyOnly;
    for (final fill in <void Function(MangaBoard)>[
      (b) => b.setSetting('下雨的城'),
      (b) => b.setCharacter(0, const MangaCharacter(name: '小明')),
      (b) => b.setNote('先画窗户'),
      (b) => b.setRtl(false),
    ]) {
      final board = MangaBoard();
      fill(board);
      final before = board.project;
      expect(board.openStory(saved), isNull);
      expect(board.shelf.first, same(before));
      board.undo();
      expect(board.newFromStory(saved, '改编'), isNull);
      expect(board.shelf.first, same(before));
    }
  });

  test('什么都没写不能写下一步;自己拼的设定也算数', () {
    const s = MangaStory();
    expect([for (var n = 1; n <= 4; n++) s.canWrite(n)], everyElement(isFalse));
    expect(s.copyWith(idea: '  ').hasSeed, isFalse);
    expect(s.withBlock(const MangaBlock('主题', text: '勇气')).canWrite(2), isTrue);
  });

  test('拿存过的故事写新的:续写换掉主题、冲突、结局,改编都留着;旧故事带给 Agent', () {
    final old = _written();
    old.setStory(old.story.withBlock(const MangaBlock('世界观', text: '海边小镇')));
    // 存进故事库的那份读回来还是它。
    final archive = ArchiveStore()
      ..add(text: '{"坏的": 1}', title: '坏的', kind: archiveStory);
    expect(savedStories(archive), isEmpty);
    final saved = MangaProject.fromJson(old.storyOnly.toJson())!;
    expect(saved.pages, hasLength(1));

    final board = MangaBoard();
    expect(board.newFromStory(saved, '续写'), isNull);
    // 眼前的系列是空的:直接放进来。
    expect(board.shelf, hasLength(1));
    expect([board.storyMode, board.storyView], [true, 0]);
    expect(_block(board.story, '主题').isEmpty, isTrue);
    expect(_block(board.story, '世界观').text, '海边小镇');
    expect(board.story.cast.single.name, '阿禾');
    expect(board.story.hasFull, isFalse);
    expect(board.agentView, allOf(contains('续写'), contains('她拆开。')));
    expect(mangaStoryRequest(board.story, 1), contains('续写「无名信」'));
    // 已经有东西了:另起一个系列。
    expect(board.newFromStory(saved, '改编'), isNull);
    expect(board.shelf, hasLength(2));
    expect(_block(board.story, '主题').text, '勇气');
    // 打开接着改:停在大故事。
    board.openStory(saved);
    expect(board.storyView, 2);
    expect(board.story.hasFull, isTrue);
  });

  group('界面', () {
    late MangaBoard board;
    late StudioViewModel chat;
    late ArchiveStore archive;
    late CharacterStore characters;
    late List<LlmRequest> seen;
    var reply = '';

    Future<void> open(WidgetTester tester, {bool on = true}) async {
      tester.view.physicalSize = const Size(1900, 1100);
      tester.view.devicePixelRatio = 1;
      // 测试字体比真字体宽:缩小一点。
      tester.platformDispatcher.textScaleFactorTestValue = 0.8;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
            .copyWith(mangaStory: on),
      );
      seen = [];
      archive = ArchiveStore();
      characters = CharacterStore();
      chat = StudioViewModel(
        characters: characters,
        config: service,
        streamChat: (req) {
          seen.add(req);
          return reply.isEmpty ? const Stream.empty() : Stream.value(reply);
        },
        manga: board,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: pennaTheme(),
          home: Scaffold(
            body: MangaWorkbench(
              board: board,
              chat: chat,
              config: service,
              archive: archive,
              onToLayout: (_, _, _, _) => null,
              onToStudio: (_, _) => null,
              onOpenSettings: () {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder chip(String label) => find.widgetWithText(PennaChip, label);

    // PennaButton 和故事里的大按钮都是 TextButton。
    Finder named(String label) => find.widgetWithText(TextButton, label);
    TextButton button(WidgetTester tester, String label) =>
        tester.widget(named(label).first);

    setUp(() {
      board = MangaBoard();
      reply = '';
    });

    testWidgets('没写想法时按钮是灰的;想法能润色;写了才发进对话', (tester) async {
      await open(tester);
      await tester.tap(find.text('故事'));
      await tester.pump();
      expect(find.text('想画一个什么故事?'), findsOneWidget);
      expect(button(tester, '写故事设定').onPressed, isNull);
      expect(button(tester, '润色').onPressed, isNull);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('story.idea')),
          matching: find.byType(TextField),
        ),
        '天台的信',
      );
      await tester.pump();
      reply = '傍晚,阿禾在天台捡到一封信。';
      await tester.runAsync(() async {
        await tester.tap(named('润色'));
        await pumpEventQueue();
      });
      await tester.pump();
      expect(board.story.idea, reply);
      expect(seen.single.messages.first['content'], contains('漫画编剧'));
      board.undo();
      await tester.pump();
      expect(find.text('天台的信'), findsOneWidget);
      reply = '';
      await tester.tap(named('写故事设定'));
      await tester.pump();
      expect(
        chat.messages.first.text,
        allOf(contains('第 1 步'), contains('天台的信')),
      );
      // 开着才教 Agent 写 <manga-story>。
      expect(seen.last.messages.first['content'], contains('【故事创作】'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('写故事能单独挑模型:润色、写故事用它,回到分镜还是对话的', (tester) async {
      board.setStory(board.story.copyWith(idea: '天台的信'));
      await open(tester);
      final service = chat.config;
      service.update(
        service.config.putLlm(
          const LlmProfile(id: 'b', name: 'B', baseUrl: 'http://b', model: 'n'),
        ),
      );
      await tester.tap(find.text('故事'));
      await tester.pump();
      // 默认和对话同一个。
      await tester.tap(find.text('和对话同一个模型'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'B · n'),
      );
      await tester.pumpAndSettle();
      expect(service.config.storyLlmId, 'b');
      expect(service.config.activeLlmId, isNull);
      // 右边对话顶栏跟着显示 B。
      Finder header(String name) => find.descendant(
        of: find.byTooltip('Agent 使用的模型'),
        matching: find.text(name),
      );
      expect(header('B'), findsOneWidget);
      reply = '傍晚的信';
      await tester.runAsync(() async {
        await tester.tap(named('润色'));
        await pumpEventQueue();
      });
      await tester.pump();
      expect(seen.last.baseUrl, 'http://b');
      seen.clear();
      reply = '写好了';
      await tester.runAsync(() async {
        await tester.tap(named('写故事设定'));
        await pumpEventQueue();
      });
      await tester.pump();
      expect(seen.map((r) => r.baseUrl), ['http://b']);
      await tester.tap(find.text('分镜'));
      await tester.pump();
      expect(header('A'), findsOneWidget);
      expect(chat.chatChain.first.id, 'a');
      // 存盘读回;那个接口删了就回到和对话同一个。
      final back = AppConfig.fromJson(service.config.toJson());
      expect([back.storyLlmId, back.storyModel], ['b', 'n']);
      expect(back.storyLlmOn, isTrue);
      expect(back.removeLlm('b').storyLlmOn, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('穿甲弹在故事里能开关,写故事和润色都带;写到后面的步骤在顶栏换模型', (tester) async {
      board.setStory(board.story.copyWith(idea: '天台的信'));
      await open(tester);
      final service = chat.config;
      service.update(
        service.config
            .putLlm(
              const LlmProfile(
                id: 'b',
                name: '一个名字特别特别长的中转站接口',
                baseUrl: 'http://b',
                model: 'some-very-long-model-name-preview-2026-12-19',
              ),
            )
            .copyWith(piercingPrompt: '【穿甲段】'),
      );
      await tester.tap(find.text('故事'));
      await tester.pumpAndSettle();
      // 开始页上下居中。
      expect(tester.getCenter(find.text('想画一个什么故事?')).dy, greaterThan(300));
      String system() => seen.last.messages.first['content']!;
      final polish = named('润色');
      Future<void> run(Finder button) async {
        await tester.runAsync(() async {
          await tester.tap(button);
          await pumpEventQueue();
        });
        await tester.pump();
      }

      reply = '傍晚的信';
      await run(polish);
      expect(system(), isNot(contains('【穿甲段】')));
      await tester.tap(named('穿甲弹'));
      await tester.pumpAndSettle();
      expect(service.config.piercing, isTrue);
      await run(polish);
      expect(system(), startsWith('【穿甲段】'));
      reply = _setting;
      await run(named('写故事设定'));
      expect(system(), startsWith('【穿甲段】'));
      expect(seen.last.baseUrl, 'http://a');
      // 写好第一步:模型和穿甲弹挪到顶栏,只有一份;换了模型,后面的用新的。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(board.storyView, 1);
      expect(named('穿甲弹'), findsOneWidget);
      await tester.tap(find.text('和对话同一个模型'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.textContaining('some-very-long'),
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      reply = _full;
      await run(named('下一步:大故事'));
      expect(seen.last.baseUrl, 'http://b');
      expect(board.storyView, 2);
      await tester.tap(named('穿甲弹'));
      await tester.pump();
      expect(service.config.piercing, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('关着没有「故事」;分镜的顶栏收成菜单', (tester) async {
      await open(tester, on: false);
      expect(find.text('故事'), findsNothing);
      expect(find.text('交给区域控制'), findsNothing);
      await tester.tap(find.text('交出去 ▾'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('交给区域控制'), findsOneWidget);
      expect(find.text('导出 PNG'), findsOneWidget);
      await tester.tapAt(const Offset(5, 500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('显示 ▾'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('动线'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(board.showFlow, isTrue);
    });

    testWidgets('设定加一块、拿掉一块;流程加页加场;分页点开一页', (tester) async {
      board = _written();
      board.viewStoryStep(1);
      await open(tester);
      await tester.tap(named('世界观'));
      await tester.pump();
      expect(board.story.blocks.last.name, '世界观');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('block.世界观')),
          matching: find.byTooltip('拿掉这一块'),
        ),
      );
      await tester.pump();
      expect(board.story.blocks.any((b) => b.name == '世界观'), isFalse);
      // 固定的三块没有叉:能拿掉的只剩基调、时代与地点、节奏。
      expect(find.byTooltip('拿掉这一块'), findsNWidgets(3));

      // 词收进菜单:点开加减,菜单不关。
      await tester.tap(find.text('温暖'));
      await tester.pumpAndSettle();
      await tester.tap(chip('遗憾'));
      await tester.pump();
      await tester.tap(chip('温暖'));
      await tester.pump();
      expect(_block(board.story, '结局').tags, ['遗憾']);
      await tester.tapAt(const Offset(5, 900));
      await tester.pumpAndSettle();

      // 流程已经写过:「下一步」只是翻过去,不重写。
      board.viewStoryStep(2);
      await tester.pump();
      await tester.tap(named('下一步:故事流程'));
      await tester.pump();
      expect(board.storyView, 3);
      expect(chat.messages, isEmpty);
      await tester.tap(
        find.descendant(
          of: find.byType(MangaStoryView),
          matching: find.byTooltip('加一页'),
        ),
      );
      await tester.pump();
      expect(board.story.scenes.first.pages, ['天台', '']);
      // 大故事平时一行,展开才是全文。
      expect(find.text('2. 转'), findsNothing);
      await tester.tap(find.text('展开'));
      await tester.pumpAndSettle();
      expect(find.text('2. 转'), findsOneWidget);
      await tester.tap(named('加一场'));
      await tester.pump();
      expect(board.story.scenes, hasLength(3));
      expect(board.story.scenes[1].part, 2);
      await tester.tap(find.byTooltip('删除这一场'));
      await tester.pump();
      expect(board.story.scenes.map((s) => s.title), ['捡到信', '对质']);

      board.applyReply(_storyboard);
      board
        ..setStoryMode(true)
        ..viewStoryStep(4);
      await tester.pump();
      await tester.tap(find.text('P1'));
      await tester.pump();
      expect(find.text('第 1 格 · 全景'), findsOneWidget);
      await tester.tap(named('去分镜改'));
      await tester.pump();
      expect(board.storyMode, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('让 Agent 改不弹窗:到右边输入框接着说;Agent 知道眼前打开的是哪里', (tester) async {
      board = _written()..viewStoryStep(1);
      await open(tester);
      final input = find.descendant(
        of: find.byType(ChatPane),
        matching: find.byType(TextField),
      );
      String typed() => tester.widget<TextField>(input).controller!.text;
      expect(find.text('想怎么改「故事设定」?直接说'), findsOneWidget);
      expect(board.agentView, contains('第 1 步「故事设定」'));
      await tester.tap(named('让 Agent 改…'));
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      expect(typed(), '改「故事设定」:');
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      await tester.enterText(input, '改「故事设定」:冷一点');
      // 换到流程的第二场:开头跟着换,打好的字留着。
      board.viewStoryStep(3);
      await tester.pump();
      await tester.tap(find.text('转 · 对质'));
      await tester.pump();
      expect(board.agentView, contains('打开的是第 2 场「对质」'));
      await tester.tap(named('让 Agent 改这场'));
      await tester.pump();
      expect(typed(), '改第 2 场「对质」:冷一点');
      // 不点按钮,直接打字也带着眼前这一场。
      await tester.enterText(input, '节奏快些');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        chat.send(typed());
        await pumpEventQueue();
      });
      expect(
        seen.last.messages.first['content'],
        contains('【眼前】用户正在「故事」里看着第 3 步「故事流程」,打开的是第 2 场「对质」'),
      );
      // 回到分镜就不提故事的哪一步。
      board.setStoryMode(false);
      expect(board.agentView, isNot(contains('【眼前】')));
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('改大故事时说的话,写故事流程时一起交给 Agent;流程写过就照新的重排', (tester) async {
      board
        ..setStoryMode(true)
        ..applyReply(_setting)
        ..applyReply(_full);
      await open(tester);
      Future<void> say(String text) async {
        await tester.runAsync(() async {
          chat.send(text);
          await pumpEventQueue();
        });
        await tester.pump();
      }

      Future<String> press(String label) async {
        await tester.runAsync(() async {
          await tester.tap(named(label));
          await pumpEventQueue();
        });
        await tester.pump();
        return chat.messages.lastWhere((m) => m.fromUser).text;
      }

      // 只是提问、没改故事的话不算。
      reply = '四段刚好。';
      await say('段数够吗');
      expect(board.story.wishes, isEmpty);
      reply =
          '<manga-story>{"step": 2, "at": 2, "parts": [{"title": "转", "text": "和好。"}]}'
          '</manga-story>';
      await say('结尾改成两个人和好');
      expect(board.story.wishes.single, (step: 2, text: '结尾改成两个人和好'));
      reply = _flow;
      expect(
        await press('下一步:故事流程'),
        allOf(contains('第 3 步「故事流程」'), contains('- 大故事 · 结尾改成两个人和好')),
      );
      // 按钮发的话不算要求。
      expect(board.story.wishes, hasLength(1));
      expect([board.storyView, board.story.flowOld], [3, false]);
      // 存盘读回还在。
      expect(
        MangaProject.fromJson(board.project.toJson())!.story.wishes,
        board.story.wishes,
      );
      // 流程写过之后又改大故事:不是翻过去看旧的,照新的重排。
      board.viewStoryStep(2);
      await tester.pump();
      expect(named('下一步:故事流程'), findsOneWidget);
      reply =
          '<manga-story>{"step": 2, "at": 1, "parts": [{"title": "起", "text": "雨天。"}]}'
          '</manga-story>';
      await say('开头改成雨天');
      reply = _flow;
      expect(
        await press('照改过的大故事重排'),
        allOf(contains('大故事改过了'), contains('和好'), contains('- 大故事 · 开头改成雨天')),
      );
      expect([board.storyView, board.story.flowOld], [3, false]);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('角色库「我的」里有图的角色放上图,没有的只有字', (tester) async {
      board = _written()..viewStoryStep(1);
      await open(tester);
      expect(find.byType(StandingArt), findsNothing);
      expect(find.text('阿'), findsNothing);
      characters.put(name: '小满', prompt: 'x');
      characters.put(
        name: '阿禾(夏服)',
        prompt: 'x',
        shots: [(path: 'a.png', fresh: null)],
      );
      expect(characters.pictured('阿禾')?.image, 'a.png');
      expect(characters.pictured('小满'), isNull);
      expect(characters.pictured('阿'), isNull);
      await tester.pump();
      expect(find.byType(StandingArt), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('保存故事进故事库,从故事库续写', (tester) async {
      board = _written();
      await open(tester);
      await tester.tap(named('保存故事'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(savedStories(archive).single.project.story.hasFull, isTrue);
      await tester.tap(named('故事库'));
      await tester.pumpAndSettle();
      await tester.tap(named('续写'));
      await tester.pumpAndSettle();
      expect(board.shelf, hasLength(2));
      expect(find.text('续写 · 无名信'), findsOneWidget);
      // 有旧故事垫着,不写想法也能开始。
      expect(button(tester, '写故事设定').onPressed, isNotNull);
    });
  });
}

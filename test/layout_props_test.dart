import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/core/section_box.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/layout/layout_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-23 用户要求:属性栏里从角色库填角色卡、点一下插入 {{名字}}、快速复制、
// 文字看得全、图层能「不写进提示词」。

const _tsv =
    'ganyu (genshin impact)\tgenshin impact\tblue hair, horns\tbodystocking\t甘雨, カンウ\n';

Future<LayoutBoard> _open(WidgetTester tester, Layout layout) async {
  tester.view.physicalSize = const Size(1600, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final characters = CharacterStore()
    ..put(
      name: '小绿',
      prompt: '1girl, green hair',
      clothing: 'school uniform',
      outfits: [(name: '泳装', prompt: 'swimsuit')],
    )
    ..put(
      name: '狐剑客(异画)',
      prompt: 'fox ears',
      custom: 'A young fox-eared\nswordsman, teal eyes',
    );
  final config = tempConfig();
  final board = LayoutBoard()..replace(layout);
  StudioViewModel vm({LayoutBoard? layout}) => StudioViewModel(
    config: config,
    characters: characters,
    characterDict: CharacterDict.parse(_tsv),
    layout: layout,
    layoutOnly: layout != null,
    streamChat: (_) => const Stream.empty(),
  );
  final main = vm(), chat = vm(layout: board);
  addTearDown(main.dispose);
  addTearDown(chat.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: Scaffold(
        body: LayoutPage(
          board: board,
          vm: main,
          chat: chat,
          config: config,
          archive: ArchiveStore(),
          onOpenStudio: () {},
          onOpenSettings: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  return board;
}

Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is PennaField && w.label == label),
  matching: find.byType(TextField),
);

Finder _action(String label, String tip) => find.descendant(
  of: find.byWidgetPredicate((w) => w is PennaField && w.label == label),
  matching: find.byTooltip(tip),
);

void main() {
  testWidgets('从角色库填角色卡:我的能换服装,内置的搜中文名;描述里点一下插变量', (tester) async {
    final board = await _open(tester, const Layout(caption: 'On ice stands'));
    await tester.tap(_action('角色卡', '从角色库填'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('小绿'));
    await tester.pump();
    await tester.tap(find.text('泳装'));
    await tester.tap(find.textContaining('狐剑客(异画)'));
    await tester.pump();
    await tester.enterText(_field('搜索'), '甘雨');
    await tester.pump();
    await tester.tap(
      find.textContaining('甘雨  genshin impact', findRichText: true),
    );
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    // 挑的那套当服装 1,别的几套跟在后面。
    expect(board.layout.cast, {
      '小绿': '【特征】1girl, green hair 【服装1·泳装】swimsuit 【服装2】school uniform',
      '狐剑客(异画)': 'A young fox-eared swordsman, teal eyes',
      '甘雨': '【特征】blue hair, horns 【服装1】bodystocking',
    });
    // 填进来的马上看得见:一人一行,写着有哪几件;点笔一件一格地改。
    expect(
      find.text('特征\u00A0· 服装\u00A01 泳装\u00A0· 服装\u00A02'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('改文字'));
    await tester.pumpAndSettle();
    expect(find.text('服装 1 · 泳装'), findsOneWidget);
    await tester.tap(find.byTooltip('改好了'));
    await tester.pumpAndSettle();
    // 光标在哪插在哪;卡分了部件的先挑是哪一件。
    Finder chip(String name) => find
        .descendant(
          of: find.byWidgetPredicate(
            (w) => w is PennaField && w.label == '整体描述',
          ),
          matching: find.text('{{$name}}'),
        )
        .last;
    await tester.tap(chip('小绿'));
    await tester.pumpAndSettle();
    expect(find.text('{小绿~特征}'), findsOneWidget);
    await tester.tap(find.text('{小绿~服装1}'));
    await tester.pumpAndSettle();
    expect(board.layout.caption, 'On ice stands {小绿~服装1}');
    expect(board.json, contains('On ice stands swimsuit'));
    // 没分部件的直接插称呼。
    await tester.tap(chip('狐剑客(异画)'));
    await tester.pumpAndSettle();
    expect(board.layout.caption, endsWith('{{狐剑客(异画)}}'));
    // 再打开:勾着的点一下去掉。
    await tester.tap(find.byTooltip('从角色库填'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('小绿  我的', findRichText: true));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(board.layout.cast.keys, isNot(contains('小绿')));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('换角色:只挑一个,别的出场角色不列;描述里的变量跟着换人,卡里没有的件标出来', (tester) async {
    final board = await _open(
      tester,
      const Layout(
        caption: '{{凛}} waits.',
        cast: {'凛': '【特征】silver hair 【服装1~上】blouse', '狐剑客(异画)': 'fox ears'},
        boxes: [
          LayoutBox(
            left: 0,
            top: 0,
            right: 200,
            bottom: 600,
            label: 'character',
            name: '凛·1',
            caption: '{凛~特征} waving, wearing {凛~服装1~上}.',
          ),
        ],
      ),
    );
    expect(find.text('换角色'), findsNWidgets(2));
    await tester.tap(find.text('换角色').first);
    await tester.pumpAndSettle();
    expect(find.text('把「凛」换成'), findsOneWidget);
    expect(
      find.textContaining('狐剑客(异画)  我的', findRichText: true),
      findsNothing,
    );
    await tester.tap(find.textContaining('小绿  我的', findRichText: true));
    await tester.pump();
    await tester.tap(find.text('泳装'));
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    final l = board.layout;
    expect(l.cast.keys, ['小绿', '狐剑客(异画)']);
    expect(l.caption, '{{小绿}} waits.');
    expect(l.boxes.single.name, '小绿·1');
    expect(l.boxes.single.caption, '{小绿~特征} waving, wearing {小绿~服装1~上}.');
    expect(
      board.json,
      contains('1girl, green hair, waving, wearing swimsuit.'),
    );
    // 小绿的泳装没拆成上、下:用整套顶上,标出来。
    expect(find.text('角色卡里没有:{小绿~服装1~上}'), findsOneWidget);
    // 什么都没换:不留操作。
    await tester.tap(find.text('换角色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(board.layout, same(l));
    await tester.pump(const Duration(seconds: 1));
  });

  // 2026-12-27 用户要求。
  testWidgets('改角色卡:一件一个小框,不露「【】」;能加、删、改名,清空的格子还留着', (tester) async {
    final board = await _open(
      tester,
      const Layout(
        caption: '{{少年}} waits in {少年~服装1~上}.',
        cast: {
          '少年':
              '【性别】a young anime boy 【特征】messy hair 【服装1·日常~上】white t-shirt '
              '【服装1·日常~下】grey shorts',
          '路人': 'A tall man',
        },
      ),
    );
    await tester.tap(find.byTooltip('改文字'));
    await tester.pumpAndSettle();
    final boxes = find.byType(SectionBox);
    List<String> labels() => [
      for (final b in tester.widgetList<SectionBox>(boxes)) b.label,
    ];
    Finder input(int i) =>
        find.descendant(of: boxes.at(i), matching: find.byType(TextField));
    String text(int i) => tester.widget<TextField>(input(i)).controller!.text;
    expect(labels(), ['性别', '特征', '服装 1 · 日常 · 上', '服装 1 · 日常 · 下', '特征']);
    expect(
      [for (var i = 0; i < 5; i++) text(i)],
      [
        'a young anime boy',
        'messy hair',
        'white t-shirt',
        'grey shorts',
        'A tall man',
      ],
    );

    // 打到一半的空格不被吃掉;清空的格子还在,只是不写进卡里。
    await tester.enterText(input(1), 'silver hair, ');
    await tester.enterText(input(3), '');
    await tester.pump();
    expect(text(1), 'silver hair, ');
    expect(labels(), hasLength(5));
    expect(
      board.layout.cast['少年'],
      '【性别】a young anime boy 【特征】silver hair, 【服装1·日常~上】white t-shirt',
    );
    expect(board.layout.cast['路人'], 'A tall man');

    // 加一件、删一件。
    await tester.tap(find.text('部件').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('年龄').last);
    await tester.pumpAndSettle();
    await tester.enterText(input(4), 'teenage');
    await tester.tap(
      find.descendant(of: boxes.at(3), matching: find.byTooltip('删除')),
    );
    await tester.pumpAndSettle();
    expect(labels(), ['性别', '特征', '服装 1 · 日常 · 上', '年龄', '特征']);
    expect(text(3), 'teenage');
    expect(
      board.layout.cast['少年'],
      '【性别】a young anime boy 【年龄】teenage 【特征】silver hair, '
      '【服装1·日常~上】white t-shirt',
    );

    // 改名:描述里的变量跟着改,还停在改的样子。
    await tester.tap(find.text('少年'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '小白',
    );
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(board.layout.cast.keys, ['小白', '路人']);
    expect(board.layout.caption, '{{小白}} waits in {小白~服装1~上}.');
    expect(labels(), hasLength(5));

    // 别处改了(Agent 写了新卡):跟着换。
    board.setCast({...board.layout.cast, '路人': 'A short man'});
    await tester.pumpAndSettle();
    expect(text(4), 'A short man');
    await tester.tap(find.byTooltip('改好了'));
    await tester.pumpAndSettle();
    expect(boxes, findsNothing);
    expect(find.text('换角色'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('角色卡能一张张去掉,也能全部去掉', (tester) async {
    final board = await _open(
      tester,
      const Layout(
        caption: '{{凛}} waits.',
        cast: {'凛': 'silver hair', '蓝': 'blue hair', '猫娘': 'cat ears'},
      ),
    );
    await tester.tap(find.byTooltip('去掉').at(1));
    await tester.pumpAndSettle();
    expect(board.layout.cast.keys, ['凛', '猫娘']);
    await tester.tap(find.byTooltip('全部去掉'));
    await tester.pumpAndSettle();
    expect(board.layout.cast, isEmpty);
    expect(board.layout.caption, '{{凛}} waits.');
    expect(find.text('换角色'), findsNothing);
    expect(find.byTooltip('全部去掉'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('长文字先收着、能展开、能复制;打全角冒号不会把字和光标弄乱;整体能收起', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final long = List.filled(40, 'a long caption').join(' ');
    final board = await _open(tester, Layout(caption: long));
    // 太长的先收着,只露几行;点「展开全文」看全,再点收回去。
    int? lines() => tester
        .state<EditableTextState>(
          find.descendant(
            of: _field('整体描述'),
            matching: find.byType(EditableText),
          ),
        )
        .renderEditable
        .maxLines;
    expect(lines(), 6);
    expect(find.text('展开全文'), findsOneWidget);
    await tester.tap(find.text('展开全文'));
    await tester.pumpAndSettle();
    expect(lines(), isNull);
    await tester.ensureVisible(find.text('收起'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(lines(), 6);
    // 点进去写字也展开,写着的时候不会收回去。
    await tester.tap(_field('整体描述'));
    await tester.pumpAndSettle();
    expect(lines(), isNull);
    await tester.tap(_action('整体描述', '复制'));
    await tester.pump();
    expect(copied, long);
    await tester.pump(const Duration(seconds: 3));
    await tester.enterText(_field('角色卡'), '凛:a girl');
    await tester.pump();
    expect(board.layout.cast, {'凛': 'a girl'});
    final text = tester.widget<TextField>(_field('角色卡')).controller!;
    expect(text.text, '凛:a girl');
    expect(text.selection.isValid, isTrue);
    await tester.tap(find.text('整体').last);
    await tester.pumpAndSettle();
    expect(_field('整体描述'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('复制描述:角色变量换成角色卡的内容,框里显示的还是变量', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    const raw =
        '{ganyu (genshin impact)~特征} waves, wearing '
        '{ganyu (genshin impact)~服装1~上}.';
    final board = await _open(
      tester,
      const Layout(
        caption: 'A park. {{ganyu (genshin impact)}} waves.',
        cast: {
          'ganyu (genshin impact)':
              '【性别】a woman 【特征】blue hair 【服装1~上】white coat 【服装1~下】black skirt',
        },
        boxes: [
          LayoutBox(
            left: 0,
            top: 0,
            right: 100,
            bottom: 300,
            label: 'character',
            name: 'ganyu (genshin impact)',
            caption: raw,
          ),
        ],
      ),
    );
    await tester.tap(_action('整体描述', '复制'));
    await tester.pump();
    expect(copied, 'A park. The woman waves.');
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byTooltip('展开').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_action('这一块的描述', '复制'));
    await tester.pumpAndSettle();
    await tester.tap(_action('这一块的描述', '复制'));
    await tester.pump();
    expect(copied, 'a woman, blue hair, waves, wearing white coat.');
    expect(board.layout.boxes.single.caption, raw);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('图层「不写进提示词」:JSON 里没有它,序号还和图层对得上,再点一下写回来', (tester) async {
    LayoutBox box(String name, int left) => LayoutBox(
      left: left,
      top: 0,
      right: left + 100,
      bottom: 300,
      name: name,
      caption: 'about $name',
    );
    final board = await _open(
      tester,
      Layout(boxes: [box('太鼓', 0), box('满月', 200)]),
    );
    expect(board.json, contains('about 太鼓'));
    await tester.tap(find.byTooltip('不写进提示词').first);
    await tester.pump();
    expect(board.json, isNot(contains('about 太鼓')));
    expect(find.text('2 · 满月'), findsOneWidget);
    expect(find.text('1 · 满月'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('写进提示词'));
    await tester.pump();
    expect(board.json, contains('about 太鼓'));
    await tester.pump(const Duration(seconds: 1));
  });
}

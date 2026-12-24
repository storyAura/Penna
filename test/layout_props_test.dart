import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/data/services/character_store.dart';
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
    expect(board.layout.cast, {
      '小绿': '1girl, green hair, swimsuit',
      '狐剑客(异画)': 'A young fox-eared swordsman, teal eyes',
      '甘雨': 'blue hair, horns, bodystocking',
    });
    // 填进来的马上看得见。
    expect(
      tester.widget<TextField>(_field('角色卡')).controller!.text,
      castText(board.layout.cast),
    );
    // 光标在哪插在哪。
    await tester.tap(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is PennaField && w.label == '整体描述',
            ),
            matching: find.text('{{小绿}}'),
          )
          .last,
    );
    await tester.pump();
    expect(board.layout.caption, 'On ice stands {{小绿}}');
    expect(board.json, contains('On ice stands the girl'));
    // 再打开:勾着的点一下去掉。
    await tester.tap(_action('角色卡', '从角色库填'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('小绿  我的', findRichText: true));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(board.layout.cast.keys, isNot(contains('小绿')));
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

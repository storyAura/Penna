import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/characters/character_assist.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/characters/characters_page.dart';

void main() {
  testWidgets('拖动排序和点击收藏写盘失败时保留顺序与星标并提示', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('penna_character_actions_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = CharacterStore(dir)
      ..put(name: '一号', prompt: 'blue hair')
      ..put(name: '二号', prompt: 'red hair');
    addTearDown(store.dispose);
    Directory('${dir.path}/my_characters.json.tmp').createSync();
    Directory('${dir.path}/character_favorites.json.tmp').createSync();
    final dict = CharacterDict.parse('hero\tseries\tblue hair\tdress');
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: CharactersPage(store: store, dict: dict),
        ),
      ),
    );
    final start = tester.getCenter(find.text('一号'));
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, -22));
    await tester.pump();
    await drag.moveTo(tester.getCenter(find.text('二号')));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(store.cards.map((c) => c.name), ['二号', '一号']);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.star_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(store.favoriteSeries, isEmpty);
    expect(find.text('保存失败'), findsOneWidget);
  });

  testWidgets('角色保存失败保留编辑内容,解除写入阻碍后可原样重试', (tester) async {
    final dir = Directory.systemTemp.createTempSync('penna_character_dialog_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final blocked = Directory('${dir.path}/my_characters.json.tmp')
      ..createSync();
    final store = CharacterStore(dir);
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(body: CharactersPage(store: store, dict: null)),
      ),
    );
    await tester.tap(find.text('添加角色'));
    await tester.pumpAndSettle();
    Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is PennaField && w.label == label),
      matching: find.byType(TextField),
    );
    await tester.enterText(field('名字'), '保留草稿');
    await tester.enterText(field('作品'), '作品 A');
    await tester.enterText(field('特征'), 'blue hair');
    await tester.enterText(field('默认服装'), 'blue dress');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.cards, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('保存失败'), findsOneWidget);
    expect(tester.widget<TextField>(field('名字')).controller!.text, '保留草稿');
    expect(tester.widget<TextField>(field('特征')).controller!.text, 'blue hair');

    blocked.deleteSync();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.cards.single.name, '保留草稿');
    expect(store.cards.single.prompt, 'blue hair');
    final reloaded = CharacterStore(dir);
    addTearDown(reloaded.dispose);
    await tester.runAsync(reloaded.load);
    expect(
      (reloaded.cards.single.ip, reloaded.cards.single.clothing),
      ('作品 A', 'blue dress'),
    );
  });

  testWidgets('AI 帮写:空着的直接填,写了的先给对比,挑了再换上', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = CharacterStore();
    addTearDown(store.dispose);
    String? asked;
    ({bool nl, int history})? seen;
    Future<CharacterPatch> assist(
      Map<String, Object> current,
      String ask, {
      Uint8List? image,
      String mime = '',
      bool nl = false,
      List<AssistTurn> history = const [],
    }) async {
      asked = '${current['Name']}|$ask';
      seen = (nl: nl, history: history.length);
      return (
        fields: {
          'traits': '1girl, silver hair, cat ears',
          'clothing': 'maid dress',
        },
        outfits: [(name: '睡衣', prompt: 'pajamas')],
        original: true,
        note: '',
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: CharactersPage(store: store, dict: null, assist: assist),
        ),
      ),
    );
    await tester.tap(find.text('添加角色'));
    await tester.pumpAndSettle();
    Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is PennaField && w.label == label),
      matching: find.byType(TextField),
    );
    String text(String label) =>
        tester.widget<TextField>(field(label)).controller!.text;
    await tester.enterText(field('名字'), '小白');
    await tester.enterText(field('默认服装'), 'school uniform');
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      '银发猫耳女仆,冷淡',
    );
    await tester.tap(find.text('AI 帮写'));
    await tester.pumpAndSettle();
    expect(asked, '小白|银发猫耳女仆,冷淡');
    expect(seen, (nl: false, history: 0));
    // 聊过的一轮留在上面:用户说的、改了哪几项。
    expect(find.text('银发猫耳女仆,冷淡'), findsOneWidget);
    expect(find.textContaining('改了:'), findsOneWidget);
    // 特征空着:直接填;默认服装写过了:等挑。
    expect(text('特征'), '1girl, silver hair, cat ears');
    expect(text('默认服装'), 'school uniform');
    expect(find.text('AI 改了 1 项'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is PennaField && w.label == '性格'),
      findsOneWidget,
    );
    await tester.tap(find.text('换上选中的'));
    await tester.pumpAndSettle();
    expect(text('默认服装'), 'maid dress');
    // 换成 NL 接着说:带上前一轮。
    await tester.tap(find.text('NL'));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      '短一点',
    );
    await tester.tap(find.text('AI 帮写'));
    await tester.pumpAndSettle();
    expect(seen, (nl: true, history: 1));
    if (find.text('换上选中的').evaluate().isNotEmpty) {
      await tester.tap(find.text('都不要'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final card = store.cards.single;
    expect(card.clothing, 'maid dress');
    expect(card.outfits, [(name: '睡衣', prompt: 'pajamas')]);
    expect(card.persona.original, isTrue);
  });

  testWidgets('每套服装能单独试出一张;服装标出 Tag 或 NL', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = CharacterStore()
      ..put(
        name: '小白',
        prompt: '1girl, white hair',
        clothing: 'She wears a long white coat.',
        outfits: [(name: '睡衣', prompt: 'pajamas, slippers')],
      );
    addTearDown(store.dispose);
    final prompts = <String>[];
    Future<({List<String> paths, String? error})> draw(String p) async {
      prompts.add(p);
      return (paths: const <String>[], error: null);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: CharactersPage(store: store, dict: null, draw: draw),
        ),
      ),
    );
    await tester.tap(find.text('修改'));
    await tester.pumpAndSettle();
    expect(find.text('NL'), findsOneWidget);
    expect(find.text('Tag'), findsNWidgets(2)); // 特征也标
    final brush = find
        .descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.brush_outlined),
        )
        .last;
    await tester.ensureVisible(brush);
    await tester.pumpAndSettle();
    await tester.tap(brush);
    await tester.pumpAndSettle();
    expect(prompts, [
      '1girl, white hair, pajamas, slippers, full body, standing, white background',
    ]);
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/characters/character_assist.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/providers/llm_http.dart' show LlmException;
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/characters/characters_page.dart';
import 'package:penna/ui/features/studio/attachment_view.dart';

/// 窗口右边 AI 帮写的输入框(没聊过、聊过两种提示)。
final _chat = find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      const {'一句话设定,或说要怎么改', '接着说要怎么改'}.contains(w.decoration?.hintText),
);

/// 真的读文件要让真时钟走几下,一步读写走一轮。
Future<void> _io(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _drop(WidgetTester tester, Offset at, String path) async {
  final p = Platform.isWindows ? at * tester.view.devicePixelRatio : at;
  for (final call in [
    MethodCall('entered', [p.dx, p.dy]),
    MethodCall('performOperation', [path]),
  ]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'desktop_drop',
      const StandardMethodCodec().encodeMethodCall(call),
      (_) {},
    );
  }
  await _io(tester);
}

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
      List<Attachment> shots = const [],
      List<Attachment> files = const [],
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
        blind: false,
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
    await tester.enterText(_chat, '银发猫耳女仆,冷淡');
    await tester.tap(find.byTooltip('发送'));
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
    await tester.enterText(_chat, '短一点');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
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

  testWidgets('AI 帮写看得到左边亮着的图,右边能附图片和文件', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('penna_character_assist_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = img.encodePng(img.Image(width: 2, height: 2));
    final store = CharacterStore(dir)
      ..put(
        name: '绿芒',
        prompt: '1girl',
        shots: [
          (path: 'a.png', fresh: (bytes: png, ext: 'png')),
          (path: 'b.png', fresh: (bytes: png, ext: 'png')),
        ],
      );
    addTearDown(store.dispose);
    final asks = <({String ask, String shots, String files, int history})>[];
    Object? problem;
    var blind = false;
    Future<CharacterPatch> assist(
      Map<String, Object> current,
      String ask, {
      List<Attachment> shots = const [],
      List<Attachment> files = const [],
      bool nl = false,
      List<AssistTurn> history = const [],
    }) async {
      asks.add((
        ask: ask,
        shots: shots.map((a) => a.name).join('、'),
        files: files.map((a) => a.name).join('、'),
        history: history.length,
      ));
      if (problem case final e?) throw e;
      return (
        fields: const <String, String>{},
        outfits: null,
        original: null,
        note: '看到了 ${asks.length}',
        blind: blind,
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
    await tester.tap(find.text('修改'));
    await tester.pumpAndSettle();
    Future<void> say(String text) async {
      await tester.enterText(_chat, text);
      await tester.tap(find.byTooltip('发送'));
      await _io(tester);
    }

    // 已有的角色:默认只带封面;点亮、点灭照点的来。
    final on = find.byTooltip('点一下不带'), off = find.byTooltip('点一下带上');
    expect((on.evaluate().length, off.evaluate().length), (1, 1));
    await say('看图填一下特征');
    expect(asks.last, (ask: '看图填一下特征', shots: '封面', files: '', history: 0));
    await tester.tap(off);
    await tester.pumpAndSettle();
    await say('再看看第二张');
    expect(asks.last.shots, '封面、设定图 2');
    await tester.tap(on.first);
    await tester.pumpAndSettle();
    await say('只看第二张');
    expect(asks.last.shots, '设定图 2');

    // 文件拖到右边那栏:附给 AI,不进设定图;发出去之后留在那句话上面。
    final notes = File('${dir.path}/设定.txt')..writeAsStringSync('她怕水');
    await _drop(tester, tester.getCenter(_chat), notes.path);
    expect(find.byType(AttachmentChip), findsOneWidget);
    await say('');
    expect(asks.last, (ask: '', shots: '设定图 2', files: '设定.txt', history: 3));
    expect(find.byType(AttachmentChip), findsOneWidget);

    // 图拖到别处:进设定图,新加的默认带上。
    final fresh = File('${dir.path}/new.png')..writeAsBytesSync(png);
    final name = find.byWidgetPredicate(
      (w) => w is PennaField && w.label == '名字',
    );
    await _drop(tester, tester.getCenter(name), fresh.path);
    expect((on.evaluate().length, off.evaluate().length), (2, 1));

    // 没写成:话和附件放回输入框。
    await _drop(tester, tester.getCenter(_chat), notes.path);
    problem = const LlmException('断了');
    await say('换个发色');
    expect(asks.last.files, '设定.txt');
    expect(find.text('没写成:断了'), findsOneWidget);
    expect(tester.widget<TextField>(_chat).controller!.text, '换个发色');
    expect(find.byType(AttachmentChip), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // 模型看不了图:回话里说一声,参考图都关掉,下一句不再带。
    problem = null;
    blind = true;
    await say('换个发色');
    expect(asks.last.shots, '设定图 2、设定图 3');
    expect(find.textContaining('这个模型看不了图'), findsOneWidget);
    expect(on, findsNothing);
    blind = false;
    await say('短一点');
    expect(asks.last.shots, '');
  });

  testWidgets('一次放进很多张图:最多亮六张,关掉一张不会自己亮起另一张', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('penna_character_refs_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = img.encodePng(img.Image(width: 2, height: 2));
    final store = CharacterStore();
    addTearDown(store.dispose);
    var asked = 0;
    Future<CharacterPatch> assist(
      Map<String, Object> current,
      String ask, {
      List<Attachment> shots = const [],
      List<Attachment> files = const [],
      bool nl = false,
      List<AssistTurn> history = const [],
    }) async {
      asked = shots.length;
      return (
        fields: const <String, String>{},
        outfits: null,
        original: null,
        note: '好',
        blind: false,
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
    final name = find.byWidgetPredicate(
      (w) => w is PennaField && w.label == '名字',
    );
    for (var i = 0; i < 8; i++) {
      final file = File('${dir.path}/$i.png')..writeAsBytesSync(png);
      await _drop(tester, tester.getCenter(name), file.path);
    }
    final on = find.byTooltip('点一下不带'), off = find.byTooltip('点一下带上');
    expect((on.evaluate().length, off.evaluate().length), (6, 2));
    await tester.tap(on.first);
    await tester.pumpAndSettle();
    expect((on.evaluate().length, off.evaluate().length), (5, 3));
    await tester.enterText(_chat, '看图填');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _io(tester);
    expect(asked, 5);
  });

  testWidgets('窗口小、界面放大时角色窗口三栏都放得下', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<CharacterPatch> assist(
      Map<String, Object> current,
      String ask, {
      List<Attachment> shots = const [],
      List<Attachment> files = const [],
      bool nl = false,
      List<AssistTurn> history = const [],
    }) => throw UnimplementedError();
    // 最小的窗口,界面大小 100%、125%、150%。
    for (final scale in [1.0, 1.25, 1.5]) {
      tester.view.physicalSize = const Size(1100, 700) / scale;
      final store = CharacterStore();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: pennaTheme(),
          home: Scaffold(
            body: CharactersPage(store: store, dict: null, assist: assist),
          ),
        ),
      );
      await tester.tap(find.text('添加角色'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 对话栏和表单都在窗口里,没被挤到外面。
      final screen = Offset.zero & tester.view.physicalSize;
      for (final f in [_chat, find.byTooltip('发送'), find.text('保存')]) {
        expect(screen.contains(tester.getCenter(f)), isTrue);
      }
      store.dispose();
    }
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

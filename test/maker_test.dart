import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/maker/character_design.dart';
import 'package:penna/core/harness/maker/maker_parts.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/data/services/config_service.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/maker/maker_board.dart';
import 'package:penna/ui/features/maker/maker_doll.dart';
import 'package:penna/ui/features/maker/maker_doll_paint.dart';
import 'package:penna/ui/features/maker/maker_figure.dart';
import 'package:penna/ui/features/maker/maker_page.dart';
import 'package:penna/ui/features/maker/maker_picker.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

final _words = parseMakerWords(
  File('assets/maker/words.tsv').readAsStringSync(),
);

MakerPick _word(String kind, bool Function(MakerWord) test) {
  final w = _words[kind]!.firstWhere(test);
  return (zh: w.zh, en: w.en, hex: w.hex);
}

const _reply =
    '换了毡帽。<character-design>{"slots": {'
    '"hat.kind": {"zh": "毡帽", "en": "structured wool fedora"}, '
    '"hat.color": {"zh": "炭灰", "en": "charcoal", "hex": "#4b5563"}, '
    '"hold.kind": null, "nope.kind": "x"}, '
    '"nl": "A young detective.\n Calm.", "name": "沈雨眠", '
    '"shots": [{"kind": "白底立绘", "prompt": "1girl, solo"}, '
    '{"kind": "乱写的", "prompt": "x"}]}</character-design>';

ConfigService _config() => tempConfig()
  ..update(
    const AppConfig(
      llms: [LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm')],
    ),
  );

void main() {
  test('词库:每一项都有词,颜色都有色号,没有重名,模板只用认得的占位', () {
    for (final part in makerParts) {
      for (final d in part.dims) {
        final list = _words[d.words];
        expect(list, isNotNull, reason: d.id);
        expect(list!, isNotEmpty, reason: d.id);
        expect({for (final w in list) w.zh}, hasLength(list.length));
        for (final w in list) {
          if (d.swatch) {
            expect(w.hex, matches(r'^#[0-9a-fA-F]{6}$'), reason: w.zh);
          }
          expect(
            w.en.replaceAll('{c}', '').replaceAll('{o}', ''),
            isNot(contains('{')),
          );
          expect(
            w.en,
            isNot(
              matches(
                RegExp(
                  r'19\d0s|victorian|vintage|retro|medieval',
                  caseSensitive: false,
                ),
              ),
            ),
            reason: w.zh,
          );
        }
      }
    }
  });

  test('标签:颜色接在款式前,「不戴」不写,穿法套进外套,一套只在没选衣服时写', () {
    MakerPick own(String en, [String hex = '']) => (zh: en, en: en, hex: hex);
    var d = const CharacterDesign(id: '1').withPicks({
      'hair.color': own('silver'),
      'hair.dye': (zh: '挑染', en: '{c} streaks', hex: ''),
      'hair.dye2': own('teal'),
      'eyes.color': own('green'),
      'hat.kind': (zh: '不戴', en: noWord, hex: ''),
      'scene.pose': own('sitting'),
      'base.set': own('trench coat, tweed vest'),
      '认不出': own('x'),
    });
    expect(
      makerTags(d),
      'silver hair, teal streaks, green eyes, trench coat, tweed vest',
    );
    expect(makerTags(d, wear: true), 'trench coat, tweed vest');
    d = d.withPicks({
      'outer.kind': own('trench coat'),
      'outer.color': own('khaki'),
      'outer.wear': (zh: '披着', en: '{o} draped over shoulders', hex: ''),
    });
    expect(makerTags(d, wear: true), 'khaki trench coat draped over shoulders');
    expect(makerTags(d, wear: false), 'silver hair, teal streaks, green eyes');
    // 手里拿的,颜色写在 holding 后面。
    expect(
      makerTags(
        const CharacterDesign(id: '1').withPicks({
          'hold.kind': own('holding lantern'),
          'hold.color': own('gold'),
        }),
      ),
      'holding gold lantern',
    );
    // 自己打的中文还没翻:先原样写着。
    expect(
      makerTags(
        const CharacterDesign(id: '1')
            .withPicks({'shoes.kind': (zh: '木屐', en: '', hex: '')}),
      ),
      '木屐',
    );
  });

  // 程序自己画、没有图的。
  const drawn = {'披散', '渐变瞳', '异色瞳', '无高光', '光腿', '赤脚'};
  final arts = parseDollArt(File('assets/maker/art.tsv').readAsStringSync());

  test('方块人的素材:词库里每个款式都有自己的图,没有出框的', () {
    final dims = {for (final a in arts) a.dim};
    for (final d in [for (final p in makerParts) ...p.dims]) {
      if (!dims.contains(d.id)) continue;
      for (final w in _words[d.words]!) {
        if (w.en == noWord || drawn.contains(w.zh)) continue;
        final own = arts.where((a) => a.dim == d.id && a.zh == w.zh);
        expect(own, isNotEmpty, reason: '${d.id} ${w.zh}');
        for (final a in own) {
          expect(File('assets/maker/art/${a.file}.webp').existsSync(), isTrue);
          expect(
            a.box.top >= dollTop &&
                a.box.bottom <= dollTop + dollSize.height &&
                a.box.left >= -36 &&
                a.box.right <= 36,
            isTrue,
            reason: '${a.file} ${a.box}',
          );
        }
      }
    }
  });

  test('词库里没有的词找最像的一件;一点不像的用这一格的默认款', () {
    String? close(String dim, String zh, [String en = '']) =>
        closestArt(arts.where((a) => a.dim == dim), (zh: zh, en: en, hex: ''));
    expect(close('hat.kind', '哑光炭灰头盔', 'matte charcoal helmet'), '头盔');
    expect(
      close('gloves.kind', '曜石黑露指战术手套', 'fingerless tactical gloves'),
      '露指手套',
    );
    expect(close('bottom.kind', '石板灰多袋束脚工装裤', 'cargo pants'), '工装裤');
    expect(close('legs.kind', '米灰罗纹中筒袜', 'ribbed crew socks'), '白色中筒袜');
    expect(close('back.kind', '深炭灰斜挎硬壳信使包', 'messenger bag'), '斜挎包');
    expect(close('hair.tie', '低马尾', 'low ponytail'), '低束发');
    expect(close('hat.kind', '不戴', noWord), isNull);
    expect(close('hold.kind', '呀', 'zzz'), isNull);
    final doll = Doll(
      const CharacterDesign(id: '1')
          .withPicks({'hold.kind': (zh: '呀', en: 'zzz', hex: '')}),
      arts,
    );
    expect(doll.looks['hold'], contains('hold_'));
  });

  test('方块人:灰的染成选的颜色、有颜色的不动;点头发、鞋、手里的东西找得到那一格', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final px = Uint8List.fromList([
      ...[200, 200, 200, 255],
      ...[214, 69, 80, 255],
      ...[162, 162, 162, 255],
      ...[200, 200, 200, 0],
    ]);
    final dyed = dyeDoll(px, const Color(0xFF4C7BD9));
    expect(dyed.sublist(0, 4), [0x4C, 0x7B, 0xD9, 255]);
    expect(dyed.sublist(4, 8), [214, 69, 80, 255]);
    expect(dyed[8], lessThan(0x4C));
    expect(dyed.sublist(12), [0, 0, 0, 0]);
    // 整件都是固定颜色的,选了颜色就换掉那个颜色。
    final red = dyeDoll(
      px,
      const Color(0xFF4C7BD9),
      main: const Color(0xFFD64550),
    );
    expect(red.sublist(4, 8), [0x4C, 0x7B, 0xD9, 255]);

    const size = Size(740, 620);
    const before = CharacterDesign(id: '1');
    final doll = Doll(
      before.withPicks({
        'hold.kind': (zh: '提灯', en: 'holding lantern', hex: ''),
        'shoes.kind': (zh: '乐福鞋', en: 'loafers', hex: ''),
      }),
      arts,
    );
    // 换了哪几格:没动的格不会跟着弹。
    final old = Doll(before, arts).looks;
    expect(
      {
        for (final id in {...old.keys, ...doll.looks.keys})
          if (old[id] != doll.looks[id]) id,
      },
      {'hold', 'shoes'},
    );
    await DollImages.shared.ready(doll);
    final view = DollView(doll, size);
    Offset at(double x, double y) =>
        Offset(size.width / 2 + x * view.unit, view.y(y));
    expect(view.hit(at(0, 10)), 'hair');
    expect(view.hit(at(-6, 28)), 'eyes');
    expect(view.hit(at(-4, 69)), 'shoes');
    expect(view.hit(at(26, 58)), 'hold');
    expect(view.hit(at(-26, 60)), isNull);
  });

  test('Agent 的回复:换了的放上、null 清掉、不认的跳过;读不了时原样', () {
    final before = const CharacterDesign(id: '1')
        .withPicks({'hold.kind': (zh: '伞', en: 'umbrella', hex: '')});
    final json = _reply.substring(
      _reply.indexOf('{'),
      _reply.lastIndexOf('}') + 1,
    );
    final r = applyDesignReply(before, json, words: _words)!;
    expect(r.dims, ['hat.kind', 'hat.color', 'hold.kind']);
    expect(makerTags(r.design), 'charcoal structured wool fedora');
    expect(r.design.nl, contains('Calm.'));
    expect(r.design.name, '沈雨眠');
    expect([for (final s in r.shots) s.kind], ['白底立绘']);
    // 之后又改搭配:描述就旧了;只改画面不算。
    expect(r.design.withPicks({'scene.pose': null}).nlOld, isFalse);
    expect(r.design.withPicks({'hat.kind': null}).nlOld, isTrue);
    expect(applyDesignReply(before, '不是 JSON'), isNull);
    // 只写中文名、词库里有的:英文和颜色从词库补上。
    final gray = _words['cloth']!.first;
    final filled = applyDesignReply(
      before,
      '{"slots": {"shoes.color": {"zh": "${gray.zh}"}}}',
      words: _words,
    )!.design.picks['shoes.color']!;
    expect(filled, (zh: gray.zh, en: gray.en, hex: gray.hex));
  });

  test('出图尺寸:立绘竖 2:3,设定表横 16:9,面积和原来差不多', () {
    const base = (width: 1024, height: 1024);
    for (final kind in makerShots) {
      final s = makerSize(kind, base);
      expect(s.width % 64 + s.height % 64, 0);
      expect(s.width * s.height / (1024 * 1024), closeTo(1, 0.12));
      expect(s.width > s.height, kind == '设定表');
    }
  });

  test('撤销、几个角色、存盘再读回来;图不随撤销丢', () async {
    final dir = Directory.systemTemp.createTempSync('penna_maker');
    addTearDown(() => dir.deleteSync(recursive: true));
    final board = MakerBoard(dir: dir, words: _words);
    final hair = _word('hair.color', (w) => w.hex.isNotEmpty);
    board.pick('hair.color', hair);
    final first = board.design.id;
    board.addImages(first, '白底立绘', ['a.png']);
    board.undo();
    expect(board.design.picks, isEmpty);
    expect(board.shots.single.images, ['a.png']);
    board.redo();
    board.add();
    expect(board.designs, hasLength(2));
    board.add();
    expect(board.designs, hasLength(2), reason: '空白的不再加');
    board.setText('name', '乙');
    board.fold({'hair.tie': true, 'list': false});
    board.flush();
    final again = MakerBoard(dir: dir, words: _words);
    await again.load();
    expect(again.index, 1);
    expect(again.design.name, '乙');
    expect(again.isOpen('hair.tie', usual: false), isTrue);
    expect(again.isOpen('list', usual: true), isFalse);
    again.select(0);
    expect(again.design.picks['hair.color'], hair);
    expect(again.shots.single.images, ['a.png']);
    // 读不了的改名留底。
    File('${dir.path}/maker.json').writeAsStringSync('坏的');
    await MakerBoard(dir: dir).load();
    expect(dir.listSync().where((f) => f.path.contains('.bad-')), hasLength(1));
    board.dispose();
    again.dispose();
  });

  test('对话:系统提示带上写法和眼前的角色,回复放进角色,不碰成稿', () async {
    final board = MakerBoard(words: _words);
    final seen = <String>[];
    final vm = StudioViewModel(
      config: _config(),
      skills: tempSkills(),
      maker: board,
      streamChat: (r) {
        seen.add('${r.messages}');
        return Stream.value(_reply);
      },
    );
    expect(vm.send('戴顶帽子'), isNull);
    await pumpEventQueue();
    expect(seen.single, contains('hat.kind'));
    expect(seen.single, contains('还什么都没选'));
    expect(seen.single, contains('60-30-10'));
    expect(makerTags(board.design), 'charcoal structured wool fedora');
    expect(vm.messages.last.toolSummary, contains('帽子和头饰'));
    expect(board.shot('白底立绘')!.prompt, '1girl, solo');
    expect(vm.blocks.every((b) => b.text.isEmpty), isTrue);
    vm.dispose();
  });

  test('说着话换到别的角色:改动、提示词还是落在原来那个上', () async {
    final board = MakerBoard(words: _words);
    board.pick('hair.color', _word('hair.color', (w) => w.hex.isNotEmpty));
    final first = board.design.id;
    final reply = StreamController<String>();
    final vm = StudioViewModel(
      config: _config(),
      skills: tempSkills(),
      maker: board,
      streamChat: (_) => reply.stream,
    );
    expect(vm.askShots(['半身立绘']), isNull);
    expect(board.asked, {'$first/半身立绘'});
    board.add();
    reply.add(_reply);
    unawaited(reply.close());
    await pumpEventQueue();
    expect(board.design.picks, isEmpty);
    expect(board.shots, isEmpty);
    expect(board.designOf(first)!.name, '沈雨眠');
    expect(board.shotsOf(first).single.kind, '白底立绘');
    vm.dispose();
  });

  testWidgets('页面:点方块打开那一格,选词进提词器,起了名字存进角色库', (tester) async {
    tester.view.physicalSize = const Size(1800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final board = MakerBoard(words: _words);
    final store = CharacterStore();
    final config = tempConfig();
    final vm = StudioViewModel(
      config: config,
      skills: tempSkills(),
      characters: store,
      maker: board,
      streamChat: (_) => const Stream.empty(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: MakerWorkbench(chat: vm, config: config, onOpenSettings: () {}),
        ),
      ),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(MakerFigure),
        matching: find.text('帽子和头饰'),
      ),
    );
    await tester.pumpAndSettle();
    expect(board.part.id, 'hat');
    final hat = _words['hat.kind']!.firstWhere((w) => w.en != noWord);
    await tester.tap(
      find.descendant(
        of: find.byType(MakerPicker),
        matching: find.text(hat.zh),
      ),
    );
    await tester.pumpAndSettle();
    expect(makerTags(board.design), hat.en);
    // 项多的格平时只展开第一项,点标题展开别的;部位清单也收得起来,都跟着存盘。
    board.openPart('hair');
    await tester.pumpAndSettle();
    final fringe = find.descendant(
      of: find.byType(MakerPicker),
      matching: find.text(_words['hair.bangs']!.first.zh),
    );
    expect(fringe, findsNothing);
    await tester.tap(find.text('刘海'));
    await tester.pumpAndSettle();
    expect(fringe, findsOneWidget);
    await tester.tap(find.byTooltip('全部收起'));
    await tester.pumpAndSettle();
    expect(fringe, findsNothing);
    expect(find.byTooltip('全部展开'), findsOneWidget);
    await tester.tap(find.byTooltip('部位清单'));
    await tester.pumpAndSettle();
    expect(find.byType(MakerPartList), findsNothing);
    // 没名字、没长相时不存。
    await tester.tap(find.text('存进角色库'));
    await tester.pumpAndSettle();
    expect(store.cards, isEmpty);
    expect(board.showing, isTrue);
    board.setText('name', '沈雨眠');
    board.setText('story', '她在等一封信。');
    board.pick('hair.color', _word('hair.color', (w) => w.en.isNotEmpty));
    await tester.tap(find.text('存进角色库'));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    final card = store.cards.single;
    expect(card.name, '沈雨眠');
    expect(card.prompt, contains('hair'));
    expect(card.clothing, hat.en);
    expect(card.intro, contains('信'));
    expect(board.saved!.card, card.id);
    // 改名再存:还是那一张。
    board.setText('name', '沈眠');
    await tester.tap(find.text('存进角色库'));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(store.cards.single.name, '沈眠');
    vm.dispose();
  });
}

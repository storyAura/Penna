import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/core/harness/maker/character_design.dart';
import 'package:penna/core/harness/maker/maker_parts.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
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
import 'package:penna/ui/features/maker/maker_setting.dart';
import 'package:penna/ui/features/maker/maker_where.dart';
import 'package:penna/ui/features/studio/design_card.dart';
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
  // 界面测试里的假时钟读不完图:页面那条要存小人的样子,用到的先读好。
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final images = DollImages.shared;
    final hat = {'hat.kind': _word('hat.kind', (w) => w.en != noWord)};
    final hair = {'hair.color': _word('hair.color', (w) => w.en.isNotEmpty)};
    for (final picks in [
      const <String, MakerPick>{},
      hat,
      {...hat, ...hair},
    ]) {
      final design = CharacterDesign(id: '0', picks: picks);
      await images.ready(
        Doll(design, await images.arts(), poses: await images.poses()),
      );
    }
  });

  test('词库:每一项都有词,颜色都有色号,没有重名,模板只用认得的占位', () {
    for (final part in makerParts) {
      for (final d in part.dims) {
        final list = _words[d.words];
        expect(list, isNotNull, reason: d.id);
        expect(list!, isNotEmpty, reason: d.id);
        expect({for (final w in list) w.zh}, hasLength(list.length));
        for (final w in list) {
          if (d.swatch) {
            expect(
              w.hex,
              matches(r'^#[0-9a-fA-F]{6}(-#[0-9a-fA-F]{6})?$'),
              reason: w.zh,
            );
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
    expect(makerOutfit(d), 'trench coat, tweed vest');
    d = d.withPicks({
      'outer.kind': own('trench coat'),
      'outer.color': own('khaki'),
      'outer.wear': (zh: '披着', en: '{o} draped over shoulders', hex: ''),
    });
    expect(makerTags(d, wear: true), 'khaki trench coat draped over shoulders');
    expect(makerTags(d, wear: false), 'silver hair, teal streaks, green eyes');
    // 存进角色库:照哪一格拆成几件。
    expect(
      makerOutfit(
        d.withPicks({
          'hat.kind': own('beret'),
          'inner.kind': own('blouse'),
          'bottom.kind': own('pleated skirt'),
          'shoes.kind': own('loafers'),
        }),
      ),
      '【头饰】beret 【上】khaki trench coat draped over shoulders, blouse '
      '【下】pleated skirt, loafers',
    );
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
  const drawn = {'披散', '渐变瞳', '透明瞳', '无高光', '光腿', '赤脚'};
  final arts = parseDollArt(File('assets/maker/art.tsv').readAsStringSync());

  test('方块人的素材:词库里每个款式都有自己的图,没有出框的', () {
    final dims = {for (final a in arts) a.dim};
    for (final d in [for (final p in makerParts) ...p.dims]) {
      // 「画面」的词只有选项小图,小人身上没有。
      if (!dims.contains(d.id) || d.id.startsWith('scene.')) continue;
      for (final w in _words[d.words]!) {
        if (w.en == noWord) continue;
        if (drawn.contains(w.zh)) {
          expect(arts.singleWhere((a) => a.zh == w.zh).file, '-');
          continue;
        }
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
    String? close(String dim, String zh, [String en = '']) => closestArt(
      [
        for (final a in arts)
          if (a.dim == dim) a,
      ],
      (zh: zh, en: en, hex: ''),
    );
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

  test('部件对得上:袖子到同一处、裤腰一样宽、鞋对着腿', () {
    Iterable<DollArt> of(String kind, int layer) =>
        arts.where((a) => a.dim == '$kind.kind' && a.layer == layer);
    for (final a in of('outer', 52).where((a) => a.arms && a.loose == null)) {
      if (a.zh == '魔法师长袍') continue;
      expect(a.box.left, closeTo(-24.6, 0.1), reason: a.zh);
    }
    for (final a in of('inner', 30).where((a) => a.box.width > 40)) {
      expect(a.box.left, closeTo(-23.6, 0.1), reason: a.zh);
    }
    for (final a in arts.where((a) => a.dim == 'waist.kind')) {
      expect(a.box.left, lessThan(-9.4), reason: a.zh);
    }
    for (final a in arts.where((a) => a.dim == 'shoes.kind' && a.file != '-')) {
      expect(a.near, inInclusiveRange(0, 2), reason: a.zh);
      expect(a.box.right, closeTo(8, 0.5), reason: a.zh);
      expect(a.box.bottom, closeTo(71.8, 0.1), reason: a.zh);
    }
    // 袜子两条腿都有;只缠一条腿的是绷带。
    for (final a in arts.where((a) => a.dim == 'legs.kind' && a.file != '-')) {
      if (a.zh != '绷带') expect(a.box.left, lessThan(-7), reason: a.zh);
    }
  });

  Doll dressed(Map<String, String> picks) => Doll(
    CharacterDesign(
      id: '1',
      picks: {
        for (final MapEntry(:key, :value) in picks.entries)
          key: _word(key, (w) => w.zh == value),
      },
    ),
    arts,
  );

  test('瞳孔落在每种眼型的眼珠里;没有图的瞳孔不会错配成别的', () {
    for (final shape in _words['eyes.shape']!) {
      final ball = arts
          .where((a) => a.zh == shape.zh)
          .map((a) => a.spot)
          .nonNulls
          .firstOrNull;
      for (final w in _words['eyes.pupil']!) {
        final pupils = dressed({'eyes.shape': shape.zh, 'eyes.pupil': w.zh})
            .pieces
            .where((p) => p.art?.dim == 'eyes.pupil')
            .toList();
        final none = ball == null || w.en == noWord || drawn.contains(w.zh);
        expect(pupils.length, none ? 0 : 2, reason: '${shape.zh} ${w.zh}');
        for (final p in pupils) {
          final off = Offset(p.box.center.dx.abs(), p.box.center.dy);
          expect((off - ball!.at).distance, lessThan(0.01));
          expect(p.box.longestSide / 2, lessThan(ball.r * 1.1));
        }
      }
    }
  });

  test('两只眼睛各选各的:颜色、叠着的瞳孔、标签;改一只不动另一只,一样了就合起来', () {
    MakerPick w(String dim, String zh) => _word(dim, (w) => w.zh == zh);
    final gold = w('eyes.color', '金色'), ice = w('eyes.color', '冰蓝');
    final star = w('eyes.pupil', '星形瞳'), ring = w('eyes.pupil', '圆环瞳');
    final board = MakerBoard(words: _words)
      ..pickEye('eyes.color', null, [gold])
      ..pickEye('eyes.pupil', null, [star, ring]);
    expect(
      makerTags(board.design),
      'golden eyes, star-shaped pupils, ringed eyes',
    );
    board.pickEye('eyes.color', true, [ice]);
    expect(
      makerTags(board.design),
      'heterochromia, golden ringed eye with star-shaped pupil on the left, '
      'ice blue ringed eye with star-shaped pupil on the right',
    );
    // 右边不要瞳孔,左边的还在。
    board.pickEye('eyes.pupil', true, const []);
    expect(board.design.picks['eyes.pupil2']!.en, noWord);
    expect(
      makerTags(board.design),
      endsWith('on the left, ice blue eye on the right'),
    );
    final doll = Doll(board.design, arts);
    List<DollPiece> of(String dim, double side) => [
      for (final p in doll.pieces)
        if (p.art?.dim == dim && p.clip!.contains(Offset(side * 6, 27))) p,
    ];
    expect(of('eyes.pupil', -1), hasLength(2));
    expect(of('eyes.pupil', 1), isEmpty);
    expect(of('eyes.shape', -1).first.color, makerHex(gold.hex));
    expect(of('eyes.shape', 1).first.color, makerHex(ice.hex));
    // 只改左边:右边留着;存盘读回来一样;改成一样就不分开记了。
    board.pickEye('eyes.color', false, [w('eyes.color', '玫红到金')]);
    expect(board.design.picks['eyes.color2'], ice);
    final again = CharacterDesign.fromJson(
      jsonDecode(jsonEncode(board.design.toJson())) as Map<String, dynamic>,
    );
    expect(again.picks, board.design.picks);
    final fade = Doll(again, arts).pieces.where((p) => p.fade != null);
    expect(fade.single.alt, const Color(0xFFFACC15));
    board
      ..pickEye('eyes.color', false, [ice])
      ..pickEye('eyes.pupil', null, [star]);
    expect(board.design.picks.keys, ['eyes.color', 'eyes.pupil']);
  });

  test('以前的「异色瞳」、Agent 写的异色瞳:右边那只换成对比色', () {
    final old = CharacterDesign.fromJson({
      'id': '1',
      'picks': {
        'eyes.color': ['金色', 'golden', '#EAB308'],
        'eyes.pupil': ['异色瞳', 'heterochromia', ''],
      },
    });
    expect(old.picks.keys, ['eyes.color', 'eyes.color2']);
    expect(makerTags(old), startsWith('heterochromia, golden eye on the left'));
    final told = applyDesignReply(
      const CharacterDesign(id: '1').withPicks({
        'eyes.color': (zh: '冰蓝', en: 'ice blue', hex: '#BAE6FD'),
        'eyes.pupil': (zh: '竖瞳', en: 'slit pupils', hex: ''),
      }),
      '{"slots": {"eyes.pupil": {"zh": "异色瞳", "en": "heterochromia"}}}',
    )!.design;
    expect(told.picks['eyes.color2']!.zh, '金色');
    expect(told.picks['eyes.pupil']!.zh, '竖瞳');
  });

  testWidgets('选词栏:第二件还没选颜色也不报错;瞳孔点几个选几个,左右分开改', (tester) async {
    final board = MakerBoard(words: _words)
      ..pick('hat.kind', _word('hat.kind', (w) => w.zh == '蝴蝶结'))
      ..pick('hat.color', _word('cloth', (w) => w.zh == '白'))
      ..openPart('hat');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 312,
            child: ListenableBuilder(
              listenable: board,
              builder: (_, _) => MakerPicker(board: board, onAsk: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('＋ 再加一个'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    board.pick('hat.kind', _word('hat.kind', (w) => w.zh == '小礼帽'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('蝴蝶结').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('大小'), findsOneWidget);

    board
      ..openPart('eyes')
      ..fold({'eyes.color': false, 'eyes.pupil': true});
    await tester.pumpAndSettle();
    for (final zh in ['星形瞳', '透明瞳']) {
      await tester.tap(find.text(zh));
      await tester.pumpAndSettle();
    }
    expect(find.text('星形瞳、透明瞳'), findsOneWidget);
    await tester.tap(find.text('右边'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('星形瞳'));
    await tester.pumpAndSettle();
    expect(find.text('星形瞳、透明瞳 / 透明瞳'), findsOneWidget);
    expect(board.design.picks['eyes.pupil2']!.zh, '透明瞳');
    // 「普通」是什么都没有,和别的不能一起。
    await tester.tap(find.text('普通'));
    await tester.pumpAndSettle();
    expect(wornOf(board.design.picks, 'eyes.pupil2'), ['eyes.pupil2']);
    await tester.tap(find.text('两只一样'));
    await tester.pumpAndSettle();
    expect(board.design.picks.keys, isNot(contains('eyes.pupil2')));
    expect(wornOf(board.design.picks, 'eyes.pupil'), hasLength(2));
    // 只有右边选了:左边的位置占住,看得出是哪只。
    board
      ..pickEye('eyes.pupil', null, const [])
      ..pickEye('eyes.pupil', true, [_word('eyes.pupil', (w) => w.zh == '竖瞳')]);
    await tester.pumpAndSettle();
    expect(find.text('— / 竖瞳'), findsOneWidget);
  });

  test('配色读成一条颜色:一段几个颜色都认,认不出的空着,没写百分比不算', () {
    String hex(String dim, String zh) => _word(dim, (w) => w.zh == zh).hex;
    final parts = readPalette(_words, '纯白 60%、薄荷绿 30%、绯红与明黄/夜蓝紫 10%');
    expect(parts.map((p) => p.share), [60, 30, 10]);
    expect(parts[0].hexes, [hex('hair.color', '纯白')]);
    expect(parts[1].hexes, [hex('cloth', '薄荷绿')]);
    expect(parts[2].hexes, [
      hex('cloth', '绯红'),
      hex('cloth', '黄'),
      hex('cloth', '紫'),
    ]);
    final en = readPalette(_words, 'khaki 60%, charcoal and teal 40%');
    expect(en[0].hexes, [hex('cloth', '卡其')]);
    expect(en[1].hexes, [hex('cloth', '炭灰'), hex('cloth', '青')]);
    expect(readPalette(_words, '某某 100%').single.hexes, isEmpty);
    expect(readPalette(_words, '白配绿'), isEmpty);
  });

  test('每种图记着从设定里取了什么:存得住,重写时跟着换', () async {
    final dir = Directory.systemTemp.createTempSync('penna_maker');
    addTearDown(() => dir.deleteSync(recursive: true));
    String reply(String idea) =>
        '<character-design>{"shots": [{"kind": "精二立绘", $idea'
        '"prompt": "1girl, broken star ring"}]}</character-design>';
    final board = MakerBoard(words: _words, dir: dir)
      ..applyReply(reply('"idea": "坐在停摆的星盘上", '));
    expect(board.shot('精二立绘')!.idea, '坐在停摆的星盘上');
    board.addImages(board.design.id, '精二立绘', ['a.png']);
    board.flush();
    final again = MakerBoard(words: _words, dir: dir);
    await again.load();
    expect(again.shot('精二立绘')!.idea, '坐在停摆的星盘上');
    expect(again.shotKind, '精二立绘');
    again.applyReply(reply(''));
    expect(again.shot('精二立绘')!.idea, '');
    expect(again.shot('精二立绘')!.images, ['a.png']);
    again.flush();
  });

  test('头发到哪、小件戴在画面哪一边照小人量,写成固定的几句', () async {
    final arts = await DollImages.shared.arts();
    MakerPick word(String dim, String zh) => _word(dim, (w) => w.zh == zh);
    final d = CharacterDesign(
      id: '1',
      picks: {
        'hair.back': word('hair.back', '浮空散开'),
        'face.ear': word('face.ear', '狐耳'),
        'hat.kind': word('hat.kind', '蝴蝶结'),
        'hat.color': (zh: '白', en: 'white', hex: '#F8FAFC'),
        'hat.kind#2': word('hat.kind', '小礼帽'),
        'neck.kind': word('neck.kind', '十字架项链'),
        'waist.kind': word('waist.kind', '怀表链'),
        'hold.kind': word('hold.kind', '书'),
      },
      fits: {'hat.kind': (x: -18.6, y: 3.2, size: 0.88, turn: 0, flip: false)},
    );
    const hair =
        'The hair is shoulder-length: its longest ends stop at the shoulders.';
    const hat =
        'On the right side of the picture, the mini top hat is worn on top of the head, '
        'partly covering the fox ear on that side, tilted to the right, '
        'about half as wide as the head.';
    expect(fixedLook(d, arts), [
      hair,
      'On the left side of the picture, the white hair bow is pinned high on the front of the hair, '
          'above the bangs, just below the fox ear on that side, about half as wide as the head.',
      hat,
      'On the right side of the picture, the book is in the hand.',
    ]);
    // 换到另一边,左右和歪的方向一起换。
    final other = fixedLook(
      d.withFit('hat.kind#2', (x: 0, y: 0, size: 1, turn: 0, flip: true)),
      arts,
    );
    expect(
      other[2],
      hat
          .replaceAll('right side', 'left side')
          .replaceAll('the right,', 'the left,'),
    );
    // 选了长短照选的;腰带挪歪了,半身图里也不写。
    final long = d
        .withPicks({'hair.length': word('hair.length', '到腰')})
        .withFit('waist.kind', (x: 9, y: 0, size: 1, turn: 0, flip: false));
    expect(fixedLook(long, arts).first, contains('reach the waist'));
    expect(fixedLook(long, arts).join(), contains('is worn at the waist'));
    expect(
      fixedLook(long, arts, bust: true).join(),
      isNot(contains('at the waist')),
    );
    expect(fixedLook(const CharacterDesign(id: '2'), arts), isEmpty);

    // Agent 漏了的补上,已经不对的去掉,写着的不重复。
    expect(withFixed('1girl, solo', [hair]), '1girl, solo. $hair');
    expect(
      withFixed('A girl. $hair She smiles.', [hair]),
      'A girl. $hair She smiles.',
    );
    expect(
      withFixed('A girl. $hair She smiles.', [hat], [hair]),
      'A girl. She smiles. $hat',
    );

    final board = MakerBoard(words: _words);
    d.picks.forEach(board.pick);
    board.applyReply(
      '<character-design>{"nl": "A girl.", '
      '"shots": [{"kind": "白底立绘", "prompt": "1girl, white background"}]}'
      '</character-design>',
    );
    expect(board.agentView(), contains('【写死的几句】\n$hair'));
    expect(board.design.nl, startsWith('A girl. $hair'));
    expect(board.shot('白底立绘')!.prompt, contains(hair));
    expect(board.fixed('1girl'), contains(hat));
  });

  testWidgets('设定页:页签换着看哪种图;点旧图看旧图,又出了新的回去看新的;档案直接改', (tester) async {
    final board = MakerBoard(words: _words);
    final id = board.design.id;
    board
      ..applyReply(
        '<character-design>{"name": "绿芒", "palette": "纯白 60%、红 40%", '
        '"shots": [{"kind": "带背景立绘", "idea": "旧塔的窗边", '
        '"prompt": "1girl, old tower"}]}</character-design>',
      )
      ..addImages(id, '带背景立绘', ['a.png', 'b.png']);
    final asked = <String>[], redrawn = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: board,
            builder: (_, _) => MakerSetting(
              board: board,
              onAskShot: asked.add,
              onRedraw: redrawn.add,
            ),
          ),
        ),
      ),
    );
    // 大图是哪张:不按小图读的那个。
    String big() => tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .whereType<FileImage>()
        .single
        .file
        .path;
    expect(find.textContaining('旧塔的窗边', findRichText: true), findsOneWidget);
    expect(big(), 'b.png');
    await tester.tap(find.byKey(const ValueKey('a.png')), warnIfMissed: false);
    await tester.pump();
    expect(big(), 'a.png');
    board.addImages(id, '带背景立绘', ['c.png']);
    await tester.pump();
    expect(big(), 'c.png');
    await tester.tap(find.text('提示词 ▾'));
    await tester.pump();
    expect(find.text('1girl, old tower'), findsOneWidget);
    await tester.tap(find.text('照设定重画'));
    await tester.tap(find.text('再出一张'));
    // 换到还没出过的那种:只有「照设定出图」。
    await tester.tap(find.text('半身立绘'));
    await tester.pump();
    expect(find.text('再出一张'), findsNothing);
    await tester.tap(find.text('照设定出图'));
    expect(asked, ['带背景立绘', '半身立绘']);
    expect(redrawn, ['带背景立绘']);
    await tester.enterText(find.text('绿芒'), '绿芒二号');
    expect(board.design.text('name'), '绿芒二号');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  test('自己配的渐变:名字照最接近的颜色叫', () {
    String en(String hex) => makerGradient(_words, hex).en;
    expect(en('#10B981-#EAB308'), 'emerald-green-to-golden gradient');
    expect(en('#BAE6FD-#DB2777'), 'ice-blue-to-magenta gradient');
    expect(en('#DC2626-#D92020'), 'crimson gradient');
    final own = makerGradient(_words, '#C0E8FF-#F9A8D4');
    expect(own, (
      zh: '冰蓝到樱粉',
      en: 'ice-blue-to-pink gradient',
      hex: '#C0E8FF-#F9A8D4',
    ));
    for (final (hex, zh) in [
      ('#0B3D1E', '墨绿'),
      ('#FF7F11', '橘'),
      ('#3A0CA3', '靛蓝'),
      ('#FFFFFF', '白'),
      ('#000000', '黑'),
      ('#FF4FA0', '玫红'),
      ('#59D926', '翠绿'),
      ('#059669', '翠绿'),
      ('#FFFF00', '黄'),
    ]) {
      expect(makerGradient(_words, '$hex-$hex').zh, '$zh渐变', reason: hex);
    }
  });

  testWidgets('选词栏:渐变能自己配,只改眼前那只;拖着不换、松手才换', (tester) async {
    final board = MakerBoard(words: _words)
      ..pickEye('eyes.color', null, [
        _word('eyes.color', (w) => w.zh == '翠绿到金'),
      ])
      ..openPart('eyes');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 312,
            child: ListenableBuilder(
              listenable: board,
              builder: (_, _) => MakerPicker(board: board, onAsk: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('上面'), findsNothing);
    await tester.tap(find.text('自己配'));
    await tester.pumpAndSettle();
    // 从选着的那种改起,打开不算改。
    expect(find.text('#059669'), findsOneWidget);
    expect(board.design.picks['eyes.color']!.zh, '翠绿到金');
    // 写色号改下面那头。
    await tester.tap(find.text('下面'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '#FACC15'), 'bae6fd');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final mine = board.design.picks['eyes.color']!;
    expect(mine.hex, '#059669-#BAE6FD');
    expect(mine.en, 'emerald-green-to-ice-blue gradient');
    expect(find.text('翠绿到冰蓝'), findsOneWidget);
    // 只改右边:左边留着刚配的。
    await tester.tap(find.text('右边').first);
    await tester.pumpAndSettle();
    final bar = find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == 96 && w.child is Stack,
    );
    final drag = await tester.startGesture(
      tester.getTopRight(bar) + const Offset(-1, 1),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(-40, 20));
    await tester.pump();
    expect(board.design.picks, isNot(contains('eyes.color2')));
    await drag.up();
    await tester.pumpAndSettle();
    expect(board.design.picks['eyes.color'], mine);
    expect(board.design.picks['eyes.color2']!.hex, endsWith('-#BAE6FD'));
    // 对调;撤销一下就回到对调前。
    final before = board.design.picks['eyes.color2']!.hex;
    await tester.tap(find.byTooltip('上下对调'));
    await tester.pumpAndSettle();
    expect(board.design.picks['eyes.color2']!.hex, startsWith('#BAE6FD-'));
    board.undo();
    await tester.pumpAndSettle();
    expect(board.design.picks['eyes.color2']!.hex, before);
    expect(find.text(before.split('-').first), findsOneWidget);
    // 换回纯色照旧能选。
    await tester.tap(find.text('纯色'));
    await tester.pumpAndSettle();
    expect(find.text('自己配'), findsNothing);
    await tester.tap(find.byTooltip('冰蓝'));
    await tester.pumpAndSettle();
    expect(board.design.picks['eyes.color2']!.zh, '冰蓝');
    expect(tester.takeException(), isNull);
  });

  test('虎牙长在嘴上:换哪种表情都碰得到嘴,不会被刘海上面的嘴盖住', () {
    for (final look in _words['face.look']!) {
      final all = dressed({'face.look': look.zh, 'face.mark': '虎牙'}).pieces;
      final fang = all.indexWhere((p) => p.art?.zh == '虎牙');
      final mouth = all.indexWhere((p) => p.art?.zh == look.zh);
      expect(fang, greaterThan(mouth), reason: look.zh);
      expect(all[fang].box.top, inInclusiveRange(31, 34), reason: look.zh);
      expect(all[fang].box.bottom, lessThan(36.5), reason: look.zh);
    }
  });

  test('姿势、视线:每个词都认得;手到了该去的地方,衣服跟着,挪过的道具拖得对', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final poses = parseDollPoses(
      File('assets/maker/poses.json').readAsStringSync(),
    );
    expect(poses.keys, [for (final w in _words['scene.pose']!) w.zh]);
    CharacterDesign of(Map<String, String> picks) => CharacterDesign(
      id: '1',
      picks: {
        for (final MapEntry(:key, :value) in picks.entries)
          key: _word(key, (w) => w.zh == value),
      },
    );
    const wear = {
      'outer.kind': '西装外套',
      'inner.kind': '白衬衫',
      'bottom.kind': '西裤',
      'shoes.kind': '乐福鞋',
      'gloves.kind': '针织手套',
    };
    const size = Size(740, 620);
    for (final w in _words['scene.pose']!) {
      final doll = Doll(of({...wear, 'scene.pose': w.zh}), arts, poses: poses);
      await DollImages.shared.ready(doll);
      final view = DollView(doll, size);
      final pose = poses[w.zh]!;
      for (final (i, hand) in [for (final a in pose.arms) a[2]].indexed) {
        if (pose.reach[i] > 1) continue;
        final on = view.hit(
          Offset(size.width / 2 + hand.dx * view.unit, view.y(hand.dy)),
        );
        // 交叠的手臂、手里的枪盖在手上面也算。
        expect(on, isIn(['gloves', 'scene', 'outer']), reason: '${w.zh} $i');
      }
      // 手臂不会还平举在原处。
      expect(
        view.hit(Offset(size.width / 2 + 29 * view.unit, view.y(42.7))),
        isNull,
        reason: w.zh,
      );
    }
    // 给 Agent 看的那张不摆姿势;换姿势不算换衣服。
    final still = Doll(of(wear), arts),
        posed = of({...wear, 'scene.pose': '叉腰'});
    expect(Doll(posed, arts).pieces.every((p) => p.pose == null), isTrue);
    expect(Doll(posed, arts, poses: poses).looks, still.looks);
    expect(Doll(posed, arts, poses: poses).stance, isNot(still.stance));

    for (final w in _words['scene.gaze']!) {
      final doll = Doll(of({'scene.gaze': w.zh}), arts, poses: poses);
      final eyes = [
        for (final p in doll.pieces)
          if (p.part == 'eyes') p,
      ];
      expect(eyes, isNotEmpty, reason: w.zh);
      expect(
        eyes.any((p) => p.art!.file == 'shut_01'),
        w.zh == '闭眼',
        reason: w.zh,
      );
      final moved = eyes.any((p) => p.pose != null);
      expect(moved, !{'看向镜头', '闭眼'}.contains(w.zh), reason: w.zh);
    }
  });

  testWidgets('「画面」一格是图片卡片:每个有图的词都有文件,点了就选上', (tester) async {
    for (final MapEntry(:key, :value) in makerPictures.entries) {
      for (var i = 1; i <= value; i++) {
        final file = 'assets/maker/scene/${key}_${'$i'.padLeft(2, '0')}.webp';
        expect(File(file).existsSync(), isTrue, reason: file);
      }
      expect(_words[key], hasLength(value));
    }
    final board = MakerBoard(words: _words)..openPart('scene');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ListenableBuilder(
              listenable: board,
              builder: (_, _) => MakerPicker(board: board, onAsk: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('叉腰'));
    await tester.pumpAndSettle();
    expect(board.design.picks['scene.pose']!.en, 'hand on own hip');
    expect(find.byType(Image), findsNWidgets(18));
  });

  test('选被盖住的那一格时,挡着它的变半透明,点得到底下的;不挡的不动', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    MakerPick of(String dim, String zh) => _word(dim, (w) => w.zh == zh);
    Future<(Doll, Set<String>)> peek(
      String part,
      Map<String, String> on,
    ) async {
      final doll = Doll(
        const CharacterDesign(id: '1').withPicks({
          for (final MapEntry(:key, :value) in on.entries) key: of(key, value),
        }),
        arts,
        poses: await DollImages.shared.poses(),
        whole: part,
      );
      await DollImages.shared.ready(doll);
      return (doll, DollView.covers(doll, part));
    }

    final (doll, faded) = await peek('legs', {
      'dress.kind': '连衣裙',
      'legs.kind': '过膝袜',
      'shoes.kind': '长靴',
    });
    expect(faded, {'dress', 'shoes'});
    final view = DollView(doll, dollSize, alone: true, faded: faded);
    final knee = Offset(view.mid - 4 * view.unit, view.y(60));
    expect(view.at(knee)!.part, 'legs');
    expect(DollView(doll, dollSize, alone: true).at(knee)!.part, 'dress');

    final shorts = {'bottom.kind': '百褶短裙', 'legs.kind': '白色中筒袜'};
    expect((await peek('legs', {...shorts, 'shoes.kind': '乐福鞋'})).$2, isEmpty);
    expect((await peek('face', {'hat.kind': '耳机', 'face.ear': '耳骨夹'})).$2, {
      'hat.kind',
    });
  });

  test('全身的一件顶内搭和下装;脱掉就穿回去;旧存档里放在内搭的搬过来', () {
    MakerPick of(String dim, String zh) => _word(dim, (w) => w.zh == zh);
    final shirt = of('inner.kind', '白衬衫'), pants = of('bottom.kind', '西裤');
    final before = const CharacterDesign(id: '1')
        .withPicks({'inner.kind': shirt, 'bottom.kind': pants});
    final on = before.withPicks({'dress.kind': of('dress.kind', '连衣裙')});
    expect(on.picks.keys, ['dress.kind']);
    // 脱掉它,换下来的穿回去;明说不要的、自己另选了的不回来。
    expect(on.withPicks({'dress.kind': null}).picks, before.picks);
    expect(on.withPicks({'dress.kind': null, 'inner.kind': null}).picks.keys, [
      'bottom.kind',
    ]);
    final skirt = of('bottom.kind', '百褶短裙');
    final swapped = on.withPicks({'bottom.kind': skirt});
    expect(swapped.picks, {'inner.kind': shirt, 'bottom.kind': skirt});
    expect(swapped.withPicks({'bottom.kind': null}).picks, on.picks);
    // 没袖子的裙子里面看得见衬衫,先选后选都穿在里面。
    expect(
      before.withPicks({'dress.kind': of('dress.kind', '吊带裙')}).picks.keys,
      unorderedEquals(['dress.kind', 'inner.kind']),
    );
    // 之后再加的衬衫穿在里面,换一件全身的也不脱。
    final both = on.withPicks({'inner.kind': shirt}).withPicks({
      'dress.kind': of('dress.kind', '吊带裙'),
    });
    expect(both.picks.keys, unorderedEquals(['dress.kind', 'inner.kind']));
    expect(makerTags(both), contains('sundress'));
    expect(both.withPicks({'bottom.kind': pants}).picks.keys, [
      'inner.kind',
      'bottom.kind',
    ]);

    final old = CharacterDesign.fromJson({
      'id': '1',
      'picks': {
        'inner.kind': ['连衣裙', 'one-piece dress', ''],
        'inner.color': ['红', 'red', '#D64550'],
      },
    });
    expect(old.picks.keys, ['dress.kind', 'dress.color']);
    // 名牌上颜色只写一遍。
    expect(partSummary(makerPartById['dress']!, old.picks), '红连衣裙');
    // 「dress shirt」是衬衫,不是裙子。
    final kept = CharacterDesign.fromJson({
      'id': '1',
      'picks': {
        'inner.kind': ['礼服衬衫', 'white dress shirt', ''],
      },
    });
    expect(kept.picks.keys, ['inner.kind']);
  });

  MakerPick hat(String zh) => _word('hat.kind', (w) => w.zh == zh);

  test('饰品戴好几件:标签都写上,去掉一件后面的补上来,颜色和位置跟着走', () {
    const bow = (x: 4.0, y: -2.0, size: 1.5, turn: 20.0, flip: false);
    const red = (zh: '红', en: 'red', hex: '#D64550');
    var d = const CharacterDesign(id: '1')
        .withPicks({
          'hat.kind': hat('毡帽'),
          'hat.kind#2': hat('蝴蝶结'),
          'hat.color#2': red,
          'hat.kind#3': hat('发夹'),
          // 衣服只能一件。
          'outer.kind#2': red,
        })
        .withFit('hat.kind#2', bow);
    expect(d.picks.keys, isNot(contains('outer.kind#2')));
    expect(makerTags(d), contains('red ${hat('蝴蝶结').en}'));
    expect(makerTags(d).split(', '), hasLength(3));
    expect(partSummary(makerPartById['hat']!, d.picks), contains('毡帽 · 红蝴蝶结'));
    expect(CharacterDesign.fromJson(d.toJson()).fits, d.fits);
    d = d.withPicks({'hat.kind': null});
    expect(wornOf(d.picks, 'hat.kind'), ['hat.kind', 'hat.kind#2']);
    expect(d.picks['hat.kind'], hat('蝴蝶结'));
    expect(d.picks['hat.color'], red);
    expect(d.fitOf('hat.kind'), bow);
    // 换成另一件,位置重新来;跑太远的拉回来。
    expect(d.withPicks({'hat.kind': hat('发带')}).fits, isEmpty);
    expect(
      d.withFit('hat.kind', (
        x: 999,
        y: 0,
        size: 9,
        turn: 190,
        flip: false,
      )).fits['hat.kind'],
      (x: 60.0, y: 0.0, size: 3.0, turn: -170.0, flip: false),
    );
  });

  test('Agent 加第二件、挪位置;给它看的话里写着挪到了哪', () {
    final board = MakerBoard(words: _words)..pick('hat.kind', hat('毡帽'));
    addTearDown(board.dispose);
    final note = board.applyReply(
      '<character-design>{"slots": {"hat.kind#2": {"zh": "蝴蝶结"}}, '
      '"fits": {"hat.kind#2": {"x": -6, "size": 0.5}, "shoes.kind": {"x": 1}}}'
      '</character-design>',
    );
    expect(note!.note, contains('帽子和头饰'));
    expect(board.design.fits.keys, ['hat.kind#2']);
    expect(board.design.fitOf('hat.kind#2').size, 0.5);
    expect(board.agentView(), contains('hat.kind#2'));
    expect(board.agentView(), contains('往画面左 6 格、大小 0.5 倍'));
    board.applyReply(
      '<character-design>{"fits": {"hat.kind#2": null}}</character-design>',
    );
    expect(board.design.fits, isEmpty);
  });

  test('再加一个、换颜色、连着拖:改的都是选中的那件,拖一下算一步撤销', () {
    final board = MakerBoard(words: _words)..pick('hat.kind', hat('毡帽'));
    addTearDown(board.dispose);
    final color = _words['cloth']!.first;
    board
      ..addItem('hat.kind')
      ..pick('hat.kind', hat('蝴蝶结'))
      ..pick('hat.color', (zh: color.zh, en: color.en, hex: color.hex));
    expect(board.item, 'hat.kind#2');
    expect(board.design.picks['hat.color#2']!.zh, color.zh);
    expect(board.design.picks['hat.color'], isNull);
    for (var i = 1; i < 5; i++) {
      board.moveItem('hat.kind#2', (
        x: i.toDouble(),
        y: 0,
        size: 1,
        turn: 0,
        flip: false,
      ));
    }
    expect(board.design.fitOf('hat.kind#2').x, 4);
    board.undo();
    expect(board.design.fits, isEmpty);
    board.removeItem('hat.kind#2');
    expect(board.design.picks.keys, ['hat.kind']);
  });

  test('挪过的画在新地方、点得到;成对的左右一起往外', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const size = Size(740, 620);
    final bow = hat('蝴蝶结');
    final doll = Doll(
      const CharacterDesign(id: '1')
          .withPicks({
            'hat.kind': bow,
            'face.ear': _word('face.ear', (w) => w.zh == '圆环耳环'),
          })
          .withFit('hat.kind', (x: 0, y: 20, size: 1, turn: 0, flip: true))
          .withFit('face.ear', (x: 8, y: 0, size: 1, turn: 0, flip: false)),
      arts,
    );
    await DollImages.shared.ready(doll);
    final view = DollView(doll, size);
    String? on(double x, double y) =>
        view.at(Offset(size.width / 2 + x * view.unit, view.y(y)))?.item;
    final at = arts.firstWhere((a) => a.zh == '蝴蝶结').box.center;
    expect(on(at.dx, at.dy), isNull);
    expect(on(-at.dx, at.dy + 20), 'hat.kind');
    final ear = doll.pieces.firstWhere((p) => p.item == 'face.ear');
    final [l, r] = [
      for (final s in ear.stamps) MatrixUtils.transformRect(s.move, s.box),
    ];
    expect(r.right, closeTo(ear.box.right + 8, 0.01));
    expect(l.left, closeTo(-r.right, 0.01));
    // 给 Agent 看的那张:真的画出了东西。
    final png = await dollPicture(const CharacterDesign(id: '1'));
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    expect(png.length, greaterThan(5000));
  });

  testWidgets('写英文描述:参考图跟着发出去,小人那张能不带', (tester) async {
    tester.view.physicalSize = const Size(1800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final board = MakerBoard(words: _words)
      ..pick('hat.kind', hat('毡帽'))
      ..setNl(true)
      ..fold({'figure': false})
      ..addRef(
        Attachment.image(
          name: 'a.png',
          mime: 'image/png',
          bytes: File('assets/avatar.png').readAsBytesSync(),
        ),
      );
    final config = _config();
    LlmRequest? sent;
    final vm = StudioViewModel(
      config: config,
      skills: tempSkills(),
      maker: board,
      streamChat: (r) {
        sent = r;
        return const Stream.empty();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: MakerWorkbench(chat: vm, config: config, onOpenSettings: () {}),
        ),
      ),
    );
    await tester.tap(find.text('让 Agent 写'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(sent!.images.values.single, hasLength(1));
    expect(sent!.messages.last['content'], contains('照参考图'));
    expect(sent!.messages.first['content'], contains(makerPicture));
    vm.dispose();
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

  test('画面方向照工作流时,设定表也换成横的出', () async {
    final config = _config();
    config.update(
      config.config.copyWith(
        comfy:
            const ComfySettings(
                  // 没人听的端口:只看排进队列的尺寸,不真的出图。
                  servers: [
                    (id: comfyLocalId, name: '', url: 'http://127.0.0.1:1'),
                  ],
                )
                .putFlow((
                  id: 'f',
                  name: 'f',
                  text: jsonEncode(defaultWorkflow('m.safetensors')),
                ))
                .copyWith(flowId: 'f'),
      ),
    );
    final vm = StudioViewModel(
      config: config,
      skills: tempSkills(),
      maker: MakerBoard(words: _words),
      streamChat: (_) => const Stream.empty(),
    );
    final sheet = vm.drawShot('设定表', '1girl');
    final size = vm.comfy.jobs.first.size!;
    expect(size.width, greaterThan(size.height));
    expect((await sheet).error, isNotNull);
    vm.dispose();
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
    expect(board.design.id, isNot(first), reason: '同一瞬间建的编号也不能撞');
    board.add();
    expect(board.designs, hasLength(2), reason: '空白的不再加');
    board.setText('name', '乙');
    board.fold({'hair.tie': true, 'list': false});
    final png = File('assets/avatar.png').readAsBytesSync();
    board
      ..addRef(Attachment.image(name: 'a.png', mime: 'image/png', bytes: png))
      ..addRef(const Attachment.text(name: 'b', text: '去掉的'))
      ..removeRef(1);
    board.flush();
    final again = MakerBoard(dir: dir, words: _words);
    await again.load();
    expect(again.index, 1);
    expect(again.design.name, '乙');
    expect(again.refs.single.bytes, png);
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
    final home = Directory.systemTemp.createTempSync('penna_maker');
    addTearDown(() => home.deleteSync(recursive: true));
    final store = CharacterStore(home);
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
    // 小人的样子要真的画一张:等它画完,再让页面接着走。
    Future<void> save() async {
      final had = board.saved;
      await tester.tap(find.text('存进角色库'));
      for (var i = 0; i < 100 && identical(board.saved, had); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle(const Duration(seconds: 3));
    }

    await save();
    final card = store.cards.single;
    expect(card.name, '沈雨眠');
    expect(card.prompt, contains('hair'));
    expect(card.clothing, '【头饰】${hat.en}');
    expect(card.intro, contains('信'));
    expect(board.saved!.card, card.id);
    // 改名再存:还是那一张。
    // 只有小人的样子:它当封面。
    expect(card.sheets, isEmpty);
    final doll = card.image;
    expect(File(doll).existsSync(), isTrue);
    board.setText('name', '沈眠');
    // 出了图再存:图当封面,小人排最后,只有新的那一张。
    final art = File('${home.path}/art.png')
      ..writeAsBytesSync(File('assets/avatar.png').readAsBytesSync());
    board.addImages(board.design.id, '白底立绘', [art.path]);
    await save();
    final now = store.cards.single;
    expect(now.name, '沈眠');
    expect(shotsOf(now), hasLength(2));
    expect(File(now.image).readAsBytesSync(), art.readAsBytesSync());
    expect(board.saved!.doll, now.sheets.single);
    expect(File(doll).existsSync(), isFalse);
    vm.dispose();
  });
}

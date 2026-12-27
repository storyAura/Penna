import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/maker/character_design.dart';
import 'package:penna/core/harness/maker/maker_parts.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/data/services/example_characters.dart';
import 'package:penna/ui/features/maker/maker_board.dart';
import 'package:penna/ui/features/maker/maker_doll_paint.dart';
import 'package:penna/ui/features/maker/maker_where.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-27 用户要求内置几样案例:「通用」的几套衣服、角色库的「故事」、角色创作的「绿芒」。

Directory _dir() {
  final dir = Directory.systemTemp.createTempSync('penna_examples_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

CharacterDesign _green() => CharacterDesign.fromJson(
  jsonDecode(File('assets/maker/example.json').readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('角色库:第一次启动加上通用服装和「故事」,删了不再加;收藏不丢', () async {
    final dir = _dir();
    final store = CharacterStore(dir)..put(name: '小绿', prompt: 'green hair');
    await store.load();
    await addExampleCharacters(store);
    expect(store.cards.map((c) => c.name), ['小绿', sharedCard, '故事']);
    final shared = store.cards[1], story = store.cards[2];
    expect(shared.outfits, hasLength(5));
    expect(
      castListing(castDefaultOf(entryOf(shared))),
      '服装1(水手服) 上、下;服装2(西式制服) 上、下;服装3(休闲卫衣) 上、下;'
      '服装4(白色连衣裙) 全身;服装5(黑色西装) 上、下;服装6(夏日浴衣) 全身',
    );
    expect(File(story.image).lengthSync(), greaterThan(10000));
    expect(story.custom, contains('violet eyes'));

    expect(store.remove(story.id), isTrue);
    expect(store.toggleSeries('vocaloid'), isTrue);
    final again = CharacterStore(dir);
    await again.load();
    await addExampleCharacters(again);
    expect(again.cards.map((c) => c.name), ['小绿', sharedCard]);
    expect(again.favoriteSeries, ['vocaloid']);
  });

  test('角色库:已经有同名的不动', () async {
    final store = CharacterStore(_dir())
      ..put(name: '故事', prompt: 'mine')
      ..put(name: sharedCard, prompt: '', clothing: 'my robe');
    await addExampleCharacters(store);
    expect(store.cards, hasLength(2));
    expect(store.cards.map((c) => c.clothing), ['my robe', '']);
    // 用户自己存的「故事」照旧一提到就算。
    expect(store.mentionedIn('画故事喝茶').single.prompt, 'mine');
  });

  test('自带的「故事」:说「写个故事」不会把它当成角色塞进去,点明了才算', () async {
    final store = CharacterStore();
    await addExampleCharacters(store);
    for (final plain in ['帮我写个故事', 'a storybook about history', '设计故事角色']) {
      expect(store.mentionedIn(plain), isEmpty, reason: plain);
    }
    for (final named in ['画「故事」在喝茶', '{{故事}} waits', '角色:故事,坐在窗边']) {
      expect(store.mentionedIn(named).single.name, '故事', reason: named);
    }
    final config = tempConfig()
      ..update(
        const AppConfig().putLlm(
          const LlmProfile(id: '1', name: 'A', baseUrl: 'http://x', model: 'm'),
        ),
      );
    final sent = <String>[];
    final vm = StudioViewModel(
      config: config,
      characters: store,
      streamChat: (r) {
        sent.add(r.messages.map((m) => '${m['content']}').join('\n'));
        return Stream.value('好');
      },
    );
    vm.send('帮我写个故事');
    await pumpEventQueue();
    expect(sent.single, isNot(contains('purple gothic lolita')));
    expect(sent.single, contains('明说是这个角色才查'));
    vm.send('画「故事」喝茶');
    await pumpEventQueue();
    expect(sent.last, contains('purple gothic lolita'));
    vm.dispose();
  });

  test('角色创作:「绿芒」第一次就在,去掉了不再加;搭过角色的接在后面', () async {
    final green = _green();
    final dir = _dir();
    final board = MakerBoard(dir: dir);
    await board.load(example: green);
    expect(board.designs.single.name, '绿芒');
    board.remove(0);
    board.flush();
    final again = MakerBoard(dir: dir);
    await again.load(example: green);
    expect(again.designs.single.isBlank, isTrue);

    // 旧存档里已经搭着别的:不换掉眼前的。
    final old = _dir();
    File('${old.path}/maker.json').writeAsStringSync(
      jsonEncode({
        'designs': [
          const CharacterDesign(id: '1', texts: {'name': '甲'}).toJson(),
        ],
        'at': 0,
      }),
    );
    final used = MakerBoard(dir: old);
    await used.load(example: green);
    expect(used.designs.map((d) => d.name), ['甲', '绿芒']);
    expect(used.design.name, '甲');
    for (final b in [board, again, used]) {
      b.dispose();
    }
  });

  test('「绿芒」的词都在词库里,英文描述和现在的搭配对得上', () async {
    final green = _green();
    final words = parseMakerWords(
      await rootBundle.loadString('assets/maker/words.tsv'),
    );
    for (final MapEntry(:key, value: p) in green.picks.entries) {
      if (!key.contains('.kind')) continue;
      final kind = words[key.split('#').first]!;
      expect(
        kind.any((w) => w.zh == p.zh && w.en == p.en),
        isTrue,
        reason: key,
      );
    }
    expect(green.nlOld, isFalse);
    for (final line in fixedLook(green, await DollImages.shared.arts())) {
      expect(green.nl, contains(line));
    }
  });
}

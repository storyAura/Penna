import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/characters/character_assist.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/characters/character_mentions.dart';
import 'package:penna/core/harness/tags/tag_dictionary.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/characters/characters_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _tsv =
    'hatsune miku\tvocaloid\t1girl, aqua eyes, twintails\tdetached sleeves\t初音ミク, 初音未来, Miku\n'
    'ganyu (genshin impact)\tgenshin impact\t1girl, goat horns, blue hair\tneck bell\t甘雨, 甘雨(原神)\n'
    'ganyu (twilight blossom) (genshin impact)\tgenshin impact\t1girl\tblue dress\n'
    'nobody\toriginal\t\t';

/// 模型按顺序说出 [replies] 里的话;发给它的请求记在 [seen] 里。
StudioViewModel _studio(
  List<String> replies, {
  List<LlmRequest>? seen,
  CharacterStore? store,
}) {
  final service = tempConfig();
  service.update(
    service.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  var turn = 0;
  return StudioViewModel(
    config: service,
    characters: store ?? CharacterStore(),
    characterDict: CharacterDict.parse(_tsv),
    streamChat: (req) {
      seen?.add(req);
      return Stream.value(replies[turn++]);
    },
  );
}

void main() {
  group('内置角色库', () {
    final dict = CharacterDict.parse(_tsv);

    test('按名字找:完全对上的最前,再是去掉括号对上的;下划线、词序、作品名都认', () {
      expect(dict.search('hatsune_miku').single.outfit, 'detached sleeves');
      expect(dict.search('miku vocaloid').single.name, 'hatsune miku');
      expect(dict.search('ganyu').map((c) => c.name), [
        'ganyu (genshin impact)',
        'ganyu (twilight blossom) (genshin impact)',
      ]);
      expect(dict.search('  '), isEmpty);
      // 中文、日文的别名也认;别名完全对上的排在只是沾边的前面。
      expect(dict.search('初音未来').single.name, 'hatsune miku');
      expect(dict.search('miku').single.name, 'hatsune miku');
      expect(dict.search('甘雨').first.name, 'ganyu (genshin impact)');
      expect(dict.search('查无此人'), isEmpty);
    });

    test('按名字找系列:完全对上的最前,下划线和大小写不分', () {
      expect(dict.searchSeries('GENSHIN_impact').single.name, 'genshin impact');
      expect(dict.searchSeries('voca').single.name, 'vocaloid');
      expect(dict.searchSeries('原神'), isEmpty);
      expect(dict.searchSeries(' '), isEmpty);
    });

    test('按系列分组:角色多的系列在前,系列里图多的角色在前', () {
      expect(dict.series, [
        (name: 'genshin impact', count: 2),
        (name: 'vocaloid', count: 1),
        (name: 'original', count: 1),
      ]);
      expect(dict.inSeries('genshin impact').map((c) => c.name), [
        'ganyu (genshin impact)',
        'ganyu (twilight blossom) (genshin impact)',
      ]);
    });

    testWidgets('页面上先列系列,点一个进去看角色,再点回来', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharactersPage(store: CharacterStore(), dict: dict),
          ),
        ),
      );
      await tester.tap(find.widgetWithText(PennaChip, '内置'));
      await tester.pumpAndSettle();
      expect(find.text('genshin impact'), findsOneWidget);

      await tester.tap(find.text('genshin impact'));
      await tester.pumpAndSettle();
      expect(
        find.text('ganyu (genshin impact), genshin impact'),
        findsOneWidget,
      );
      expect(find.text('vocaloid'), findsNothing);

      await tester.tap(find.text('全部系列'));
      await tester.pumpAndSettle();
      expect(find.text('vocaloid'), findsOneWidget);
    });

    test('变身、换装后另起名字的形态:查到一个,本体和其他形态一起带出来', () {
      final dict = CharacterDict.parse(
        'moria luluka\tmeitantei precure!\t1girl, grey hair\tblack dress\n'
        'cure arcana shadow\tmeitantei precure!\t\tmagical girl\t\tmoria luluka\n'
        'akechi anna\tmeitantei precure!\t1girl, orange hair\t\n'
        'cure arcana\tmeitantei precure!\t1girl, blonde hair\t\t\tmoria luluka\n',
      );
      expect(dict.parentOf('cure arcana'), 'moria luluka');
      expect(dict.parentOf('moria luluka'), isNull);
      expect(dict.formsOf('moria luluka').map((h) => h.name), [
        'cure arcana shadow',
        'cure arcana',
      ]);
      // 查的是形态:先给本体,再给兄弟形态。
      expect(dict.formsOf('cure arcana').map((h) => h.name), [
        'moria luluka',
        'cure arcana shadow',
      ]);
      expect(dict.formsOf('akechi anna'), isEmpty);

      // 已经列过的不重复;用户自己存的原样留着,不找形态。
      final mine = (
        name: 'moria luluka',
        series: '',
        looks: '',
        outfit: '',
        prompt: 'my luluka',
        intro: '',
        outfits: const <({String name, String prompt})>[],
        alias: '',
        custom: '',
      );
      final hits = dict.withForms([
        mine,
        ...dict.search('cure arcana'),
      ], perHit: 5);
      expect(hits.map((h) => h.name), [
        'moria luluka',
        'cure arcana',
        'moria luluka',
        'cure arcana shadow',
      ]);
      expect(hits.first.prompt, 'my luluka');

      final text = formatCharacterResults({
        'cure arcana': dict.withForms(dict.search('cure arcana')),
      }, formOf: dict.parentOf);
      expect(text, contains('形态:moria luluka 的另一个样子'));
      expect(
        RegExp('形态:').allMatches(text).length,
        2, // cure arcana 和 cure arcana shadow 两个形态
      );
    });

    testWidgets('角色卡:「只要服装」只复制服装,形态标出是谁的', (tester) async {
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
      final dict = CharacterDict.parse(
        'moria luluka\tmeitantei precure!\t1girl, grey hair\tblack dress, veil\n'
        'cure arcana\tmeitantei precure!\t1girl, blonde hair\tmagical girl\t\tmoria luluka\n',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: pennaTheme(),
          home: Scaffold(
            body: CharactersPage(store: CharacterStore(), dict: dict),
          ),
        ),
      );
      await tester.tap(find.widgetWithText(PennaChip, '内置'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'moria luluka');
      await tester.pumpAndSettle();
      expect(find.text('moria luluka 的形态'), findsOneWidget);
      await tester.tap(find.text('只要服装').first);
      await tester.pump();
      expect(copied, 'black dress, veil');
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    test('随程序打包的那份:合并好了,外貌和服装分开', () {
      final real = CharacterDict.parse(
        utf8.decode(
          gzip.decode(
            File('assets/danbooru_characters.tsv.gz').readAsBytesSync(),
          ),
        ),
      );
      expect(real.length, greaterThan(60000));
      final miku = real.search('hatsune miku').first;
      expect(characterTrigger(miku), 'hatsune miku, vocaloid');
      expect(miku.looks, contains('twintails'));
      expect(miku.looks, isNot(contains('sleeves')));
      expect(miku.outfit, contains('detached sleeves'));
      expect(real.search('初音未来').first.name, 'hatsune miku');
      expect(real.search('甘雨').first.name, 'ganyu (genshin impact)');
      // 形态:名字对不上的变身(来自 wiki)和挂着父标签的换装都认。
      expect(
        real.formsOf('moria luluka').map((h) => h.name),
        contains('cure arcana shadow'),
      );
      expect(real.parentOf('yuki miku'), 'hatsune miku');
      // 更正版里形态继承了本体的别名:按译名也找得到。
      expect(
        real.search('露露卡', limit: 10).map((h) => h.name),
        containsAll(['moria luluka', 'moria luluka (civilian)']),
      );
    });
  });

  test('回复里的两种标签拆得出来,给人看的话里不带;没写完的先不显示', () {
    final made = splitCharacterTags(
      '我查一下。\n<search-character>ganyu</search-character>\n'
      '<save-character name="小蓝">blue hair girl</save-character>',
    );
    expect(made.prose, '我查一下。');
    expect(made.queries, ['ganyu']);
    expect(made.saves.single.name, '小蓝');
    expect(made.saves.single.prompt, 'blue hair girl');

    expect(splitCharacterTags('好\n<search-character>gan').prose, '好');
    expect(splitCharacterTags('好 <save-char').prose, '好');
    expect(splitCharacterTags('好 <s').prose, '好');
  });

  group('用户自己存的角色', () {
    test('角色索引写失败保留提示词和图片,同一时刻重试换图也能读回', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = CharacterStore(dir);
      final time = DateTime(2026);
      CharacterCard? put(int pixel) => store.put(
        name: 'A',
        prompt: 'version $pixel',
        image: (bytes: [pixel], ext: 'png'),
        now: time,
      );
      final original = put(1)!;
      final image = File(original.image);
      final blocked = Directory('${dir.path}/my_characters.json.tmp')
        ..createSync();
      expect(put(2), isNull);
      expect(store.remove(original.id), isFalse);
      expect(store.cards.single, original);
      expect(image.parent.listSync().map((f) => f.path), [image.path]);
      expect(image.readAsBytesSync(), [1]);
      blocked.deleteSync();

      final updated = put(2)!;
      final again = CharacterStore(dir);
      await again.load();
      expect(again.cards.single.prompt, updated.prompt);
      expect(File(again.cards.single.image).readAsBytesSync(), [2]);
      expect(image.existsSync(), isFalse);
    });

    test('存、同名换掉、带图、删;重开读得回来', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      final store = CharacterStore(dir);
      final first = store.put(
        name: '小蓝',
        prompt: 'blue hair',
        image: (bytes: [1, 2, 3], ext: 'png'),
      )!;
      expect(File(first.image).readAsBytesSync(), [1, 2, 3]);

      // 同名:换掉提示词,图留着。
      store.put(name: '小蓝', prompt: 'long blue hair');
      expect(store.cards.single.prompt, 'long blue hair');
      expect(store.cards.single.image, first.image);
      expect(store.put(name: ' ', prompt: 'x'), isNull);

      final again = CharacterStore(dir);
      await again.load();
      expect(again.find('画一张小蓝').single.prompt, 'long blue hair');

      again.remove(first.id);
      expect(again.cards, isEmpty);
      expect(File(first.image).existsSync(), isFalse);
    });

    test('别名能搜到;简介和几套服装重开读得回来;只换提示词时服装留着', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      final store = CharacterStore(dir);
      store.put(
        name: 'phoenix reffaella',
        alias: '菲欧妮，小菲',
        intro: '王女',
        prompt: 'blonde hair',
        outfits: [
          (name: '礼服', prompt: 'white dress'),
          (name: '原装', prompt: ''),
          (name: ' ', prompt: ' '),
        ],
      );
      expect(store.find('画小菲').single.name, 'phoenix reffaella');
      // Agent 存同名角色只换提示词,别名、简介、服装不丢。
      store.put(name: 'phoenix reffaella', prompt: 'long blonde hair');

      final again = CharacterStore(dir);
      await again.load();
      final card = again.cards.single;
      expect(
        (card.alias, card.intro, card.prompt),
        ('菲欧妮，小菲', '王女', 'long blonde hair'),
      );
      expect(card.outfits, [
        (name: '礼服', prompt: 'white dress'),
        (name: '原装', prompt: ''),
      ]);
    });

    test('拖着换顺序;改一个不挪位置;只换封面时原样存', () {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = CharacterStore(dir);
      for (final n in ['a', 'b', 'c']) {
        store.put(name: n, prompt: n);
      }
      String order() => store.cards.map((c) => c.name).join();
      expect(order(), 'cba');
      final index = File('${dir.path}/my_characters.json');
      final before = index.readAsStringSync();
      final blocked = Directory('${index.path}.tmp')..createSync();
      bool moveLast() => store.move(store.cards.last.id, store.cards.first.id);
      expect(moveLast(), isFalse);
      expect(order(), 'cba');
      expect(index.readAsStringSync(), before);
      blocked.deleteSync();
      expect(moveLast(), isTrue);
      expect(order(), 'acb');
      store.put(name: 'b', prompt: 'bb');
      expect(order(), 'acb');
      final first = store.cards.first;
      store.put(
        id: first.id,
        name: first.name,
        prompt: first.prompt,
        image: (bytes: [9], ext: 'png'),
      );
      expect(store.cards.first.image, endsWith('.png'));
      expect(store.cards.first.prompt, 'a');
    });

    test('几张设定图:第一张当封面,换掉的旧图回收,设定和原创标记存得下', () async {
      final dir = Directory.systemTemp.createTempSync('penna_shots');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = CharacterStore(dir);
      final card = store.put(
        name: '小白',
        prompt: '1girl, white hair',
        persona: (
          gender: 'girl',
          age: '17',
          original: true,
          personality: '冷淡',
          catchphrase: '……嗯',
          palette: '银、藏青',
        ),
        shots: [
          (path: 'a.png', fresh: (bytes: [1], ext: 'png')),
          (path: 'b.webp', fresh: (bytes: [2], ext: 'webp')),
          (path: 'c.jpg', fresh: (bytes: [3], ext: 'jpg')),
        ],
      )!;
      expect(card.image, endsWith('.png'));
      expect(card.sheets.length, 2);
      final [b, c] = card.sheets;
      // 第三张换成封面,去掉第一张:第一张的文件回收,另两张留着。
      final next = store.put(
        id: card.id,
        name: card.name,
        prompt: card.prompt,
        shots: [(path: c, fresh: null), (path: b, fresh: null)],
      )!;
      expect(shotsOf(next), [c, b]);
      expect(File(card.image).existsSync(), isFalse);
      expect(File(b).existsSync() && File(c).existsSync(), isTrue);
      expect(next.persona.personality, '冷淡');

      final reloaded = CharacterStore(dir);
      await reloaded.load();
      final back = reloaded.cards.single;
      expect(shotsOf(back), [c, b]);
      expect(back.persona, next.persona);
      expect(characterToJson(entryOf(back)), containsPair('Original', true));
      // 只去掉封面:设定图留着。
      expect(reloaded.removeImage(back.id), isTrue);
      expect(reloaded.cards.single.sheets, [b]);
      expect(File(c).existsSync(), isFalse);
      reloaded.remove(back.id);
      expect(File(b).existsSync(), isFalse);
    });
  });

  group('AI 帮写角色', () {
    test('读 <character> 里的 JSON:只要改的项,Clothing-N 拼成几套服装', () {
      final patch = parseCharacterPatch('''
好的。
<character>
{"Traits": ["1girl", "silver hair"], "clothing-3": "pajamas", "Clothing-2": "maid dress",
 "Clothing-2-name": "女仆装", "Original": true, "Personality": "冷淡", "Unknown": 1}
</character>''');
      expect(patch.fields, {
        'traits': '1girl, silver hair',
        'personality': '冷淡',
      });
      expect(patch.outfits, [
        (name: '女仆装', prompt: 'maid dress'),
        (name: '', prompt: 'pajamas'),
      ]);
      expect(patch.original, isTrue);
      expect(parseCharacterPatch('{"Intro": "学生会长"}').fields, {
        'intro': '学生会长',
      });
      expect(patch.note, '好的。');
      // 只问一句、没交角色卡:整段话当回话。
      final asked = parseCharacterPatch('要猫耳还是狐耳?');
      expect(asked.fields, isEmpty);
      expect(asked.note, '要猫耳还是狐耳?');
      expect(
        () => parseCharacterPatch('<character>坏了</character>'),
        throwsFormatException,
      );
    });

    test('交给模型的消息带着前几轮和写法', () {
      final m = characterAssistMessage(
        {'Name': '小白'},
        '再短一点',
        nl: true,
        history: [(ask: '银发猫耳', reply: '改了:特征', files: const [])],
      );
      expect(m, contains('【之前的对话】\n用户:银发猫耳\n你:改了:特征'));
      expect(m, contains('【写法】NL'));
      expect(m, endsWith('【用户的话】\n再短一点'));
      final plain = characterAssistMessage({}, 'x');
      expect(plain, isNot(contains('之前的对话')));
      expect(plain, isNot(contains('【图】')));
    });

    Attachment pic(String name, int byte) => Attachment.image(
      name: name,
      mime: 'image/png',
      bytes: Uint8List.fromList([byte]),
    );

    test('左边的图、前几轮附的、这次附的按先后交出去,话里写明各是什么', () async {
      final seen = <LlmRequest>[];
      final vm = _studio([
        '<character>{"Traits": "1girl"}</character>',
      ], seen: seen);
      addTearDown(vm.dispose);
      final patch = await vm.assistCharacter(
        {'Name': '小白'},
        '看图填',
        shots: [pic('封面', 1)],
        files: [
          pic('全身.png', 3),
          const Attachment.text(name: '设定.txt', text: '她怕水'),
        ],
        history: [
          (ask: '先看这张', reply: '好', files: [pic('旧.png', 2)]),
        ],
      );
      expect((patch.fields['traits'], patch.blind), ('1girl', false));
      expect(seen.single.images[1]!.map((i) => i.bytes.single), [1, 2, 3]);
      final said = seen.single.messages[1]['content']!;
      expect(said, contains('1. 封面\n2. 用户之前附的「旧.png」\n3. 用户这次附的「全身.png」'));
      expect(said, contains('<file name="设定.txt">\n她怕水\n</file>'));
      expect(said, contains('用户:先看这张(附了「旧.png」)'));
    });

    test('模型看不了图:自动带的去掉再问一次,用户自己附的不悄悄丢', () async {
      final service = tempConfig();
      service.update(
        service.config.putLlm(
          const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
        ),
      );
      final seen = <LlmRequest>[];
      var status = 400;
      final vm = StudioViewModel(
        config: service,
        streamChat: (req) {
          seen.add(req);
          return req.images.isEmpty
              ? Stream.value('<character>{"Traits": "1girl"}</character>')
              : Stream.error(LlmException('不收', status: status));
        },
      );
      addTearDown(vm.dispose);
      final patch = await vm.assistCharacter({}, '银发', shots: [pic('封面', 1)]);
      expect((patch.fields['traits'], patch.blind), ('1girl', true));
      expect(seen.length, 2);
      expect(seen.last.messages[1]['content'], contains('【图】没有带上'));
      await expectLater(
        vm.assistCharacter(
          {},
          '照这张',
          shots: [pic('封面', 1)],
          files: [pic('b', 2)],
        ),
        throwsA(isA<LlmException>()),
      );
      expect(seen.length, 3);
      // 限流不是看不了图:照实报错,不去掉图重来。
      status = 429;
      await expectLater(
        vm.assistCharacter({}, '银发', shots: [pic('封面', 1)]),
        throwsA(isA<LlmException>()),
      );
      expect(seen.length, 4);
    });
  });

  group('角色的标准 JSON', () {
    test('导出再导入一字不差;键不分大小写,Clothing-N 按号排,数组拼成一串', () {
      final store = CharacterStore()
        ..put(
          name: '小蓝',
          ip: '原创',
          alias: 'Lan',
          prompt: '1girl, blue hair',
          clothing: 'school uniform',
          outfits: [
            (name: '泳装', prompt: 'swimsuit'),
            (name: '', prompt: 'pajamas'),
          ],
        );
      final text = store.exportJson();
      final json = (jsonDecode(text) as List).single as Map;
      expect(json.keys, [
        'Name',
        'ip',
        'Alias',
        'Traits',
        'Clothing',
        'Clothing-2',
        'Clothing-2-name',
        'Clothing-3',
      ]);
      final back = parseCharacters(text).single, card = store.cards.single;
      expect(
        (back.name, back.ip, back.alias, back.prompt, back.clothing),
        (card.name, card.ip, card.alias, card.prompt, card.clothing),
      );
      expect(back.outfits, card.outfits);

      final loose = parseCharacters('''```json
{"characters": [
  {"NAME": "小绿", "IP": "原创", "traits": ["green hair", "red eyes"],
   "Clothing-10": "coat", "Clothing-3": "dress", "clothing-3-name": "礼服"},
  {"Name": "没特征的"},
  "不是对象"
]}
```''').single;
      expect(loose.prompt, 'green hair, red eyes');
      expect(loose.outfits, [
        (name: '礼服', prompt: 'dress'),
        (name: '', prompt: 'coat'),
      ]);
      expect(() => parseCharacters('不是 JSON'), throwsFormatException);
    });

    test('导入:同名的改那一个,空着的项不盖掉原来的,图和位置留着', () {
      final store = CharacterStore()
        ..put(name: 'a', prompt: 'a')
        ..put(name: '小蓝', prompt: 'blue', alias: 'Lan', clothing: 'coat');
      final names = store.importAll(
        parseCharacters(
          '[{"Name": "小蓝", "ip": "原创", "Traits": "long blue hair"},'
          ' {"Name": "新来的", "Traits": "x"}]',
        ),
      );
      expect(names, ['小蓝', '新来的']);
      expect(store.cards.map((c) => c.name), ['新来的', '小蓝', 'a']);
      final lan = store.cards[1];
      expect(
        (lan.ip, lan.alias, lan.prompt, lan.clothing),
        ('原创', 'Lan', 'long blue hair', 'coat'),
      );
    });

    test('旧版本的 characters.json 启动时搬成新格式,旧文件不动', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      addTearDown(() => dir.deleteSync(recursive: true));
      final legacy = File('${dir.path}/characters.json');
      final image = File('${dir.path}/characters/x.webp');
      image.parent.createSync();
      image.writeAsBytesSync([1]);
      final old = jsonEncode([
        {
          'id': '1',
          'name': '小蓝',
          'alias': 'Lan',
          'prompt': 'blue hair, school uniform',
          'outfits': [
            {'name': '泳装', 'prompt': 'swimsuit'},
          ],
          'image': image.path,
          'time': '2026-11-01T00:00:00.000',
        },
      ]);
      legacy.writeAsStringSync(old);

      final store = CharacterStore(dir);
      await store.load();
      final card = store.cards.single;
      expect(
        (
          card.id,
          card.name,
          card.alias,
          card.prompt,
          card.clothing,
          card.image,
        ),
        ('1', '小蓝', 'Lan', 'blue hair, school uniform', '', image.path),
      );
      expect(card.outfits, [(name: '泳装', prompt: 'swimsuit')]);
      expect(legacy.readAsStringSync(), old);
      final saved = jsonDecode(
        File('${dir.path}/my_characters.json').readAsStringSync(),
      );
      expect((saved as List).single['Traits'], 'blue hair, school uniform');

      // 再开一次读的是新文件:旧文件改了也不再搬。
      store.put(
        name: '小蓝',
        prompt: 'long blue hair',
        image: (bytes: [2], ext: 'webp'),
      );
      expect(image.readAsBytesSync(), [1]);
      legacy.writeAsStringSync('[]');
      final again = CharacterStore(dir);
      await again.load();
      expect(again.cards.single.prompt, 'long blue hair');
      expect(again.cards.single.time, isNot(DateTime(2026, 11)));
    });
  });

  group('收藏内置的系列和角色', () {
    test('点一下收藏、再点取消;新收藏的在前;重开读得回来;坏文件留底', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = CharacterStore(dir)..put(name: '小蓝', prompt: 'blue');
      store.toggleSeries('vocaloid');
      store.toggleSeries('genshin impact');
      final index = File('${dir.path}/character_favorites.json');
      final before = index.readAsStringSync();
      final blocked = Directory('${index.path}.tmp')..createSync();
      expect(store.toggleCharacter('hatsune miku'), isFalse);
      expect(store.toggleSeries('vocaloid'), isFalse);
      expect(store.favoriteCharacters, isEmpty);
      expect(store.favoriteSeries, ['genshin impact', 'vocaloid']);
      expect(index.readAsStringSync(), before);
      blocked.deleteSync();
      expect(store.toggleCharacter('hatsune miku'), isTrue);
      expect(store.favoriteSeries, ['genshin impact', 'vocaloid']);
      expect(store.isFavoriteCharacter('hatsune miku'), isTrue);
      expect(store.toggleSeries('vocaloid'), isTrue);
      expect(store.favoriteSeries, ['genshin impact']);

      final again = CharacterStore(dir);
      await again.load();
      expect(again.favoriteSeries, ['genshin impact']);
      expect(again.favoriteCharacters, ['hatsune miku']);
      // 收藏另存一个文件,「我的」那份没被改成别的格式。
      expect(
        jsonDecode(File('${dir.path}/my_characters.json').readAsStringSync()),
        isList,
      );

      File('${dir.path}/character_favorites.json').writeAsStringSync('{坏');
      final broken = CharacterStore(dir);
      await broken.load();
      expect(broken.favoriteSeries, isEmpty);
      expect(
        dir.listSync().where((f) => f.path.contains('favorites.json.bad-')),
        hasLength(1),
      );
    });

    test('按名字取回内置的角色和系列的角色数', () {
      final dict = CharacterDict.parse(_tsv);
      expect(dict.byName('hatsune miku')!.series, 'vocaloid');
      expect(dict.byName('没有这个'), isNull);
      expect(dict.countOf('genshin impact'), 2);
      expect(dict.countOf('没有这个'), 0);
    });

    testWidgets('「我的」「内置」「收藏」分开;收藏的系列和角色在收藏里', (tester) async {
      final store = CharacterStore()..put(name: '小蓝', prompt: 'blue hair');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharactersPage(store: store, dict: CharacterDict.parse(_tsv)),
          ),
        ),
      );
      // 默认是「全部」:自己存的和内置的都在。
      expect(find.text('小蓝'), findsOneWidget);
      expect(find.text('vocaloid'), findsOneWidget);

      await tester.tap(find.widgetWithText(PennaChip, '我的'));
      await tester.pumpAndSettle();
      expect(find.text('小蓝'), findsOneWidget);
      expect(find.text('vocaloid'), findsNothing);

      await tester.tap(find.widgetWithText(PennaChip, '内置'));
      await tester.pumpAndSettle();
      expect(find.text('小蓝'), findsNothing);
      await tester.tap(find.byTooltip('收藏').first);
      await tester.tap(find.text('vocaloid'));
      await tester.pumpAndSettle();
      // 系列头上一颗星,角色卡上一颗星。
      await tester.tap(find.byTooltip('收藏').last);
      await tester.pump();
      expect(store.favoriteSeries, isNotEmpty);
      expect(store.favoriteCharacters, isNotEmpty);

      await tester.tap(find.widgetWithText(PennaChip, '收藏'));
      await tester.pumpAndSettle();
      expect(find.text('hatsune miku, vocaloid'), findsOneWidget);
      expect(find.text('genshin impact'), findsOneWidget);
    });
  });

  group('程序替模型先查角色库', () {
    test('从一句话里认出角色:中日文别名、英文整词;普通的词不当人名', () {
      final dict = CharacterDict.parse(
        '$_tsv\n'
        'ninja (final fantasy)\tfinal fantasy\t1boy\t\t忍者, 忍者(FF)\n'
        'tenma\tinazuma eleven\t1boy\t\t松風天馬, 拓天, 雨天\n'
        'white (among us)\tamong us\tno humans\t\t\n',
      );
      final mentions = CharacterMentions(
        dict,
        tags: TagDictionary.parse(
          'ninja\t100\t忍者, しのび\nwhite_shirt\t100\t白衬衫\n',
        ),
      );
      // 普通标签里的词(white shirt 的 white)不当成角色名。
      expect(mentions.inText('1girl, white shirt, long hair'), isEmpty);
      expect(mentions.inText('画一张初音未来和甘雨的合照'), [
        'hatsune miku',
        'ganyu (genshin impact)',
      ]);
      expect(mentions.inText('draw Ganyu at the beach'), [
        'ganyu (genshin impact)',
      ]);
      // ganyuu 不是 ganyu;「忍者」是通用标签的意思;「雨天」排在后面的别名里不算。
      expect(mentions.inText('ganyuu, 一个忍者在雨天奔跑'), isEmpty);
      expect(mentions.inText('松風天馬踢球'), ['tenma']);
      expect(mentions.inText('甘雨 初音未来 松風天馬', limit: 2), hasLength(2));
    });

    test('模型不查也拿得到:提到的角色查好接在消息后面,回复上记一笔;系统提示最后钉着先查再写', () async {
      final seen = <LlmRequest>[];
      final store = CharacterStore()
        ..put(name: '小绿', prompt: 'green hair girl');
      final vm = _studio(['好了', '好了', '好了'], seen: seen, store: store);

      vm.send('画初音未来在雨里唱歌');
      await pumpEventQueue();
      final system = seen.last.messages.first['content']!;
      expect(system, contains('【先查再写】'));
      expect(system.indexOf('【先查再写】'), greaterThan(system.indexOf('【可用的技能】')));
      final asked = seen.last.messages.last['content']!;
      expect(asked, startsWith('画初音未来在雨里唱歌'));
      expect(asked, contains('【程序已按用户这句话里的名字查了角色库】'));
      expect(asked, contains('触发词:hatsune miku, vocaloid'));
      expect(vm.messages.last.toolSummary, '已按名字查了角色库:hatsune miku');

      // 用户自己存的也认;没提到角色的就不带。
      vm.send('给小绿画一张');
      await pumpEventQueue();
      expect(
        seen.last.messages.last['content'],
        contains('特征:green hair girl'),
      );
      // 上一条的查询结果不再重发。
      expect(
        seen.last.messages[1]['content'],
        isNot(contains('【程序已按用户这句话里的名字查了角色库】')),
      );
    });

    test('交规划问卷时保留原题的角色资料,换题不带', () async {
      const form = '<options form>\n# 光线\n暖光\n冷光\n# 构图\n近景\n远景\n</options>';
      const answer = '光线:冷光\n构图:自己填写的角度';
      final seen = <LlmRequest>[];
      final store = CharacterStore()..put(name: '小绿', prompt: 'jade earrings');
      final vm = _studio([form, form, '好了'], seen: seen, store: store);
      addTearDown(vm.dispose);
      vm.send('给小绿写三页');
      await pumpEventQueue();
      vm.send(answer);
      await pumpEventQueue();
      final request = seen.last.messages;
      expect(request[1], seen.first.messages[1]);
      expect(request.last['content'], answer);
      expect(request.first['content'], contains('【画面规划已确认】'));
      expect(request.first['content'], isNot(contains('【先规划再写】')));

      vm.send('换一题,只画海');
      await pumpEventQueue();
      expect(seen.last.messages[1]['content'], '给小绿写三页');
      expect(seen.last.messages.first['content'], contains('【先规划再写】'));
    });

    test('问卷前的显式查询只代替查到的角色,不漏掉另一位', () async {
      final store = CharacterStore()
        ..put(name: '小蓝', prompt: 'blue ribbon')
        ..put(name: '小绿', prompt: 'jade earrings');
      final seen = <LlmRequest>[];
      final vm = _studio(
        [
          '<search-character>小蓝</search-character>',
          '<options form>\n# 光线\n暖光\n冷光\n</options>',
          '好了',
        ],
        seen: seen,
        store: store,
      );
      addTearDown(vm.dispose);
      vm.send('小蓝和小绿坐在窗前');
      await pumpEventQueue();
      expect(seen, hasLength(2));
      vm.send('光线:暖光');
      await pumpEventQueue();
      final body = seen.last.messages.skip(1).map((m) => m['content']).join();
      expect('blue ribbon'.allMatches(body), hasLength(1));
      expect('jade earrings'.allMatches(body), hasLength(1));
      expect(seen.last.messages.first['content'], contains('【画面规划已确认】'));
    });

    test('问卷改选了角色时只给新角色,没有标题的第一项也能确认', () async {
      final store = CharacterStore()
        ..put(name: '小蓝', prompt: 'blue ribbon')
        ..put(name: '小绿', prompt: 'jade earrings');
      final seen = <LlmRequest>[];
      final vm = _studio(
        ['<options form>\n窗边\n山上\n# 主角\n小绿\n小蓝\n</options>', '好了'],
        seen: seen,
        store: store,
      );
      addTearDown(vm.dispose);
      vm.send('给小绿写三页');
      await pumpEventQueue();
      vm.send('窗边\n主角:小蓝');
      await pumpEventQueue();
      final request = seen.last.messages;
      expect(request[1]['content'], '给小绿写三页');
      expect(request.last['content'], contains('blue ribbon'));
      expect(request.first['content'], contains('【画面规划已确认】'));
    });

    test('自己存的角色用了内置角色的叫法:只算自己存的那个', () async {
      final store = CharacterStore()
        ..put(name: '小雨', alias: '甘雨', prompt: 'my girl');
      final vm = _studio(['好了'], store: store);

      vm.send('画甘雨在海边');
      await pumpEventQueue();
      expect(vm.messages.last.toolSummary, '已按名字查了角色库:小雨');
    });

    test('点了上一条的选项:查回来的资料里写明这是回答,不要再问一遍', () async {
      final seen = <LlmRequest>[];
      final store = CharacterStore()..put(name: 'ganyu', prompt: 'my ganyu');
      final vm = _studio(
        ['<options>\nganyu(自己存的)\nganyu (genshin impact)\n</options>', '好了'],
        seen: seen,
        store: store,
      );

      vm.send('画 ganyu');
      await pumpEventQueue();
      expect(seen.last.messages.last['content'], isNot(contains('在回答你上一条')));

      vm.send('ganyu(自己存的)');
      await pumpEventQueue();
      final asked = seen.last.messages.last['content']!;
      expect(asked, contains('用户这句话是在回答你上一条用 <options> 问的问题'));
      expect(asked, contains('同名的不要再问'));
    });
  });

  group('Agent 用角色库', () {
    test('查:结果交还给模型,外貌和服装分开,自己存的排在前面', () async {
      final seen = <LlmRequest>[];
      final store = CharacterStore()
        ..put(
          name: 'ganyu',
          alias: '小甘',
          intro: '秘书',
          prompt: 'my ganyu',
          outfits: [(name: '泳装', prompt: 'blue bikini')],
        );
      final vm = _studio(
        ['<search-character>ganyu</search-character>', '好了'],
        seen: seen,
        store: store,
      );

      vm.send('画甘雨,换一身泳装');
      await pumpEventQueue();

      expect(seen, hasLength(2));
      // 自己存了哪些角色,一开始就告诉了模型。
      expect(seen.first.messages.first['content'], contains('ganyu(别名:小甘)'));
      final handed = seen.last.messages.last['content']!;
      expect(handed, contains('特征:my ganyu'));
      expect(handed, contains('别名:小甘'));
      expect(handed, contains('简介:秘书'));
      expect(handed, contains('服装·泳装:blue bikini'));
      expect(handed, contains('触发词:ganyu (genshin impact), genshin impact'));
      expect(handed, contains('外貌:1girl, goat horns, blue hair'));
      expect(handed, contains('服装:neck bell'));
      // 自己存的和内置的撞了名:默认用自己存的,不问(2026-11-21 用户要求)。
      expect(handed, contains('默认就是用户自己存的那个'));
      expect(vm.messages[2].toolSummary, '查了角色库 · 3 个');
      expect(vm.messages.last.text, '好了');
      expect(vm.isStreaming, isFalse);
    });

    test('只查到内置的:不用问', () async {
      final seen = <LlmRequest>[];
      final vm = _studio([
        '<search-character>miku</search-character>',
        '好了',
      ], seen: seen);

      vm.send('画初音');
      await pumpEventQueue();

      final handed = seen.last.messages.last['content']!;
      expect(handed, contains('hatsune miku'));
      expect(handed, isNot(contains('<options> 问用户')));
    });

    test('存:写进角色库,用户这次发来的图一起存;回复上记一笔', () async {
      final dir = Directory.systemTemp.createTempSync('penna_chars');
      final store = CharacterStore(dir);
      final vm = _studio([
        '存好了。<save-character name="小蓝">blue hair girl</save-character>',
      ], store: store);

      vm.send(
        '把她存进角色库,叫小蓝',
        attachments: [
          Attachment.image(
            name: 'a.png',
            mime: 'image/png',
            bytes: Uint8List.fromList([9]),
          ),
        ],
      );
      await pumpEventQueue();

      final card = store.cards.single;
      expect((card.name, card.prompt), ('小蓝', 'blue hair girl'));
      expect(File(card.image).readAsBytesSync(), [9]);
      expect(vm.messages.last.toolSummary, '已存进角色库:小蓝');
    });

    test('存:标签里是 JSON 数组时一次存好几个,作品、服装都在;查回来看得到', () async {
      final store = CharacterStore();
      final vm = _studio([
        '整理好了。<save-character>\n[{"Name": "小蓝", "ip": "原创", '
            '"Traits": "blue hair", "Clothing": "coat", '
            '"Clothing-2": "swimsuit", "Clothing-2-name": "泳装"},'
            ' {"Name": "小绿", "Traits": "green hair"}]\n</save-character>',
      ], store: store);

      vm.send('把这两个角色整理进角色库');
      await pumpEventQueue();

      expect(store.cards.map((c) => c.name), ['小绿', '小蓝']);
      // 同一微秒里存的两个,编号也不能撞。
      expect(store.cards.map((c) => c.id).toSet(), hasLength(2));
      expect(vm.messages.last.text, contains('整理好了'));
      expect(vm.messages.last.toolSummary, '已存进角色库:小蓝、小绿');
      final found = formatCharacterResults({'小蓝': vm.findCharacters('小蓝')});
      expect(found, contains('作品:原创'));
      expect(found, contains('默认服装:coat'));
      expect(found, contains('服装·泳装:swimsuit'));
    });
  });

  test('角色的图能单独删掉;自检测时用到的角色带上它的图', () {
    final dir = Directory.systemTemp.createTempSync('penna_character_pic_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = CharacterStore(dir)
      ..put(
        name: '小葱',
        alias: 'Si',
        prompt: 'green hair',
        image: (bytes: [1, 2, 3], ext: 'webp'),
      )
      ..put(name: '小绿', prompt: 'short hair');
    addTearDown(store.dispose);
    final vm = _studio(const [], store: store);
    final si = store.find('小葱').single;
    expect(File(si.image).existsSync(), isTrue);

    // 提示词里写的是别名也认;没配图的不带。
    final shot = (label: '', prompt: 'Si and 小绿 in a park', images: <String>[]);
    expect(vm.castPictures('', [shot]).map((c) => c.name), ['小葱']);
    expect(vm.castPictures('画一张风景', []), isEmpty);

    expect(store.removeImage(si.id), isTrue);
    expect(File(si.image).existsSync(), isFalse);
    expect(store.find('小葱').single.image, isEmpty);
    expect(store.find('小葱').single.prompt, 'green hair');
    expect(store.removeImage(si.id), isFalse);
    expect(vm.castPictures('', [shot]), isEmpty);
  });
}

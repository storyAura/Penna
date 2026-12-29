import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/data/services/character_json.dart';

const CharacterEntry _rin = (
  name: '凛',
  ip: '原创',
  alias: '',
  intro: '',
  prompt: 'silver bob hair, blue eyes, mole under eye',
  clothing:
      '【上】white sailor blouse, navy scarf 【中】brown leather belt '
      '【下】pleated skirt, knee socks',
  clothingName: '水手服',
  outfits: [(name: '雨衣', prompt: '【全身】yellow raincoat, rain boots')],
  custom: '',
  tag: '',
  persona: (
    gender: '1girl',
    age: 'young adult',
    original: true,
    personality: '',
    catchphrase: '',
    palette: '',
  ),
);

const CharacterEntry _aoi = (
  name: '葵',
  ip: '',
  alias: '',
  intro: '',
  prompt: 'long red hair, green eyes',
  clothing: 'grey hoodie, denim shorts',
  clothingName: '',
  outfits: [],
  custom: '',
  tag: '',
  persona: noPersona,
);

const _box = LayoutBox(
  left: 0,
  top: 0,
  right: 400,
  bottom: 1000,
  label: 'character',
  name: '凛·1',
);

/// 交出去的一段描述:只有一个人物块,写着 [caption]。
(String box, String summary) _out(
  String caption,
  Map<String, String> cast, {
  String summary = 'A rooftop.',
}) {
  final out = jsonDecode(
    mossLayoutJson(
      Layout(
        caption: summary,
        cast: cast,
        boxes: [_box.copyWith(caption: caption)],
      ),
    ),
  ) as Map;
  return (
    (out['items'] as List).single['caption'] as String,
    out['summary']['caption'] as String,
  );
}

void main() {
  final rin = castOfEntry(_rin), aoi = castOfEntry(_aoi);

  test('服装拆成部件:读写对得上,没拆的算一整套,拼回去不带标记', () {
    expect(outfitParts('a red dress'), [(name: '', text: 'a red dress')]);
    expect(outfitParts(_rin.clothing).map((p) => p.name), ['上', '中', '下']);
    expect(joinOutfit(outfitParts(_rin.clothing)), _rin.clothing);
    expect(
      flatOutfit(_rin.clothing),
      'white sailor blouse, navy scarf, brown leather belt, '
      'pleated skirt, knee socks',
    );
    final back = characterFromJson(
      jsonDecode(jsonEncode(characterToJson(_rin))),
    );
    expect(
      (back!.persona, back.clothing, back.clothingName),
      (_rin.persona, _rin.clothing, '水手服'),
    );
    // 「通用」不用写特征,别的还是要。
    expect(
      characterFromJson({'Name': '通用', 'Clothing': 'bathrobe'}),
      isNotNull,
    );
    expect(characterFromJson({'Name': '凛', 'Clothing': 'bathrobe'}), isNull);
  });

  test('角色卡写成一行、拆得回来;给 Agent 的清单只有哪几件,没有内容', () {
    expect(castCardText(castCard(rin)), rin);
    expect(parseCastText(castText({'凛': rin})), {'凛': rin});
    expect(castListing(rin), '特征;服装1(水手服) 上、中、下;服装2(雨衣) 全身');
    expect(castListing(aoi), '特征;服装1 整套');
    expect(castListing('Rin, a girl in a coat'), '特征');
    // 拿另一套当服装 1。
    expect(
      castListing(castOfEntry(_rin, first: 1)),
      '特征;服装1(雨衣) 全身;服装2(水手服) 上、中、下',
    );
  });

  test('服装的名字带括号、带点也读得回来,不会当成长相', () {
    for (final name in ['校服(冬)', '校服(冬)改', '(旧)校服', '2号·校服']) {
      final card = castOfEntry((
        name: '凛',
        ip: '',
        alias: '',
        intro: '',
        prompt: 'silver hair',
        clothing: '【上】white shirt 【下】grey skirt',
        clothingName: name,
        outfits: const [],
        custom: '',
        tag: '',
        persona: noPersona,
      ));
      expect(castCard(card).traits, 'silver hair', reason: name);
      expect(castCard(card).outfits[1]!.name, name);
      expect(castCardText(castCard(card)), card);
    }
    // Agent 照清单的样子写的、号码写成汉字的。
    expect(castCard('【服装3(泳装(夏))~全身】swimsuit').outfits[3]!.name, '泳装(夏)');
    expect(castCard('【服装二】raincoat').outfits.keys, [2]);
  });

  test('变量换成卡里的内容:一层两层花括号、全角波浪线、短横线的写法都认', () {
    final cast = {
      '凛': rin,
      sharedCard: castCardText(castCard('【服装1~全身】white bathrobe, slippers')),
    };
    expect(
      fillCast(
        '{凛~特征} leaning on the railing, wearing {凛~服装1~上}, wind in her hair',
        cast,
      ),
      '1girl, young adult, silver bob hair, blue eyes, mole under eye, '
      'leaning on the railing, wearing white sailor blouse, navy scarf, '
      'wind in her hair',
    );
    expect(fillCast('{{凛～服装2～全身}}.', cast), 'yellow raincoat, rain boots.');
    expect(fillCast('in {通用-服装-全身1}', cast), 'in white bathrobe, slippers');
    expect(fillCast('in {通用~服装1~全身}', cast), 'in white bathrobe, slippers');
    // 别的花括号不碰;`{{凛}}` 还是短称。
    expect(fillCast('{a|b} and {{凛}}', cast), '{a|b} and the girl');
  });

  test('拆法对不上时用最接近的顶上,整套只写一遍,并挑得出来', () {
    final cast = {'葵': aoi, '凛': rin};
    expect(
      fillCast('wearing {葵~服装1~上} and {葵~服装1~下}, smiling', cast),
      'wearing grey hoodie, denim shorts, and, smiling',
    );
    expect(fillCast('in {葵~服装2}', cast), 'in grey hoodie, denim shorts');
    expect(fillCast('in {凛~服装1~鞋}, smiling', cast), 'in, smiling');
    final page = Layout(
      caption: '{葵~服装1~上} {凛~服装1~下} {凛~服装3~上} {猫~特征}',
      cast: cast,
    );
    expect(castMissing(page), {'{葵~服装1~上}', '{凛~服装3~上}', '{猫~特征}'});
    expect(castUnknown(page), {'猫'});
  });

  test('人物块写了变量就不再重复整张卡;没写的照旧补上', () {
    final cast = {'凛': rin};
    const looks =
        '1girl, young adult, silver bob hair, blue eyes, mole under eye';
    expect(_out('{凛~特征}, smiling.', cast).$1, '$looks, smiling.');
    // 只写了衣服:长相补在前面。
    expect(
      _out('wearing {凛~服装2~全身}', cast).$1,
      '$looks. wearing yellow raincoat, rain boots',
    );
    // 一个部件变量都没写:整张卡,衣服是服装 1。
    expect(
      _out('She smiles.', cast).$1,
      '$looks, white sailor blouse, navy scarf, brown leather belt, '
      'pleated skirt, knee socks. She smiles.',
    );
  });

  test('整体描述末尾那句只列这页用到的衣服;自己写了长相的不再列', () {
    final cast = {'凛': rin};
    expect(
      _out('{凛~特征} wearing {凛~服装1~上}', cast).$2,
      'A rooftop. Characters: 1girl, young adult, silver bob hair, blue eyes, '
      'mole under eye, white sailor blouse, navy scarf.',
    );
    expect(
      _out('{凛~特征}', cast, summary: '{凛~特征} on a rooftop.').$2,
      '1girl, young adult, silver bob hair, blue eyes, mole under eye, '
      'on a rooftop.',
    );
  });

  test('换角色只换卡:描述里的变量、人物块的名字跟着换', () {
    final page = Layout(
      caption: '{{凛}} at dusk with {{蓝}}.',
      cast: {'凛': rin, '蓝': 'Ao, a tall girl'},
      boxes: [
        _box.copyWith(caption: '{凛~特征} waving, wearing {凛~服装1~上}'),
        const LayoutBox(
          left: 0,
          top: 0,
          right: 9,
          bottom: 9,
          name: '凛的伞',
          caption: 'An umbrella next to {{凛}}.',
        ),
      ],
    );
    final next = swapCast(page, '凛', '葵', aoi);
    expect(next.cast.keys, ['葵', '蓝']);
    expect(next.caption, '{{葵}} at dusk with {{蓝}}.');
    expect(next.boxes.map((b) => b.name), ['葵·1', '凛的伞']);
    expect(next.boxes[1].caption, 'An umbrella next to {{葵}}.');
    final out = mossLayoutJson(next);
    expect(out, contains('long red hair, green eyes, waving, wearing grey'));
    expect(out, isNot(contains('silver bob')));
  });

  test('Agent 按部件写的角色卡读得了;改一件只换那一件', () {
    final read = parseMossLayout(
      '{"summary": {"caption": "x", "cast": {"凛": {"性别": "1girl", '
      '"特征": "silver hair", "服装1(校服)": {"上": "blouse", "下": "skirt"}}}}, '
      '"items": []}',
      width: 832,
      height: 1216,
    )!;
    expect(castListing(read.cast['凛']!), '特征;服装1(校服) 上、下');
    final next = mergeCast(
      read.cast,
      parseCast({
        '凛': {
          '特征': 'red hair',
          '服装1': {'下': 'jeans'},
          '服装2': {'全身': 'raincoat'},
        },
      }),
    );
    expect(next['凛'], contains('【特征】red hair'));
    expect(next['凛'], contains('【服装1·校服~上】blouse 【服装1·校服~下】jeans'));
    expect(next['凛'], contains('【服装2~全身】raincoat'));
    expect(next['凛'], contains('【性别】1girl'));
  });

  // 2026-12-30 用户转来的反馈:「复制出来的tag没有同步角色的」,「a full shot of standing」。
  test('没分部件的卡加一套衣服:长相还在;长相空着的要说出来', () {
    final outfit = parseCast({
      '蛋卷': {
        '服装1': {'上': 'white sailor blouse', '下': 'grey skirt'},
      },
    });
    final cast = mergeCast({'蛋卷': 'a girl, short brown hair'}, outfit);
    expect(castListing(cast['蛋卷']!), '特征;服装1 上、下');
    const text = 'a full shot of {蛋卷~特征} standing in {蛋卷~服装1~上}. {{蛋卷}}';
    expect(
      fillCast(text, cast),
      'a full shot of a girl, short brown hair, standing in '
      'white sailor blouse. The girl',
    );
    // 写了特征的是整张重写,照旧整张换。
    expect(mergeCast({'蛋卷': 'red hair in a robe'}, {'蛋卷': '【特征】black hair'}), {
      '蛋卷': '【特征】black hair',
    });

    // 只有衣服的卡:称呼不留空,长相的变量列进「角色卡里没有」。
    expect(fillCast('{{蛋卷}} waves.', outfit), 'The character waves.');
    expect(castMissing(Layout(caption: text, cast: outfit)), {'{蛋卷~特征}'});
  });

  test('导入交出去的 JSON:照抄的长相和衣服认回变量,再交出去一样', () {
    final cast = {'凛': rin};
    final page = Layout(
      caption: 'A rooftop.',
      cast: cast,
      boxes: [_box.copyWith(caption: '{凛~特征} waving in {凛~服装1~上}.')],
    );
    final once = mossLayoutJson(page);
    final back = layoutToVars(
      parseMossLayout(once, width: 832, height: 1216)!.copyWith(cast: cast),
    );
    expect(back.boxes.single.caption, contains('{凛~服装1~上}'));
    expect(back.caption, 'A rooftop.');
  });
}

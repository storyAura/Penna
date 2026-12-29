import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 局部修改(2026-12-26 用户要求):改一处时 Agent 不直接拿到全部段落,按类型只拿对应的几段;
// 角色卡 Agent 只看得到有哪几件,换角色只换卡。

LayoutBox _box(
  String name,
  String caption, {
  String label = 'object',
  int top = 0,
}) => LayoutBox(
  left: 0,
  top: top,
  right: 200,
  bottom: top + 200,
  name: name,
  label: label,
  caption: caption,
);

const _rin =
    '【性别】1girl 【特征】silver bob hair, blue eyes '
    '【服装1·水手服~上】white sailor blouse 【服装1·水手服~下】navy pleated skirt';

final _night = Layout(
  style: 'Soft watercolor.',
  caption:
      'A quiet rooftop at night. A massive full moon glows above the city. '
      '{{凛}} rests by the railing. A paper lantern sways nearby.',
  cast: const {'凛': _rin},
  boxes: [
    _box('满月', 'A massive full moon hanging low in the sky.'),
    _box('灯笼', 'A paper lantern with a warm glow.', top: 210),
    _box(
      '凛·1',
      '{凛~特征} leaning on the railing, wearing {凛~服装1~上}.',
      label: 'character',
      top: 420,
    ),
  ],
);

({
  StudioViewModel chat,
  LayoutBoard board,
  List<List<Map<String, String>>> seen,
})
_chat(List<String> replies, {CharacterStore? characters}) {
  final service = tempConfig();
  service.update(
    service.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  final board = LayoutBoard();
  final seen = <List<Map<String, String>>>[];
  final chat = StudioViewModel(
    config: service,
    layout: board,
    layoutOnly: true,
    characters: characters,
    streamChat: (request) {
      seen.add(request.messages);
      return Stream.value(replies[seen.length - 1]);
    },
  );
  return (chat: chat, board: board, seen: seen);
}

String _body(StudioViewModel chat, int page) =>
    chat.pages[page].blocks.map((b) => b.text).join();

Layout _pageOf(StudioViewModel chat, int page) =>
    Layout.fromJson(jsonDecode(_body(chat, page)) as Map<String, dynamic>);

void main() {
  test('目录只写有哪几部分、在哪、多长,不带描述', () {
    final out = layoutOutline(_night);
    expect(out, contains('- 画风:2 词'));
    expect(out, contains('1. 满月(object,中景):横向 0%–24%'));
    expect(out, contains('描述 9 词'));
    expect(out, isNot(contains('moon')));
    expect(out, isNot(contains('watercolor')));
    expect(layoutOutline(_night, ratio: true), contains('bbox [0,0,240,164]'));
  });

  test('一句话说到哪几部分:块照名字和序号,画风、整体照类型词,漫画照第几格', () {
    Set<int> boxes(String s, [Layout? l]) =>
        layoutPartsSaid(s, l ?? _night).boxes;
    expect(boxes('把满月改成新月'), {0});
    expect(boxes('凛笑一下'), {2});
    expect(boxes('第二块再大一点'), {1});
    expect(boxes('好看一点'), isEmpty);
    expect(layoutPartsSaid('换个画风', _night).style, isTrue);
    expect(layoutPartsSaid('光线暗一点', _night).caption, isTrue);
    expect(boxes('每一块都写细一点'), {0, 1, 2});

    final comic = Layout(
      boxes: [
        _box('第1格', 'Panel 1'),
        _box('第3格', 'Panel 3'),
        _box('凛·1', 'In panel 1, {{凛}}.', label: 'character'),
        _box('凛·3', 'In panel 3, {{凛}}.', label: 'character'),
        _box('台词·3', 'a bubble', label: 'text'),
      ],
    );
    expect(boxes('第三格的凛改成笑着', comic), {1, 3});
    // 只说了第几格、没点谁:那一格里的都给。
    expect(boxes('第3格改成夜晚', comic), {1, 3, 4});
    expect(boxes('凛都改成短发', comic), {2, 3});

    final asked = layoutPartsAsked('满月、整体描述, 凛的角色卡, 太阳', _night);
    expect(asked.parts.boxes, {0});
    expect(asked.parts.caption, isTrue);
    expect(asked.parts.cast, {'凛'});
    expect(asked.unknown, ['太阳']);
  });

  test('改一处:只附那一块的原文和整体描述里说到它的句子,别的块原样留着', () async {
    final (:chat, :board, :seen) = _chat([
      '换好了。<edit-layout>[{"op": "replace", "at": "满月", '
          '"find": "massive full moon", "with": "thin crescent moon"}, '
          '{"op": "replace", "at": "summary", "find": "massive full moon", '
          '"with": "thin crescent moon"}]</edit-layout>',
      '好的。',
    ]);
    board.replace(_night);
    chat.send('把满月改成新月');
    await pumpEventQueue();
    final system = seen.single.first['content']!;
    final ask = seen.single.last['content']!;
    expect(system, contains('【局部修改】'));
    expect(system, isNot(contains('hanging low')));
    expect(system, isNot(contains('silver bob hair')));
    expect(ask, contains('A massive full moon hanging low in the sky.'));
    expect(ask, contains('A massive full moon glows above the city.'));
    expect(ask, isNot(contains('lantern')));
    expect(ask, isNot(contains('railing')));

    expect(board.layout.boxes[0].caption, contains('thin crescent moon'));
    expect(board.layout.caption, contains('A thin crescent moon glows'));
    expect(board.layout.boxes[1].caption, _night.boxes[1].caption);
    expect(board.layout.boxes[2].caption, _night.boxes[2].caption);

    // 下一句说的是别的:上一句附的原文不再跟着。
    chat.send('灯笼亮一点');
    await pumpEventQueue();
    final again = seen.last.map((m) => m['content']).join('\n');
    expect(again, isNot(contains('hanging low')));
    expect(seen.last.last['content'], contains('warm glow'));
    chat.dispose();
  });

  test('没附上的由 Agent 自己读:<read-parts> 交还原文,下一句话时不再重发', () async {
    final (:chat, :board, :seen) = _chat([
      '我看看相邻的。<read-parts>灯笼, 画风, 凛的角色卡, 太阳</read-parts>',
      '看好了。',
      '好的。',
    ]);
    board.replace(_night);
    chat.send('好看一点');
    await pumpEventQueue();
    expect(seen, hasLength(2));
    final read = seen.last.last['content']!;
    expect(read, contains('A paper lantern with a warm glow.'));
    expect(read, contains('Soft watercolor.'));
    expect(read, contains('"上":"white sailor blouse"'));
    expect(read, contains('没有找到:太阳'));
    expect(chat.messages[2].toolSummary, contains('读了布局'));

    chat.send('谢谢');
    await pumpEventQueue();
    final again = seen.last.map((m) => m['content']).join('\n');
    expect(again, isNot(contains('warm glow')));
    expect(again, contains('这里的原文已省略'));
    chat.dispose();
  });

  test('整个重排:没写描述的块、整体描述沿用原来的', () {
    final board = LayoutBoard()..replace(_night);
    expect(
      board.apply(
        '{"width": 832, "height": 1216, "summary": {}, "items": ['
        '{"name": "满月", "label": "object", "bbox": [400, 0, 800, 400]},'
        '{"name": "灯笼", "label": "object", "caption": "A red lantern.", '
        '"bbox": [0, 500, 200, 700]}], '
        '"bbox_coord_space": "abs", "bbox_format": "xyxy"}',
      ),
      isTrue,
    );
    final l = board.layout;
    expect(l.boxes, hasLength(2));
    expect(
      (l.boxes[0].left, l.boxes[0].caption),
      (400, _night.boxes[0].caption),
    );
    expect(l.boxes[1].caption, 'A red lantern.');
    expect(l.caption, _night.caption);
    expect(l.cast, {'凛': _rin});
  });

  test('角色库里的角色:Agent 只看得到有哪几件,程序照角色库补上卡', () async {
    final store = CharacterStore()
      ..put(
        name: '凛',
        prompt: 'silver bob hair, blue eyes',
        clothing: '【上】white sailor blouse 【下】navy pleated skirt',
        clothingName: '水手服',
        persona: (
          gender: '1girl',
          age: 'young adult',
          original: true,
          personality: '',
          catchphrase: '',
          palette: '',
        ),
      )
      ..put(name: '通用', prompt: '', clothing: '【全身】plain white robe');
    final (:chat, :board, :seen) = _chat([
      '排好了。<layout>{"width": 832, "height": 1216, "summary": {"caption": '
          '"{{凛}} stands on a rooftop."}, "items": [{"name": "凛·1", '
          '"label": "character", "caption": "{凛~特征} leaning on the railing, '
          'wearing {通用~服装1~全身}.", "bbox": [0, 0, 400, 900]}], '
          '"bbox_coord_space": "abs", "bbox_format": "xyxy"}</layout>',
    ], characters: store);
    chat.send('画凛');
    await pumpEventQueue();
    final sent = seen.single.map((m) => m['content']).join('\n');
    expect(sent, contains('特征;服装1(水手服) 上、下'));
    expect(sent, contains('角色库里还有「通用」'));
    expect(sent, isNot(contains('white sailor blouse')));
    expect(sent, isNot(contains('silver bob hair')));

    expect(board.layout.cast.keys, {'凛', '通用'});
    expect(
      board.json,
      contains(
        '1girl, young adult, silver bob hair, blue eyes, leaning on the '
        'railing, wearing plain white robe.',
      ),
    );
    chat.dispose();
  });

  test('角色库里只写了长相的:Agent 配的衣服留着,长相用角色库的;卡里长相丢了的补回来', () async {
    final store = CharacterStore()..put(name: '蛋卷', prompt: 'short brown hair');
    String reply(String cast) =>
        '<layout>{"width": 832, "height": 1216, "summary": {"caption": '
        '"{{蛋卷}} waits."$cast}, "items": [{"name": "蛋卷·1", '
        '"label": "character", "caption": "{蛋卷~特征} standing, wearing '
        '{蛋卷~服装1~上}.", "bbox": [0, 0, 400, 900]}], '
        '"bbox_coord_space": "abs", "bbox_format": "xyxy"}</layout>';
    final (:chat, :board, :seen) = _chat([
      reply(
        ', "cast": {"蛋卷": {"特征": "long red hair", '
        '"服装1": {"上": "white sailor blouse"}}}',
      ),
      reply(''),
    ], characters: store);
    chat.send('画蛋卷');
    await pumpEventQueue();
    const want = 'short brown hair standing, wearing white sailor blouse.';
    expect(seen, hasLength(1));
    expect(board.json, contains(want));

    // 旧版本丢过长相的卡:Agent 再放一次布局就补上。
    board.setCast({'蛋卷': '【服装1~上】white sailor blouse'});
    chat.send('再来一次');
    await pumpEventQueue();
    expect(board.json, contains(want));
    chat.dispose();
  });

  test('改角色卡、换角色:同系列每一页一起变,描述不用重写,能撤销', () async {
    final (:chat, :board, seen: _) = _chat(const []);
    board.replace(_night);
    expect(chat.addPage(), isNull);
    board.replace(_night);

    // 改一件衣服:另一页跟着改。
    board.setCast({'凛': _rin.replaceFirst('navy', 'red')});
    expect(_pageOf(chat, 0).cast['凛'], contains('red pleated skirt'));

    chat.swapCharacter('凛', '蓝', '【特征】long blue hair 【服装1~上】grey hoodie');
    for (final l in [board.layout, _pageOf(chat, 0)]) {
      expect(l.cast.keys, ['蓝']);
      expect(l.boxes[2].name, '蓝·1');
      final json = mossLayoutJson(l);
      expect(
        json,
        contains('long blue hair leaning on the railing, wearing grey hoodie'),
      );
      expect(json, isNot(contains('silver bob')));
    }
    expect(chat.undo(), isNull);
    expect(board.layout.cast.keys, ['凛']);
    expect(_pageOf(chat, 0).cast.keys, ['凛']);

    // 去掉一张:每一页一起去掉(不然下次放布局又从别的页带回来),也能撤销。
    chat.dropCharacters({'凛'});
    expect(board.layout.cast, isEmpty);
    expect(_pageOf(chat, 0).cast, isEmpty);
    expect(chat.undo(), isNull);
    expect(_pageOf(chat, 0).cast.keys, ['凛']);
    expect(board.layout.cast.keys, ['凛']);

    // 从档案库放回一份旧布局:只换这一页,别的页的卡不动。
    board.replace(_night.copyWith(cast: {'凛': '【特征】red hair'}));
    expect(_pageOf(chat, 0).cast['凛'], contains('silver bob'));
    chat.dispose();
  });

  test('写了角色卡里没有的变量:程序让 Agent 改一次', () async {
    final (:chat, :board, :seen) = _chat([
      '换好了。<edit-layout>[{"op": "set", "at": "凛·1", "caption": '
          '"{凛~特征} waving, wearing {凛~服装2~上}."}]</edit-layout>',
      '补上了。<edit-layout>[{"op": "set", "at": "summary", "cast": '
          '{"凛": {"服装2(雨衣)": {"上": "yellow raincoat"}}}}]</edit-layout>',
    ]);
    board.replace(_night);
    chat.send('凛换上雨衣');
    await pumpEventQueue();
    expect(seen, hasLength(2));
    expect(seen.last.last['content'], contains('{凛~服装2~上}'));
    expect(castMissing(board.layout), isEmpty);
    // 只写了新的一套:原来的特征和水手服还在。
    expect(castListing(board.layout.cast['凛']!), '特征;服装1(水手服) 上、下;服装2(雨衣) 上');
    expect(chat.isStreaming, isFalse);
    chat.dispose();
  });

  test('副聊天也是只拿说到的那几块,能读原文', () async {
    final (:chat, :board, :seen) = _chat([
      '<read-parts>灯笼</read-parts>',
      '看好了。',
    ]);
    board.replace(_night);
    final side = SideChat(chat);
    side.send('满月小一点');
    await pumpEventQueue();
    expect(seen, hasLength(2));
    expect(seen.first.last['content'], contains('hanging low'));
    expect(seen.first.first['content'], isNot(contains('hanging low')));
    expect(seen.last.last['content'], contains('warm glow'));
    side.dispose();
    chat.dispose();
  });
}

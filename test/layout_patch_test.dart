import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/draft_block.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-23:描述里的角色写成 {{名字}};图层能关掉、不写进提示词;Agent 能局部改布局。

const _fox =
    'A young anthropomorphic fox-eared swordsman with fluffy light cyan hair, '
    'teal eyes, wearing a patterned blue haori';

LayoutBox _box(
  String name,
  String caption, {
  String label = 'object',
  String layer = 'middle',
  int left = 0,
}) => LayoutBox(
  left: left,
  top: 100,
  right: left + 200,
  bottom: 600,
  label: label,
  name: name,
  caption: caption,
  layer: layer,
);

final _scene = Layout(
  caption: 'In the foreground, {{狐剑客}} stands on ice. Behind {{狐剑客}}, a full moon glows.',
  cast: const {'狐剑客': _fox},
  boxes: [
    _box('狐剑客·1', '{{狐剑客}} looks back.', label: 'character', layer: 'front'),
    _box('太鼓', 'A giant red drum beside {{狐剑客}}.', left: 300),
    _box('满月', 'A massive full moon.', layer: 'back', left: 500),
  ],
);

Map<String, dynamic> _out(Layout l) =>
    jsonDecode(mossLayoutJson(l)) as Map<String, dynamic>;

void main() {
  test('交出去时 {{名字}} 换成角色卡开头的短称,整张卡只在人物块和末尾各一次', () {
    final out = _out(_scene);
    expect(
      out['summary']['caption'],
      'In the foreground, the young anthropomorphic fox-eared swordsman stands on ice. '
      'Behind the young anthropomorphic fox-eared swordsman, a full moon glows. '
      'Characters: $_fox.',
    );
    final items = out['items'] as List;
    expect(
      items[0]['caption'],
      '$_fox. The young anthropomorphic fox-eared swordsman looks back.',
    );
    expect(
      items[1]['caption'],
      'A giant red drum beside the young anthropomorphic fox-eared swordsman.',
    );
    // 给 Agent 的草稿留着变量。
    expect(mossLayoutJson(_scene, draft: true), contains('{{狐剑客}} looks back'));
    expect(jsonEncode(out), isNot(contains('{{')));
  });

  test('短称:标签写法、只有特征、撞名的分得开;前面的冠词不重复;没有的角色只去括号', () {
    const cast = {
      '猫': '1girl, grey hair, cat ears',
      '犬': '1girl, brown hair, dog ears',
      '无': 'purple eyes, twintails',
      '凛': 'Rin, a slender girl with a black bob',
    };
    expect(
      fillCast('{{猫}} hugs {{犬}}. {{无}} waves at the {{凛}}, {{谁}} too.', cast),
      'The girl with grey hair hugs the girl with brown hair. '
      'The character with purple eyes waves at Rin, 谁 too.',
    );
    expect(castUnknown(const Layout(caption: '{{谁}} waves', cast: cast)), {
      '谁',
    });
  });

  test('整体描述里提到、没有人物块的角色也带上角色卡;人物块名字没对上时看描述开头', () {
    expect(
      _out(
        const Layout(caption: '{{狐剑客}} waits.', cast: {'狐剑客': _fox}),
      )['summary']['caption'],
      endsWith('Characters: $_fox.'),
    );
    final l = Layout(
      cast: const {'狐剑客': _fox},
      boxes: [
        _box('主角', '{{狐剑客}} runs.', label: 'character'),
        // 只是提到别人,不能把别人的角色卡接上来。
        _box('路人', 'A tall man behind {{狐剑客}}.', label: 'character'),
      ],
    );
    expect(castMisses(l).map((b) => b.name), ['路人']);
  });

  test('Agent 又把外貌写了一遍:放上画板时换成变量;交出去的 JSON 再导入不重复', () {
    final board = LayoutBoard()..replace(_scene);
    expect(
      board.apply(
        jsonEncode({
          'summary': {
            'caption': 'A low angle view. In the foreground, a fox-eared swordsman stands.',
          },
          'items': [
            {
              'name': '狐剑客·1',
              'label': 'character',
              'caption': 'The young fox-eared swordsman turns.',
              'bbox': [0, 100, 200, 600],
            },
          ],
          'bbox_coord_space': 'abs',
          'bbox_format': 'xyxy',
        }),
      ),
      isTrue,
    );
    expect(
      board.layout.caption,
      'A low angle view. In the foreground, {{狐剑客}} stands.',
    );
    expect(board.layout.boxes.single.caption, '{{狐剑客}} turns.');

    board.replace(_scene);
    final once = board.json;
    expect(board.apply(once), isTrue);
    expect(board.json, once);
    expect(board.layout.caption, _scene.caption);
  });

  test('关掉的图层:JSON、给 Agent 的都不带,留在画板上,Agent 重写整份也不丢', () {
    final board = LayoutBoard()..replace(_scene);
    board.setMuted(1, true);
    expect(board.takeAction(), contains('太鼓'));
    expect(board.json, isNot(contains('drum')));
    expect(board.prompt, isNot(contains('A giant red drum')));
    expect(board.prompt, contains('用户先关掉了它'));
    expect(Layout.fromJson(board.layout.toJson()).boxes[1].muted, isTrue);
    expect(
      board.apply(
        '{"summary": {"caption": "New."}, "items": [{"name": "满月", '
        '"label": "object", "caption": "Moon.", "bbox": [500, 100, 700, 600]}], '
        '"bbox_coord_space": "abs", "bbox_format": "xyxy"}',
      ),
      isTrue,
    );
    final kept = board.layout.boxes.where((b) => b.muted).single;
    expect(kept.name, '太鼓');
    board.setMuted(board.layout.boxes.indexOf(kept), false);
    expect(board.json, contains('drum'));
  });

  test('局部改:set / replace / add / remove,没提到的一字不动;没做成的说得出原因', () {
    final edits = parseLayoutEdits('''
```json
[
  {"op": "set", "at": "狐剑客·1", "bbox": [10, 120, 260, 700]},
  {"op": "replace", "at": 3, "find": "massive full", "with": "thin crescent"},
  {"op": "replace", "at": "summary", "find": "a full moon", "with": "a crescent moon"},
  {"op": "add", "name": "灯笼", "label": "object", "layer": "front", "caption": "A lantern {lit}.", "bbox": [600, 40, 700, 200]},
  {"op": "remove", "at": "太鼓"},
  {"op": "replace", "at": "满月", "find": "no such text", "with": "x"},
  {"op": "set", "at": "不存在", "caption": "x"}
]
```''')!;
    final done = patchLayout(_scene, edits);
    expect(done.changed, 5);
    expect(done.problems, hasLength(2));
    expect(done.problems.first, contains('第 6 项(满月)'));

    final board = LayoutBoard()..replace(_scene);
    expect(board.apply(done.json), isTrue);
    final names = {for (final b in board.layout.boxes) b.name: b};
    expect(names.keys, unorderedEquals(['狐剑客·1', '满月', '灯笼']));
    expect(names['狐剑客·1']!.left, 10);
    expect(names['狐剑客·1']!.caption, '{{狐剑客}} looks back.');
    expect(names['满月']!.caption, 'A thin crescent moon.');
    expect(board.layout.caption, contains('a crescent moon glows'));
    expect(parseLayoutEdits('not json'), isNull);
    expect(parseLayoutEdits('[{"op": "set"'), isNull);
  });

  test('拆标签:流式半截不显示,没写 page 的合成一份,旧回复里不重发', () {
    expect(splitEditLayout('好的<edit-lay').prose, '好的');
    expect(splitEditLayout('好的<edit-layout>[{"op"').prose, '好的');
    final two = splitEditLayout(
      'a<edit-layout>[{"op":"remove","at":1}]</edit-layout>'
      '<edit-layout>[{"op":"remove","at":2}]</edit-layout>'
      '<edit-layout page="新">[{"op":"remove","at":3}]</edit-layout>',
    );
    expect(two.edits, hasLength(2));
    expect(parseLayoutEdits(two.edits.first.spec), hasLength(2));
    expect(
      forgetLayouts('x<edit-layout>[1]</edit-layout>'),
      isNot(contains('<edit-layout>')),
    );
    expect(
      cleanReplyPrompts(
        '<edit-layout>[{"op":"replace","at":"小葱","find":"a","with":"Si (小葱) waves"}]</edit-layout>',
      ),
      allOf(contains('"with":"Si waves"'), contains('"at":"小葱"')),
    );
  });

  test('对话里:局部改放到画板上;有一处没改成就让 Agent 只重写那一处', () async {
    final service = tempConfig();
    service.update(
      service.config.putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
      ),
    );
    final replies = [
      '改好了<edit-layout>[{"op":"replace","at":"满月","find":"massive","with":"tiny"},'
          '{"op":"remove","at":"大鼓"}]</edit-layout>',
      '好<edit-layout>[{"op":"remove","at":"太鼓"}]</edit-layout>',
      '另一版<edit-layout page="新" name="新月">[{"op":"replace","at":"满月","find":"tiny","with":"red"}]</edit-layout>',
    ];
    final seen = <String>[];
    final board = LayoutBoard();
    final chat = StudioViewModel(
      config: service,
      layout: board,
      layoutOnly: true,
      streamChat: (request) {
        seen.add(request.messages.last['content']!);
        return Stream.value(replies[seen.length - 1]);
      },
    );
    board.replace(_scene);
    chat.send('月亮小一点,去掉鼓');
    await pumpEventQueue();
    expect(seen, hasLength(2));
    expect(seen.last, contains('【程序检查:有几处没改成】'));
    expect(seen.last, contains('大鼓'));
    expect(
      board.layout.boxes.map((b) => b.name),
      unorderedEquals(['狐剑客·1', '满月']),
    );
    expect(board.json, contains('A tiny full moon.'));
    expect(chat.isStreaming, isFalse);

    // 在这页的基础上另出一版:原来那页不动。
    chat.send('再来一版红月亮');
    await pumpEventQueue();
    expect(chat.seriesLength, 2);
    expect(board.layout.boxes, hasLength(2));
    expect(board.json, contains('A red full moon.'));
  });
}

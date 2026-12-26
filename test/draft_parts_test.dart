import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/draft_outline.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 工作台成稿的局部修改(2026-12-27 用户要求):改一处时 Agent 先只看目录,说到的那几段才附原文,
// 别的自己决定读不读;没看过原文就改的不放进成稿。区域控制的在 layout_parts_test.dart。

const _rain =
    '【画面】A girl in a red dress waits under a street lamp.\n〔译〕穿红裙的女孩在路灯下等人。\n'
    '【外貌】Silver bob hair, blue eyes.\n〔译〕银色短发,蓝眼睛。\n'
    '【服装】A red pleated dress with a white collar.\n〔译〕红色百褶裙,白领子。\n'
    '【动作】She holds a transparent umbrella.\n〔译〕她撑着一把透明雨伞。\n'
    '【场景】An empty bus stop at night.\n〔译〕夜里空荡荡的公交站。\n'
    '【光影】Cold rim light from the lamp.\n〔译〕路灯打出冷色轮廓光。';

/// 两个人的一页:一个人写成几段。
const _pair =
    '【画面】Two girls share a bench.\n'
    '【小绿·外貌】green twin tails\n'
    '【小绿·服装】white sweater\n'
    '【小绿·动作】holding a cup\n'
    '【小蓝·外貌】blue ponytail\n'
    '【小蓝·服装】black coat\n'
    '【小蓝·动作】reading a book\n'
    '【互动】leaning on each other\n'
    '【场景】a park in autumn\n'
    '【光影】soft sunset light';

/// 工作台:第 1 页是 [_rain],后面接着 [more];眼前停在第 1 页。回复照 [replies] 一条条给。
({StudioViewModel vm, List<List<Map<String, String>>> seen}) _studio(
  List<String> replies, {
  List<String> more = const [],
  bool auto = true,
  String first = _rain,
}) {
  final service = tempConfig();
  service.update(
    const AppConfig()
        .putLlm(
          const LlmProfile(id: '1', name: 'A', baseUrl: 'http://x', model: 'm'),
        )
        .copyWith(autoApprove: auto),
  );
  final seen = <List<Map<String, String>>>[];
  final vm = StudioViewModel(
    config: service,
    blocks: [(text: first, pinned: false)],
    streamChat: (r) {
      seen.add(r.messages);
      return Stream.value(
        seen.length <= replies.length ? replies[seen.length - 1] : '好了。',
      );
    },
  );
  for (final t in more) {
    vm.addPage();
    vm.setText(0, t);
  }
  vm.openPage(0);
  return (vm: vm, seen: seen);
}

String _system(List<Map<String, String>> m) => m.first['content']!;

void main() {
  group('认用户说的是哪几段', () {
    test('说到的那一类,连同概括整张图的那段', () {
      expect(draftPartsSaid('裙子换成蓝色的', _rain), {'服装', '画面'});
      expect(draftPartsSaid('光线再暗一点', _rain), {'光影', '画面'});
      expect(draftPartsSaid('【场景】那段太长了', _rain), {'场景', '画面'});
      // 标注里没有的说法,去各段的译文里找:雨伞写在动作里。
      expect(draftPartsSaid('把雨伞去掉', _rain), {'动作', '画面'});
    });

    test('点了名的只要那个人的', () {
      expect(draftPartsSaid('小绿的衣服换成校服', _pair), {'小绿·服装', '画面'});
      expect(
        draftPartsSaid('两个人的衣服都换成校服', _pair),
        containsAll(['小绿·服装', '小蓝·服装']),
      );
    });

    test('认不出哪段、说到一大半、一共没几段的,不只给几段', () {
      expect(draftPartsSaid('这版不太对,再改改', _rain), isEmpty);
      expect(draftPartsSaid('你好', _rain), isEmpty);
      expect(draftPartsSaid('外貌服装动作场景光影都改一下', _rain), isEmpty);
      expect(
        draftPartsSaid('裙子换成蓝色的', '【服装】a red dress\n【场景】a bus stop'),
        isEmpty,
      );
    });

    test('要新的一张、整篇的活、翻旧账不算改一处', () {
      for (final ask in [
        '裙子换成蓝色的',
        '表情太僵了',
        '给她加一顶帽子',
        'make the dress shorter',
        '她的头发是银色的',
        '服装参考这张图',
        '角色的衣服换成一套校服',
        '表情改成一个微笑',
        '另外把光线调亮',
        '单独把裙子改短',
        '服装重新写一下,多写点细节',
        '整条裙子换成蓝色',
      ]) {
        expect(wantsLocalEdit(ask), isTrue, reason: ask);
      }
      for (final ask in [
        '参考这张图', '角色换成小蓝', '把人物都换掉', '再来一张穿蓝裙子的', '新开一页,裙子换成蓝色', //
        '另存一份穿蓝裙子的', '多写几页不同表情的', '生成3张不同姿势的', '整条都重写',
        '写一张她坐在窗边的', '把整篇翻译成中文', '衣服换回上一版的',
        '服装那段发给我看看,别写进成稿', '构图仰拍,姿势坐着,神态微笑,光线逆光,服装校服',
      ]) {
        expect(wantsLocalEdit(ask), isFalse, reason: ask);
      }
    });

    test('说的是哪几页', () {
      expect(pagesSaid('第三页的裙子换成蓝色', 5), {3});
      expect(pagesSaid('第2-4页的裙子都换', 5), {2, 3, 4});
      expect(pagesSaid('2到4页的裙子都换', 5), {2, 3, 4});
      expect(pagesSaid('后两页的裙子都换', 5), {4, 5});
      expect(pagesSaid('每一页的裙子都换', 3), {1, 2, 3});
      expect(pagesSaid('上一页的裙子', 5, here: 4), {3});
      expect(pagesSaid('第 9 页的裙子', 5), isNull);
      expect(pagesSaid('裙子换成蓝色', 5), isNull);
    });
  });

  group('主聊天', () {
    test('改一处:系统提示只有目录,说到的几段接在那句话后面', () async {
      final (:vm, :seen) = _studio([
        '改好了。\n<draft>\n【服装】A blue pleated dress with a white collar.\n</draft>',
      ]);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();

      final system = _system(seen.single);
      expect(system, contains('- 场景:'));
      expect(system, contains('【局部修改】'));
      expect(system, isNot(contains('An empty bus stop')));
      expect(system, isNot(contains('A red pleated dress')));
      final ask = seen.single.last['content']!;
      expect(ask, startsWith('裙子换成蓝色的'));
      expect(ask, contains('【服装】A red pleated dress'));
      expect(ask, contains('【画面】A girl in a red dress'));
      expect(ask, isNot(contains('An empty bus stop')));
      // 存下来的话还是用户那句,别的段一个字不动。
      expect(vm.messages.first.text, '裙子换成蓝色的');
      expect(vm.body, contains('【服装】A blue pleated dress'));
      expect(vm.body, contains('An empty bus stop at night.'));
      expect(vm.messages.last.toolSummary, contains('局部修改'));
    });

    test('认不出要改哪几段:照旧给全文', () async {
      final (:vm, :seen) = _studio(const []);
      vm.send('这版不太对,再改改');
      await pumpEventQueue();
      expect(_system(seen.single), contains('An empty bus stop'));
      expect(_system(seen.single), isNot(contains('【局部修改】')));
      expect(vm.messages.last.toolSummary, isNull);
    });

    test('要看别的段就写 read-parts;下一句话时读过的原文、旧成稿都不重发', () async {
      final (:vm, :seen) = _studio([
        '<read-parts>场景, 光影, 天气</read-parts>',
        '<draft>\n【动作】She holds a folded umbrella.\n'
            '【场景】An empty bus stop after the rain.\n</draft>',
      ]);
      vm.send('把雨伞收起来,换个动作');
      await pumpEventQueue();

      final read = seen[1].last['content']!;
      expect(read, contains('【场景】An empty bus stop at night.'));
      expect(read, contains('【光影】Cold rim light'));
      expect(read, contains('没有找到:天气'));
      expect(vm.body, contains('after the rain'));
      // 小字只写用户说到的段;它自己多读的在「读了成稿」那一行。
      expect(vm.messages.last.toolSummary, isNot(contains('光影')));
      expect(vm.messages.last.toolSummary, contains('动作'));

      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      final sent = seen[2].map((m) => m['content']!).join('\n');
      expect(sent, isNot(contains('after the rain')));
      expect(sent, isNot(contains('Cold rim light')));
      expect(sent, contains('〔程序注'));

      // 不像改一处的那句,旧成稿照旧原样带着。
      vm.send('你觉得怎么样');
      await pumpEventQueue();
      expect(
        seen[3].skip(1).map((m) => m['content']!).join('\n'),
        contains('after the rain'),
      );
    });

    test('没看过原文就改了的段不放进成稿,把原文给它重写', () async {
      final (:vm, :seen) = _studio([
        '<draft>\n【服装】A blue dress.\n【场景】A beach.\n</draft>',
        '<draft>\n【服装】A blue pleated dress with a white collar.\n</draft>',
      ]);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(seen.length, 2);
      final back = seen[1].last['content']!;
      expect(back, contains('没有放进成稿'));
      expect(back, contains('【场景】An empty bus stop at night.'));
      expect(vm.body, contains('An empty bus stop at night.'));
      expect(vm.body, contains('A blue pleated dress'));
    });

    test('只给了几段时写 replace 会丢掉别的段:也不放', () async {
      final (:vm, :seen) = _studio([
        '<draft replace>\n【服装】A blue dress.\n</draft>',
      ]);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(seen.length, 2);
      expect(seen[1].last['content'], contains('【光影】Cold rim light'));
      expect(vm.body, _rain);
    });

    test('好几页一起改:每页附上那一段,没读过的页照样拦下', () async {
      final (:vm, :seen) = _studio(
        [
          '<draft page="1">\n【服装】A blue dress.\n</draft>\n'
              '<draft page="2">\n【服装】A blue coat.\n</draft>\n'
              '<draft page="3">\n【光影】Warm light.\n</draft>',
          '<draft page="1">\n【服装】A blue dress.\n</draft>\n'
              '<draft page="2">\n【服装】A blue coat.\n</draft>',
        ],
        more: [
          _rain.replaceAll('red', 'green'),
          _rain.replaceAll('red', 'pink'),
        ],
      );
      vm.send('每一页的裙子都换成蓝色的');
      await pumpEventQueue();

      final ask = seen.first.last['content']!;
      expect(ask, contains('<draft-parts page="2">'));
      expect(ask, contains('A green pleated dress'));
      expect(ask, contains('A pink pleated dress'));
      expect(ask, contains('第 3 页有这几段:画面、外貌、服装'));
      // 别的页只列名字,不带全文。
      expect(_system(seen.first), isNot(contains('A green pleated dress')));
      expect(seen[1].last['content'], contains('<draft-parts page="3">'));
      expect(vm.pages[1].blocks.single.text, contains('A blue coat.'));
      expect(vm.pages[2].blocks.single.text, contains('Cold rim light'));
    });

    test('答了它问的那一句:连同原来说的一起给', () async {
      final (:vm, :seen) = _studio([
        '场景里也提到了她的裙子,一起改吗?\n<options>\n只改这一处\n连场景一起改\n</options>',
      ], auto: false);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(_system(seen.first), contains('先用 <options> 问一句'));
      vm.send('连场景一起改');
      await pumpEventQueue();
      final ask = seen[1].last['content']!;
      expect(ask, contains('【服装】A red pleated dress'));
      expect(ask, contains('【场景】An empty bus stop'));
      expect(ask, isNot(contains('【光影】')));
    });

    test('还等着确认的改动算上:接着改的是那一版', () async {
      final (:vm, :seen) = _studio([
        '<draft>\n【服装】A blue pleated dress with a white collar.\n</draft>',
      ], auto: false);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(vm.pending, isNotNull);
      vm.send('裙子再短一点');
      await pumpEventQueue();
      expect(seen[1].last['content'], contains('【服装】A blue pleated dress'));
    });

    test('还等着确认时点「重新回复」、改了话再发:照没改之前的那一版来', () async {
      final (:vm, :seen) = _studio([
        for (var i = 0; i < 2; i++)
          '<draft>\n【服装】A blue pleated dress with a white collar.\n</draft>',
      ], auto: false);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(vm.pending, isNotNull);
      vm.regenerate();
      await pumpEventQueue();
      vm.editMessage(0, '裙子换成黑色的');
      await pumpEventQueue();
      expect(seen.length, 3);
      for (final again in seen.skip(1)) {
        expect(again.last['content'], contains('【服装】A red pleated dress'));
        expect(again.last['content'], isNot(contains('A blue pleated')));
      }
    });

    test('选中一段来讨论:只有那一段的原文,固定的段在目录里标出来', () async {
      final (:vm, :seen) = _studio(['<draft>\n【光影】Warm rim light.\n</draft>']);
      final from = vm.body.indexOf('【外貌】');
      final to = vm.body.indexOf('【服装】') - 1;
      expect(vm.pinSection(from, to, 'Silver bob hair, blue eyes.'), isTrue);
      vm.quoteSection('【光影】Cold rim light from the lamp.\n〔译〕路灯打出冷色轮廓光。');
      vm.send('暖一点');
      await pumpEventQueue();
      final system = _system(seen.single);
      expect(system, contains('用户这次只说他选中的那一段'));
      expect(system, contains(RegExp('- 外貌:.*用户固定了')));
      expect(seen.single.last['content'], contains('Cold rim light'));
      expect(seen.single.last['content'], isNot(contains('<draft-parts')));
      expect(vm.finalPrompt, contains('Warm rim light.'));
      expect(vm.finalPrompt, contains('An empty bus stop'));
    });

    test('用了技能、去读了整个系列的那一轮给全文', () async {
      final (:vm, :seen) = _studio(['<read-series>系列 1</read-series>']);
      vm.send('裙子换成蓝色的');
      await pumpEventQueue();
      expect(_system(seen[0]), isNot(contains('An empty bus stop')));
      expect(_system(seen[1]), contains('An empty bus stop'));
      vm.send('裙子换成蓝色的', skillIds: const ['danbooru-tags']);
      await pumpEventQueue();
      expect(_system(seen[2]), contains('An empty bus stop'));
    });
  });

  test('副聊天也一样:只给目录和说到的几段,没看过的拦下来重写', () async {
    final (:vm, :seen) = _studio([
      '<draft>\n【服装】A blue dress.\n【场景】A beach.\n</draft>',
      '<read-parts>光影</read-parts>',
      '<draft>\n【服装】A blue pleated dress with a white collar.\n</draft>',
    ]);
    final side = SideChat(vm);
    addTearDown(side.dispose);
    side.send('裙子换成蓝色的');
    await pumpEventQueue();
    expect(seen.length, 3);
    expect(_system(seen[0]), contains('- 场景:'));
    expect(_system(seen[0]), isNot(contains('An empty bus stop')));
    expect(seen[0].last['content'], contains('【服装】A red pleated dress'));
    expect(seen[1].last['content'], contains('没有放进成稿'));
    expect(seen[2].last['content'], contains('【光影】Cold rim light'));
    expect(vm.body, contains('A blue pleated dress'));
    expect(vm.body, contains('An empty bus stop at night.'));
    expect(side.messages.last.toolSummary, contains('局部修改'));
  });

  test('旧回复里的成稿省掉,搬页的标签留着', () {
    final text = forgetDrafts(
      '改好了。\n<draft page="3" name="雨夜">\n【画面】a\n【服装】b\n</draft>\n'
      '<draft page="1-20" copy="新系列"></draft>\n<draft>\n【光影】写到一半',
    );
    expect(text, contains('page="3"、name="雨夜"、画面、服装'));
    expect(text, contains('<draft page="1-20" copy="新系列"></draft>'));
    expect(text, isNot(contains('写到一半')));
    expect(forgetDrafts('写进 <draft> 里就行'), '写进 <draft> 里就行');
  });
}

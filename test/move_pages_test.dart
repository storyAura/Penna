import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/draft_block.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

// 2026-12-25 用户反馈:叫 Agent 开个新系列写 20 页,写到了旧系列的第 1 页起,旧段还留着;
// 叫它把 20 页挪到新系列,它把 20 页重写了一遍。另有:导出整个系列的提示词。

StudioViewModel _studio(String Function(LlmRequest) reply) => StudioViewModel(
  config: tempConfig()
    ..update(
      const AppConfig().putLlm(
        const LlmProfile(id: '1', name: 'A', baseUrl: 'http://x', model: 'm'),
      ),
    ),
  blocks: const [(text: '【主体】p1', pinned: false)],
  streamChat: (r) => Stream.value(reply(r)),
);

/// 「甲」五页 p1–p5,后面是「乙」两页 q1、q2;眼前停在 p1。
void _twoSeries(StudioViewModel vm) {
  vm.renameSeries(vm.series, '甲');
  for (var n = 2; n <= 5; n++) {
    vm.addPage();
    vm.setText(0, '【主体】p$n');
  }
  vm.addPage(newSeries: true);
  vm.setText(0, '【主体】q1');
  vm.renameSeries(vm.series, '乙');
  vm.addPage();
  vm.setText(0, '【主体】q2');
  vm.openPage(0);
}

/// 各系列:名字 → 里面各页的字。
Map<String, String> _layout(StudioViewModel vm) => {
  for (final s in vm.seriesIds)
    vm.seriesName(s): vm.finalPromptsOf(s).join(' '),
};

Future<StudioViewModel> _ask(
  String reply, {
  String ask = '挪一下',
  void Function(StudioViewModel vm) setUp = _twoSeries,
}) async {
  final vm = _studio((_) => reply);
  setUp(vm);
  vm.send(ask);
  await pumpEventQueue();
  return vm;
}

void main() {
  test('页码可以写一段、几页、全部;对不上返回 null;写给人看时连着的缩成一段', () {
    expect(pageNumbers('3', 5), {3});
    expect(pageNumbers('1-3', 5), {1, 2, 3});
    expect(pageNumbers('1, 3，4 到 5', 5), {1, 3, 4, 5});
    expect(pageNumbers('全部', 2), {1, 2});
    for (final bad in ['', '0', '6', '4-9', '3-1', 'x', '1-2-3']) {
      expect(pageNumbers(bad, 5), isNull, reason: bad);
    }
    expect(pageRanges([3, 1, 2, 7, 5, 6, 9], '、'), '1-3、5-7、9');
    expect(pageRanges([2, 3], '、'), '2、3');
  });

  test('拆出挪页的标签:不算成稿,里面写了什么都不要', () {
    final d = splitDrafts(
      '好。<draft page="1-20" move="新系列" series="丙">【主体】x</draft>',
    ).drafts.single;
    expect((d.page, d.move, d.series, d.writes), ('1-20', '新系列', '丙', false));
    expect(d.sections, isEmpty);
    expect(splitDrafts('<draft>【主体】x</draft>').drafts.single.writes, isTrue);
  });

  test('挪到新系列:内容原样、起好名字,一步能撤回', () async {
    final vm = await _ask('<draft page="2-4" move="新系列" series="丙"></draft>');
    expect(_layout(vm), {'甲': 'p1 p5', '乙': 'q1 q2', '丙': 'p2 p3 p4'});
    expect(vm.messages.last.toolSummary, contains('第 2-4 页挪到了「丙」'));
    vm.undo();
    expect(_layout(vm), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2'});
  });

  test('一次拆成几组、挪到已有的系列、再删一页:页码都按动手之前数', () async {
    final vm = await _ask(
      '<draft page="1,3" move="新系列" series="丙"></draft>'
      '<draft page="4" move="乙"></draft>'
      '<draft page="5" delete></draft>',
    );
    expect(_layout(vm), {'甲': 'p2', '乙': 'q1 q2 p4', '丙': 'p1 p3'});
    // 目标系列排在前面时,后面几样的位置也算得对。
    final back = await _ask(
      '<draft page="1" move="甲"></draft><draft page="2" delete></draft>',
      setUp: (vm) {
        _twoSeries(vm);
        vm.openPage(5);
      },
    );
    expect(_layout(back), {'甲': 'p1 p2 p3 p4 p5 q1'});
  });

  test('整个系列挪去新系列就是改名;页码对不上时一页都不动', () async {
    final all = await _ask('<draft page="全部" move="新系列" series="丙"></draft>');
    expect(_layout(all), {'丙': 'p1 p2 p3 p4 p5', '乙': 'q1 q2'});

    final bad = await _ask(
      '<draft page="1" move="乙"></draft><draft page="4-9" move="乙"></draft>',
    );
    expect(_layout(bad), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2'});
    expect(bad.messages.last.toolSummary, contains('没有第 4-9 页'));
  });

  test('拆出复制页的标签:从哪拿、只要哪几段', () {
    final d = splitDrafts(
      '<draft page="1-3" copy="新系列" from="乙" only="角色, 画风" series="丙"></draft>',
    ).drafts.single;
    expect((d.move, d.copy, d.from, d.writes), ('新系列', true, '乙', false));
    expect(d.only, {'角色', '画风'});
    expect(
      splitDrafts('<draft page="1" move="乙"></draft>').drafts.single.copy,
      isFalse,
    );
    const page = '【画面】a\n【小绿·外貌】b\n〔译〕乙\n【小绿·服装】c\n【场景】d';
    expect(pickSections(page, {'小绿'}), '【小绿·外貌】b\n〔译〕乙\n【小绿·服装】c');
    expect(pickSections(page, {'场景', '服装'}), '【小绿·服装】c\n【场景】d');
  });

  test('复制到新系列:程序照搬,原来的页留着,一步能撤回', () async {
    final vm = await _ask(
      '好。<draft page="2-4" copy="新系列" series="丙"></draft>',
      ask: '把第 2 到 4 页复制到新系列',
    );
    expect(_layout(vm), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2', '丙': 'p2 p3 p4'});
    // 眼前换到了复制出来的第一页。
    expect((vm.seriesName(vm.series), vm.finalPrompt), ('丙', 'p2'));
    expect(vm.messages.last.toolSummary, contains('第 2-4 页复制到了「丙」'));
    vm.undo();
    expect(_layout(vm), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2'});
  });

  test('复制完同一条回复里接着改:写在复制出来的页上,不用再确认,原来的不动', () async {
    final vm = await _ask(
      '<draft page="全部" copy="新系列" series="丙"></draft>'
      '<draft page="1" series="丙">【主体】n1</draft>'
      '<draft page="5">【画风】ink</draft>',
      ask: '复制到新系列,第一页换个角色',
    );
    expect(_layout(vm), {
      '甲': 'p1 p2 p3 p4 p5',
      '乙': 'q1 q2',
      '丙': 'n1 p2 p3 p4 p5\nink',
    });
    expect(vm.pages.every((p) => p.pending == null), isTrue);
  });

  test('没复制成时,后面写的不会落到原来的页上', () async {
    final vm = await _ask(
      '<draft page="4-9" copy="新系列"></draft>'
      '<draft replace page="1">【主体】n1</draft>',
    );
    expect(_layout(vm), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2'});
    expect(vm.pages.every((p) => p.pending == null), isTrue);
    expect(vm.messages.last.toolSummary, contains('页没复制:没有第 4-9 页'));
  });

  test('从别的系列、档案库里拿;复制、挪、删写在一起时页码都按动手之前数', () async {
    final vm = await _ask(
      '<draft page="2" copy="甲" from="乙"></draft>'
      '<draft page="1" move="乙"></draft>'
      '<draft page="5" delete></draft>',
    );
    expect(_layout(vm), {'甲': 'p2 p3 p4 q2', '乙': 'q1 q2 p1'});

    final store = ArchiveStore()
      ..addPages([
        (title: '第 1 页 · 海边', text: '【主体】s1\n【画风】ink'),
        (title: '第 2 页', text: '【主体】s2'),
      ], category: '存着的');
    final from = await _ask(
      '<draft page="全部" copy="新系列" from="存着的" series="丙" only="画风"></draft>',
      setUp: (vm) {
        _twoSeries(vm);
        vm.archive = store;
      },
    );
    // 第 2 条没有【画风】,跳过。
    expect(_layout(from)['丙'], 'ink');
    expect(from.pageName, '海边');
    expect(store.entries, hasLength(2));
  });

  test('区域控制也能照搬整页,再在复制出来的那页上局部改', () async {
    final board = LayoutBoard();
    final vm = StudioViewModel(
      config: tempConfig()
        ..update(
          const AppConfig().putLlm(
            const LlmProfile(
              id: '1',
              name: 'A',
              baseUrl: 'http://x',
              model: 'm',
            ),
          ),
        ),
      layout: board,
      layoutOnly: true,
      streamChat: (r) => Stream.value(
        '<draft page="全部" copy="新系列" series="丙"></draft>'
        '<edit-layout page="2">[{"op":"set","at":"b2","caption":"new"}]</edit-layout>',
      ),
    );
    for (final n in [1, 2]) {
      if (n > 1) vm.addPage();
      board.replace(
        Layout(
          width: 832,
          height: 1216,
          boxes: [
            LayoutBox(
              left: 0,
              top: 0,
              right: 100 * n,
              bottom: 200,
              name: 'b$n',
              caption: 'old',
            ),
          ],
        ),
      );
    }
    vm.renameSeries(vm.series, '甲');
    vm.openPage(0);
    vm.send('整个系列复制一份,第二页改一下');
    await pumpEventQueue();
    List<String> boxes(String series) => [
      for (final p in vm.pages)
        if (vm.seriesName(p.series) == series)
          for (final b in Layout.fromJson(
            jsonDecode(p.blocks.map((b) => b.text).join())
                as Map<String, dynamic>,
          ).boxes)
            '${b.name} ${b.right} ${b.caption}',
    ];
    expect(boxes('甲'), ['b1 100 old', 'b2 200 old']);
    expect(boxes('丙'), ['b1 100 old', 'b2 200 new']);
    expect(vm.messages.last.toolSummary, contains('第 1、2 页复制到了「丙」'));
  });

  test('副聊天也能挪页;系统提示里教了怎么写', () async {
    var system = '';
    final vm = _studio((r) {
      system = '${r.messages.first['content']}';
      return '<draft page="1-2" move="新系列" series="丙"></draft>';
    });
    _twoSeries(vm);
    final side = SideChat(vm);
    vm.side = side;
    side.send('把前两页单独挪到新系列');
    await pumpEventQueue();
    expect(_layout(vm), {'甲': 'p3 p4 p5', '乙': 'q1 q2', '丙': 'p1 p2'});
    expect(side.messages.last.toolSummary, contains('挪到了「丙」'));
    expect(system, contains('move="新系列"'));
  });

  // 2026-12-27 用户反馈:叫副聊天「copy 08-10 到系列7」,标签露在回复里,一页都没复制。
  test('标签的引号写成中文的、单引号、没写,都认;普通 HTML 和正文里的引号不动', () {
    const want = '<draft page="8-10" copy="系列 7"></draft>';
    for (final raw in [
      want,
      '<draft page=“8-10” copy=“系列 7”></draft>',
      '<draft page=”8-10” copy=「系列 7」></draft>',
      "<draft page='8-10' copy=‘系列 7’></draft>",
      '<draft page=8-10 copy="系列 7"></draft>',
    ]) {
      expect(straightTags(raw), want, reason: raw);
    }
    for (final same in [
      '他说“好”,<b class=“x”>粗</b> a<b=“c”',
      '<draft page="1" name="她说“走” it\'s page=2">【主体】“x”</draft>',
      '<draft replace>“x”</draft>',
    ]) {
      expect(straightTags(same), same);
    }
  });

  test('复制进刚新建的空系列:引号、空格写法不一样也复制得成,空白的第 1 页不留着', () async {
    // 眼前是「甲」;第 3 个系列没起名,只有一张空白页。
    void blank(StudioViewModel vm) {
      _twoSeries(vm);
      vm.addPage(newSeries: true);
      vm.openPage(0);
    }

    const reply = '<draft page=“3-5” copy=“系列3”></draft>\n\n复制好了。';
    final vm = _studio((_) => reply);
    blank(vm);
    final side = SideChat(vm);
    vm.side = side;
    side.send('copy一下当前系列03-05到系列3里面');
    await pumpEventQueue();
    expect(_layout(vm), {
      '甲': 'p1 p2 p3 p4 p5',
      '乙': 'q1 q2',
      '系列 3': 'p3 p4 p5',
    });
    expect(vm.seriesLength, 3);
    expect(vm.finalPrompt, 'p3');
    expect(side.messages.last.text, isNot(contains('“3-5”')));

    // 眼前就停在那张空白页上、从别的系列拿,也一样;一步能撤回。
    final main = _studio(
      (_) => '<draft page="1-2" copy="系列 3" from="甲"></draft>',
    );
    blank(main);
    main.openPage(main.pages.length - 1);
    main.send('拿两页过来');
    await pumpEventQueue();
    expect(_layout(main), {
      '甲': 'p1 p2 p3 p4 p5',
      '乙': 'q1 q2',
      '系列 3': 'p1 p2',
    });
    expect(main.finalPrompt, 'p1');
  });

  group('要新系列却写成了已有的页码', () {
    String pages(String series) =>
        '<draft page="1" name="一" series="$series">【主体】n1</draft>'
        '<draft page="2" name="二">【主体】n2</draft>';

    test('报的系列名对不上、用户说了新系列:另起一个,旧的不动', () async {
      final vm = await _ask(pages('丙'), ask: '开个新系列,先写 2p');
      expect(_layout(vm), {'甲': 'p1 p2 p3 p4 p5', '乙': 'q1 q2', '丙': 'n1 n2'});
      expect(vm.messages.last.toolSummary, contains('另起了一个系列'));
    });

    test('没说新系列,但系列名、页名都换了:也另起', () async {
      void named(StudioViewModel vm) {
        _twoSeries(vm);
        vm.renamePage(0, '旧名');
      }

      final vm = await _ask(pages('丙'), ask: '写一组夜晚的', setUp: named);
      expect(_layout(vm)['丙'], 'n1 n2');
      expect(_layout(vm)['甲'], 'p1 p2 p3 p4 p5');
    });

    test('还是这个系列的名字、或点名要改那几页:照页码写', () async {
      for (final (series, ask) in [('甲', '改成晚上'), ('丙', '第 1 页和第 2 页换成晚上')]) {
        final vm = _studio((_) => pages(series));
        _twoSeries(vm);
        vm.config.update(vm.config.config.copyWith(autoApprove: true));
        vm.send(ask);
        await pumpEventQueue();
        expect(_layout(vm), {'甲': 'n1 n2 p3 p4 p5', '乙': 'q1 q2'});
      }
    });
  });

  group('新成稿的段换了叫法', () {
    const old = '【画面】a\n【角色】b\n【场景】c\n【光影与镜头】d';

    test('场景与光影接过场景、光影与镜头,不留两份', () {
      const next = '【画面】1\n【角色】2\n【互动】3\n【场景与光影】4';
      expect(mergeSections(old, next), next);
      expect(rewritesAllSections(old, next), isTrue);
      // 用户另加的段还在。
      expect(
        mergeSections('$old\n【画风】e', next),
        '【画面】1\n【角色】2\n【场景与光影】4\n【画风】e\n【互动】3',
      );
    });

    test('一整段角色拆成外貌、服装、动作、神态:旧的那段拿掉,放在原来的位置', () {
      const split = '【外貌】1\n【服装】2\n【动作】3\n【神态】4';
      expect(mergeSections(old, split), '【画面】a\n$split\n【场景】c\n【光影与镜头】d');
      expect(
        mergeSections(old, '【角色】\n$split'),
        '【画面】a\n$split\n【场景】c\n【光影与镜头】d',
      );
      expect(
        mergeSections('【画面】a\n【小绿】b\n【小蓝】c', '【小绿·外貌】1\n【小绿·服装】2'),
        '【画面】a\n【小绿·外貌】1\n【小绿·服装】2\n【小蓝】c',
      );
    });

    test('只补一段时旧的照旧留着,不丢没写到的东西', () {
      expect(mergeSections(old, '【动作】x'), '$old\n【动作】x');
      expect(mergeSections(old, '【光影】x'), '$old\n【光影】x');
      expect(mergeSections(old, '【互动】x'), '$old\n【互动】x');
    });

    test('被固定区隔成几栏时,各栏里被接过去的旧段都拿掉', () {
      expect(
        mergeAcross([
          '【画面】a\n【场景】b',
          '\n【光影与镜头】c\n【文字】d',
        ], '【画面】1\n【场景与光影】2\n【文字】3'),
        ['【画面】1\n【场景与光影】2', '\n【文字】3'],
      );
    });

    test('交给出图插件时,一个人的几段并回【角色·名字】', () {
      expect(
        joinPeople('【画面】a\n【小绿·外貌】b\n【小绿·动作】c\n【小蓝·外貌】d\n【互动】e'),
        '【画面】a\n【角色·小绿】b c\n【角色·小蓝】d\n【互动】e',
      );
      expect(joinPeople('【外貌】a\n【服装】b\n【场景】c'), '【角色】a b\n【场景】c');
      expect(joinPeople('【角色·小绿】a'), '【角色·小绿】a');
      expect(joinPeople('plain'), 'plain');
    });
  });

  test('导出系列:一页一段,空白页跳过;带分段的是 Markdown', () {
    final vm = _studio((_) => '');
    vm.renameSeries(vm.series, '甲');
    vm.renamePage(0, '开头');
    vm.setText(0, '【主体】a fox\n〔译〕狐狸\n【光影】dusk');
    vm.addPage();
    vm.addPage();
    vm.setText(0, 'plain');
    expect(
      vm.exportSeries(vm.series),
      '甲\n\n第 1 页 · 开头\na fox\ndusk\n\n第 3 页\nplain',
    );
    expect(
      vm.exportSeries(vm.series, sections: true),
      '# 甲\n\n## 第 1 页 · 开头\n\n**主体**\n\na fox\n\n> 狐狸\n\n**光影**\n\ndusk'
      '\n\n## 第 3 页\n\nplain',
    );
    vm.addPage(newSeries: true);
    expect(vm.exportSeries(vm.series), '');
  });
}

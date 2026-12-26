import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/draft_block.dart';
import 'package:penna/core/harness/draft_plan.dart';
import 'package:penna/ui/features/studio/chat_message.dart';
import 'package:penna/ui/features/studio/chat_message_view.dart';

String _page(int n, {bool first = false}) =>
    '<draft page="${first ? '新系列' : n}" name="第$n景"'
    '${first ? ' series="海边小镇"' : ''}>\n【画面】scene $n, seaside town\n</draft>';

List<AgentDraft> _drafts(String reply) => splitDrafts(reply).drafts;

void main() {
  group('这条回复打算写几页', () {
    final two = _drafts('${_page(1, first: true)}\n${_page(2)}');
    int? plan(String ask, [String prose = '']) =>
        plannedPages(two, ask: ask, prose: prose);

    test('用户说的页数、张数;页码和量词不当页数', () {
      expect(plan('开个新系列,先写 20p'), 20);
      expect(plan('写二十页海边的日常'), 20);
      expect(plan('把第 3 到 12 页重写一遍'), 10);
      expect(plan('来 8 张不同场景的图'), 8);
      expect(plan('把第 5 页改成晚上'), isNull);
      expect(plan('房间里有两张床'), isNull);
      expect(plan('给两个人各写一套'), isNull);
    });

    test('Agent 说的比用户说的准,标签上写的最准;比已经写的还少就不算', () {
      expect(plan('写 20 页', '先写前 10 页给主人看'), 10);
      expect(
        plannedPages(
          _drafts(
            '<draft page="新" total="6">\na\n</draft>\n<draft page="新">\nb',
          ),
          ask: '写 20 页',
        ),
        6,
      );
      expect(plannedPages([...two, ...two], ask: '写 3 页'), isNull);
    });
  });

  test('按前面几页的快慢估还要多久;半路才看到就从回复开始算', () {
    final t0 = DateTime(2026, 12, 26, 14, 30);
    DateTime at(int s) => t0.add(Duration(seconds: s));
    final pace = WritePace()..see(0, at(4), since: t0);
    expect(pace.left(20, at(10)), isNull);
    pace.see(1, at(14), since: t0);
    expect(pace.left(5, at(14)), const Duration(seconds: 40));
    // 这一页写得比平均慢,也不会倒数到零。
    expect(pace.left(5, at(200)), const Duration(seconds: 4));

    final late = WritePace()..see(4, at(40), since: t0);
    expect(late.left(8, at(40)), const Duration(seconds: 40));
    expect(late.left(4, at(40)), isNull);
  });

  Widget view(
    String text, {
    bool streaming = false,
    List<AgentDraft>? adopted,
    List<AgentDraft>? generated,
    double width = 520,
  }) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: width,
          child: ChatMessageView(
            message: ChatMessage(
              text: text,
              fromUser: false,
              time: DateTime.now().subtract(const Duration(seconds: 30)),
              took: streaming ? null : const Duration(seconds: 90),
            ),
            streaming: streaming,
            ask: '先写 5 页',
            draftStatus: (_) => DraftStatus.ready,
            onAdoptDraft: (_) {},
            onAdoptDrafts: (d) => adopted?.addAll(d),
            onGenerate: (_) {},
            onGenerateDrafts: (d) => generated?.addAll(d),
          ),
        ),
      ),
    ),
  );

  testWidgets('一次写好几页:收在一个盒子里,点一格看内容,再点收起;全部放、系列出图', (tester) async {
    final adopted = <AgentDraft>[], generated = <AgentDraft>[];
    await tester.pumpWidget(
      view(
        [for (var i = 1; i <= 5; i++) _page(i, first: i == 1)].join('\n'),
        adopted: adopted,
        generated: generated,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第3景'), findsOneWidget);
    expect(find.textContaining('scene 3'), findsNothing);

    await tester.tap(find.text('第3景'));
    await tester.pumpAndSettle();
    expect(find.textContaining('scene 3', findRichText: true), findsWidgets);
    expect(find.text('放到成稿'), findsOneWidget);
    await tester.tap(find.text('第3景'));
    await tester.pumpAndSettle();
    expect(find.text('放到成稿'), findsNothing);

    await tester.tap(find.text('全部放到成稿'));
    await tester.tap(find.text('系列出图'));
    expect(adopted.length, 5);
    expect(generated.length, 5);

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('第3景'), findsNothing);
  });

  testWidgets('正在写:没写到的留空格子,有进度和大约几点写完;只写一页的还是一张卡片', (tester) async {
    final half =
        '${_page(1, first: true)}\n${_page(2)}\n<draft page="3" name="第3景">\n【画面】scene';
    await tester.pumpWidget(view(half, streaming: true, width: 330));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2 / 5 页'), findsOneWidget);
    expect(find.textContaining('后写完'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(
            find.ancestor(
              of: find.text('系列出图'),
              matching: find.byType(TextButton),
            ),
          )
          .onPressed,
      isNull,
    );

    await tester.pumpWidget(view(_page(2)));
    await tester.pumpAndSettle();
    expect(find.textContaining('新成稿 · 第 2 页'), findsOneWidget);
    expect(find.text('系列出图'), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/draft_block.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/features/studio/chat_message_view.dart';
import 'package:penna/ui/features/studio/markdown_text.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _llm = LlmProfile(
  id: 'a',
  name: '测试模型',
  baseUrl: 'http://localhost/v1',
  model: 'm',
);

const _view =
    '整份给你。\n'
    '<show-prompt name="床边闲坐">\n'
    '【画面】An anime illustration of a girl sitting on a bed.\n'
    '〔译〕一张女孩坐在床边的插画。\n'
    '【光影】Soft window light.\n'
    '</show-prompt>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('只给你看的提示词', () {
    test('和成稿写法一样拆开,拆完剩下的话里不认成稿', () {
      final shown = splitDrafts(_view, tag: showPromptTag);
      expect(shown.prose, '整份给你。');
      expect(shown.drafts.single.name, '床边闲坐');
      expect(shown.drafts.single.complete, isTrue);
      expect(shown.drafts.single.sections.map((s) => s.label), ['画面', '光影']);
      expect(shown.drafts.single.sections.first.zh, '一张女孩坐在床边的插画。');
      expect(splitDrafts(shown.prose).drafts, isEmpty);
      // 流式时开始标签只到一半先不显示。
      expect(splitDrafts('好的<show-pr', tag: showPromptTag).prose, '好的');
      // 成稿标签不被当成它。
      expect(
        splitDrafts('<draft>【a】x</draft>', tag: showPromptTag).drafts,
        isEmpty,
      );
    });

    test('认得出只要看、别写进成稿的说法', () {
      for (final ask in ['发一份给我', '操你妈逼不要写进去 单独发给我', '贴出来看看', '别动成稿,给我看看']) {
        expect(wantsShowOnly(ask), isTrue, reason: ask);
      }
      for (final ask in ['给小绿画一张在厨房做饭的图', '不要改发型', '写进成稿', '把光影改暖一点']) {
        expect(wantsShowOnly(ask), isFalse, reason: ask);
      }
    });

    test('用户说了单独发,回复里的成稿也不自动放进去;平常照放', () async {
      Future<String> run(String ask) async {
        final vm = StudioViewModel(
          config: tempConfig()..update(const AppConfig().putLlm(_llm)),
          streamChat: (_) => Stream.value('<draft>【画面】a girl on a bed</draft>'),
        );
        vm.send(ask);
        await pumpEventQueue();
        return vm.body;
      }

      expect(await run('单独发给我'), isEmpty);
      expect(await run('写一张床边的图,直接写'), contains('a girl on a bed'));
    });
  });

  group('正文排版', () {
    test('切出代码块和表格,没写完的代码块也算', () {
      final blocks = proseBlocks(
        '看这个:\n```json\n{"a": 1}\n```\n'
        '| 方案 | 区别 |\n|---|:--:|\n| A | 逆光 |\n| B | 顺光 |\n'
        '就这些\n```text\n半截',
      );
      expect(blocks.map((b) => b.kind), [
        ProseKind.text,
        ProseKind.code,
        ProseKind.table,
        ProseKind.text,
        ProseKind.code,
      ]);
      expect(blocks[1].lang, 'json');
      expect(blocks[1].text, '{"a": 1}');
      expect(blocks[2].text.split('\n'), hasLength(3));
      expect(blocks[4].text, '半截');
      expect(tableCells('| A | 逆光<br>侧脸 |'), ['A', '逆光\n侧脸']);
      // 单独一行带竖线的话不算表格。
      expect(proseBlocks('a | b').single.kind, ProseKind.text);
    });

    testWidgets('要点换行后对齐;几行连着选中,复制出来一行还是一行', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              child: RichProse(
                '## 结论\n\n- **服装:**一二三四五六七八九十一二三四五六七八九十\n- 第二条\n  1. 小点',
                style: TextStyle(fontSize: 14),
              ),
            ),
          ),
        ),
      );
      final first = tester.getRect(find.textContaining('服装'));
      final second = tester.getRect(find.text('第二条'));
      expect(first.left, second.left);
      expect(first.height, greaterThan(second.height));
      expect(tester.getRect(find.text('小点')).left, greaterThan(second.left));

      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final area = tester.state<SelectionAreaState>(find.byType(SelectionArea));
      await tester.pumpAndSettle();
      area.selectableRegion.selectAll();
      await tester.pumpAndSettle();
      area.selectableRegion.contextMenuButtonItems
          .firstWhere((i) => i.type == ContextMenuButtonType.copy)
          .onPressed!();
      expect(copied.single, '结论\n服装:一二三四五六七八九十一二三四五六七八九十\n第二条\n小点');
      await tester.pumpAndSettle();
    });

    testWidgets('回复里画成提示词卡片、代码块和表格', (tester) async {
      final reply = ChatMessage(
        text:
            '$_view\n两种写法:\n| 版本 | 光线 |\n|---|---|\n| A | 逆光 |\n'
            '```json\n{"steps": 30}\n```',
        fromUser: false,
        time: DateTime(2026, 12, 7),
      );
      AgentDraft? adopted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChatMessageView(
                message: reply,
                onAdoptDraft: (d) => adopted = d,
                draftStatus: (_) => DraftStatus.ready,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('提示词 · 床边闲坐'), findsOneWidget);
      expect(find.text('画面'), findsOneWidget);
      expect(find.byTooltip('复制这一段'), findsNWidgets(2));
      expect(find.text('json'), findsOneWidget);
      // 表格一行一张小卡:左边第一列,右边「列名 内容」。
      expect(find.text('A'), findsOneWidget);
      expect(find.text('光线'), findsOneWidget);
      expect(find.text('逆光'), findsOneWidget);
      expect(find.text('版本'), findsNothing);
      // 正文里不再出现标签和表格的竖线。
      expect(find.textContaining('show-prompt'), findsNothing);
      expect(find.textContaining('|---'), findsNothing);
      await tester.tap(find.text('放到成稿'));
      expect(adopted?.name, '床边闲坐');
    });

    testWidgets('给程序看的查询标签不露在正文里,写到一半也不露', (tester) async {
      for (final text in [
        '我先看看原文。<read-parts page="2">满月, 凛的角色卡</read-parts>',
        '我先看看原文。<read-parts>满',
        '我先看看原文。<read-series>女仆六景</read-series>',
        '我先看看原文。<web-search>海边</web-search>',
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatMessageView(
                message: ChatMessage(
                  text: text,
                  fromUser: false,
                  time: DateTime(2026, 12, 26),
                ),
                onAdoptDraft: (_) {},
                draftStatus: (_) => DraftStatus.ready,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('我先看看原文。'), findsWidgets);
        expect(find.textContaining('<read'), findsNothing, reason: text);
        expect(find.textContaining('满'), findsNothing, reason: text);
      }
    });
  });
}

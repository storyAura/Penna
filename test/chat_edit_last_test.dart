import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/core/widgets.dart';
import 'package:penna/ui/features/studio/chat_message_view.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';
import 'package:penna/ui/shell.dart';

import 'fixtures.dart';

const _llm = LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm');

void main() {
  testWidgets('思考默认收着;「修改上一条」把最后那条用户消息换成输入框,改好重发', (tester) async {
    final config = tempConfig()..update(const AppConfig(llms: [_llm]));
    final seen = <LlmRequest>[];
    final vm = StudioViewModel(
      config: config,
      streamChat: (req) {
        seen.add(req);
        return Stream.value('改好了');
      },
      messages: [
        ChatMessage(fromUser: true, text: '画一只猫', time: DateTime(2026)),
        ChatMessage(
          fromUser: false,
          text: '好的',
          thinking: '先想想猫的姿势',
          time: DateTime(2026),
        ),
      ],
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(vm.dispose);
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: vm,
            builder: (_, _) => ChatPane(
              vm: vm,
              config: config,
              input: input,
              inputFocus: focus,
              onQuickAction: (_) {},
              onOpenSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('思考过程'), findsOneWidget);
    expect(find.text('先想想猫的姿势'), findsNothing);

    await tester.tap(find.widgetWithText(PennaButton, '修改上一条'));
    await tester.pumpAndSettle();
    final box = find.widgetWithText(TextField, '画一只猫');
    expect(box, findsOneWidget);
    await tester.enterText(box, '画一只橘猫');
    await tester.tap(find.widgetWithText(PennaButton, '发送'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(seen, hasLength(1));
    expect(vm.messages.map((m) => m.text), ['画一只橘猫', '改好了']);
  });

  testWidgets('切换对话不会把原来的编辑框和未发送内容带到另一条消息', (tester) async {
    Map<String, dynamic> ask(String text) =>
        ChatMessage(fromUser: true, text: text, time: DateTime(2026)).toJson();
    final vm =
        StudioViewModel(
          config: tempConfig(),
          streamChat: (_) => const Stream.empty(),
        )..restore({
          'chatId': 'a',
          'messages': [ask('猫')],
          'chats': [
            {
              'id': 'b',
              'messages': [ask('狗')],
            },
          ],
        });
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(vm.dispose);
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: vm,
            builder: (_, _) => ChatPane(
              vm: vm,
              config: vm.config,
              input: input,
              inputFocus: focus,
              onQuickAction: (_) {},
              onOpenSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑并重新发送'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '猫'), '一只橘猫');
    expect(vm.openChat('b'), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('一只橘猫'), findsNothing);
    await tester.tap(find.byTooltip('编辑并重新发送'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '狗'), findsOneWidget);
  });

  testWidgets('副聊天往上翻着看时,最新的回复变长不把看着的内容顶走', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = tempConfig()..update(const AppConfig(llms: [_llm]));
    final live = StreamController<String>();
    var asked = 0;
    final vm = StudioViewModel(
      config: config,
      streamChat: (_) =>
          ++asked <= 12 ? Stream.value('回答 $asked') : live.stream,
    );
    final side = SideChat(vm);
    vm.side = side;
    addTearDown(() async {
      vm.dispose();
      await live.close();
    });
    for (var i = 1; i <= 12; i++) {
      expect(side.send('第 $i 问'), isNull);
      await tester.runAsync(pumpEventQueue);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(vm: vm, config: config, skills: tempSkills()),
      ),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(StudioPage),
        matching: find.widgetWithText(PennaButton, '副聊天'),
      ),
    );
    await tester.pumpAndSettle();
    expect(side.send('再问一句'), isNull);
    await tester.pump();
    live.add('开始写');
    await tester.pump();
    // 往上拖,停在中间某条上。
    final list = find.byWidgetPredicate((w) => w is ListView && w.reverse);
    await tester.drag(list, const Offset(0, 500));
    await tester.pumpAndSettle();
    bool isAsk(Widget w) =>
        w is SelectableText && (w.data?.startsWith('第 ') ?? false);
    final shown = tester.widget<SelectableText>(
      find
          .descendant(of: list, matching: find.byWidgetPredicate(isAsk))
          .hitTestable()
          .first,
    );
    final reading = find.descendant(
      of: list,
      matching: find.byWidgetPredicate(
        (w) => isAsk(w) && w is SelectableText && w.data == shown.data,
      ),
    );
    final before = tester.getTopLeft(reading).dy;
    for (var n = 0; n < 10; n++) {
      live.add('\n又写了一行 $n');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(reading).dy, closeTo(before, 1));
  });

  testWidgets('回复写着时前面的消息不重建,说完再照常重建', (tester) async {
    final config = tempConfig()..update(const AppConfig(llms: [_llm]));
    final live = StreamController<String>();
    var asked = 0;
    final vm = StudioViewModel(
      config: config,
      // 说完后还会来要点子,那时给空的。
      streamChat: (_) => asked++ == 0 ? live.stream : const Stream.empty(),
      messages: [
        ChatMessage(fromUser: true, text: '画一只猫', time: DateTime(2026)),
        ChatMessage(fromUser: false, text: '好的', time: DateTime(2026)),
      ],
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: vm,
            builder: (_, _) => ChatPane(
              vm: vm,
              config: config,
              input: input,
              inputFocus: focus,
              onQuickAction: (_) {},
              onOpenSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ChatMessageView first() =>
        tester.widget<ChatMessageView>(find.byType(ChatMessageView).first);
    expect(vm.send('再画一只'), isNull);
    await tester.pump();
    live.add('写');
    await tester.pump();
    final before = first();
    live.add('着');
    await tester.pump();
    expect(identical(first(), before), isTrue);
    unawaited(live.close());
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(vm.isStreaming, isFalse);
    expect(identical(first(), before), isFalse);
  });
}

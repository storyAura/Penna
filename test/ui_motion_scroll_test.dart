import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/scroll_strip.dart';
import 'package:penna/ui/core/smooth_scroll.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/l10n/l10n.dart';
import 'package:penna/ui/features/layout/layout_camera.dart';
import 'package:penna/ui/features/characters/characters_page.dart';
import 'package:penna/ui/features/studio/chat_message_view.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/chat_tabs.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';
import 'package:penna/ui/shell.dart';

import 'fixtures.dart';

Future<ScrollController> _strip(
  WidgetTester tester,
  ScrollController parent,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          controller: parent,
          children: [
            ScrollStrip(
              visible: 2,
              children: List.generate(
                10,
                (_) => const SizedBox(width: 100, height: 32),
              ),
            ),
            const SizedBox(height: 1500),
          ],
        ),
      ),
    ),
  );
  return _stripScroll(tester);
}

/// 能滚的那一层(另一层是量尺寸用的,没有 controller)。
final _scrolling = find.byWidgetPredicate(
  (w) => w is SingleChildScrollView && w.controller != null,
);

ScrollController _stripScroll(WidgetTester tester) => tester
    .widgetList<SingleChildScrollView>(
      find.descendant(
        of: find.byType(ScrollStrip),
        matching: find.byType(SingleChildScrollView),
      ),
    )
    .firstWhere((w) => w.controller != null)
    .controller!;

void main() {
  testWidgets('横向条只为显示出来的按钮提供一次键盘焦点', (tester) async {
    final visited = <int>[];
    var reachedEnd = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('开始'),
              ),
              ScrollStrip(
                visible: 2,
                children: [
                  for (var i = 0; i < 3; i++)
                    TextButton(
                      onPressed: () {},
                      onFocusChange: (focused) {
                        if (focused) visited.add(i);
                      },
                      child: Text('按钮 $i'),
                    ),
                ],
              ),
              TextButton(
                onPressed: () {},
                onFocusChange: (focused) => reachedEnd = focused,
                child: const Text('结束'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && !reachedEnd; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }

    expect(reachedEnd, isTrue);
    expect(visited, [0, 1, 2]);
  });

  testWidgets('横向按钮条的一次水平滚轮只滚一次', (tester) async {
    final parent = ScrollController();
    addTearDown(parent.dispose);
    final strip = await _strip(tester, parent);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(_scrolling),
        scrollDelta: const Offset(100, 0),
      ),
    );
    await tester.pump();

    expect(strip.offset, 100);
    expect(parent.offset, 0);
  });

  testWidgets('按钮条把纵向滚轮转为横滚后,父列表不再重复滚动', (tester) async {
    final parent = ScrollController();
    addTearDown(parent.dispose);
    final strip = await _strip(tester, parent);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(_scrolling),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pump();

    expect(strip.offset, 100);
    expect(parent.offset, 0);
  });

  testWidgets('按钮条已滚到尽头时,纵向滚轮仍能交给父列表', (tester) async {
    final parent = ScrollController();
    addTearDown(parent.dispose);
    final strip = await _strip(tester, parent);
    strip.jumpTo(strip.position.maxScrollExtent);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(_scrolling),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pump();

    expect(strip.offset, strip.position.maxScrollExtent);
    expect(parent.offset, 100);
  });

  testWidgets('对话标签的一次水平滚轮只滚一次', (tester) async {
    final vm =
        StudioViewModel(
          config: tempConfig(),
          streamChat: (_) => const Stream.empty(),
        )..restore({
          'chatId': '0',
          'chats': [
            for (var i = 1; i < 12; i++)
              {
                'id': '$i',
                'messages': [
                  ChatMessage(
                    fromUser: true,
                    text: '第 $i 场对话',
                    time: DateTime(2026, 11, 4),
                  ).toJson(),
                ],
              },
          ],
        });
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 300, child: ChatTabs(vm: vm)),
          ),
        ),
      ),
    );
    final scroll = _stripScroll(tester);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(_scrolling),
        scrollDelta: const Offset(100, 0),
      ),
    );
    await tester.pump();

    expect(scroll.offset, 100);
  });

  testWidgets('恢复靠右的对话时,当前标签在滚动条内可见', (tester) async {
    final vm =
        StudioViewModel(
          config: tempConfig(),
          streamChat: (_) => const Stream.empty(),
        )..restore({
          'chatId': 'z',
          'messages': [
            ChatMessage(
              fromUser: true,
              text: '猫',
              time: DateTime(2026),
            ).toJson(),
          ],
          'chats': [
            for (var i = 0; i < 10; i++)
              {
                'id': '$i',
                'messages': [
                  ChatMessage(
                    fromUser: true,
                    text: '对话$i',
                    time: DateTime(2026),
                  ).toJson(),
                ],
              },
          ],
        });
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ListenableBuilder(
              listenable: vm,
              builder: (_, _) => ChatTabs(vm: vm),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('猫').hitTestable(), findsOneWidget);
    expect(_stripScroll(tester).position.extentAfter, 0);
    await tester.tap(find.text('对话9'));
    await tester.pumpAndSettle();
    expect(vm.chatId, '9');
    await tester.tap(find.byTooltip('关掉这个标签(历史里还在)').hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.text('猫'), findsNothing);
    expect(vm.pastChats.any((c) => c.id == 'z'), isTrue);
  });

  testWidgets('减少动画时滚轮立即到位', (tester) async {
    final scroll = SmoothScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: ListView(
          controller: scroll,
          children: const [SizedBox(height: 2000)],
        ),
      ),
    );

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(ListView)),
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.pump();

    expect(scroll.offset, 120);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('普通滚轮仍平滑移动,连续滚动累加到目标', (tester) async {
    final scroll = SmoothScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: scroll,
          children: const [SizedBox(height: 2000)],
        ),
      ),
    );
    final at = tester.getCenter(find.byType(ListView));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(scroll.offset, greaterThan(0));
    expect(scroll.offset, lessThan(120));

    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)),
    );
    await tester.pumpAndSettle();

    expect(scroll.offset, 240);
  });

  testWidgets('同帧反向滚轮抵消后不会继续向原方向滚动', (tester) async {
    final scroll = SmoothScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: scroll,
          children: const [SizedBox(height: 2000)],
        ),
      ),
    );
    scroll.jumpTo(500);
    final at = tester.getCenter(find.byType(ListView));
    for (final delta in [120.0, -120.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: at, scrollDelta: Offset(0, delta)),
      );
    }
    await tester.pumpAndSettle();
    expect(scroll.offset, 500);
  });

  testWidgets('拖动或跳转打断滚轮动画后不再沿用旧目标', (tester) async {
    final scroll = SmoothScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: scroll,
          children: const [SizedBox(height: 2000)],
        ),
      ),
    );
    scroll.jumpTo(500);
    scroll.position.pointerScroll(120);
    scroll.jumpTo(800);
    scroll.position.pointerScroll(40);
    await tester.pumpAndSettle();
    expect(scroll.offset, 840);
  });

  testWidgets('连续滚向同一边界沿用当前动画', (tester) async {
    final scroll = SmoothScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: scroll,
          children: const [SizedBox(height: 2000)],
        ),
      ),
    );
    final end = scroll.position.maxScrollExtent;
    scroll.jumpTo(end - 100);
    scroll.position.pointerScroll(200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    scroll.position.pointerScroll(200);
    await tester.pump(const Duration(milliseconds: 165));
    expect(scroll.offset, end);
    expect(scroll.position.isScrollingNotifier.value, isFalse);
  });

  testWidgets('等待回复的打字点随减少动画设置停止和恢复', (tester) async {
    Future<void> show(bool reduce) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: const TypingDots(),
        ),
      ),
    );
    await show(false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await show(true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, 0);
    expect(find.byType(TypingDots), findsOneWidget);
    await show(false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
  });

  testWidgets('跳点不会推动或重建等候时间,后台计时暂停', (tester) async {
    final since = DateTime.now();
    Future<void> show(bool visible) => tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: visible,
          child: TypingDots(since: since),
        ),
      ),
    );
    await show(true);
    final clock = find.descendant(
      of: find.byType(Elapsed),
      matching: find.byType(Text),
    );
    final labels = {tester.widget<Text>(clock)};
    final positions = {tester.getTopLeft(clock)};
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      labels.add(tester.widget<Text>(clock));
      positions.add(tester.getTopLeft(clock));
    }
    expect((labels.length, positions.length), (1, 1));
    await show(false);
    final hiddenLabel = tester.widget<Text>(clock);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Text>(clock), same(hiddenLabel));
    await show(true);
    final visibleLabel = tester.widget<Text>(clock);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(clock), isNot(same(visibleLabel)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('切页暂停后台打字动画,返回时恢复', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = tempConfig()
      ..update(
        const AppConfig().putLlm(
          const LlmProfile(
            id: 'a',
            name: '测试模型',
            baseUrl: 'http://localhost/v1',
            model: 'm',
          ),
        ),
      );
    final reply = StreamController<String>();
    final vm = StudioViewModel(config: config, streamChat: (_) => reply.stream);
    addTearDown(() async {
      vm.dispose();
      await reply.close();
    });
    expect(vm.send('等待回复'), isNull);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(vm: vm, config: config, skills: tempSkills()),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.tap(find.byTooltip('设置'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(vm.isStreaming, isTrue);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.tap(find.byTooltip('工作台'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(vm.isStreaming, isTrue);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
  });

  testWidgets('回复与向上翻阅落在同一帧时保留阅读位置', (tester) async {
    final config = tempConfig()
      ..update(
        const AppConfig(
          llms: [
            LlmProfile(
              id: 'a',
              name: 'A',
              baseUrl: 'http://localhost/v1',
              model: 'm',
            ),
          ],
        ),
      );
    final reply = StreamController<String>();
    final vm = StudioViewModel(
      config: config,
      streamChat: (_) => reply.stream,
      messages: [
        for (var i = 0; i < 15; i++)
          ChatMessage(fromUser: true, text: '第 $i 条', time: DateTime(2026)),
      ],
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    addTearDown(() async {
      vm.dispose();
      await reply.close();
    });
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
    final scroll = tester
        .widget<ListView>(
          find.byWidgetPredicate(
            (w) => w is ListView && w.controller is SmoothScrollController,
          ),
        )
        .controller!;
    expect(vm.send('下一条'), isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(scroll.position.extentAfter, lessThan(1));
    reply.add('开始回复');
    await tester.idle();
    final reading = scroll.offset - 240;
    scroll.jumpTo(reading);
    await tester.pump();
    expect(scroll.offset, reading);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byTooltip('回到底部'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, lessThan(1));
  });

  testWidgets('回复写着时滚轮往上一拨就停在那里,后面的字不把人拉回底部', (tester) async {
    final config = tempConfig()
      ..update(
        const AppConfig(
          llms: [
            LlmProfile(
              id: 'a',
              name: 'A',
              baseUrl: 'http://localhost/v1',
              model: 'm',
            ),
          ],
        ),
      );
    final reply = StreamController<String>();
    final vm = StudioViewModel(
      config: config,
      streamChat: (_) => reply.stream,
      messages: [
        for (var i = 0; i < 15; i++)
          ChatMessage(fromUser: true, text: '第 $i 条', time: DateTime(2026)),
      ],
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    addTearDown(() async {
      vm.dispose();
      await reply.close();
    });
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
    final scroll = tester
        .widget<ListView>(
          find.byWidgetPredicate(
            (w) => w is ListView && w.controller is SmoothScrollController,
          ),
        )
        .controller!;
    expect(vm.send('下一条'), isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(scroll.position.extentAfter, lessThan(1));
    reply.add('开始回复');
    await tester.pump();
    final at = tester.getCenter(find.byType(ListView));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, -300)),
    );
    // 滚轮动画第一帧还没挪动时,又来了好几段字。
    for (var n = 0; n < 6; n++) {
      reply.add('\n又写了一行 $n');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, greaterThan(200));
  });

  testWidgets('模型思考时往上翻,想完收起思考也不把人拉到底', (tester) async {
    final config = tempConfig()
      ..update(
        const AppConfig(
          llms: [
            LlmProfile(
              id: 'a',
              name: 'A',
              baseUrl: 'http://localhost/v1',
              model: 'm',
            ),
          ],
        ),
      );
    final reply = StreamController<String>();
    final vm = StudioViewModel(
      config: config,
      streamChat: (_) => reply.stream,
      messages: [
        for (var i = 0; i < 15; i++)
          ChatMessage(fromUser: true, text: '第 $i 条', time: DateTime(2026)),
      ],
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    addTearDown(() async {
      vm.dispose();
      await reply.close();
    });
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
    final scroll = tester
        .widget<ListView>(
          find.byWidgetPredicate(
            (w) => w is ListView && w.controller is SmoothScrollController,
          ),
        )
        .controller!;
    expect(vm.send('下一条'), isNull);
    await tester.pump();
    reply.add('<think>');
    for (var n = 0; n < 60; n++) {
      reply.add('\n想了一行 $n');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.position.extentAfter, lessThan(1));
    final at = tester.getCenter(find.byType(ListView));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, -300)),
    );
    // 滚轮是平滑滚动,多走几帧等它停下。
    for (var n = 0; n < 60; n++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final before = scroll.offset;
    for (var n = 0; n < 6; n++) {
      reply.add('\n又想了一行 $n');
      await tester.pump(const Duration(milliseconds: 16));
    }
    reply.add('</think>开始回复');
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.offset, closeTo(before, 1));
    expect(scroll.position.extentAfter, greaterThan(200));
  });

  testWidgets('短窗口能滚到设置最后一项,切页不重建后台角色库', (tester) async {
    tester.view.physicalSize = const Size(960, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(vm: vm, config: vm.config, skills: tempSkills()),
      ),
    );
    await tester.pumpAndSettle();
    final characters = tester.widget<CharactersPage>(
      find.byType(CharactersPage),
    );
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CharactersPage>(find.byType(CharactersPage)),
      same(characters),
    );
    await tester.ensureVisible(find.text('软件设置'));
    await tester.pumpAndSettle();
    expect(find.text('软件设置').hitTestable(), findsOneWidget);
    expect(find.text('教程').hitTestable(), findsOneWidget);
    expect(find.byTooltip('设置').hitTestable(), findsOneWidget);
  });

  testWidgets('英文窄窗口下 API 卡片、各工作区和 3D 画布都能排版', (tester) async {
    tester.view.physicalSize = const Size(960, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final language = currentLanguage;
    useLanguage('en');
    addTearDown(() => useLanguage(language));
    final vm = StudioViewModel(
      config: tempConfig()
        ..update(
          const AppConfig(
            llms: [
              LlmProfile(
                id: 'a',
                name: 'Local',
                baseUrl: 'http://localhost',
                model: 'm',
              ),
            ],
          ),
        ),
      streamChat: (_) => const Stream.empty(),
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(vm: vm, config: vm.config, skills: tempSkills()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('区域控制工作台')));
    await tester.pumpAndSettle();
    final button = find.byTooltip(tr('3D 视图'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(CameraPanel), findsOneWidget);
  });

  testWidgets('减少动画时切换页面和导航选中态立即完成', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: AppShell(vm: vm, config: vm.config, skills: tempSkills()),
      ),
    );

    await tester.tap(find.byTooltip('设置'));
    await tester.pump();

    expect(tester.binding.transientCallbackCount, 0);
  });
}

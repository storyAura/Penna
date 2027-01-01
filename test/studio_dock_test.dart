import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:fl_panel/model.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/ui/core/pane_splitter.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/prompt_pane.dart';
import 'package:penna/ui/features/studio/studio_layout.dart';
import 'package:penna/ui/features/studio/studio_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'package:penna/core/harness/comfyui.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/ui/features/studio/side_chat.dart';

import 'fixtures.dart';

Finder key(String id) => find.byKey(Key(id));
Finder grip(String panel) => key('dock-title-$panel');
Finder rail(String panel) => key('dock-rail-$panel');
Finder get chat => find.byType(ChatPane);
Finder get draft => find.byType(PromptPane);

Future<StudioViewModel> _open(
  WidgetTester tester, {
  Stream<String>? reply,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1460, 960);
  addTearDown(tester.view.reset);
  final config = tempConfig()
    ..update(
      const AppConfig().putLlm(
        const LlmProfile(
          id: 'a',
          name: 'test',
          baseUrl: 'http://localhost/v1',
          model: 'm',
        ),
      ),
    );
  final vm = StudioViewModel(
    config: config,
    streamChat: (_) => reply ?? const Stream.empty(),
  );
  vm.side = SideChat(vm);
  addTearDown(vm.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: pennaTheme(),
      home: Scaffold(
        body: StudioPage(
          vm: vm,
          config: config,
          archive: ArchiveStore(),
          onOpenSettings: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return vm;
}

Future<TestGesture> _drag(WidgetTester tester, Finder f, Offset to) async {
  final from = tester.getCenter(f);
  final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await drag.moveTo(Offset.lerp(from, to, .5)!);
  await tester.pump();
  await drag.moveTo(to);
  await tester.pump();
  return drag;
}

Future<Rect> _drop(WidgetTester tester, Finder f, Offset to) async {
  final d = await _drag(tester, f, to);
  final preview = tester.getRect(key('dock-preview'));
  await d.up();
  await tester.pumpAndSettle();
  expect(key('dock-preview'), findsNothing);
  return preview.inflate(2);
}

void main() {
  test('四个方向插入、窄窗拒绝过度分栏、无效存档不丢主面板', () {
    final root = StudioLayout.initial();
    final layout = StudioLayout.solver.layout(
      root,
      const PanelRect(0, 0, 1600, 900),
    );
    final rect = layout.rectOf('draft')!;
    for (final (x, y, axis, before) in [
      (38.0, 450.0, PanelAxis.horizontal, true),
      (rect.width - 38, 450.0, PanelAxis.horizontal, false),
      (400.0, 38.0, PanelAxis.vertical, true),
      (400.0, 860.0, PanelAxis.vertical, false),
    ]) {
      final next = StudioLayout.drop(
        root: root,
        layout: layout,
        panel: StudioPanel.queue,
        hit: DockLeafHit('draft', x, y),
      )!;
      final group = next.leafOf('queue')!;
      expect(next.parentOf(group.id)!.axis, axis);
      final list = next.leaves.toList();
      expect(list.indexOf(group) < list.indexOf(next.leafOf('draft')!), before);
    }
    final small = StudioLayout.solver.layout(
      root,
      const PanelRect(0, 0, 720, 580),
    );
    expect(
      StudioLayout.drop(
        root: root,
        layout: small,
        panel: StudioPanel.queue,
        hit: const DockLeafHit('draft', 50, 290),
      ),
      isNull,
    );
    final store = StudioLayoutStore(tempConfig().dir);
    store.file.writeAsStringSync('{broken');
    expect(store.read().tabs.map((tab) => tab.id), ['draft', 'chat']);
    store.write(SinglePanel(id: 'only', tab: StudioPanel.queue.tab));
    expect(store.read().tabs.map((tab) => tab.id), ['draft', 'chat']);
  });
  testWidgets('拖侧栏、合组、重排和取消后保留主副聊天与输入', (tester) async {
    final vm = await _open(tester);
    final state = tester.state(chat);
    final input = tester.widget<ChatPane>(chat).input;
    input.text = 'pending';
    await tester.tap(find.text('副聊天'));
    await tester.pumpAndSettle();
    final side = find
        .descendant(of: chat, matching: find.byType(EditableText))
        .first;
    final second = tester.widget<EditableText>(side).controller;
    expect(second, isNot(same(input)));
    second.text = 'side pending';
    await _drop(tester, rail('queue'), tester.getCenter(draft));
    final store = StudioLayoutStore(vm.config.dir);
    expect(store.read().leafOf('draft')!.tabs.length, 2);
    await _drop(
      tester,
      grip('queue'),
      tester.getTopLeft(grip('draft')) + const Offset(4, 8),
    );
    expect(store.read().leafOf('draft')!.tabs.first.id, 'queue');
    final saved = store.file.readAsStringSync();
    final drag = await _drag(tester, grip('chat'), const Offset(140, 390));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await drag.up();
    await tester.pumpAndSettle();
    expect(store.file.readAsStringSync(), saved);
    tester.view.physicalSize = const Size(720, 670);
    await tester.pumpAndSettle();
    expect(find.byType(PaneSplitter), findsNothing);
    tester.view.physicalSize = const Size(1460, 960);
    await tester.pumpAndSettle();
    expect(store.file.readAsStringSync(), saved);
    expect(tester.state(chat), same(state));
    expect(input.text, 'pending');
    expect(second.text, 'side pending');
    expect(tester.widget<EditableText>(side).controller, same(second));
    await tester.tap(grip('chat'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认布局'));
    await tester.pumpAndSettle();
    expect(store.read().tabs.map((t) => t.id), ['draft', 'chat']);
    expect(tester.state(chat), same(state));
  });

  testWidgets('分隔比例落盘，回复途中从右栏拖入历史不重建对话', (tester) async {
    final reply = StreamController<String>.broadcast();
    addTearDown(reply.close);
    final vm = await _open(tester, reply: reply.stream);
    final width = tester.getSize(draft).width;
    await tester.drag(find.byType(PaneSplitter), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(draft).width, greaterThan(width));
    final store = StudioLayoutStore(vm.config.dir);
    expect(
      StudioLayout.solver
          .layout(store.read(), const PanelRect(30, 0, 1396, 960))
          .rectOf('draft')!
          .width,
      closeTo(tester.getSize(draft).width, 1),
    );
    final state = tester.state(chat);
    expect(vm.send('test'), isNull);
    await tester.pump();
    final drag = await _drag(tester, rail('history'), tester.getCenter(draft));
    await drag.up();
    await tester.pump();
    expect(store.read().leafOf('history'), isNotNull);
    expect(vm.isStreaming, isTrue);
    expect(tester.state(chat), same(state));
    vm.stop();
    await tester.pumpAndSettle();
    expect(vm.isStreaming, isFalse);
  });

  testWidgets('拖动出图队列时任务只提交一次，完成后仍可查', (tester) async {
    final vm = await _open(tester);
    final runner = vm.comfy;
    final result = Completer<List<ComfyImage>>();
    var starts = 0;
    runner.backendSnapshot = ([_]) => 'mock';
    runner.laneOf = (_) => 'mock';
    runner.laneName = (_) => 'mock';
    runner.viaPlugin = (prompt, size, settings, {lane = '', onCancel}) {
      starts++;
      return result.future;
    };
    final job = runner.generate('fixture', owner: 'test');
    await tester.pump();
    final id = runner.laneJobFor('test')!.id;
    final drag = await _drag(tester, rail('queue'), const Offset(60, 430));
    await drag.up();
    await tester.pump();
    expect(grip('queue'), findsOneWidget);
    expect(runner.laneJobFor('test')!.id, id);
    expect(runner.runningCount, 1);
    result.complete([]);
    await tester.pump();
    await job;
    expect(starts, 1);
    expect(runner.runningCount, 0);
    expect(runner.jobs.single.id, id);
  });
}

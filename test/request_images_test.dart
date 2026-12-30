import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/maker/maker_board.dart';
import 'package:penna/ui/features/manga/manga_board.dart';
import 'package:penna/ui/features/studio/attachment_view.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

Attachment _image(String name) => Attachment.image(
  name: name,
  mime: 'image/png',
  bytes: File('assets/$name').readAsBytesSync(),
);

StudioViewModel _studio(
  List<LlmRequest> seen, {
  MakerBoard? maker,
  MangaBoard? manga,
  bool layoutOnly = false,
}) {
  final service = tempConfig();
  service.update(
    service.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  final vm = StudioViewModel(
    config: service,
    maker: maker,
    manga: manga,
    layout: layoutOnly ? LayoutBoard() : null,
    layoutOnly: layoutOnly,
    streamChat: (r) {
      seen.add(r);
      return Stream.value('OK');
    },
  );
  addTearDown(vm.dispose);
  return vm;
}

void main() {
  test('主副聊天按实际请求顺序预览，不把回复的预览重新发送或另存', () async {
    final seen = <LlmRequest>[];
    final vm = _studio(seen);
    vm.config.update(vm.config.config.copyWith(onlyTurnImages: false));
    final side = SideChat(vm);
    addTearDown(side.dispose);
    final a = _image('avatar.png'), b = _image('wordmark.png');
    vm.send('A', attachments: [a]);
    await pumpEventQueue();
    vm.send('B', attachments: [b]);
    await pumpEventQueue();
    final reply = vm.messages.last;
    expect(reply.requestImages!.map((x) => x.bytes), [a.bytes, b.bytes]);
    expect(
      reply.requestImages!.first.bytes,
      same(seen.last.images[1]!.first.bytes),
    );
    expect(reply.attachments, isEmpty);
    expect(ChatMessage.fromJson(reply.toJson()).requestImages, isNull);
    side.send('C', attachments: [b]);
    await pumpEventQueue();
    expect(side.messages.last.requestImages!.single.bytes, same(b.bytes));
    expect(seen.last.images.values.single.single.bytes, same(b.bytes));
    await vm.config.flushed();
  });

  test('文档模式的文本文件不计作图片,同图两次保留两个序号', () {
    final a = _image('avatar.png');
    final row = ChatMessage(fromUser: false, text: '', time: DateTime(2026));
    final image = (mime: a.mime!, bytes: a.bytes!);
    final sent = row.withRequestImages(
      LlmRequest(
        baseUrl: '',
        apiKey: '',
        model: 'm',
        messages: const [],
        images: {
          1: [image, (mime: 'text/plain', bytes: a.bytes!)],
          2: [image],
        },
      ),
    );
    expect(sent.requestImages!.map((x) => x.name), ['图片 1.png', '图片 2.png']);
  });

  test('只发本轮：旧图不重传，文字和文件不丢，点选、重答沿用本轮', () async {
    final seen = <LlmRequest>[];
    final vm = _studio(seen);
    final a = _image('avatar.png'), b = _image('wordmark.png');
    // 默认就只发本轮;关掉要存得住。
    expect(AppConfig.fromJson(<String, dynamic>{}).onlyTurnImages, isTrue);
    final off = vm.config.config.copyWith(onlyTurnImages: false);
    expect(AppConfig.fromJson(off.toJson()).onlyTurnImages, isFalse);
    vm.send(
      'A',
      attachments: [
        ...List.filled(23, a),
        const Attachment.text(name: 'a.txt', text: 'NOTE'),
      ],
    );
    await pumpEventQueue();
    vm.send('B', attachments: List.filled(4, b));
    await pumpEventQueue();
    expect(seen.last.images.keys, [3]);
    expect(seen.last.images[3]!, hasLength(4));
    expect(seen.last.messages[1]['content'], contains('NOTE'));
    expect(vm.messages.first.attachments, hasLength(24));
    expect(vm.messages.last.requestImages!, hasLength(4));
    vm.send('继续', followUp: true);
    await pumpEventQueue();
    expect(seen.last.images[3]!, hasLength(4));
    expect(vm.regenerate(), isNull);
    await pumpEventQueue();
    expect(seen.last.images[3]!, hasLength(4));
    vm.send('只发文字');
    await pumpEventQueue();
    expect(seen.last.images, isEmpty);
    expect(vm.messages.last.requestImages, isNull);
    expect(vm.messages.first.text, 'A');
    await vm.config.flushed();
  });

  test('副聊天不借主聊天的图，关掉选项恢复原来的历史发送', () async {
    final seen = <LlmRequest>[];
    final vm = _studio(seen);
    final side = SideChat(vm);
    addTearDown(side.dispose);
    side.send('', attachments: [_image('avatar.png')]);
    await pumpEventQueue();
    side.send('继续', followUp: true);
    await pumpEventQueue();
    expect(seen.last.images.values.single, hasLength(1));
    side.send('新提问');
    await pumpEventQueue();
    expect(seen.last.images, isEmpty);
    expect(seen.last.messages[1]['content'], isNotEmpty);
    vm.config.update(vm.config.config.copyWith(onlyTurnImages: false));
    side.send('恢复');
    await pumpEventQueue();
    expect(seen.last.images.values.single, hasLength(1));
    await vm.config.flushed();
  });

  test('同轮工具回执和点选不切断图片范围，存档恢复不改变边界', () {
    final a = _image('avatar.png');
    ChatMessage message(ChatImageScope scope, {bool tool = false}) =>
        ChatMessage(
          fromUser: true,
          text: '',
          time: DateTime(2026),
          tool: tool,
          imageScope: scope,
          attachments: [a],
        );
    final m = message(ChatImageScope.followUp);
    final restored = ChatMessage.fromJson(m.toJson());
    final history = [
      message(ChatImageScope.history),
      message(ChatImageScope.turn),
      message(ChatImageScope.history, tool: true),
      restored,
    ];
    expect(chatImageHistory(history).map((m) => m.attachments.length), [
      0,
      1,
      1,
      0,
    ]);
    expect(history.first.attachments, hasLength(1));
  });

  test('区域控制、漫画分镜的主副聊天也只发本轮图片', () async {
    for (final manga in [false, true]) {
      final seen = <LlmRequest>[];
      final vm = _studio(
        seen,
        manga: manga ? MangaBoard() : null,
        layoutOnly: !manga,
      );
      final side = SideChat(vm);
      addTearDown(side.dispose);
      vm.send('照这张图', attachments: [_image('avatar.png')]);
      await pumpEventQueue();
      expect(seen.last.images.values.single, hasLength(1));
      vm.send('换个角色');
      await pumpEventQueue();
      expect(seen.last.images, isEmpty);
      side.send('照这张图', attachments: [_image('avatar.png')]);
      await pumpEventQueue();
      expect(seen.last.images.values.single, hasLength(1));
      side.send('换个角色');
      await pumpEventQueue();
      expect(seen.last.images, isEmpty);
      await vm.config.flushed();
    }
  });

  test('角色创作的参考图一直带着,不受「只发本轮图片」管', () async {
    final seen = <LlmRequest>[];
    final vm = _studio(seen, maker: MakerBoard());
    vm.send('照这张图', attachments: [_image('avatar.png')]);
    await pumpEventQueue();
    vm.send('头发改短');
    await pumpEventQueue();
    expect(seen.last.images.values.single, hasLength(1));
    await vm.config.flushed();
  });

  testWidgets('一排放不下时滚轮横着滚', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: RequestImages(
                images: List.filled(20, _image('avatar.png')),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('请求图片 · 20'));
    await t.pumpAndSettle();
    final list = find.byType(ListView);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await t.sendEventToBinding(mouse.hover(t.getCenter(list)));
    await t.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await t.pump();
    expect(t.widget<ListView>(list).controller!.offset, 120);
  });

  testWidgets('从回复打开第二张请求图，再次附到输入区的是这一张', (t) async {
    final seen = <LlmRequest>[];
    final vm = _studio(seen);
    final a = _image('avatar.png'), b = _image('wordmark.png');
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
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
    vm.send('A + B', attachments: [a, b]);
    await t.pumpAndSettle();
    // 平时只有一行字,点开才排出缩略图。
    final second = find.descendant(
      of: find.byType(RequestImages),
      matching: find.text('2'),
    );
    expect(second, findsNothing);
    await t.tap(find.text('请求图片 · 2'));
    await t.pumpAndSettle();
    await t.tap(second);
    await t.pumpAndSettle();
    expect(find.text('图片 2.png'), findsOneWidget);
    await t.tap(find.text('附到输入框'));
    await t.pumpAndSettle();
    final chip = t.widget<AttachmentChip>(find.byType(AttachmentChip));
    expect(chip.attachment.bytes, same(b.bytes));
    expect(seen, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/attachment.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/theme.dart';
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

StudioViewModel _studio(List<LlmRequest> seen) {
  final service = tempConfig();
  service.update(
    service.config.putLlm(
      const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
    ),
  );
  final vm = StudioViewModel(
    config: service,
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
    expect(find.text('请求图片 · 2'), findsOneWidget);
    await t.tap(
      find.descendant(of: find.byType(RequestImages), matching: find.text('2')),
    );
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

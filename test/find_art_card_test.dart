import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/ui/features/studio/chat_art_card.dart';
import 'package:penna/ui/features/studio/chat_message.dart';
import 'package:penna/ui/features/studio/chat_message_view.dart';

// 和 official_art_test 分开:testWidgets 会把整个文件的网络换成一律回 400 的假的。
void main() {
  testWidgets('回复里的 <find-art> 拆掉,开着时画成卡片,点「打开」调回调', (tester) async {
    final reply = ChatMessage(
      fromUser: false,
      text: '点下面的卡片挑一张。<find-art>gawr gura</find-art>',
      time: DateTime(2026),
    );
    Widget view(Future<bool> Function(String)? find) => MaterialApp(
      home: Scaffold(
        body: ChatMessageView(
          message: reply,
          onAdoptDraft: (_) {},
          draftStatus: (_) => DraftStatus.ready,
          onFindArt: find,
        ),
      ),
    );
    await tester.pumpWidget(view(null));
    await tester.pumpAndSettle();
    expect(find.textContaining('find-art'), findsNothing);
    expect(find.byType(FindArtCard), findsNothing);

    final asked = <String>[];
    await tester.pumpWidget(
      view((name) async {
        asked.add(name);
        return true;
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FindArtCard), findsOneWidget);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(asked, ['gawr gura']);
    expect(find.text('再找一次'), findsOneWidget);
  });
}

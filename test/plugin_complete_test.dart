import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/plugins/plugin_host.dart';
import 'package:penna/ui/features/plugins/plugin_complete.dart';

void main() {
  testWidgets('补全:光标前那一截去问,Tab 写入;Enter 要先用 ↑↓ 挑过;Esc 收起', (tester) async {
    final asked = <String>[];
    Future<PluginCompletion?> source(String before, String where) async {
      asked.add('$where:$before');
      if (!before.startsWith('lo')) return null;
      return PluginCompletion.parse({
        'replace': before.length,
        'items': [
          {'text': 'long hair, ', 'label': 'long hair', 'hint': '长发'},
          {'text': 'looking at viewer, ', 'label': 'looking at viewer'},
        ],
      }, before.length);
    }

    final input = TextEditingController();
    final enters = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            // 外面的 onKey(对话框的 Enter 发送)排在补全后面。
            onKeyEvent: (_, e) {
              if (e is KeyDownEvent &&
                  e.logicalKey == LogicalKeyboardKey.enter) {
                enters.add(input.text);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: PluginCompleter(
              controller: input,
              where: 'chat',
              source: source,
              child: TextField(controller: input, maxLines: null),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '1girl, lo');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(asked.last, 'chat:lo', reason: '只问最后一个逗号之后的');
    expect(find.text('long hair'), findsOneWidget);
    expect(find.text('Tab 写入 · ↑↓ 选择 · Esc 收起'), findsOneWidget);

    // 没挑过时 Enter 照常交给外面(发送),不写入。
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(enters, ['1girl, lo']);
    expect(input.text, '1girl, lo');

    // Tab 写入第一项,换掉的是 lo。
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(input.text, '1girl, long hair, ');
    expect(input.selection.baseOffset, input.text.length);
    expect(find.text('long hair'), findsNothing);

    // ↓ 挑第二项后 Enter 写入它。
    input.value = const TextEditingValue(
      text: 'lo',
      selection: TextSelection.collapsed(offset: 2),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(input.text, 'looking at viewer, ');
    expect(enters, hasLength(1));

    // Esc 收起;光标前还是那一截就不再弹。
    input.value = const TextEditingValue(
      text: 'lon',
      selection: TextSelection.collapsed(offset: 3),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('long hair'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('long hair'), findsNothing);
    final before = asked.length;
    input.selection = const TextSelection.collapsed(offset: 3);
    await tester.pump(const Duration(milliseconds: 200));
    expect(asked.length, before);

    // 输入法正在拼字、带 @ 的都不问。
    input.value = const TextEditingValue(
      text: 'lo',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    input.value = const TextEditingValue(
      text: '@lo',
      selection: TextSelection.collapsed(offset: 3),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(asked.length, before);
  });
}

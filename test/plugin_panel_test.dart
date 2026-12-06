import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/plugins/plugin_manifest.dart';
import 'package:penna/ui/features/plugins/plugin_fields.dart';

PluginField _f(
  String key,
  String type, {
  Object? fallback,
  bool toggle = false,
}) => PluginField(
  key: key,
  label: {'zh': key},
  type: type,
  fallback: fallback,
  options: type == 'choice' ? const ['light', 'strong'] : const [],
  toggle: toggle,
);

void main() {
  group('折叠块收起时的那一小行', () {
    String summary(List<PluginField> fields, Map<String, Object?> values) =>
        pluginFoldSummary(
          fields,
          (f) => values[f.key] ?? f.fallback ?? f.empty,
          'zh-Hans',
        );

    test('没改过的不写,整块都是默认值时是空的', () {
      final fields = [
        _f('uc_preset', 'choice', fallback: 'light'),
        _f('uc', 'string', fallback: ''),
        _f('steps', 'number', fallback: 23),
        _f('quality', 'bool', fallback: true),
      ];
      expect(summary(fields, {}), '');
      expect(summary(fields, {'steps': 23.0, 'uc': ''}), '');
    });

    test('文字写头一行,选项写选中的,数字和开关带名字', () {
      final fields = [
        _f('uc_preset', 'choice', fallback: 'light'),
        _f('uc', 'string', fallback: ''),
        _f('steps', 'number', fallback: 23),
        _f('quality', 'bool', fallback: true),
        _f('ref', 'image'),
      ];
      expect(
        summary(fields, {
          'uc_preset': 'strong',
          'uc': '  lowres, bad hands\n\nsketch',
          'steps': 28,
          'quality': false,
          'ref': r'C:\a.png',
        }),
        'strong · lowres, bad hands · steps 28 · quality 关 · ref',
      );
    });

    test('列表写开着的有几个,令牌不写', () {
      final fields = [
        _f('characters', 'list', toggle: true),
        _f('token', 'secret'),
      ];
      expect(
        summary(fields, {
          'characters': [
            {'_id': '1', 'prompt': 'a'},
            {'_id': '2', '_on': false, 'prompt': 'b'},
            {'_id': '3', 'prompt': 'c'},
          ],
          'token': 'pst-secret',
        }),
        'characters 2',
      );
      expect(summary(fields, {'characters': const []}), '');
    });
  });

  testWidgets('那一小行再长,折叠箭头也贴着右边不动', (tester) async {
    Future<double> arrowRight(String summary) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: PluginFoldBox(
                  title: '固定前后缀',
                  summary: summary,
                  children: const [Text('里面')],
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getTopRight(find.byIcon(Icons.expand_more)).dx;
    }

    final short = await arrowRight('a');
    final long = await arrowRight('0.60::artist:ai_dongdong, ' * 20);
    expect(long, short);
    expect(tester.takeException(), isNull);
    expect(find.text('里面'), findsNothing);
    await tester.tap(find.text('固定前后缀'));
    await tester.pumpAndSettle();
    expect(find.text('里面'), findsOneWidget);
  });
}

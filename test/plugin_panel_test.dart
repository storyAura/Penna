import 'dart:convert';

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

  group('选项显示出来的名字(optionLabels)', () {
    PluginManifest manifest(Object? labels) => parseManifest(
      jsonEncode({
        'apiVersion': 1,
        'id': 'demo',
        'name': 'Demo',
        'version': '1.0.0',
        'description': 'd',
        'settings': [
          {
            'key': 'ref_type',
            'label': '参考内容',
            'type': 'choice',
            'options': ['character', 'costume'],
            'optionLabels': ?labels,
          },
        ],
      }),
      pennaVersion: '9.9.9',
    );

    test('按语言显示,没写的语言用 zh,存的还是选项本身', () {
      final f = manifest({
        'zh': ['角色', '服装'],
        'en': ['Character', 'Outfit'],
      }).settings.single;
      expect(f.optionLabelIn('costume', 'en'), 'Outfit');
      expect(f.optionLabelIn('costume', 'zh-Hant'), '服装');
      expect(f.optionLabelIn('旧的值', 'en'), '旧的值');
      expect(pluginFoldSummary([f], (_) => 'costume', 'zh-Hans'), '服装');
    });

    test('没写就显示选项本身;个数对不上的清单不收', () {
      expect(
        manifest(null).settings.single.optionLabelIn('costume', 'en'),
        'costume',
      );
      expect(
        () => manifest({
          'zh': ['角色'],
        }),
        throwsA(anything),
      );
    });
  });

  test('状态:插件分好了几项就照它,没分的按「 · 」拆开', () {
    final plain = PluginStatus.parse({'text': 'Anlas 10,500 · Opus · 这张免费'});
    expect(
      [for (final i in plain.items) i.text],
      ['Anlas 10,500', 'Opus', '这张免费'],
    );
    expect(plain.items.every((i) => i.tone.isEmpty), isTrue);
    final red = PluginStatus.parse({'text': '先填令牌', 'warn': true});
    expect(red.items.single, (text: '先填令牌', tone: 'warn'));
    final toned = PluginStatus.parse({
      'text': 'Anlas 3 · 这张约 20 Anlas',
      'items': [
        {'text': 'Anlas 3'},
        {'text': '这张约 20 Anlas', 'tone': 'warn'},
        {'text': '  '},
      ],
    });
    expect(toned.items, [
      (text: 'Anlas 3', tone: ''),
      (text: '这张约 20 Anlas', tone: 'warn'),
    ]);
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/studio/studio_page.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';
import 'package:penna/ui/shell.dart';

import 'fixtures.dart';

void main() {
  test('档案库的系列能改名、合并、整个删掉,别的分区不动', () {
    final archive = ArchiveStore()
      ..add(text: 'a', category: 'A')
      ..add(text: 'b', category: 'B')
      ..add(text: 'c', category: 'C')
      ..add(text: 'x', category: 'A', kind: archiveLayout);
    archive.recategorize(archivePrompt, {'A', 'B'}, 'AB');
    expect(archive.categoriesOf(archivePrompt).toSet(), {'AB', 'C'});
    expect(archive.countsOf(archivePrompt)['AB'], 2);
    expect(archive.categoriesOf(archiveLayout), ['A']);
    archive.removeCategories(archivePrompt, {'AB'});
    expect(archive.entries.map((e) => e.text), ['x', 'c']);
  });

  group('档案库', () {
    test('整组存盘保持页序、同一时刻的编号唯一,换分类名按原分类一次完成', () async {
      final dir = Directory.systemTemp.createTempSync('penna_archive');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/archive.json');
      final store = ArchiveStore(file);
      final time = DateTime(2026, 1, 1);
      final first = store.add(text: 'old', category: 'B', now: time)!;
      var changes = 0;
      store.addListener(() => changes++);
      final ids = store.addPages(
        [(title: '1', text: 'first'), (title: '2', text: 'second')],
        category: 'A',
        now: time,
      )!;
      expect(changes, 1);
      expect({...ids, first}, hasLength(3));
      expect(store.entries.map((e) => e.id), [...ids, first]);
      expect(
        store.renameCategories(archivePrompt, {'A': 'B', 'B': 'A'}),
        isTrue,
      );
      expect(changes, 2);
      final reopened = ArchiveStore(file);
      await reopened.load();
      expect(reopened.entries.map((e) => (e.text, e.category)), [
        ('first', 'B'),
        ('second', 'B'),
        ('old', 'A'),
      ]);
    });

    test('索引写失败保留原存档与预览,恢复后可重试', () async {
      final dir = Directory.systemTemp.createTempSync('penna_archive');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/archive.json');
      final store = ArchiveStore(file);
      final id = store.add(text: 'old', category: 'A')!;
      expect(store.setImage(id, Uint8List.fromList([1])), isTrue);
      final image = File(store.entries.single.image);
      var changes = 0;
      store.addListener(() => changes++);
      final blocked = Directory('${file.path}.tmp')..createSync();

      expect(store.add(text: 'new'), isNull);
      expect(
        store.addPages([(title: '1', text: 'a'), (title: '2', text: 'b')]),
        isNull,
      );
      expect(store.renameCategories(archivePrompt, {'A': 'B'}), isFalse);
      expect(store.setImage(id, Uint8List.fromList([2])), isFalse);
      expect(store.removeCategories(archivePrompt, {'A'}), isFalse);
      expect(changes, 0);
      expect(store.entries.single.category, 'A');
      expect(image.parent.listSync().map((e) => e.path), [image.path]);
      expect(image.readAsBytesSync(), [1]);
      final reopened = ArchiveStore(file);
      await reopened.load();
      expect(reopened.entries, store.entries);

      blocked.deleteSync();
      expect(store.remove(id), isTrue);
      expect(image.existsSync(), isFalse);
      expect(changes, 1);
    });

    test('旧档案共用预览图时,换图只回收最后一份引用', () async {
      final dir = Directory.systemTemp.createTempSync('penna_shared_preview');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/archive.json');
      final store = ArchiveStore(file);
      final first = store.add(text: 'a')!;
      store.setImage(first, Uint8List.fromList([1]));
      final image = File(store.entries.single.image);
      final row = (jsonDecode(file.readAsStringSync()) as List).single as Map;
      file.writeAsStringSync(
        jsonEncode([
          row,
          {...row, 'id': 'second'},
        ]),
      );
      await store.load();
      expect(store.setImage(first, Uint8List.fromList([2])), isTrue);
      expect(image.readAsBytesSync(), [1]);
      expect(store.remove('second'), isTrue);
      expect(image.existsSync(), isFalse);
    });

    test('迁移后的档案换图或删除,原数据目录的预览继续可用', () async {
      final dir = Directory.systemTemp.createTempSync('penna_archive');
      addTearDown(() => dir.deleteSync(recursive: true));
      final original = ArchiveStore(File('${dir.path}/original/archive.json'));
      final id = original.add(text: 'scene')!;
      expect(original.setImage(id, Uint8List.fromList([1])), isTrue);
      final originalImage = File(original.entries.single.image);
      final copy = File('${dir.path}/copy/archive.json');
      copy.parent.createSync();
      original.file!.copySync(copy.path);
      final moved = ArchiveStore(copy);
      await moved.load();
      expect(moved.setImage(id, Uint8List.fromList([2])), isTrue);
      expect(moved.remove(id), isTrue);
      expect(originalImage.readAsBytesSync(), [1]);
    });

    test('拖着换顺序;换预览图存成文件,存盘读回还在,删条目时图跟着删', () async {
      final dir = Directory.systemTemp.createTempSync('penna_archive');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = ArchiveStore(File('${dir.path}/archive.json'));
      for (final (i, t) in ['a', 'b', 'c'].indexed) {
        store.add(text: t, now: DateTime(2026, 1, 1, i));
      }
      String order() => store.entries.map((e) => e.text).join();
      expect(order(), 'cba');
      final a = store.entries.last.id, c = store.entries.first.id;
      store.move(a, c);
      expect(order(), 'acb');

      expect(store.setImage(a, Uint8List.fromList([1, 2, 3])), isTrue);
      final image = store.entries.first.image;
      expect(File(image).readAsBytesSync(), [1, 2, 3]);
      final again = ArchiveStore(File('${dir.path}/archive.json'));
      await again.load();
      expect(again.entries.map((e) => e.image).first, image);
      expect(again.entries.map((e) => e.text).join(), 'acb');

      store.remove(a);
      expect(File(image).existsSync(), isFalse);
      // 只在内存里的不存图。
      expect(ArchiveStore().setImage('x', Uint8List(1)), isFalse);
    });

    test('存一条带时间和分类;空的不存;分类没填归未分类;能删', () {
      final store = ArchiveStore();
      store.add(text: '  ');
      store.add(text: 'a fox', now: DateTime(2026, 10, 9, 8));
      store.add(
        text: '【主体】a cat',
        title: '猫',
        category: ' 动物 ',
        now: DateTime(2026, 10, 9, 9),
      );

      expect(store.entries.map((e) => e.title), ['猫', '']);
      expect(store.entries.first.time, DateTime(2026, 10, 9, 9));
      expect(store.categoriesOf(archivePrompt), ['动物', uncategorized]);
      // 分类按最近存的排,不按条目的位置;「未分类」在最后。
      store.add(text: 'a car', category: '车', now: DateTime(2026, 10, 9, 7));
      store.add(text: 'a bus', category: '车', now: DateTime(2026, 10, 9, 10));
      store.move(store.entries.first.id, store.entries.last.id);
      expect(store.categoriesOf(archivePrompt), ['车', '动物', uncategorized]);
      expect(store.countsOf(archivePrompt), {
        '车': 2,
        '动物': 1,
        uncategorized: 1,
      });
      store.remove(store.entries.firstWhere((e) => e.text == 'a car').id);
      store.remove(store.entries.firstWhere((e) => e.text == 'a bus').id);

      store.remove(store.entries.first.id);
      expect(store.entries.single.text, 'a fox');
    });

    test('存盘后重新打开还在;读不了的文件改名留底', () async {
      final dir = Directory.systemTemp.createTempSync('penna_archive');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/archive.json');
      ArchiveStore(file).add(text: 'a fox', title: '狐', category: '动物');

      final reopened = ArchiveStore(file);
      await reopened.load();
      expect(reopened.entries.single.title, '狐');
      expect(reopened.entries.single.category, '动物');

      file.writeAsStringSync('{坏的');
      final broken = ArchiveStore(file);
      await broken.load();
      expect(broken.entries, isEmpty);
      expect(
        dir.listSync().map((f) => f.path),
        contains(contains('archive.json.bad-')),
      );
    });
  });

  testWidgets('工作区点保存 → 档案库里看得到,能按分类筛、放回成稿', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = StudioViewModel(
      config: tempConfig(),
      streamChat: (_) => const Stream.empty(),
      blocks: const [(text: '【主体】a fox', pinned: false)],
    );
    addTearDown(vm.dispose);
    final archive = ArchiveStore()..add(text: 'old cat', category: '动物');
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: AppShell(
          vm: vm,
          config: vm.config,
          skills: tempSkills(),
          archive: archive,
        ),
      ),
    );

    // 区域控制工作台也有「保存」:点工作台这一页的。
    await tester.tap(
      find.descendant(of: find.byType(StudioPage), matching: find.text('保存')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '可留空'), '狐狸');
    await tester.enterText(find.widgetWithText(TextField, '动物'), '写实');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(archive.entries.first.text, '【主体】a fox');
    expect(archive.entries.first.category, '写实');

    await tester.tap(find.byTooltip('档案库'));
    await tester.pumpAndSettle();
    // 左边一行一个系列,先看最近存过东西的那个(刚存的「写实」)。
    expect(find.text('狐狸'), findsOneWidget);
    expect(find.text('old cat'), findsNothing);

    // 点左边的「动物」:右边换成它的各条。
    await tester.tap(find.text('动物').first);
    await tester.pumpAndSettle();
    expect(find.text('狐狸'), findsNothing);
    expect(find.text('old cat'), findsOneWidget);

    await tester.tap(find.text('放回成稿'));
    await tester.pumpAndSettle();
    expect(vm.pending!.added, 'old cat');
  });
}

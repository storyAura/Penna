// 选文件的窗口要换成假的,只能从平台接口包里拿。
// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/layout.dart';
import 'package:penna/core/harness/series_file.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/archive/archive_page.dart';
import 'package:penna/ui/features/layout/layout_board.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

/// 假的存文件、选文件窗口:都指着 [path]。
class _Files extends FileSelectorPlatform {
  _Files(this.path);

  final String path;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(path);

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation(path);
}

StudioViewModel _vm({LayoutBoard? board}) => StudioViewModel(
  config: tempConfig(),
  skills: tempSkills(),
  streamChat: (_) => const Stream.empty(),
  layout: board,
  layoutOnly: board != null,
);

const _dawn = '【画面】a quiet harbor\n〔译〕安静的港口\n【光影】soft fog\n〔译〕薄雾';

void main() {
  test('工作区导出的系列文件原样读得回来:页名、分段、译文都在,空白页跳过', () {
    final a = _vm();
    a
      ..renameSeries(a.series, '海边小镇')
      ..renamePage(0, '清晨')
      ..setText(0, _dawn)
      ..addPage()
      ..addPage()
      ..setText(0, 'plain');
    final file = decodeSeries(encodeSeries(a.seriesFile(a.series)));
    expect(file.name, '海边小镇');
    expect(file.kind, archivePrompt);
    expect(file.pages, [(name: '清晨', text: _dawn), (name: '', text: 'plain')]);

    final b = _vm()..setText(0, '原来的');
    expect(b.openSeriesFile(file), isNull);
    final mine = [
      for (final p in b.pages)
        if (p.series == b.series) p,
    ];
    expect(b.seriesName(b.series), '海边小镇');
    expect(mine.map((p) => p.name), ['清晨', '']);
    expect(mine.first.blocks.map((e) => e.text).join().trim(), _dawn);
    expect(b.pages.first.blocks.map((e) => e.text).join(), '原来的');
  });

  test('区域控制的系列:布局和页名读得回来,放错地方会说该去哪边', () {
    final a = _vm(board: LayoutBoard());
    a.renameSeries(a.series, '布局们');
    a.layout!.replace(const Layout(caption: '港口', width: 768, height: 512));
    a.renamePage(0, '远景');
    final file = decodeSeries(encodeSeries(a.seriesFile(a.series)));
    expect(file.kind, archiveLayout);

    final b = _vm(board: LayoutBoard());
    b.layout!.replace(const Layout(caption: '别的'));
    expect(b.openSeriesFile(file), isNull);
    expect(b.layout!.layout.caption, '港口');
    expect(b.layout!.layout.width, 768);
    expect(b.pageName, '远景');
    expect(b.seriesCount, 2);
    expect(_vm().openSeriesFile(file), contains('区域控制'));
    expect(
      b.openSeriesFile((name: '', kind: archivePrompt, pages: const [])),
      contains('工作台'),
    );
  });

  test('读不了的说清楚是哪一种', () {
    void bad(Object? j, String why) => expect(
      () => decodeSeries(j is String ? j : jsonEncode(j)),
      throwsA(isA<FormatException>().having((e) => e.message, 'message', why)),
    );
    const head = {'format': 'penna-series', 'version': 1, 'name': '甲'};
    bad('随便写的', '不是系列文件');
    bad([1, 2], '不是系列文件');
    bad({...head, 'version': 2}, '这份系列文件要更新的 Penna 才能打开');
    bad({...head, 'kind': 'prompt', 'pages': const []}, '这份系列文件里的内容读不了');
    bad({
      ...head,
      'kind': 'manga',
      'pages': [
        {'name': 'x', 'data': 3},
      ],
    }, '这份系列文件里的内容读不了');
  });

  testWidgets('档案库:右键一个系列导出成文件,再导入成另一个系列', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('penna-series');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}${Platform.pathSeparator}a';
    FileSelectorPlatform.instance = _Files(path);
    final archive = ArchiveStore()
      ..addPages([
        (title: '第 1 页 · 清晨', text: _dawn),
        (title: '第 2 页', text: 'plain'),
      ], category: '海边小镇');
    await tester.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: ArchivePage(
            archive: archive,
            vm: _vm(),
            board: LayoutBoard(),
            onOpenStudio: () {},
            onOpenLayout: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> export(String item) async {
      await tester.tap(find.text('海边小镇').first, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await export('导出提示词…');
    expect(
      File('$path.txt').readAsStringSync(),
      '海边小镇\n\n第 1 页 · 清晨\na quiet harbor\nsoft fog\n\n第 2 页\nplain',
    );
    await export('导出系列文件…');
    expect(decodeSeries(File('$path.json').readAsStringSync()).pages, [
      (name: '清晨', text: _dawn),
      (name: '', text: 'plain'),
    ]);

    FileSelectorPlatform.instance = _Files('$path.json');
    await tester.tap(find.text('导入系列…'));
    await tester.pumpAndSettle();
    expect(archive.categoriesOf(archivePrompt).toSet(), {'海边小镇', '海边小镇 2'});
    final copy = archive.entries.where((e) => e.category == '海边小镇 2');
    expect(copy.map((e) => e.text), [_dawn, 'plain']);
    expect(copy.first.title, '第 1 页 · 清晨');
  });
}

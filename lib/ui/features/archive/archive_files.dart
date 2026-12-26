part of 'archive_page.dart';

/// 存档的系列导出、导入(2026-12-26 用户要求档案库里也要能)。
extension _Files on _ArchivePageState {
  List<ArchiveEntry> _entriesOf(String category) => [
    for (final e in widget.archive.entries)
      if (e.kind == _kind && e.category == category) e,
  ];

  /// 只有提示词的 TXT / 带分段和译文的 Markdown。漫画、故事是大纲和正文。
  Future<void> _exportText(String category) async {
    final entries = _entriesOf(category);
    String name(int i) => entries[i].title.isEmpty
        ? tr('第 {0} 页{1}', [i + 1, ''])
        : entries[i].title;
    await saveSeriesText(
      context,
      tr(category),
      plain: seriesText(tr(category), [
        for (final (i, e) in entries.indexed)
          (name: name(i), text: _texts(e, widget.board.exportJson).clean),
      ]),
      marked: _kind != archivePrompt
          ? null
          : seriesText(tr(category), marked: true, [
              for (final (i, e) in entries.indexed)
                (name: name(i), text: e.text),
            ]),
    );
  }

  Future<void> _exportFile(String category) => saveSeriesFile(context, (
    name: tr(category),
    kind: _kind,
    pages: [
      for (final e in _entriesOf(category))
        (name: givenPageName(e.title), text: e.text),
    ],
  ));

  /// 导入一份系列文件:放进它那一类的分区,已经有同名的就在名字后面加 2、3。
  Future<void> _importSeries() async {
    final file = await pickSeriesFile(context);
    if (file == null || !mounted) return;
    final taken = widget.archive.categoriesOf(file.kind);
    final base = file.name.isEmpty ? tr('导入的系列') : file.name;
    var name = base;
    for (var n = 2; taken.contains(name); n++) {
      name = '$base $n';
    }
    final ids = widget.archive.addPages(
      [
        for (final (i, p) in file.pages.indexed)
          (
            title: file.kind == archivePrompt
                ? tr('第 {0} 页{1}', [
                    i + 1,
                    p.name.isEmpty ? '' : ' · ${p.name}',
                  ])
                : p.name,
            text: p.text,
          ),
      ],
      category: name,
      kind: file.kind,
    );
    if (!_saved(ids != null)) return;
    _show(file.kind, name);
    showToast(context, tr('已导入「{0}」{1} 页', [name, file.pages.length]));
  }
}

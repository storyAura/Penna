import 'dart:convert';

import '../../data/services/archive_store.dart';
import '../../l10n/l10n.dart';
import 'draft_block.dart';
import 'layout.dart';
import 'manga/manga.dart';

// 一个系列存成文件(2026-12-26 用户要求:工作区和档案库都能导出、能导入,要一个规范的格式)。
// 「系列文件」是 JSON,能原样读回来:
// {"format":"penna-series","version":1,"name":"系列名","kind":"prompt",
//  "pages":[{"name":"页名","text":"【画面】…\n〔译〕…"}]}
// kind 是 prompt(提示词,text 带分段标注和译文)、layout(区域控制)、manga(漫画)、story(故事);
// 后三种的页把内容放在 data 里(一个 JSON 对象)。TXT 和 Markdown 只给人看、给别的工具用。

const _format = 'penna-series', _version = 1;

/// 一个系列:名字、哪一类(档案库的分区,[archivePrompt] 这几个)、按先后的各页。
/// 页的 text 和档案库里存的一样:提示词带分段标注,别的几类是 JSON。
typedef SeriesFile = ({
  String name,
  String kind,
  List<({String name, String text})> pages,
});

String encodeSeries(SeriesFile s) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': _format,
      'version': _version,
      'name': s.name,
      'kind': s.kind,
      'pages': [
        for (final p in s.pages)
          {
            'name': p.name,
            if (s.kind == archivePrompt)
              'text': p.text
            else
              'data': jsonDecode(p.text),
          },
      ],
    });

/// 读一份系列文件;不是这种文件、或里面的内容读不了时抛 [FormatException](说得出原因的)。
SeriesFile decodeSeries(String text) {
  final Object? j;
  try {
    j = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on FormatException {
    throw FormatException(tr('不是系列文件'));
  }
  if (j is! Map || j['format'] != _format) {
    throw FormatException(tr('不是系列文件'));
  }
  if (j['version'] case final int v when v > _version) {
    throw FormatException(tr('这份系列文件要更新的 Penna 才能打开'));
  }
  try {
    final kind = j['kind'] as String;
    final pages = [
      for (final p in (j['pages'] as List).cast<Map<String, dynamic>>())
        (
          name: (p['name'] as String? ?? '').trim(),
          text: switch (kind) {
            archivePrompt => p['text'] as String,
            // 先照自己的格式读一遍再写回去:读不了的不收。
            archiveLayout => jsonEncode(
              Layout.fromJson(p['data'] as Map<String, dynamic>).toJson(),
            ),
            archiveManga || archiveStory => jsonEncode(
              MangaProject.fromJson(p['data'])!.toJson(),
            ),
            _ => throw FormatException(kind),
          },
        ),
    ].where((p) => p.text.trim().isNotEmpty);
    if (pages.isEmpty) throw const FormatException('没有页');
    return (
      name: (j['name'] as String? ?? '').trim(),
      kind: kind,
      pages: List.unmodifiable(pages),
    );
  } on Object {
    throw FormatException(tr('这份系列文件里的内容读不了'));
  }
}

/// 给人看的那份:系列名,下面一页一段([rows] 是页名和那页的字)。
/// [marked] 为真是 Markdown,带分段标注和译文;不然只有字。
String seriesText(
  String title,
  List<({String name, String text})> rows, {
  bool marked = false,
}) => [
  marked ? '# $title' : title,
  for (final r in rows)
    marked
        ? '## ${r.name}\n\n${_sectionsMarkdown(r.text)}'
        : '${r.name}\n${r.text.trim()}',
].join('\n\n');

String _sectionsMarkdown(String text) {
  final spans = sectionSpans(text);
  if (spans.isEmpty) return text.trim();
  return [
    for (final s in spans) ...[
      if (s.label.isNotEmpty) '**${s.label}**',
      text.substring(s.textStart, s.textEnd).trim(),
      if (s.zh.isNotEmpty) '> ${s.zh.trim()}',
    ],
  ].join('\n\n');
}

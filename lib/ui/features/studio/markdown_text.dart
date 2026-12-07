import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final _bullet = RegExp(r'^(\s*)[-*+]\s+(.*)$');
final _numbered = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$');
final _rule = RegExp(r'^\s*(?:-{3,}|\*{3,}|_{3,})\s*$');
final _quote = RegExp(r'^\s*>\s?(.*)$');

/// 行内的粗体和代码:`**粗**`、`__粗__`、`` `代码` ``。
final _inline = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`([^`\n]+)`');

/// 把模型回复里常见的 Markdown 画成带样式的文字:标题、粗体、行内代码、列表、引用、分割线。
/// 整条回复还是一段文字,所以能连着选中复制。
// ponytail: 只认这几样,链接原样显示;代码块和表格由外面的 [RichProse] 切出来另画。
// 模型开始大量用别的写法时换成 flutter_markdown_plus 这类现成的包。
TextSpan markdownSpan(String text, TextStyle base) {
  final bold = base.copyWith(fontWeight: FontWeight.w700);
  List<InlineSpan> inline(String line, TextStyle style) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(line)) {
      if (m.start > at) out.add(TextSpan(text: line.substring(at, m.start)));
      final code = m[3];
      out.add(
        code != null
            ? TextSpan(
                text: code,
                style: style.copyWith(
                  backgroundColor: PennaColors.slate100,
                  color: PennaColors.slate700,
                ),
              )
            : TextSpan(
                text: m[1] ?? m[2],
                style: style.copyWith(fontWeight: FontWeight.w700),
              ),
      );
      at = m.end;
    }
    if (at < line.length) out.add(TextSpan(text: line.substring(at)));
    return out;
  }

  final lines = text.split('\n');
  final spans = <InlineSpan>[];
  for (final (i, line) in lines.indexed) {
    final nl = i == lines.length - 1 ? '' : '\n';
    final h = _heading.firstMatch(line);
    final b = _bullet.firstMatch(line);
    final n = _numbered.firstMatch(line);
    final q = _quote.firstMatch(line);
    if (_rule.hasMatch(line)) {
      spans.add(
        TextSpan(
          text: '────────────$nl',
          style: base.copyWith(color: PennaColors.border, height: 1.2),
        ),
      );
    } else if (h != null) {
      // 一级最大,往下每级小一点,最小也比正文粗。
      final size = (base.fontSize ?? 14) + (4 - h[1]!.length).clamp(0, 3) * 1.5;
      spans.add(
        TextSpan(
          style: bold.copyWith(fontSize: size),
          children: [
            ...inline(h[2]!, bold),
            TextSpan(text: nl),
          ],
        ),
      );
    } else if (b != null) {
      spans.add(
        TextSpan(
          children: [
            TextSpan(
              text: '${b[1]}  •  ',
              style: base.copyWith(color: PennaColors.slate400),
            ),
            ...inline(b[2]!, base),
            TextSpan(text: nl),
          ],
        ),
      );
    } else if (n != null) {
      spans.add(
        TextSpan(
          children: [
            TextSpan(text: '${n[1]}  ${n[2]}.  ', style: bold),
            ...inline(n[3]!, base),
            TextSpan(text: nl),
          ],
        ),
      );
    } else if (q != null) {
      spans.add(
        TextSpan(
          style: base.copyWith(color: PennaColors.slate500),
          children: [
            const TextSpan(text: '▏ '),
            ...inline(q[1]!, base.copyWith(color: PennaColors.slate500)),
            TextSpan(text: nl),
          ],
        ),
      );
    } else {
      spans.add(
        TextSpan(
          children: [
            ...inline(line, base),
            TextSpan(text: nl),
          ],
        ),
      );
    }
  }
  return TextSpan(style: base, children: spans);
}

/// 正文里的一块是什么:普通的话、``` 代码块、Markdown 表格。
enum ProseKind { text, code, table }

/// 正文切成的一块;[lang] 是代码块第一行写的语言(没写是空串)。
typedef ProseBlock = ({ProseKind kind, String text, String lang});

final _fence = RegExp(r'^\s*```\s*([\w+-]*)\s*$');
final _tableRow = RegExp(r'^\s*\|.*\|\s*$');
final _tableRule = RegExp(
  r'^\s*\|?(\s*:?-{2,}:?\s*\|)+(\s*:?-{2,}:?\s*)?\|?\s*$',
);

/// 把正文切成话、代码块、表格几块(2026-12-07 用户要求:回复里的 JSON、对比不要是一坨生文字)。
/// 流式时还没写完的代码块(没有结尾的 ```)也算代码块。
List<ProseBlock> proseBlocks(String text) {
  final out = <ProseBlock>[];
  final lines = text.split('\n');
  final words = <String>[];
  void flush() {
    final t = words.join('\n').trim();
    if (t.isNotEmpty) out.add((kind: ProseKind.text, text: t, lang: ''));
    words.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (_fence.firstMatch(line) case final f?) {
      flush();
      final code = <String>[];
      for (i++; i < lines.length && !_fence.hasMatch(lines[i]); i++) {
        code.add(lines[i]);
      }
      i++;
      out.add((kind: ProseKind.code, text: code.join('\n'), lang: f[1]!));
    } else if (_tableRow.hasMatch(line) &&
        i + 1 < lines.length &&
        _tableRule.hasMatch(lines[i + 1])) {
      flush();
      final rows = [line];
      for (i += 2; i < lines.length && _tableRow.hasMatch(lines[i]); i++) {
        rows.add(lines[i]);
      }
      out.add((kind: ProseKind.table, text: rows.join('\n'), lang: ''));
    } else {
      words.add(line);
      i++;
    }
  }
  flush();
  return out;
}

/// 表格的一行拆成格子:去掉两头的 |,`<br>` 换成换行。
List<String> tableCells(String row) {
  var t = row.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|')) t = t.substring(0, t.length - 1);
  return [
    for (final c in t.split('|'))
      c.trim().replaceAll(RegExp(r'<br\s*/?>'), '\n'),
  ];
}

/// 回复正文:话照 [markdownSpan] 画,代码块画成带复制按钮的框,表格画成表格。
class RichProse extends StatelessWidget {
  const RichProse(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final blocks = proseBlocks(text);
    Widget words(String t) => SelectableText.rich(
      markdownSpan(t, style),
      contextMenuBuilder: pennaTextMenu,
    );
    if (blocks.length == 1 && blocks.single.kind == ProseKind.text) {
      return words(blocks.single.text);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in blocks.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          switch (b.kind) {
            ProseKind.text => words(b.text),
            ProseKind.code => CodeBlock(code: b.text, lang: b.lang),
            ProseKind.table => _ProseTable(rows: b.text, style: style),
          },
        ],
      ],
    );
  }
}

/// 一段代码(JSON、参数、命令):等宽字,右上角复制。
class CodeBlock extends StatelessWidget {
  const CodeBlock({super.key, required this.code, this.lang = ''});

  final String code;
  final String lang;

  @override
  Widget build(BuildContext context) {
    return PennaCard(
      color: PennaColors.slate50,
      radius: 10,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(
              children: [
                Text(
                  lang.isEmpty ? tr('代码') : lang,
                  style: monoStyle.copyWith(
                    fontSize: 11,
                    color: PennaColors.slate400,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => copyWithToast(context, code, tr('已复制')),
                  tooltip: tr('复制'),
                  icon: const Icon(Icons.content_copy, size: 14),
                  color: PennaColors.slate500,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(26),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SelectableText(
              code,
              contextMenuBuilder: pennaTextMenu,
              style: monoStyle.copyWith(
                fontSize: 12,
                height: 1.5,
                color: PennaColors.slate700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Markdown 表格:第一行是表头,格子里照样认粗体和行内代码。
class _ProseTable extends StatelessWidget {
  const _ProseTable({required this.rows, required this.style});

  final String rows;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final cells = [for (final r in rows.split('\n')) tableCells(r)];
    final width = cells.fold(0, (n, r) => r.length > n ? r.length : n);
    final small = style.copyWith(fontSize: 13, height: 1.5);
    final head = small.copyWith(fontWeight: FontWeight.w700);
    return Table(
      border: TableBorder.all(
        color: PennaColors.border,
        borderRadius: BorderRadius.circular(8),
      ),
      children: [
        for (final (i, row) in cells.indexed)
          TableRow(
            decoration: i == 0
                ? BoxDecoration(color: PennaColors.slate50)
                : null,
            children: [
              for (var c = 0; c < width; c++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: SelectableText.rich(
                    markdownSpan(
                      c < row.length ? row[c] : '',
                      i == 0 ? head : small,
                    ),
                    contextMenuBuilder: pennaTextMenu,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

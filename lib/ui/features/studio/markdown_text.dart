import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;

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

List<InlineSpan> _inlineSpans(String line, TextStyle style) {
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

/// 把模型回复里常见的 Markdown 画成带样式的文字:标题、粗体、行内代码、列表、引用、分割线。
/// 整段还是一段文字(更新说明、看图意见用);对话里的回复用 [RichProse],要点换行能对齐。
// ponytail: 只认这几样,链接原样显示;代码块和表格由外面的 [RichProse] 切出来另画。
// 模型开始大量用别的写法时换成 flutter_markdown_plus 这类现成的包。
TextSpan markdownSpan(String text, TextStyle base) {
  final bold = base.copyWith(fontWeight: FontWeight.w700);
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
            ..._inlineSpans(h[2]!, bold),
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
            ..._inlineSpans(b[2]!, base),
            TextSpan(text: nl),
          ],
        ),
      );
    } else if (n != null) {
      spans.add(
        TextSpan(
          children: [
            TextSpan(text: '${n[1]}  ${n[2]}.  ', style: bold),
            ..._inlineSpans(n[3]!, base),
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
            ..._inlineSpans(q[1]!, base.copyWith(color: PennaColors.slate500)),
            TextSpan(text: nl),
          ],
        ),
      );
    } else {
      spans.add(
        TextSpan(
          children: [
            ..._inlineSpans(line, base),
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

/// 回复正文:一行一个部件,要点、编号换行后和第一行的字对齐;代码块画成带复制按钮的框,
/// 表格一行一张小卡(2026-12-26 用户选的样式,见 [_ProseTable])。
class RichProse extends StatelessWidget {
  const RichProse(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in proseBlocks(text).indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          switch (b.kind) {
            ProseKind.code => CodeBlock(code: b.text, lang: b.lang),
            ProseKind.text => _Selectable(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _proseLines(b.text, style),
              ),
            ),
            ProseKind.table => _Selectable(
              child: _ProseTable(rows: b.text, style: style),
            ),
          },
        ],
      ],
    );
  }
}

Widget _words(String text, TextStyle style) =>
    Text.rich(TextSpan(style: style, children: _inlineSpans(text, style)));

List<Widget> _proseLines(String text, TextStyle base) {
  final out = <Widget>[];
  // 空行不占一整行,只在下一段前面多留一点。
  var gap = false;
  void add(Widget child, {String indent = '', double top = 0}) {
    final space = out.isEmpty ? 0.0 : (gap && top < 8 ? 8.0 : top);
    out.add(
      Padding(
        padding: EdgeInsets.only(
          left: (indent.length ~/ 2).clamp(0, 5) * 14,
          top: space,
        ),
        child: child,
      ),
    );
    gap = false;
  }

  Widget item(String mark, String words, Color color) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SelectionContainer.disabled(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 17),
          child: Text('$mark ', style: base.copyWith(color: color)),
        ),
      ),
      Expanded(child: _words(words, base)),
    ],
  );

  for (final line in text.split('\n')) {
    if (line.trim().isEmpty) {
      gap = true;
    } else if (_rule.hasMatch(line)) {
      add(Divider(height: 9, color: PennaColors.border), top: 4);
    } else if (_heading.firstMatch(line) case final h?) {
      // 一级最大,往下每级小一点,最小也比正文大半号。
      final size =
          (base.fontSize ?? 14) + (4 - h[1]!.length).clamp(0.5, 3).toDouble();
      add(
        _words(
          h[2]!,
          base.copyWith(fontSize: size, fontWeight: FontWeight.w700),
        ),
        top: 14,
      );
      gap = false;
    } else if (_bullet.firstMatch(line) case final b?) {
      add(item('•', b[2]!, PennaColors.primary), indent: b[1]!, top: 4);
    } else if (_numbered.firstMatch(line) case final n?) {
      add(item('${n[2]}.', n[3]!, PennaColors.primary), indent: n[1]!, top: 4);
    } else if (_quote.firstMatch(line) case final q?) {
      add(
        Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: PennaColors.border, width: 3),
            ),
          ),
          child: _words(q[1]!, base.copyWith(color: PennaColors.slate500)),
        ),
      );
    } else {
      final words = line.trimLeft();
      add(
        _words(words, base),
        indent: line.substring(0, line.length - words.length),
      );
    }
  }
  return out;
}

/// 里面的几行字能连着选中;复制出来一行还是一行(系统默认把几行直接接在一起)。
class _Selectable extends StatefulWidget {
  const _Selectable({required this.child});

  final Widget child;

  @override
  State<_Selectable> createState() => _SelectableState();
}

class _SelectableState extends State<_Selectable> {
  final _lines = _Lines();

  @override
  void dispose() {
    _lines.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    contextMenuBuilder: pennaSelectionMenu,
    child: SelectionContainer(delegate: _lines, child: widget.child),
  );
}

class _Lines extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final parts = [
      for (final s in selectables) ?s.getSelectedContent()?.plainText,
    ];
    return parts.isEmpty ? null : SelectedContent(plainText: parts.join('\n'));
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

/// Markdown 表格:一行一张小卡(2026-12-26 用户选的样式 B;以前平均分列、画满格子线,像表单)。
/// 左边是第一列,右边一列写一行「列名 内容」;窄的地方(副聊天)第一列放在上面。
class _ProseTable extends StatelessWidget {
  const _ProseTable({required this.rows, required this.style});

  final String rows;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final [head, ...cells] = [for (final r in rows.split('\n')) tableCells(r)];
    final small = style.copyWith(fontSize: 13, height: 1.6);
    final lead = small.copyWith(
      fontWeight: FontWeight.w600,
      color: PennaColors.primary,
    );
    final name = small.copyWith(
      fontSize: 12,
      height: 13 * 1.6 / 12,
      color: PennaColors.slate500,
    );
    // 字体在主题里,不在 [style] 上:不带上它量出来的宽度不对。
    final inherited = DefaultTextStyle.of(context).style;
    double wide(String text) {
      final painter = TextPainter(
        text: TextSpan(
          style: inherited.merge(lead),
          children: _inlineSpans(text, lead),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    Widget details(List<String> row) => Table(
      columnWidths: const {
        0: MinColumnWidth(IntrinsicColumnWidth(), FractionColumnWidth(0.36)),
      },
      children: [
        for (final (c, text) in row.indexed.skip(1))
          if (text.isNotEmpty)
            TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _words(c < head.length ? head[c] : '', name),
                ),
                _words(text, small),
              ],
            ),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        // 各张卡的第一列一样宽,右边才对得齐。
        final left = [for (final row in cells) wide(row.first)]
            .fold(0.0, (a, b) => a > b ? a : b)
            .clamp(0.0, box.maxWidth * 0.34);
        final narrow = box.maxWidth < 340;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in cells.indexed)
              Container(
                margin: EdgeInsets.only(top: i == 0 ? 0 : 7),
                padding: const EdgeInsets.fromLTRB(13, 9, 13, 10),
                decoration: BoxDecoration(
                  color: PennaColors.card,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: row.length < 2
                    ? _words(row.first, small)
                    : narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_words(row.first, lead), details(row)],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 多留一像素:量出来正好那么宽时偶尔会折行。
                          SizedBox(
                            width: left + 1,
                            child: _words(row.first, lead),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: details(row)),
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }
}

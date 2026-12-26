part of 'layout.dart';

// 局部修改(2026-12-26 用户要求):改一处时 Agent 不直接拿到全部内容。系统提示里只放目录
// (有哪几部分、各在哪、写了多长),用户点到的那几部分附上原文,别的由 Agent 自己决定读不读:
// `<read-parts>满月, 整体描述</read-parts>`。

const readPartsTag = 'read-parts';

/// 布局里的几部分:画风、整体描述、哪几张角色卡(名字)、哪几块(从 0 数)。
typedef LayoutParts = ({
  bool style,
  bool caption,
  Set<String> cast,
  Set<int> boxes,
});

extension LayoutPartsX on LayoutParts {
  bool get isEmpty => !style && !caption && cast.isEmpty && boxes.isEmpty;
}

/// 除了角色卡的全部:整份重写描述、大改时用。
LayoutParts allLayoutParts(Layout l) => (
  style: true,
  caption: true,
  cast: const {},
  boxes: {
    for (final (i, b) in l.boxes.indexed)
      if (!b.skipped) i,
  },
);

/// 对名字时不看空白和引号,「第三格」当「第3格」。
String _tight(String s) => s
    .replaceAll(RegExp(r'[\s「」『』"“”]+'), '')
    .replaceAllMapped(
      RegExp(r'第([一二两三四五六七八九十]+)(?=[块个层格])'),
      (m) => '第${wordNumber(m[1]!)}',
    );

/// 漫画里这一块是第几格的:「凛·3」「台词·3」「第3格」是 3,别的是 null。
String? _cellOf(LayoutBox b) {
  final m = RegExp(r'(?:^第(\d+)格|[·・•](\d+))$').firstMatch(_tight(b.name));
  return m?[1] ?? m?[2];
}

/// 用户这句话说到了哪几部分:块照名字(「凛·1」说「凛」也算)、「第 3 块」认;
/// 漫画说了「第 3 格」就只要那一格里的(没点谁就是那一格全部)。
/// 整体描述、画风照类型词认,说了「全部」「每一块」就是全都要。
/// 角色卡不自动附:内容默认不给 Agent 看。
// ponytail: 只照字面认,没认出来的由 Agent 自己读,最多多一轮。
LayoutParts layoutPartsSaid(String text, Layout l) {
  final said = _tight(text);
  bool has(String words) => RegExp(words).hasMatch(said);
  if (has('全部|所有|整份|[每各]一?[块格个段]')) return allLayoutParts(l);
  final cells = {for (final m in RegExp(r'第(\d+)格').allMatches(said)) m[1]!};
  final named = {
    for (final (i, b) in l.boxes.indexed)
      if (!b.skipped &&
          (has('第${i + 1}[块个层]') ||
              [
                _tight(b.name),
                _tight(castKeyOf(b.name)),
              ].any((n) => n.isNotEmpty && said.contains(n))))
        i,
  };
  bool inCell(int i) => cells.contains(_cellOf(l.boxes[i]));
  bool panel(int i) => _tight(l.boxes[i].name).startsWith('第');
  return (
    style: has('画风|风格|配色|上色|线条|色调'),
    caption: has('整体|场景|背景|氛围|光|天气|时间|构图|色调'),
    cast: const {},
    boxes: {
      for (final i in named)
        if (cells.isEmpty || inCell(i) || _cellOf(l.boxes[i]) == null) i,
      if (cells.isNotEmpty && !named.any((i) => inCell(i) && !panel(i)))
        for (final (i, b) in l.boxes.indexed)
          if (!b.skipped && inCell(i)) i,
    },
  );
}

/// `<read-parts>` 里点名的几部分:块的名字或序号、「整体描述」「画风」「凛的角色卡」「全部」,
/// 逗号、顿号、换行隔开。认不得的放进 [unknown]。
({LayoutParts parts, List<String> unknown}) layoutPartsAsked(
  String query,
  Layout l,
) {
  var style = false, caption = false;
  final cast = <String>{}, boxes = <int>{};
  final unknown = <String>[];
  for (final raw in query.split(RegExp(r'[,，、;；\n]'))) {
    final q = _tight(raw);
    if (q.isEmpty) continue;
    if (const {'全部', '所有', 'all'}.contains(q)) {
      style = caption = true;
      boxes.addAll(allLayoutParts(l).boxes);
      continue;
    }
    if (const {'整体描述', '整体', 'summary', 'caption'}.contains(q)) {
      caption = true;
      continue;
    }
    if (const {'画风', 'style'}.contains(q)) {
      style = true;
      continue;
    }
    final no = RegExp(r'^第?(\d+)[块个层]?$').firstMatch(q)?[1];
    final cell = RegExp(r'^第?(\d+)格$').firstMatch(q)?[1];
    final named = {
      for (final (i, b) in l.boxes.indexed)
        if (!b.skipped &&
            (_tight(b.name) == q ||
                '${i + 1}' == no ||
                cell != null && _cellOf(b) == cell ||
                _tight(castKeyOf(b.name)) == q))
          i,
    };
    final who = q.replaceFirst(RegExp(r'的?角色卡$'), '');
    if (who == q && named.isNotEmpty) {
      boxes.addAll(named);
      continue;
    }
    final cards = l.cast.keys.where((k) => who.isEmpty || _tight(k) == who);
    if (cards.isEmpty) unknown.add(raw.trim());
    cast.addAll(cards);
  }
  return (
    parts: (style: style, caption: caption, cast: cast, boxes: boxes),
    unknown: unknown,
  );
}

/// 一段英文描述有多长,写给模型看的。
String _length(String text) {
  final words = RegExp(r'\S+').allMatches(text).length;
  return words == 0 ? '还空着' : '$words 词';
}

const _layerNames = {'front': '前景', 'middle': '中景', 'back': '后景'};

/// 目录:各部分写了多长、各块叫什么、在哪,不带描述。
String layoutOutline(Layout l, {bool ratio = false}) {
  final items = _draftItems(l, ratio);
  String pct(int v, int side) => '${(v * 100 / side).round()}%';
  String where(int i, LayoutBox b) {
    if (b.offscreen) return '转到镜头外了,不用管它';
    if (b.muted) return '用户先关掉了它:画面里不要它,描述里也不要提;程序替他留着,不用写回来';
    final item = items[i]!;
    return [
      '横向 ${pct(b.left, l.width)}–${pct(b.right, l.width)},'
          '纵向 ${pct(b.top, l.height)}–${pct(b.bottom, l.height)}',
      'bbox ${jsonEncode(item['bbox'])}',
      if (item['shape'] case final shape?) 'shape ${jsonEncode(shape)}',
      if (item['text'] case final text?) '文字 ${jsonEncode(text)}',
      '描述 ${_length(b.caption)}',
    ].join(';');
  }

  return [
    '- 画风:${_length(l.style)}',
    '- 整体描述:${_length(l.caption)}',
    if (l.meta.trim().isNotEmpty) '- 类型(meta):${l.meta.trim()}',
    '- 排法(canvas):${l.canvas}',
    if (l.boxes.isNotEmpty) '- 各块按前后排(开头的数字是序号,1 在最前;百分比是占画布的范围,0% 是左边或顶上):',
    for (final (i, b) in l.boxes.indexed)
      '${i + 1}. ${b.name.isEmpty ? '(没起名)' : b.name}'
          '(${b.label},${_layerNames[b.layer]}):${where(i, b)}',
  ].join('\n');
}

/// 第几块 → 它在草稿 JSON 里的那一项(不写进提示词的块没有)。
Map<int, Map<Object?, Object?>> _draftItems(Layout l, bool ratio) {
  final root = jsonDecode(mossLayoutJson(l, draft: true, ratio: ratio)) as Map;
  final items = root['items'] as List;
  final at = [
    for (final (i, b) in l.boxes.indexed)
      if (!b.skipped) i,
  ];
  return {for (final (k, i) in at.indexed) i: items[k] as Map};
}

/// 整体描述里说到 [boxes] 这几块的句子:提到同一个角色、写着它要画的字,
/// 或用了它描述开头那几个实词(「A massive full moon hangs …」认 massive、full、moon)。
// ponytail: 只认字面,认漏了 Agent 会自己读整段。
List<String> _captionAbout(Layout l, Set<int> boxes) {
  const common = {
    'with', 'from', 'this', 'that', 'very', 'made', 'into', 'over', 'large', //
    'small', 'panel', 'shot', 'background', 'foreground', 'upper', 'lower',
  };
  Iterable<String> words(String s) =>
      RegExp(r'[a-z]{4,}')
          .allMatches(s.toLowerCase())
          .map((m) => m[0]!)
          .where((w) => !common.contains(w));
  final who = <String>{}, about = <String>{}, texts = <String>{};
  for (final b in boxes.map((i) => l.boxes[i])) {
    if (castOf(l, b) case final name?) {
      who.add(name);
    } else if (b.label == 'text') {
      texts.addAll(
        b.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty),
      );
    } else {
      about.addAll(
        words(b.caption.trim().split(RegExp(r'\s+')).take(6).join(' ')),
      );
    }
  }
  return [
    for (final s in l.caption.trim().split(RegExp(r'(?<=[.!?]["”’]?)\s+')))
      if (castVarsIn(s, l.cast.keys).any(who.contains) ||
          texts.any(s.contains) ||
          words(s).any(about.contains))
        s,
  ];
}

/// 那几部分的原文,给 Agent 看;一部分都没有是空串。没要整体描述时,
/// 附上里面说到这几块的句子:改了块,那几句多半也要换。
String describeLayoutParts(Layout l, LayoutParts parts, {bool ratio = false}) {
  if (parts.isEmpty) return '';
  final items = _draftItems(l, ratio);
  String or(String s) => s.trim().isEmpty ? '(还空着)' : s.trim();
  final about = parts.caption ? const [] : _captionAbout(l, parts.boxes);
  return [
    '<board-parts>',
    if (parts.style) '画风(summary 的 style):\n${or(l.style)}',
    if (parts.caption) '整体描述(summary 的 caption):\n${or(l.caption)}',
    for (final name in parts.cast)
      '「$name」的角色卡(summary 的 cast):\n'
          '${jsonEncode({name: castJson(l.cast[name]!)})}',
    for (final i in parts.boxes)
      if (items[i] case final item?) '第 ${i + 1} 块:\n${jsonEncode(item)}',
    if (about.isNotEmpty)
      '整体描述里说到它的句子(要换用 replace,at 写 "summary"):\n${about.join('\n')}',
    '</board-parts>',
  ].join('\n\n');
}

final _partsBlock = RegExp(r'<(board|draft)-parts\b[^>]*>[\s\S]*?</\1-parts>');

/// 前几轮读过的原文(画板的、成稿的)不重发:可能已经改过。
String forgetParts(String text) =>
    text.replaceAll(_partsBlock, '〔程序注:这里的原文已省略,现在可能改过了;要用再写 <$readPartsTag>〕');

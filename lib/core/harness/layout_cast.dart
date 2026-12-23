part of 'layout.dart';

// 本系列角色卡(用户反馈:三页漫画里十四行诗被画成了维尔汀的银发)。Agent 每格自己
// 描述角色时常漏掉发色瞳色、一格塞两三个人,出图模型只好猜,特征就串到别人身上。
// 所以角色卡由程序记在系列上,交出去时原样接在每个人物块的描述前面。
// 描述里提到角色一律写变量 {{名字}}(2026-12-23 用户要求:外貌只在角色卡里写一份),
// 交出去时换成角色卡开头的短称("the fox-eared swordsman"),整段特征仍只在角色卡里出现。

/// 人物块名字里的角色卡名:「凛·2」是「凛」;没有「·」的就是整个名字。
String castKeyOf(String name) => name.split(RegExp('[·・•]')).first.trim();

/// 描述里的角色变量。前面的冠词一起认:短称自己带着。
final _castVar = RegExp(
  r'(?:\b(?:an?|the)\s+)?\{\{\s*([^{}\n]+?)\s*\}\}',
  caseSensitive: false,
);

/// 一段描述开头就是谁(「{{凛}} stands …」);不是变量开头返回 null。
final _castLead = RegExp(r'^\s*\{\{\s*([^{}\n]+?)\s*\}\}');

/// [text] 里提到的角色(变量里的名字)。
Set<String> castVarsIn(String text) => {
  for (final m in _castVar.allMatches(text)) castKeyOf(m[1]!),
};

/// 属性栏里点一下插进描述的写法。
String castVar(String name) => '{{$name}}';

final _cardClause = RegExp(r'\s*(?:[,;]|\.(?=\s|$))\s*');
final _cardDetail = RegExp(
  r'\s(?:with|who|whose|wearing|featuring|dressed|holding|carrying|in)\s',
);

/// 角色卡开头写了是谁:名字(大写开头)、a / the 什么人、1girl 这种。
final _cardSubject = RegExp(
  r'^(?:[A-Z]|(?:an?|the)\s|\d?(?:girl|boy|other)s?$)',
);

/// 角色卡开头说"是谁"的那几个词:「A young fox-eared swordsman with white hair, …」是
/// 「the young fox-eared swordsman」,标签写法的「1girl, …」是「the girl」,名字开头的就是名字;
/// 只有特征没写是谁的(「grey hair, …」)是「the character with grey hair」。
/// [more] 时把后面第一样特征也带上(两个角色短称一样时用来分开)。
String _cardShort(String card, {bool more = false}) {
  final parts = card.trim().split(_cardClause)..removeWhere((s) => s.isEmpty);
  if (parts.isEmpty) return '';
  final cut = _cardDetail.firstMatch(parts.first)?.start;
  final head = more || cut == null
      ? parts.first
      : parts.first.substring(0, cut);
  if (!_cardSubject.hasMatch(head)) return 'the character with ${parts.first}';
  final short = head
      .replaceFirstMapped(
        RegExp(r'^\d?(girl|boy|other)s?$', caseSensitive: false),
        (m) => 'the ${m[1]!.toLowerCase()}',
      )
      .replaceFirst(RegExp(r'^(?:an?|the)\s+', caseSensitive: false), 'the ');
  return more && cut == null && parts.length > 1
      ? '$short with ${parts[1]}'
      : short;
}

/// 每个角色的短称;撞了的带上第一样特征。
Map<String, String> _castShorts(Map<String, String> cast) {
  final short = {for (final e in cast.entries) e.key: _cardShort(e.value)};
  final all = [for (final s in short.values) s.toLowerCase()];
  return {
    for (final MapEntry(:key, :value) in short.entries)
      key: all.where((s) => s == value.toLowerCase()).length > 1
          ? _cardShort(cast[key]!, more: true)
          : value,
  };
}

/// 把 [text] 里的 `{{名字}}` 换成 [cast] 里那个角色的短称,句子开头的大写;
/// 角色卡里没有的只去掉括号。
String fillCast(String text, Map<String, String> cast) {
  if (!text.contains('{{')) return text;
  final shorts = _castShorts(cast);
  return text.replaceAllMapped(_castVar, (m) {
    final s = shorts[castKeyOf(m[1]!)] ?? m[1]!;
    final before = text.substring(0, m.start).trimRight();
    final starts = before.isEmpty || RegExp(r'[.!?。!?]$').hasMatch(before);
    return starts && s.isNotEmpty ? s[0].toUpperCase() + s.substring(1) : s;
  });
}

/// Agent 没写变量、把角色又描述了一遍时补救:[text] 里照抄的整张角色卡、短称、
/// 冠词加几个形容词加短称最后两个词(「a fox-eared swordsman」)换成 `{{名字}}`。
/// 两个角色分不开的(都是 the girl)不换。
// ponytail: 只认字面;换了说法的(the masked warrior)认不出来,靠提示词要求 Agent 写变量。
String castToVars(String text, Map<String, String> cast) {
  final shorts = _castShorts(cast);
  String tail(String s) {
    final words = s.split(RegExp(r'\s+'));
    return words.length < 3 ? '' : words.skip(words.length - 2).join(' ');
  }

  final tails = [for (final s in shorts.values) tail(s).toLowerCase()];
  var out = text;
  for (final MapEntry(:key, value: card) in cast.entries) {
    final short = shorts[key]!;
    final named = !short.startsWith('the ');
    final end = tail(short);
    out = out.replaceAll(card, castVar(key));
    if (named && short.length >= 3) {
      out = out.replaceAll(
        RegExp('\\b${RegExp.escape(short)}\\b'),
        castVar(key),
      );
    } else if (!named &&
        end.isNotEmpty &&
        tails.where((t) => t == end.toLowerCase()).length == 1) {
      out = out.replaceAll(
        RegExp(
          '\\b(?:an?|the)\\s+(?:[\\w-]+\\s+){0,4}?${RegExp.escape(end)}\\b',
          caseSensitive: false,
        ),
        castVar(key),
      );
    }
  }
  return out;
}

/// 刚读回来的布局 [l]:描述里又把角色写了一遍的换成变量(见 [castToVars])。
/// 导入交出去的 JSON 时,程序接上去的角色卡(人物块开头、整体描述末尾)先拿掉,
/// 名字也照它认回来,不然再交出去就有两遍。
Layout layoutToVars(Layout l) {
  if (l.cast.isEmpty) return l;
  final boxes = [
    for (final b in l.boxes)
      if (b.label != 'character')
        b
      else
        switch (l.cast.entries
            .where((e) => b.caption.trimLeft().startsWith(_sentence(e.value)))
            .firstOrNull) {
          null => b,
          final e => b.copyWith(
            name: b.name.trim().isEmpty ? e.key : null,
            caption: b.caption
                .trimLeft()
                .substring(_sentence(e.value).length)
                .trimLeft(),
          ),
        },
  ];
  final line = _castLine(l.copyWith(boxes: boxes));
  final caption = line.isEmpty
      ? l.caption
      : l.caption.replaceFirst(line, '').trimRight();
  return l.copyWith(
    caption: castToVars(caption, l.cast),
    boxes: [
      for (final b in boxes) b.copyWith(caption: castToVars(b.caption, l.cast)),
    ],
  );
}

/// 描述里写了、角色卡里却没有的角色名。
Set<String> castUnknown(Layout l) => {
  for (final t in [
    l.caption,
    for (final b in l.boxes)
      if (!b.skipped) b.caption,
  ])
    ...castVarsIn(t).where((n) => !l.cast.containsKey(n)),
};

/// [b] 对上的角色卡:照名字对,对不上再看描述是不是以 `{{名字}}` 开头;
/// 不是人物块、或都没对上返回 null。
String? castCardFor(Layout l, LayoutBox b) {
  if (b.label != 'character') return null;
  final lead = _castLead.firstMatch(b.caption)?[1];
  return l.cast[castKeyOf(b.name)] ??
      (lead == null ? null : l.cast[castKeyOf(lead)]);
}

/// 有角色卡时,对不上任何一张的人物块(多半是一块装了几个人)。
List<LayoutBox> castMisses(Layout l) => [
  if (l.cast.isNotEmpty)
    for (final b in l.boxes)
      if (b.label == 'character' && !b.skipped && castCardFor(l, b) == null) b,
];

/// 读 summary.cast:{名字: 英文角色卡},空的不要。
Map<String, String> parseCast(Object? v) => Map.unmodifiable({
  if (v is Map)
    for (final MapEntry(:key, :value) in v.entries)
      if (key is String &&
          value is String &&
          key.trim().isNotEmpty &&
          value.trim().isNotEmpty)
        key.trim(): value.trim(),
});

/// 属性栏里一行一个:「名字: 角色卡」。
String castText(Map<String, String> cast) =>
    cast.entries.map((e) => '${e.key}: ${e.value}').join('\n');

/// [castText] 反过来;冒号全角半角都认,没写冒号或冒号后面是空的那行不要。
Map<String, String> parseCastText(String text) => parseCast({
  for (final line in text.split('\n'))
    if (RegExp('^([^:：]+)[:：](.*)\$').firstMatch(line) case final m?)
      m[1]!: m[2]!,
});

String _sentence(String s) =>
    s.isEmpty || RegExp(r'[.!?。!?]$').hasMatch(s) ? s : '$s.';

/// 交出去的人物块描述:角色卡在前;导入过交出去的 JSON 时已经带着,不再加。
String _castCaption(Layout l, LayoutBox b) {
  final caption = fillCast(b.caption.trim(), l.cast);
  final card = castCardFor(l, b);
  if (card == null || caption.contains(card)) return caption;
  return [_sentence(card), caption].where((s) => s.isNotEmpty).join(' ');
}

/// 交出去的整体描述末尾那句:这页出现的角色(有人物块的、整体描述里提到的)各一张卡,按出场先后。
String _castLine(Layout l) {
  final cards = <String>{
    for (final b in l.boxes)
      if (!b.skipped) ?castCardFor(l, b),
    for (final name in castVarsIn(l.caption)) ?l.cast[name],
  };
  if (cards.isEmpty) return '';
  final strip = RegExp(r'[.。]+$');
  return 'Characters: ${cards.map((c) => c.replaceAll(strip, '')).join('; ')}.';
}

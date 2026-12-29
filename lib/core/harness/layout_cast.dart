part of 'layout.dart';

// 本系列角色卡(用户反馈:三页漫画里十四行诗被画成了维尔汀的银发)。Agent 每格自己
// 描述角色时常漏掉发色瞳色、一格塞两三个人,出图模型只好猜,特征就串到别人身上。
// 所以角色卡由程序记在系列上,交出去时原样接在每个人物块的描述前面。
// 描述里提到角色一律写变量 {{名字}}(2026-12-23 用户要求:外貌只在角色卡里写一份),
// 交出去时换成角色卡开头的短称("the fox-eared swordsman");长相和衣服写 {名字~特征}、
// {名字~服装1~上} 这样的部件变量(2026-12-26 用户要求,见 layout_cast_parts.dart)。

/// 人物块名字里的角色卡名:「凛·2」是「凛」;没有「·」的就是整个名字。
String castKeyOf(String name) => name.split(RegExp('[·・•]')).first.trim();

/// 描述里的角色变量。前面的冠词一起认:短称自己带着。
final _castVar = RegExp(
  r'(?:\b(?:an?|the)\s+)?\{\{\s*([^{}\n]+?)\s*\}\}',
  caseSensitive: false,
);

/// 花括号里的变量说的是谁:`{{凛}}`、`{凛~特征}`;不是变量返回 null。
String? _varName(Match brace, Iterable<String> names) =>
    _partVar(brace[1]!, names)?.name ??
    (brace[0]!.startsWith('{{') ? castKeyOf(brace[1]!) : null);

/// 一段描述开头就是谁(「{{凛}} stands …」「{凛~特征} stands …」);不是变量开头返回 null。
String? _castLead(String text, Iterable<String> names) =>
    switch (_braces.matchAsPrefix(text.trimLeft())) {
      final m? => _varName(m, names),
      null => null,
    };

/// [text] 里提到的角色(变量里的名字);[names] 是有角色卡的那些。
Set<String> castVarsIn(String text, [Iterable<String> names = const []]) => {
  for (final m in _braces.allMatches(text)) ?_varName(m, names),
};

/// 布局里写着描述的几处(不写进提示词的块不算)。
List<String> _castTexts(Layout l) => [
  l.caption,
  for (final b in l.boxes)
    if (!b.skipped) b.caption,
];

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
  // 只有衣服的卡:不留空,不然句子缺主语。
  if (parts.isEmpty) return 'the character';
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
  // 分了部件的只拿性别和特征来称呼,年龄、服装不算。
  final cards = {
    for (final e in cast.entries)
      e.key: switch (castCard(e.value)) {
        final c => joinPhrases([c.gender, c.traits]),
      },
  };
  final short = {for (final e in cards.entries) e.key: _cardShort(e.value)};
  final all = [for (final s in short.values) s.toLowerCase()];
  return {
    for (final MapEntry(:key, :value) in short.entries)
      key: all.where((s) => s == value.toLowerCase()).length > 1
          ? _cardShort(cards[key]!, more: true)
          : value,
  };
}

/// 把 [text] 里的变量换成 [cast] 里的内容:部件变量换成卡里那一件,
/// `{{名字}}` 换成那个角色的短称,句子开头的大写;角色卡里没有的只去掉括号。
String fillCast(String text, Map<String, String> cast) {
  if (!text.contains('{')) return text;
  final filled = _fillParts(text, cast);
  if (!filled.contains('{{')) return filled;
  final shorts = _castShorts(cast);
  return filled.replaceAllMapped(_castVar, (m) {
    final s = shorts[castKeyOf(m[1]!)] ?? m[1]!;
    final before = filled.substring(0, m.start).trimRight();
    final starts = before.isEmpty || RegExp(r'[.!?。!?]$').hasMatch(before);
    return starts && s.isNotEmpty ? s[0].toUpperCase() + s.substring(1) : s;
  });
}

/// Agent 没写变量、把角色又描述了一遍时补救:[text] 里照抄的整张角色卡、短称、
/// 冠词加几个形容词加短称最后两个词(「a fox-eared swordsman」)换成 `{{名字}}`;
/// 分了部件的卡,照抄的长相、某一件衣服换成那一件的变量。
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
    if (card.contains('【')) {
      for (final p in castPieces(key, card)) {
        // 太短的(hat、boots)别处也会写到,不认。
        if (p.text.length >= 12) out = out.replaceAll(p.text, p.variable);
      }
    } else {
      out = out.replaceAll(card, castVar(key));
    }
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
  final named = [
    for (final b in boxes) b.copyWith(caption: castToVars(b.caption, l.cast)),
  ];
  final line = _castLine(l.copyWith(boxes: named));
  final caption = line.isEmpty
      ? l.caption
      : l.caption.replaceFirst(line, '').trimRight();
  return l.copyWith(caption: castToVars(caption, l.cast), boxes: named);
}

/// 描述里写了、角色卡里却没有的角色名。
Set<String> castUnknown(Layout l) => {
  for (final t in _castTexts(l))
    ...castVarsIn(t, l.cast.keys).where((n) => !l.cast.containsKey(n)),
};

/// [b] 是哪张角色卡的:照名字对,对不上再看描述是不是以它的变量开头;
/// 不是人物块、或都没对上返回 null。
String? castOf(Layout l, LayoutBox b) {
  if (b.label != 'character') return null;
  for (final name in [castKeyOf(b.name), _castLead(b.caption, l.cast.keys)]) {
    if (name != sharedCard && l.cast.containsKey(name)) return name;
  }
  return null;
}

/// 有角色卡时,对不上任何一张的人物块(多半是一块装了几个人)。
List<LayoutBox> castMisses(Layout l) => [
  if (l.cast.keys.any((k) => k != sharedCard))
    for (final b in l.boxes)
      if (b.label == 'character' && !b.skipped && castOf(l, b) == null) b,
];

/// 读 summary.cast:{名字: 英文角色卡},也认按部件写的对象(见 [_castValue]);空的不要。
Map<String, String> parseCast(Object? v) => Map.unmodifiable({
  if (v is Map)
    for (final MapEntry(:key, :value) in v.entries)
      if (key is String && key.trim().isNotEmpty)
        if (_castValue(value) case final card when card.isNotEmpty)
          key.trim(): card,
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

/// 这段人物描述里没写到、要由程序补的:一个部件变量都没写的补整张卡(分了部件的是长相和服装 1);
/// 写了衣服没写长相的只补长相;写了长相的不补(只画到脸的镜头就不该带衣服)。
String _castAdd(String raw, String name, Map<String, String> cast) {
  final card = castCard(cast[name]!);
  final used = [
    for (final v in _partVars(raw, cast.keys))
      if (v.name == name || v.name == sharedCard) v,
  ];
  if (used.any((v) => !v.path.first.startsWith('服装'))) return '';
  return used.isNotEmpty
      ? _looks(card)
      : joinPhrases([
          _looks(card),
          for (final p in _wearing(card, const ['服装1']).parts) p.text,
        ]);
}

/// 交出去的人物块描述:没写变量的角色卡在前(见 [_castAdd]);
/// 导入过交出去的 JSON 时已经带着,不再加。
String _castCaption(Layout l, LayoutBox b) {
  final caption = fillCast(b.caption.trim(), l.cast);
  final name = castOf(l, b);
  if (name == null) return caption;
  final add = _castAdd(b.caption, name, l.cast);
  if (add.isEmpty || caption.contains(add)) return caption;
  return [_sentence(add), caption].where((s) => s.isNotEmpty).join(' ');
}

/// 交出去的整体描述末尾那句:这页出现的角色(有人物块的、整体描述里提到的)各一张卡,按出场先后。
/// 分了部件的只写这页用到的衣服(一件都没点名是服装 1);整体描述里自己写了长相的不再列。
String _castLine(Layout l) {
  final worn = <String, Set<String>>{};
  void note(String name, String text, {bool own = false}) {
    final mine = worn[name] ??= {};
    for (final v in _partVars(text, l.cast.keys)) {
      // 人物块里([own])写着通用服装:就是这个人穿着。整体描述里的说不清是谁的,不算。
      if (v.name != name && !(own && v.name == sharedCard)) continue;
      final card = l.cast[v.name];
      if (card == null || !v.path.first.startsWith('服装')) continue;
      mine.addAll(_wearing(castCard(card), v.path).parts.map((p) => p.text));
    }
  }

  for (final b in l.boxes) {
    if (b.skipped) continue;
    if (castOf(l, b) case final name?) note(name, b.caption, own: true);
  }
  final said = <String>{};
  for (final v in _partVars(l.caption, l.cast.keys)) {
    if (v.path.first == '特征') said.add(v.name);
  }
  for (final name in castVarsIn(l.caption, l.cast.keys)) {
    if (name != sharedCard && l.cast.containsKey(name)) note(name, l.caption);
  }
  final cards = <String>{
    for (final MapEntry(key: name, value: clothes) in worn.entries)
      if (!said.contains(name))
        switch (castCard(l.cast[name]!)) {
          final card => joinPhrases([
            _looks(card),
            if (clothes.isNotEmpty)
              ...clothes
            else
              for (final p in _wearing(card, const ['服装1']).parts) p.text,
          ]),
        },
  };
  if (cards.isEmpty) return '';
  final strip = RegExp(r'[.。]+$');
  return 'Characters: ${cards.map((c) => c.replaceAll(strip, '')).join('; ')}.';
}

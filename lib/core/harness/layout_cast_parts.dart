part of 'layout.dart';

// 角色卡分部件(2026-12-26 用户要求):一张卡写着性别、年龄、特征和几套服装,服装按需分上、中、下。
// 描述里只写变量:{凛~特征}、{凛~服装1~上}、{通用~服装1~全身}。Agent 看得到一张卡有哪几件,
// 看不到内容;交出去时由程序换成卡里的内容。换角色只换卡([swapCast]),描述不用重写。
//
// 一张卡还是一行文字(属性栏里能直接改,旧存档照读):
// 【性别】1girl 【特征】silver bob hair 【服装1·水手服~上】white sailor blouse 【服装1·水手服~下】…
// 没有标记的(以前的一整句英文)整句算特征,没有服装。

/// 一套服装:名字(没起是空的)和拆成的几件(没拆的只有一件,那件名字是空的)。
typedef CastOutfit = ({String name, List<OutfitPart> parts});

/// 拆开的角色卡;[outfits] 的键是第几套。
typedef CastCard = ({
  String gender,
  String age,
  String traits,
  Map<int, CastOutfit> outfits,
});

/// 「服装1」「服装1·水手服~上」:第几套、名字、哪一件。「服装」开头的都认得出来。
final _outfitLabel = RegExp(
  r'^服装\s*(\d+|[一二两三四五六七八九十]+)?\s*([^~～]*?)\s*(?:[~～]\s*(.*))?$',
);

/// 名字前面的点去掉;也认写在括号里的(告诉 Agent 时是那样写的)。
String _outfitName(String raw) =>
    (RegExp(r'^[(（](.*)[)）]$').firstMatch(raw)?[1] ??
            raw.replaceFirst(RegExp(r'^[·•・]'), ''))
        .trim();

/// 把一张卡的那行文字拆开。认不得的标记算特征,不丢内容。
CastCard castCard(String text) {
  var gender = '', age = '';
  final traits = <String>[];
  final outfits = <int, CastOutfit>{};
  for (final p in outfitParts(text)) {
    final m = _outfitLabel.firstMatch(p.name);
    if (m != null) {
      final no = m[1] == null ? 1 : wordNumber(m[1]!);
      final old = outfits[no];
      final name = _outfitName(m[2]!);
      outfits[no] = (
        name: name.isEmpty ? old?.name ?? '' : name,
        parts: [...?old?.parts, (name: (m[3] ?? '').trim(), text: p.text)],
      );
    } else if (p.name == '性别') {
      gender = p.text;
    } else if (p.name == '年龄') {
      age = p.text;
    } else {
      traits.add(p.text);
    }
  }
  return (
    gender: gender,
    age: age,
    traits: joinPhrases(traits),
    outfits: {for (final n in outfits.keys.toList()..sort()) n: outfits[n]!},
  );
}

/// [castCard] 反过来:写成一行,空着的不写。只有特征的不带标记。
String castCardText(CastCard c) {
  final outfits = [
    for (final MapEntry(key: n, value: o) in c.outfits.entries)
      for (final p in o.parts)
        if (p.text.trim().isNotEmpty)
          '【服装$n${o.name.isEmpty ? '' : '·${o.name}'}'
              '${p.name.isEmpty ? '' : '~${p.name}'}】${p.text}',
  ];
  final plain = c.gender.isEmpty && c.age.isEmpty && outfits.isEmpty;
  return [
    if (c.gender.isNotEmpty) '【性别】${c.gender}',
    if (c.age.isNotEmpty) '【年龄】${c.age}',
    if (c.traits.isNotEmpty) plain ? c.traits : '【特征】${c.traits}',
    ...outfits,
  ].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 角色库里的一个角色写成角色卡;[first] 是拿第几套当服装 1(0 是默认服装,后面是另几套)。
String castOfEntry(CharacterEntry c, {int first = 0}) {
  final all = [(name: c.clothingName, prompt: c.clothing), ...c.outfits];
  final order = [
    all[first],
    for (final (i, o) in all.indexed)
      if (i != first) o,
  ].where((o) => o.prompt.trim().isNotEmpty);
  return castCardText((
    gender: c.persona.gender,
    age: c.persona.age,
    traits: c.prompt,
    outfits: {
      for (final (i, o) in order.indexed)
        i + 1: (
          name: o.name.replaceAll(RegExp(r'[~～【】]'), ' ').trim(),
          parts: outfitParts(o.prompt),
        ),
    },
  ));
}

/// 没点名哪一种写法时用哪张卡:用户自己写了「用户自定义」、服装又没拆成部件的用自定义那一段,
/// 其余的分部件。
String castDefaultOf(CharacterEntry c) {
  final split = [c.clothing, for (final o in c.outfits) o.prompt].any(
    (s) => outfitParts(s).length > 1 || outfitParts(s).first.name.isNotEmpty,
  );
  return c.custom.trim().isEmpty || split
      ? castOfEntry(c)
      : c.custom.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 名字当变量用:去掉冒号、换行、花括号、「~」和「·」后面那段,不然角色卡读不回来。
String castNameOf(String name) =>
    castKeyOf(name).replaceAll(RegExp(r'[:：{}~～\s]+'), ' ').trim();

/// Agent 写进 summary.cast 的一张:一句英文,或按部件写的对象
/// ({"特征": "…", "服装1": {"上": "…", "下": "…"}})。
String _castValue(Object? v) {
  String text(Object? t) => switch (t) {
    final String s => s.trim(),
    final List l => l.whereType<String>().join(', '),
    final num n => '$n',
    _ => '',
  };
  if (v is! Map) return text(v);
  return castCardText(
    castCard(
      [
        for (final e in v.entries)
          if (e.value case final Map parts)
            for (final p in parts.entries) '【${e.key}~${p.key}】${text(p.value)}'
          else
            '【${e.key}】${text(e.value)}',
      ].join(' '),
    ),
  );
}

/// [_castValue] 反过来:交给 Agent 看的样子和它写的一样;没分部件的是一句话。
Object castJson(String card) {
  if (!card.contains('【')) return card;
  final c = castCard(card);
  return {
    if (c.gender.isNotEmpty) '性别': c.gender,
    if (c.age.isNotEmpty) '年龄': c.age,
    if (c.traits.isNotEmpty) '特征': c.traits,
    for (final MapEntry(key: n, value: o) in c.outfits.entries)
      '服装$n${o.name.isEmpty ? '' : '(${o.name})'}':
          o.parts.any((p) => p.name.isEmpty)
          ? joinPhrases(o.parts.map((p) => p.text))
          : {for (final p in o.parts) p.name: p.text},
  };
}

/// 新写的几张卡盖在原来的上面。两边都分了部件的只换写到的那几件(Agent 看不到内容,
/// 改一件不该把整张重写);没分部件的整张换,但新写的没带特征(只加了一套衣服)时,
/// 原来那整句当特征留着(2026-12-30 用户转来的反馈:复制出来只有衣服、没有长相)。
Map<String, String> mergeCast(
  Map<String, String> old,
  Map<String, String> fresh,
) => {
  ...old,
  for (final MapEntry(key: name, value: card) in fresh.entries)
    name: switch (old[name]) {
      final was?
          when card.contains('【') &&
              (was.contains('【') || castCard(card).traits.isEmpty) =>
        castCardText(_mergeCard(castCard(was), castCard(card))),
      _ => card,
    },
};

CastCard _mergeCard(CastCard a, CastCard b) {
  String pick(String now, String was) => now.isEmpty ? was : now;
  bool whole(CastOutfit o) => o.parts.any((p) => p.name.isEmpty);
  List<OutfitPart> parts(CastOutfit was, CastOutfit now) {
    // 一边是整套、一边分了件:混在一起会穿两遍,用新写的。
    if (whole(was) || whole(now)) return now.parts;
    final fresh = {for (final p in now.parts) p.name: p.text};
    return [
      for (final p in was.parts)
        (name: p.name, text: fresh.remove(p.name) ?? p.text),
      for (final e in fresh.entries) (name: e.key, text: e.value),
    ];
  }

  return (
    gender: pick(b.gender, a.gender),
    age: pick(b.age, a.age),
    traits: pick(b.traits, a.traits),
    outfits: {
      ...a.outfits,
      for (final MapEntry(key: n, value: now) in b.outfits.entries)
        n: switch (a.outfits[n]) {
          null => now,
          final was => (name: pick(now.name, was.name), parts: parts(was, now)),
        },
    },
  );
}

/// 整个长相:性别、年龄、特征接起来。
String _looks(CastCard c) => looksOf(c.gender, c.age, c.traits);

/// 这张卡写了长相没有(只写了几件衣服的是换装)。
bool castHasLooks(String card) => _looks(castCard(card)).isNotEmpty;

/// 一张卡有的每一件:变量怎么写、换成什么(没有内容的不列)。
List<({String variable, String text})> castPieces(String name, String card) {
  final c = castCard(card);
  return [
    if (_looks(c) case final t when t.isNotEmpty)
      (variable: '{$name~特征}', text: t),
    for (final MapEntry(key: n, value: o) in c.outfits.entries)
      for (final p in o.parts)
        if (p.text.isNotEmpty)
          (
            variable: '{$name~服装$n${p.name.isEmpty ? '' : '~${p.name}'}}',
            text: p.text,
          ),
  ];
}

/// 告诉 Agent 一张卡有哪几件,不带内容:「特征;服装1(水手服)上、中、下;服装2 整套」。
String castListing(String card) {
  final c = castCard(card);
  return [
    if (_looks(c).isNotEmpty) '特征',
    for (final MapEntry(key: n, value: o) in c.outfits.entries)
      '服装$n${o.name.isEmpty ? '' : '(${o.name})'}'
          '${o.parts.any((p) => p.name.isEmpty) ? ' 整套' : ' ${o.parts.map((p) => p.name).join('、')}'}',
  ].join(';');
}

/// 花括号里的一个变量:一层、两层都认。
final _braces = RegExp(r'\{\{?\s*([^{}\n]+?)\s*\}\}?');
final _partHead = RegExp(r'^(?:特征|性别|年龄|服装.*)$');

/// `凛~服装1~上` 拆成名字和后面几段;不是部件变量(`{{凛}}`、别的花括号)返回 null。
/// 「~」全角的也认;写成「通用-服装-全身1」这样用「-」隔开的,开头得是 [names] 里的名字。
({String name, List<String> path})? _partVar(
  String inner, [
  Iterable<String> names = const [],
]) {
  var cut = inner.split(RegExp(r'\s*[~～]\s*'));
  if (cut.length < 2) {
    final name = [
      ...names,
      sharedCard,
    ].where((n) => inner.startsWith('$n-')).firstOrNull;
    if (name == null) return null;
    cut = [name, ...inner.substring(name.length + 1).split(RegExp(r'\s*-\s*'))];
  }
  final path = cut.skip(1).toList();
  return _partHead.hasMatch(path.first)
      ? (name: castKeyOf(cut.first), path: path)
      : null;
}

/// [text] 里的部件变量,照先后。
Iterable<({String raw, String name, List<String> path})> _partVars(
  String text, [
  Iterable<String> names = const [],
]) sync* {
  for (final m in _braces.allMatches(text)) {
    final v = _partVar(m[1]!, names);
    if (v != null) yield (raw: m[0]!, name: v.name, path: v.path);
  }
}

/// 服装变量指的是哪几件。[exact] 为假是卡里没有这一套或这一件,拿最接近的顶上:
/// 没有这一套用第一套;没拆开的给整套([whole],一段话里只写一遍);要「全身」而拆开了的给全部。
({List<OutfitPart> parts, bool exact, bool whole}) _wearing(
  CastCard card,
  List<String> path,
) {
  final digits = RegExp(r'\d+');
  final part = path.length > 1 ? path[1] : '';
  // 「服装-全身1」:号写在部件后面的,也是第几套。
  final no = int.parse(
    digits.firstMatch(path.first)?[0] ?? digits.firstMatch(part)?[0] ?? '1',
  );
  final right = card.outfits.containsKey(no);
  final parts =
      card.outfits[right ? no : card.outfits.keys.firstOrNull]?.parts ??
      const <OutfitPart>[];
  if (part.isEmpty) return (parts: parts, exact: right, whole: false);
  for (final name in [part, part.replaceAll(RegExp(r'\s*\d+$'), '')]) {
    final hit = [
      for (final p in parts)
        if (p.name == name) p,
    ];
    if (hit.isNotEmpty) return (parts: hit, exact: right, whole: false);
  }
  if (part.startsWith('全身')) {
    final one = parts.length == 1 && parts.single.name.isEmpty;
    return (parts: parts, exact: right && one, whole: false);
  }
  return (
    parts: [
      for (final p in parts)
        if (p.name.isEmpty || p.name == '全身') p,
    ],
    exact: false,
    whole: true,
  );
}

/// 把 [text] 里的部件变量换成 [cast] 里的内容,内容末尾的标点去掉;后面紧跟着字、
/// 内容又是一串词的补个逗号(「… mole under eye, leaning on …」)。
String _fillParts(String text, Map<String, String> cast) {
  final cards = <String, CastCard>{};
  final once = <String>{};
  String value(({String name, List<String> path}) v) {
    final text = cast[v.name];
    if (text == null) return '';
    final card = cards[v.name] ??= castCard(text);
    switch (v.path.first) {
      case '性别':
        return card.gender;
      case '年龄':
        return card.age;
      case '特征':
        return _looks(card);
    }
    final w = _wearing(card, v.path);
    if (w.whole && !once.add(v.name)) return '';
    return joinPhrases(w.parts.map((p) => p.text));
  }

  final out = StringBuffer();
  var from = 0;
  var gap = false;
  for (final m in _braces.allMatches(text)) {
    final v = _partVar(m[1]!, cast.keys);
    if (v == null) continue;
    out.write(text.substring(from, m.start));
    from = m.end;
    final s = value(v).replaceAll(RegExp(r'[\s.,;。,；]+$'), '');
    out.write(s);
    if (s.isEmpty) {
      gap = true;
      continue;
    }
    final next = RegExp(r'^\s*([{(A-Za-z0-9])')
        .firstMatch(text.substring(from));
    if (next != null && (next[1] == '{' || s.contains(','))) out.write(',');
  }
  out.write(text.substring(from));
  if (!gap) return '$out';
  // 有一件没换出东西:把它两边剩下的空格、逗号收拢。
  return '$out'
      .replaceAllMapped(RegExp(r'\s+([,.;])'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'([,;])(?:\s*[,;])+'), (m) => m[1]!)
      .replaceAll(RegExp(r' {2,}'), ' ')
      .replaceFirst(RegExp(r'^[\s,;]+'), '');
}

/// 描述里写了、角色卡里却对不上的变量(没有这张卡、没写长相、没有这一套或这一件),照原样写。
Set<String> castMissing(Layout l) => {
  for (final t in _castTexts(l))
    for (final v in _partVars(t, l.cast.keys))
      if (switch (l.cast[v.name]) {
        null => true,
        final card =>
          v.path.first.startsWith('服装')
              ? !_wearing(castCard(card), v.path).exact
              : !castHasLooks(card),
      })
        v.raw,
};

/// 去掉 [names] 这几张角色卡,别的不动。
Layout dropCast(Layout l, Set<String> names) => l.copyWith(
  cast: {
    for (final e in l.cast.entries)
      if (!names.contains(e.key)) e.key: e.value,
  },
);

/// 换角色(2026-12-26 用户要求):[from] 的卡换成 [to] 的 [card],
/// 描述里的变量、人物块的名字跟着换;描述一个字不用重写。
Layout swapCast(Layout l, String from, String to, String card) {
  String rename(String text) => text.replaceAllMapped(_braces, (m) {
    final v = _partVar(m[1]!, l.cast.keys);
    final name = v?.name ?? (m[0]!.startsWith('{{') ? castKeyOf(m[1]!) : null);
    return name == from ? m[0]!.replaceFirst(from, to) : m[0]!;
  });
  return l.copyWith(
    caption: rename(l.caption),
    cast: {
      for (final e in l.cast.entries)
        if (e.key == from) to: card else if (e.key != to) e.key: e.value,
    },
    boxes: [
      for (final b in l.boxes)
        b.copyWith(
          caption: rename(b.caption),
          name: castKeyOf(b.name) == from
              ? b.name.replaceFirst(from, to)
              : null,
        ),
    ],
  );
}

import 'package:flutter/painting.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import 'maker_doll.dart';

/// 头发到哪里(格),写成什么。
const _long = [
  (31.0, 'very short: its longest ends stop above the ears'),
  (38.5, 'short: its longest ends stop at the neck'),
  (47.0, 'shoulder-length: its longest ends stop at the shoulders'),
  (62.0, 'long: its longest ends reach the waist'),
  (double.infinity, 'very long: its longest ends reach past the knees'),
];

/// 一件的中心多高,写成戴在哪;[_high] 以上是头发,[_bust] 以下半身图里看不到。
const _high = 20.5, _bust = 50.0;
const _spots = [
  (7.5, 'on top of the head'),
  (_high, 'high on the front of the hair, above the bangs'),
  (31.0, 'at eye height'),
  (42.0, 'at jaw height'),
  (_bust, 'on the chest'),
  (57.0, 'at the waist'),
  (66.0, 'on the thigh'),
  (double.infinity, 'on the lower leg'),
];

/// 头宽的几分之几。
const _wide = [
  (0.18, 'small'),
  (0.29, 'about a quarter as wide as the head'),
  (0.41, 'about a third as wide as the head'),
  (0.58, 'about half as wide as the head'),
  (0.8, 'about two thirds as wide as the head'),
  (double.infinity, 'as wide as the head'),
];

/// 图上本来就歪着画的(顺时针几度)。
const _lean = {'小礼帽': 17.0};

const _head = 31.0, _hairTop = 7.3;

String _pick(List<(double, String)> table, double v) =>
    table.firstWhere((r) => v < r.$1).$2;

/// 照小人量出来的几句英文:头发到哪、小件戴在画面哪一边、多高、多大。每条提示词里原样带着,
/// 几张图才对得上(2026-12-24 用户反馈白底立绘的头发变长、帽子和蝴蝶结跑位)。
/// 左右说画面的:「her right side」出图模型时对时错。戴在正中、没挪过的不用说;
/// [bust] 是半身图,腰以下的不写。
List<String> fixedLook(
  CharacterDesign design,
  List<DollArt> arts, {
  bool bust = false,
}) {
  if (arts.isEmpty) return const [];
  final picks = design.picks, pieces = Doll(design, arts).pieces;
  final ends = [
    for (final p in pieces)
      if (p.art?.dim case 'hair.back' || 'hair.tie') p.box.bottom,
  ];
  // 头顶上的兽耳、角:露在头发外面的那一截。
  final ear = pieces
      .where((p) => p.art?.dim == 'face.ear' && p.art!.near != null)
      .where((p) => p.box.top < _hairTop && p.fit == makerFit0)
      .firstOrNull;
  final said = <String>{};
  return [
    if (ends.isNotEmpty && picks.keys.any((k) => k.startsWith('hair.')))
      'The hair is ${_pick(_long, ends.reduce((a, b) => a > b ? a : b))}.',
    for (final p in pieces)
      if (p.item case final key? when p.art?.near == null && said.add(key))
        ?_where(p, wornWords(picks, key), ear, bust: bust),
  ];
}

String? _where(DollPiece p, String name, DollPiece? ear, {required bool bust}) {
  final dim = baseDim(p.item!), f = p.fit;
  if (name.isEmpty || dim == 'back.kind') return null;
  final at = MatrixUtils.transformRect(p.stamps.first.move, p.box);
  final x = at.center.dx, y = at.center.dy;
  final moved =
      f.x.abs() + f.y.abs() > 4 || (f.size - 1).abs() > 0.2 || f.turn.abs() > 8;
  final middle = x.abs() < 3;
  if (!moved && (middle || p.art!.cap) || bust && y >= _bust) return null;
  final item = name.replaceFirst(RegExp('^holding (an? )?'), '');
  // 名字里已经说了在哪的(mole under eye)。
  final says = item.split(RegExp(' (on|under|across|over|around) '));
  final be = RegExp(r'[^s]s$').hasMatch(says.first) ? 'are' : 'is';
  final side = 'on the ${x < 0 ? 'left' : 'right'} side of the picture';
  // 手上戴的只说哪边。
  if (dim == 'gloves.kind' || says.length > 1 && !moved) {
    return middle ? null : 'The $item $be $side.';
  }
  // 哪一边写在最前面,出图模型才不会看漏(试过写在后面,蝴蝶结换不过去)。
  final the = middle
      ? 'In the middle, the $item'
      : 'O${side.substring(1)}, the $item';
  // 小人平举着手,手里的只说哪只手。
  if (dim == 'hold.kind') return middle ? null : '$the $be in the hand.';
  final turn = f.turn + (f.flip ? -1 : 1) * (_lean[p.art!.zh] ?? 0);
  final hair = y >= 7.5 && y < _high;
  final where = [
    if (hair && x.abs() > 12)
      'on the side of the head, above eye level'
    else
      _pick(_spots, y),
    if (ear != null && y < _high) ?_byEar(at, ear),
    if (turn.abs() >= 8) 'tilted to the ${turn > 0 ? 'right' : 'left'}',
    if (y < _high) _pick(_wide, at.width / _head),
  ];
  return '$the $be ${hair ? 'pinned' : 'worn'} ${where.join(', ')}.';
}

/// 挨着头顶哪只耳朵:盖住一点,还是在它下面。
String? _byEar(Rect at, DollPiece ear) {
  final near = ear.art!.near!, far = ear.box.right;
  final e = at.center.dx < 0
      ? Rect.fromLTRB(-far, ear.box.top, -near, _hairTop)
      : Rect.fromLTRB(near, ear.box.top, far, _hairTop);
  final name = ear.art!.en.replaceFirst(RegExp(r's$'), '');
  final over = at.intersect(e);
  if (over.width > 0 && over.height > e.height * 0.15) {
    return 'partly covering the $name on that side';
  }
  final under = at.center.dx > e.left - 3 && at.center.dx < e.right + 3;
  return under && at.top >= e.bottom - 3
      ? 'just below the $name on that side'
      : null;
}

/// [text] 里带上 [now] 这几句:少了的补在最后;[old] 里已经不对的去掉。
String withFixed(String text, List<String> now, [List<String> old = const []]) {
  var out = text;
  for (final s in old) {
    if (!now.contains(s)) {
      out = out.replaceAll(RegExp('${RegExp.escape(s)} ?'), '');
    }
  }
  out = out.trim();
  final missing = [
    for (final s in now)
      if (!out.contains(s)) s,
  ];
  if (missing.isEmpty) return out;
  final end = out.isEmpty || RegExp(r'[.。!?]$').hasMatch(out) ? '' : '.';
  return '$out$end ${missing.join(' ')}'.trim();
}

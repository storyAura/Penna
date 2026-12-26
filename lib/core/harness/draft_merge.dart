part of 'draft_block.dart';

// 新成稿怎么并进已有的成稿:按标注对号入座,换了名字的段由新段接过去。

/// 这份成稿并进 [current] 后,旧的段一段都不会留下:同标注的全写了、换了名字接过去了(见 [_heirs]),
/// 或它本身就是另写的一整篇(见 [_wholeNew])。
bool rewritesAllSections(String current, String draft) {
  final old = _labels(current);
  final fresh = sectionSpans(draft);
  final labels = {for (final s in fresh) s.label};
  final heirs = _heirs(old, _filledLabels(draft, fresh));
  return (old.isNotEmpty &&
          old.every((l) => labels.contains(l) || heirs.containsKey(l))) ||
      _wholeNew(old, fresh);
}

/// [text] 里标注是 [labels] 的那几段,原样拿出来;「小绿」也认「小绿·外貌」,「外貌」也认。
String pickSections(String text, Set<String> labels) => [
  for (final s in sectionSpans(text))
    if (labels.contains(s.label) ||
        s.label.split(RegExp('[·・]')).any(labels.contains))
      text.substring(s.start, s.end).trim(),
].join('\n');

Set<String> _labels(String text) => {
  for (final s in sectionSpans(text))
    if (s.label.isNotEmpty) s.label,
};

/// [spans] 里写了内容的标注(只写标注、后面留空的是要删掉那段)。
Set<String> _filledLabels(String text, List<SectionSpan> spans) => {
  for (final s in spans)
    if (s.label.isNotEmpty && !_isEmpty(text, s)) s.label,
};

bool _isEmpty(String text, SectionSpan s) =>
    text.substring(s.textStart, s.end).trim().isEmpty;

/// 没带 replace 的成稿什么时候仍算另写的一整篇:它一个标注都没有,
/// 或者标注和成稿 [old] 一个都对不上、段数又不比成稿少(至少两段)。
/// 只来了一两段新标注是往后接:2026-12-09 用户反馈说「每页加上我的画风」,
/// 以前「标注全对不上就整篇重写」把每页都换成了只剩【画风】一段。整篇重写要靠 `<draft replace>`。
bool _wholeNew(Set<String> old, List<SectionSpan> fresh) {
  final labels = {
    for (final s in fresh)
      if (s.label.isNotEmpty) s.label,
  };
  if (labels.isEmpty) return true;
  if (labels.intersection(old).isNotEmpty ||
      labels.length < (old.length < 2 ? 2 : old.length)) {
    return false;
  }
  // 写的几段全是在接旧段的(把【角色】拆成外貌、服装、动作、神态),别的旧段没提:不是整篇。
  final heirs = _heirs(old, labels);
  return !{for (final l in heirs.values) ...l}.containsAll(labels) ||
      heirs.length == old.length;
}

/// 标注里并在一起的几样:「场景与光影」是场景、光影两样。
final _joint = RegExp(r'\s*(?:[与與和及、/+&]|\band\b)\s*');
Set<String> _topics(String label) => {
  for (final t in label.split(_joint))
    if (t.isNotEmpty) t,
};

/// 一个人写成一整段时的标注(「动漫风格」第 4 版以前)。
final _person = RegExp(
  r'^(?:角色|人物|主体|主體|キャラ|Character|Subject)\s*\d*$',
  caseSensitive: false,
);

/// 把人物拆开写的几段:「外貌」「动作」,几个人时是「小绿·外貌」。
final _look = RegExp('外貌|外见|外見|Looks?|Appearance', caseSensitive: false);
final _outfit = RegExp('服装|服裝|衣着|衣著|Outfit|Cloth', caseSensitive: false);
final _trait = RegExp(
  '${_look.pattern}|${_outfit.pattern}|动作|動作|姿势|姿勢|姿态|神态|神態|表情|视线|視線|Pose|Action|Expression',
  caseSensitive: false,
);

/// 成稿里的哪些旧段([old] 的标注)换了名字,由新成稿的哪几段([fresh] 的标注)接过去;
/// 接过去的旧段不能留着,不然一页里有两份场景、两份光线
/// (2026-12-25 用户反馈:旧稿是【场景】【光影与镜头】,新稿写成【场景与光影】,并完三段都在)。
/// - 人物的一整段(【角色】或角色名)拆成了几段:外貌和服装都写了才算,只补一段动作时旧的照旧留着。
/// - 几样并成一段:新标注把旧标注的几样都包括了;只对上其中一样的(【光影与镜头】对【场景与光影】),
///   要新成稿已经交代了一半以上的旧段才算,不然会把没写到的镜头丢掉。
// ponytail: 只看标注的字面,「环境」接「场景」这种换了说法的认不出来,靠 Preset 规定标注的叫法。
Map<String, List<String>> _heirs(Set<String> old, Set<String> fresh) {
  final added = fresh.difference(old).toList();
  if (added.isEmpty) return const {};
  final heirs = <String, List<String>>{};
  final partly = <String, List<String>>{};
  for (final label in old.difference(fresh)) {
    final split = [
      for (final l in added)
        if (_trait.hasMatch(l) &&
            (_person.hasMatch(label) || l.startsWith('$label·')))
          l,
    ];
    if (split.any(_look.hasMatch) && split.any(_outfit.hasMatch)) {
      heirs[label] = split;
      continue;
    }
    final mine = _topics(label);
    final whole = [
      for (final l in added)
        if (_topics(l).containsAll(mine)) l,
    ];
    final some = [
      for (final l in added)
        if (_topics(l).intersection(mine).isNotEmpty) l,
    ];
    if (whole.isNotEmpty) {
      heirs[label] = whole;
    } else if (some.isNotEmpty) {
      partly[label] = some;
    }
  }
  final covered = old.intersection(fresh).length + heirs.length;
  return {...heirs, if (covered * 2 > old.length) ...partly};
}

/// 把 Agent 给的 [draft] 并进成稿的一栏文字 [current],按标注对号入座:
/// 标注相同的段换成新的,换了名字的旧段由新段接过去(见 [_heirs]),没见过的标注接在最后,
/// 只写了标注、后面留空的段删掉,[draft] 里没提到的段原样保留。
/// [draft] 是另写的一整篇时(见 [_wholeNew])直接用它。
String mergeSections(String current, String draft) {
  final fresh = sectionSpans(draft);
  final had = _labels(current);
  if (_wholeNew(had, fresh)) return draft;
  final heirs = _heirs(had, _filledLabels(draft, fresh));
  // 旧段全交代了、又有换名字的:照新成稿的先后排。用户不要分段的文字(空的【】)在时不能这样换。
  if (heirs.isNotEmpty &&
      rewritesAllSections(current, draft) &&
      sectionSpans(current).every((s) => s.label.isNotEmpty)) {
    return [
      for (final s in fresh)
        if (!_isEmpty(draft, s)) draft.substring(s.start, s.end),
    ].join('\n');
  }
  return _mergeInto(current, draft, heirs);
}

String _mergeInto(
  String current,
  String draft,
  Map<String, List<String>> heirs,
) {
  final old = sectionSpans(current);
  final fresh = sectionSpans(draft);
  final placed = <String>{};
  final out = [
    // 一个标注都没有的普通文字切不出段,整栏当一段留着。
    if (old.isEmpty && current.trim().isNotEmpty) (label: '', text: current),
    for (final s in old)
      if (heirs[s.label] case final taken?) ...[
        // 接过去的新段就放在旧段原来的位置上。
        for (final f in fresh)
          if (taken.contains(f.label) && placed.add(f.label))
            (label: f.label, text: draft.substring(f.start, f.end)),
      ] else
        (label: s.label, text: current.substring(s.start, s.end)),
  ];
  for (final s in fresh) {
    final empty = _isEmpty(draft, s);
    final at = s.label.isEmpty ? -1 : out.indexWhere((o) => o.label == s.label);
    final piece = (label: s.label, text: draft.substring(s.start, s.end));
    if (at < 0) {
      if (!empty) out.add(piece);
    } else if (empty) {
      out.removeAt(at);
    } else {
      out[at] = piece;
    }
  }
  return out.map((o) => o.text).join('\n');
}

/// 成稿被固定区隔成几栏时用的 [mergeSections]:[draft] 里的每一段去它标注所在的那一栏
/// (换了名字的去旧段那一栏),哪一栏都没有的新标注接在最后一栏后面。
/// 返回每一栏并好之后的文字,没被提到的栏原样返回。
/// 和 [mergeSections] 一样,[draft] 是另写的一整篇时:第一栏换成 [draft],其余清空。
List<String> mergeAcross(List<String> columns, String draft) {
  final labels = [for (final c in columns) _labels(c)];
  final all = {for (final l in labels) ...l};
  final fresh = sectionSpans(draft);
  if (_wholeNew(all, fresh)) {
    return [draft, for (var i = 1; i < columns.length; i++) ''];
  }
  final heirs = _heirs(all, _filledLabels(draft, fresh));
  // 只有一栏又有换名字的段:走 [mergeSections],先后能照新成稿排;开头的换行同下面一样留着。
  if (columns.length == 1 && heirs.isNotEmpty) {
    final c = columns.single;
    return [
      c.substring(0, c.length - c.trimLeft().length) + mergeSections(c, draft),
    ];
  }
  bool owns(Set<String> mine, String label) =>
      mine.contains(label) ||
      mine.any((l) => heirs[l]?.contains(label) ?? false);
  // 每一栏分到的那几段;-1 是哪一栏都没有的新标注。
  final mine = <int, List<String>>{};
  for (final s in fresh) {
    final owner = labels.indexWhere((l) => owns(l, s.label));
    // 只写了标注、后面留空是"删掉这段",找不到主人的就没有可删的。
    if (owner < 0 && _isEmpty(draft, s)) continue;
    mine.putIfAbsent(owner, () => []).add(draft.substring(s.start, s.end));
  }
  // 旧段被别的栏里的新段接过去了:这一栏没分到段,也要把它拿掉。
  for (final (i, l) in labels.indexed) {
    if (l.any(heirs.containsKey)) mine.putIfAbsent(i, () => []);
  }
  final extra = mine[-1]?.join('\n');
  return [
    for (final (i, c) in columns.indexed)
      switch ((mine[i], i == columns.length - 1 ? extra : null)) {
        (null, null) => c,
        // 这一栏没有要换的段,只是来了新的:接在后面。
        (null, final added?) => c.trim().isEmpty ? added : '$c\n$added',
        // 固定区后面那一栏是以换行开头的,并完要留着:
        // 不然这栏第一段的标注就不在行首了,换行也丢了。
        (final own?, final added) =>
          c.substring(0, c.length - c.trimLeft().length) +
              _mergeInto(c, [...own, ?added].join('\n'), heirs),
      },
  ];
}

/// 交给出图插件的成稿:分成几段写的一个人(【小绿·外貌】【小绿·服装】【小绿·动作】)并回一段
/// 【角色·小绿】,没写名字的(【外貌】【服装】)并成【角色】。插件(NovelAI)按这个标注
/// 给每个人单独一条角色提示词,拆开了它认不出来。
String joinPeople(String text) {
  final out = <({String label, String text})>[];
  for (final s in sectionSpans(text)) {
    final dot = s.label.lastIndexOf(RegExp('[·・]'));
    final name = dot < 0 ? '' : s.label.substring(0, dot).trim();
    final person = !_trait.hasMatch(s.label.substring(dot + 1))
        ? null
        : name.isEmpty || _person.hasMatch(name)
        ? '角色'
        : '角色·$name';
    final body = text.substring(s.textStart, s.textEnd).trim();
    final at = person == null ? -1 : out.indexWhere((o) => o.label == person);
    if (at < 0) {
      out.add((label: person ?? s.label, text: body));
    } else {
      out[at] = (label: person!, text: '${out[at].text} $body');
    }
  }
  if (out.isEmpty) return text;
  return [
    for (final o in out) '${o.label.isEmpty ? '' : '【${o.label}】'}${o.text}',
  ].join('\n');
}

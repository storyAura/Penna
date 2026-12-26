import 'draft_block.dart';
import 'draft_plan.dart' show wordNumber;
import 'layout.dart' show readPartsTag;

// 成稿的局部修改(2026-12-27 用户要求,区域控制那边是 layout_outline.dart):用户只改一处时,
// Agent 只看目录(有哪几段、各写了多长),他说到的那几段附上原文,别的由它自己写 `<read-parts>` 来读。
// ponytail: 只照字面认,中文说法认得多,英文认几个常用的,日文只认汉字。认不出要改哪几段的照旧全给,
// 不会比以前差;要认得更准再让便宜的模型先分一次类。

/// 一类内容:分段标注里怎么叫([label]),用户平常怎么说([said]);[body] 是写在人身上的。
typedef _Kind = ({RegExp label, RegExp said, bool body});

RegExp _any(String pattern) => RegExp(pattern, caseSensitive: false);

final List<_Kind> _kinds = [
  (
    body: true,
    label: _any(r'外[貌观觀见見]|[长長]相|特[征徵]|[发髮]型|容貌|面部|身[体體]|Look|Appearance|Hair'),
    said: _any(
      r'外[貌观觀]|[长長]相|[头頭][发髮]|[发髮][型色]|[长長短黑白金银銀红紅蓝藍粉绿綠紫卷直双雙][发髮]|'
      r'[刘瀏劉]海|[马馬]尾|辫|辮|呆毛|眼睛|眼珠|瞳|[脸臉]|皮[肤膚]|[肤膚]色|身材|身高|胸|年[龄齡]|'
      r'耳朵|[兽獸猫貓]耳|尾巴|[妆妝]|\b(?:hair|eyes?|face|skin|ears?|tail)\b',
    ),
  ),
  (
    body: true,
    label: _any(r'服[装裝饰飾]|衣|穿|[配饰][饰飾]|Outfit|Cloth|Costume'),
    said: _any(
      r'服[装裝饰飾]|衣|裙|[裤褲]|[袜襪]|[黑白肉灰][丝絲]|鞋|靴|帽|穿|[脱脫]|[领領][带帶口结結子]|袖|手套|'
      r'[围圍]巾|眼[镜鏡]|泳[装裝]|制服|校服|和服|旗袍|[头頭首][饰飾]|蝴蝶[结結]|[项項][链鏈圈]|'
      r'\b(?:outfit|cloth\w*|dress|skirt|shirt|shoes?|socks?|stockings?|hat|wear\w*)\b',
    ),
  ),
  (
    body: true,
    label: _any(r'[动動]作|姿|[体體][态態位]|手|交互|Pose|Action|Gesture'),
    said: _any(
      r'[动動]作|姿[势勢态態]|[体體]位|坐|站|躺|跪|趴|蹲|抱|[举舉]|弯腰|[靠倚]|走|跑|跳|[转轉]身|回[头頭]|'
      r'手|[脚腳]|腿|\b(?:pose|posture|sit\w*|stand\w*|lying|hands?|arms?|legs?)\b',
    ),
  ),
  (
    body: true,
    label: _any(r'神[态態情]|表情|眼神|[视視][线線]|Expression|Gaze|Emotion'),
    said: _any(
      r'神[态態情]|表情|眼神|[视視][线線]|目光|笑|哭|[脸臉][红紅]|害羞|生[气氣]|嘴|舌|看[向着著镜鏡]|'
      r'\b(?:expression|smil\w*|gaze|looking at)\b',
    ),
  ),
  (
    body: false,
    label: _any(r'互[动動]|交互|交合|[关關][系係]|Interaction'),
    said: _any(r'互[动動]|[两兩][个個]?人|一起|彼此|\binteract\w*'),
  ),
  (
    body: false,
    label: _any(
      r'[场場]景|背景|[环環]境|地[点點]|道具|物件|[装裝][饰飾]|前景|Scene|Background|Setting|Environment',
    ),
    said: _any(
      r'[场場]景|背景|地[点點]|[环環]境|房[间間]|室[内內外]|天[空气氣]|海[边邊]|街|教室|床|沙[发發]|窗|'
      r'桌|椅|道具|前景|白天|[夜晚]|\b(?:background|scene|room|sky|street|beach|night)\b',
    ),
  ),
  (
    body: false,
    label: _any(r'光|影|色|Light|Color'),
    said: _any(
      r'光|影|(?<!漂)亮|暗|[夜晚]|白天|黄昏|清晨|早上|日落|色[调調]|'
      r'\b(?:light\w*|shadows?|dark\w*|bright\w*|night|sunset)\b',
    ),
  ),
  (
    body: false,
    label: _any(
      r'[镜鏡][头頭]|[构構][图圖]|[视視]角|[摄攝]影|Camera|Composition|Framing|Shot',
    ),
    said: _any(
      r'[镜鏡][头頭]|[构構][图圖]|[视視]角|景深|特[写寫]|俯|仰[视視拍角]|平[视視]|角度|[机機]位|'
      r'[远遠近全中]景|全身|半身|拉[近远遠]|放大|[缩縮]小|[竖豎横橫][构構]|'
      r'\b(?:camera|angle|composition|close-?up|framing|wide shot)\b',
    ),
  ),
  (
    body: false,
    label: _any(r'[画畫][风風质質]|[风風]格|[质質]感|Style|Quality'),
    said: _any(
      r'[画畫][风風质質]|[风風]格|[质質]感|[上配]色|[线線][条條]|[赛賽]璐璐|水彩|厚[涂塗]|[写寫][实實]|\bstyle\b',
    ),
  ),
  (
    body: false,
    label: _any(r'文字|排版|水印|Text|Typography'),
    said: _any(r'文字|[标標][题題语語]|水印|[对對]白|\b(?:text|title|watermark)\b'),
  ),
];

/// 一个人写成一整段的标注:【角色】【人物 2】【主体与动作】。
final _person = _any(r'角色|人物|主[体體]|キャラ|Character|Subject');

/// 用户说的是整个人:长相、衣服、动作都算。
final _anyone = _any(r'角色|人物|主角|主[体體]|\bcharacter\b');

/// 概括整张图的那一段:改了别的段,它里面多半也提到了,跟着附上。
final _overview = _any(r'^(?:目标)?[画畫]面$|^整[体體]|概[述括]|Overview|Summary');

/// 像是在说要改。
final _edits = _any(
  r'[换換改]|[调調](?!色)|[变變]|去[掉除]|[删刪加减減]|不要|[别別](?![的人墅])|不[对對好是用]|太|更|'
  r'[应應]|[点點些修]|重[写寫]|[润潤]色|[扩擴][写寫]|精[简簡]|[优優]化|[细細]化|丰富|豐富|[补補]|保留|[让讓把]|'
  r'想要|希望|错|錯|崩|奇怪|'
  r"\b(?:make|change|replace|swap|remove|delete|add|fix|turn|instead|without|more|less|too|should|don'?t)\b",
);

/// 照着什么来:没说只要它的哪一样(「服装参考这张」),就是照着另做一张。
final _byReference = _any(r'[参參]考|复刻|復刻|模仿|仿[照写寫]|照着|照著');

/// 不是改一处:把人整个换掉、要新的一张、整篇的活(复制、重写、翻译、转标签)、翻旧账。
final _notLocal = _any(
  [
    r'[复複][制製]',
    r'(?:角色|人物|主角)[都全也再给給我部]{0,3}[换換]|[换換][个個掉]?(?:角色|人物|主角)',
    r'(?:[写寫画畫来來出开開]|生成|再加)[个個出]?[一几幾两兩三四五六七八九十\d]+[张張页頁幅组組套]',
    r'再[来來画畫写寫出开開](?:[一几幾两兩三四五六七八九十\d]|[张張页頁])',
    r'(?:另|[单單][独獨])外?[一几幾两兩起写寫画畫开開存]',
    r'新(?:的|一|建|开|開|增)*[页頁张張系組组]|[下后後][一面几幾][页頁张張个個]',
    r'[换換]一?[张張幅]|接着|接著|[继繼][续續]|[续續][写寫集]|[从從][头頭]|推倒',
    r'翻[译譯]|[标標][签籤]|\btags?\b|json|[中英日]文|写法|寫法',
    r'整[篇份]|整[条條](?=提示|[都全重])|通篇|全[文篇]|每一?[段块塊]|[所全][有部]的?段',
    r'[恢还還][复復原]|[换換改变變用]回|撤[回销銷]|上一?[个個]?版|第[一二三四五六七八九\d]+版',
    r'之前|[刚剛]才|原[来來]的?[那版]|[旧舊]的?[那版稿]',
    r'\b(?:another|new page|translate|whole|entire|rewrite all|revert|restore|previous|reference)\b',
  ].join('|'),
);

/// 没说「改」的话,这么短的也当成在说要改哪里:「她的头发是银色的」。
const _shortAsk = 30;

/// 一口气说了更多类的,是在描述一整张画。
const _fewKinds = 3;

/// 用户这句话 [ask] 像是只改稿子的一处。
bool wantsLocalEdit(String ask) {
  final kinds = _kinds.where((k) => k.said.hasMatch(ask)).length;
  return (_edits.hasMatch(ask) || ask.length <= _shortAsk) &&
      kinds <= _fewKinds &&
      (kinds > 0 || !_byReference.hasMatch(ask)) &&
      !_notLocal.hasMatch(ask) &&
      !wantsShowOnly(ask);
}

/// 说稿子本身的词、虚字、改来改去的动词:拿词去对内容时在这些地方断开。
final _filler = RegExp(
  r'[画畫]面|整[体體]|人物|角色|提示[词詞]|系列|第.{1,3}[页頁张張]|'
  r'[页頁张張图圖段的了把在是和与與跟给給让讓这這那她他它我你您们們吧啊呢吗嗎嘛就都也还還再很更最要想不没沒有个個只一些点點'
  r'上下里裡换換改成加减減去掉变變调調删刪修请請帮幫能可以会會太别別对對应應该該]',
);
final _han = RegExp(r'[一-鿿]{2,}');
final _word = RegExp(r'[a-z]{4,}');
const _common = {
  'with', 'from', 'this', 'that', 'make', 'more', 'less', 'into', 'have', //
  'should', 'change', 'remove', 'please', 'instead', 'replace', 'without',
};

/// 拿来和各段内容对的词:中文两个字一组,英文四个字母以上。
Set<String> _cues(String ask) => {
  for (final m in _han.allMatches(ask.replaceAll(_filler, ' ')))
    for (var i = 0; i + 2 <= m[0]!.length; i++) m[0]!.substring(i, i + 2),
  for (final m in _word.allMatches(ask.toLowerCase()))
    if (!_common.contains(m[0])) m[0]!,
};

/// 标注里的人名:「小绿·服装」是小绿。
String? _nameIn(String label) {
  final dot = label.lastIndexOf(RegExp('[·・]'));
  return dot <= 0 ? null : label.substring(0, dot).trim();
}

/// 用户这句话 [ask] 要改 [draft] 的哪几段(标注),连同概括整张图的那一段。
/// 认标注的名字、各类内容的说法(「裙子」是服装),再拿词去各段的原文和译文里找(「雨伞」写在动作里)。
/// 认不出来、说到的超过一半段落、或一共没几段,返回空的:照旧全给。
Set<String> draftPartsSaid(String ask, String draft) {
  final spans = [
    for (final s in sectionSpans(draft))
      if (s.label.isNotEmpty) s,
  ];
  if (spans.length < 3) return const {};
  final labels = {for (final s in spans) s.label};
  final overview = labels.where(_overview.hasMatch).toSet();
  bool onBody(String l) => _kinds.any((k) => k.body && k.label.hasMatch(l));
  // 哪一类都不是的标注多半是人名,一个人写成一整段。
  final people = {
    for (final l in labels.difference(overview))
      if (_person.hasMatch(l) || !_kinds.any((k) => k.label.hasMatch(l))) l,
  };
  // 说到了一类、这页却没有那一段(没有【神态】却说表情):多半写在写人的几段里,
  // 再没有就在概括整张图的那段里。
  Iterable<String> sectionsOf(_Kind k) {
    final own = labels.where(k.label.hasMatch);
    if (own.isNotEmpty || !k.body) return own;
    final body = people.isEmpty ? labels.where(onBody) : people;
    return body.isEmpty ? overview : body;
  }

  final hit = {
    for (final l in labels)
      if (RegExp('${RegExp.escape(l)}(?:】|.{0,2}段)').hasMatch(ask)) l,
    for (final k in _kinds)
      if (k.said.hasMatch(ask)) ...sectionsOf(k),
    if (_anyone.hasMatch(ask)) ...{...people, ...labels.where(onBody)},
  };
  // 点了名的只要那个人的;只点了名、没说哪一样的,他的几段都要。
  final names = {
    for (final l in labels) ?_nameIn(l),
    ...people.where((l) => !_person.hasMatch(l)),
  };
  final said = names.where(ask.contains).toSet();
  if (said.isNotEmpty) {
    String? owner(String l) => _nameIn(l) ?? (names.contains(l) ? l : null);
    hit.removeWhere((l) => owner(l) != null && !said.contains(owner(l)));
    if (!hit.any((l) => said.contains(owner(l)))) {
      hit.addAll(labels.where((l) => said.contains(owner(l))));
    }
  }
  final texts = {
    for (final s in spans)
      s.label: draft.substring(s.textStart, s.end).toLowerCase(),
  };
  final found = {
    ...hit,
    for (final cue in _cues(ask))
      // 一半以上的段里都有的词分不出是哪一段。
      if (labels.where((l) => texts[l]!.contains(cue)).toList() case final at
          when at.length * 2 <= labels.length)
        ...at,
  };
  bool few(Set<String> s) =>
      s.isNotEmpty && s.difference(overview).length * 2 <= labels.length;
  final picked = few(found) ? found : hit;
  return few(picked) ? {...picked, ...overview} : const {};
}

/// 用户这句话说的是系列里的哪几页(从 1 数,一共 [count] 页,眼前是第 [here] 页):
/// 「第三页」「2-5 页」「31 到 38」「p3」「后三页」「上一页」「每一页」。
/// 没说是哪页、说的页不存在,返回 null。
Set<int>? pagesSaid(String ask, int count, {int here = 1}) {
  const n = r'(?:\d+|[一二两三四五六七八九十]+)';
  String? at(String pattern) => _any(pattern).firstMatch(ask)?[1];
  String digits(String s) => s.replaceAllMapped(
    RegExp('[一二两三四五六七八九十]+'),
    (m) => '${wordNumber(m[0]!)}',
  );
  if (RegExp('([前后後])\\s*($n)\\s*[页頁张張]').firstMatch(ask) case final m?) {
    final k = int.parse(digits(m[2]!));
    return k < 1 || k > count
        ? null
        : pageNumbers(m[1] == '前' ? '1-$k' : '${count - k + 1}-$count', count);
  }
  final page =
      at('第\\s*($n(?:\\s*(?:[-–—~～到至、,，和及]|第)+\\s*$n)*)\\s*[页頁张張]') ??
      at(r'(\d+(?:\s*[-–—~～到至、,，和]\s*\d+)*)\s*[页頁]') ??
      at(r'\bp\s*(\d+(?:\s*[-~]\s*\d+)?)(?![a-z\d])') ??
      at(r'(?<![\d.:])(\d{1,3}\s*[到至~-]\s*\d{1,3})(?![\d.:岁歲%])');
  if (page != null) {
    return pageNumbers(
      digits(page).replaceAll('第', '').replaceAll(RegExp('[和及]'), ','),
      count,
    );
  }
  if (RegExp('最[后後]一?[页頁张張]').hasMatch(ask)) return {count};
  if (RegExp('[上前]一?[页頁张張]').hasMatch(ask)) {
    return here > 1 ? {here - 1} : null;
  }
  return _any(
        r'每一?[页頁张張]|各[页頁]|[所全][有部]|全都|[整这這][个個]系列|\b(?:every|all) pages?\b',
      ).hasMatch(ask)
      ? pageNumbers('全部', count)
      : null;
}

/// 一段写了多长:英文数词,中文数字。
String _length(String text) {
  final n = RegExp(r'[一-鿿぀-ヿ]|[^\s一-鿿぀-ヿ]+').allMatches(text).length;
  return n == 0 ? '还空着' : '$n 词';
}

/// 目录:一行一段,只写标注和长度。[pinned] 是用户固定了的几段。
String draftOutline(String draft, {Set<String> pinned = const {}}) => [
  for (final s in sectionSpans(draft))
    '- ${s.label.isEmpty ? '(用户不要分段的文字,会原样留着)' : s.label}:'
        '${_length(draft.substring(s.textStart, s.textEnd))}'
        '${pinned.contains(s.label) ? ',用户固定了,不能改' : ''}',
].join('\n');

/// 这份成稿里有哪几段(标注),按先后。
List<String> draftLabels(String draft) => [
  for (final s in sectionSpans(draft))
    if (s.label.isNotEmpty) s.label,
];

/// `<read-parts>` 里点名的几段,用逗号、顿号、换行隔开:标注全名,或其中一截
/// (「外貌」「小绿」都认「小绿·外貌」),「全部」是整页。认不得的放进 [unknown]。
({Set<String> labels, List<String> unknown}) draftPartsAsked(
  String query,
  String draft,
) {
  String tight(String s) =>
      s.replaceAll(RegExp(r'[\s·・的「」【】]'), '').toLowerCase();
  final all = draftLabels(draft);
  final labels = <String>{};
  final unknown = <String>[];
  for (final raw in query.split(RegExp(r'[,，、;；\n]'))) {
    final q = tight(raw);
    if (q.isEmpty) continue;
    if (const {'全部', '所有', '整页', 'all'}.contains(q)) {
      labels.addAll(all);
      continue;
    }
    final same = all.where((l) => tight(l) == q);
    final found = same.isEmpty ? all.where((l) => tight(l).contains(q)) : same;
    found.isEmpty ? unknown.add(raw.trim()) : labels.addAll(found);
  }
  return (labels: labels, unknown: unknown);
}

/// 第 [page] 页里 [labels] 这几段的原文,给 Agent 看;包在 `<draft-parts>` 里,下一轮不重发。
String describeDraftParts(int page, String draft, Set<String> labels) =>
    '<draft-parts page="$page">\n${pickSections(draft, labels)}\n</draft-parts>';

final _partsBlock = RegExp(
  r'<draft-parts page="(\d+)">\n([\s\S]*?)\n</draft-parts>',
);

/// [text] 里附着的原文:第几页的哪几段。
Map<int, Set<String>> draftPartsIn(String text) {
  final out = <int, Set<String>>{};
  for (final m in _partsBlock.allMatches(text)) {
    (out[int.parse(m[1]!)] ??= {}).addAll(draftLabels(m[2]!));
  }
  return out;
}

/// 写了内容的 `<draft>`;停在半路没有结束标签的,后面接着【才算。
final _draftBlock = RegExp(
  r'<draft\b([^>]*)>(?:([\s\S]*?)</draft>|\s*(【[\s\S]*)$)',
);
final _whichPage = RegExp(r'(?:page|name)\s*=\s*"[^"]*"');

/// 只给目录的那一轮,发回去的旧回复里写了内容的 `<draft>` 换成一句话:旧稿可能已经改过,
/// 留在上文里会被照抄回去,也占掉大半篇幅。搬页、删页的标签本来就是空的,留着。
/// 这句话不带标签,同 `forgetLayouts`。
String forgetDrafts(String reply) => reply.replaceAllMapped(_draftBlock, (m) {
  final text = m[2] ?? m[3]!;
  if (text.trim().isEmpty) return m[0]!;
  final what = [
    for (final a in _whichPage.allMatches(m[1]!)) a[0]!,
    ...draftLabels(text),
  ].join('、');
  return '〔程序注:这里写过一份成稿($what),内容省略;现在的样子看【当前成稿】的目录,'
      '要原文写 <$readPartsTag>。这是程序写的记号,不要照抄〕';
});

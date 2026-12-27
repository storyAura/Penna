import 'dart:convert';

part 'draft_merge.dart';

/// 新成稿里的一段:[label] 是这段写的是什么(没标就是空串),
/// [zh] 是这段的中文对照(没有就是空串)。
typedef DraftSection = ({String label, String text, String zh});

/// Agent 回复里另出的那份新成稿,供用户放到左侧。
class AgentDraft {
  const AgentDraft({
    required this.sections,
    required this.complete,
    this.page,
    this.name,
    this.series,
    this.replace = false,
    this.delete = false,
    this.move,
    this.copy = false,
    this.from,
    this.only = const {},
    this.total,
  });

  final List<DraftSection> sections;

  /// `<draft page="N" delete></draft>`:删掉这一页(2026-11-23 用户反馈:以前没有删页的写法,
  /// 叫 Agent 删一页,它只能把那页的段都写空,结果是清空页面)。
  final bool delete;

  /// `<draft page="1-20" move="新系列" series="名字"></draft>`:把这几页原样挪走,内容一个字不动
  /// (2026-12-25 用户反馈:以前没有挪页的写法,叫 Agent 把 20 页挪到新系列,它把 20 页重写了一遍)。
  /// 写的是「新系列」或已有的系列名;不是挪页时为 null。
  final String? move;

  /// 写的是 `copy=` 不是 `move=`:复制一份过去,原来的页留着(2026-12-26 用户反馈:叫 Agent
  /// 把这个系列的页复制到新系列,它把每一页重新写了一遍)。
  final bool copy;

  /// 从哪个系列拿页(`from="系列名"`,工作区里的、档案库里存着的都行);null 是眼前这个系列。
  final String? from;

  /// 复制时只要哪几段(`only="角色,画风"`,写分段标注);空的是整页。
  final Set<String> only;

  /// 这条回复一共要写几页(`total="20"`,写在第一份上),算进度用。
  final int? total;

  /// 这份是要写进成稿的;删页、挪页、复制页的不是。
  bool get writes => !delete && move == null;

  /// `<draft replace>`:整篇重写,放进去时整篇换掉,没写到的旧段都删掉(不按标注并进去)。
  final bool replace;

  /// 这份成稿要去哪一页:null 是当前页,数字是系列里的第几页,别的(如「新」)是新开一页。
  final String? page;

  /// 模型给这一页、给这个系列起的名字;没起就是 null。
  final String? name;
  final String? series;

  /// 结束标签已经到了;为 false 表示还在生成,或被停在半路。
  final bool complete;

  /// 放进成稿的文字:每段一行,行首带【标注】;有中文对照的在下一行,行首是〔译〕。
  String get text => sections
      .map(
        (s) =>
            '${s.label.isEmpty ? '' : '【${s.label}】'}${s.text}'
            '${s.zh.isEmpty ? '' : '\n$zhMark${s.zh}'}',
      )
      .join('\n');
}

/// 成稿里一段的中文对照那一行的开头。
const zhMark = '〔译〕';

/// 成稿里的中文对照行,连同它前面的换行。
final _zhInBody = RegExp('(?:^|\n)$zhMark[^\n]*');

/// 模型写的中文对照行;繁体、日文的〔譯〕〔訳〕和「译:」这种写法也认。
final _zhLine = RegExp(r'^(?:〔[译譯訳]〕|[译譯訳][:：])[ \t]*');

/// 写在提示词同一行里的〔译〕(模型常这样):拆成单独一行。
final _zhInline = RegExp(r'[ \t]*(?=〔[译譯訳]〕)');

/// 成稿的开始标签,可以带页码和名字:
/// `<draft>`、`<draft page="3">`、`<draft page="新" name="远景" series="午后客厅">`。
RegExp _openOf(String tag) =>
    RegExp('<$tag((?:\\s+(?:[a-z]+\\s*=\\s*"[^"\\n]*"|replace|delete))*)\\s*>');
final _attr = RegExp(r'([a-z]+)\s*=\s*"([^"\n]*)"');

/// 流式生成时开始标签可能只到了一半(`<dra`、`<draft page="`),先不显示出来。
RegExp _halfOf(String tag) {
  var p = r'[^>\n]*';
  for (final c in tag.split('').reversed) {
    p = '(?:${RegExp.escape(c)}$p)?';
  }
  return RegExp('<$p\$');
}

/// 只给用户看、不进成稿的提示词(2026-12-07 用户反馈:说「发一份给我」「单独发给我」,
/// Agent 只会一遍遍写进成稿,逼急了才把整段生文字贴在正文里)。里面的写法和 `<draft>` 一样,
/// 界面画成能复制、能出图的提示词卡片,用户要时自己点「放到成稿」。
const showPromptTag = 'show-prompt';

/// 用户这句话明说了只要看、要单独发、别写进成稿。这时回复里的 `<draft>` 也不自动放进成稿,
/// 卡片照样能手动放(模型没照【只给你看】写时的兜底)。
// ponytail: 只认这几种说法,漏掉的还靠系统提示;误判的代价是多点一下「放到成稿」。
bool wantsShowOnly(String ask) => RegExp(
  r'单独发|发给我|发一份|发我|贴出来|贴给我|复制给我|给我看看|'
  r'(?:不要|别|不用)再?(?:写进|放进|放到|写到|塞进)|(?:不要|别)动成稿',
).hasMatch(ask);

/// 用户这句话点名要改已有的页(「第 5 页换成……」「这页的角色换掉」),不是要新开一页。
bool asksToChangePage(String ask) =>
    RegExp(r'页|頁|ページ|page|替换|替換|覆盖|覆蓋', caseSensitive: false).hasMatch(ask) &&
    !RegExp(
      r'(?:(?<!更)新|另|单独|單獨|再[开開加写寫来來]|多[开開加写寫来來]|new|another).{0,4}(?:页|頁|ページ|page)',
      caseSensitive: false,
    ).hasMatch(ask);

/// 用户这句话说了要另起一个系列。
bool asksForNewSeries(String ask) => RegExp(
  r'(?:新|另).{0,4}(?:系列|シリーズ)|(?:new|another)\s+series',
  caseSensitive: false,
).hasMatch(ask);

/// 标签上写的页码,可以是一页、几页、一段:`3`、`1,3,5-7`、`全部`。[count] 是一共几页;
/// 有一个对不上就返回 null。
Set<int>? pageNumbers(String page, int count) {
  if (RegExp(r'^(?:全部|all)$', caseSensitive: false).hasMatch(page.trim())) {
    return {for (var n = 1; n <= count; n++) n};
  }
  final out = <int>{};
  final parts = page
      .replaceAllMapped(RegExp(r'\s*(?:[-–—~～]|到|至)\s*'), (_) => '-')
      .split(RegExp(r'[,，、\s]+'))
      .where((p) => p.isNotEmpty);
  for (final part in parts) {
    final ends = [for (final n in part.split('-')) int.tryParse(n) ?? 0];
    if (ends.length > 2 || ends.first < 1 || ends.last > count) return null;
    if (ends.last < ends.first) return null;
    for (var n = ends.first; n <= ends.last; n++) {
      out.add(n);
    }
  }
  return out.isEmpty ? null : out;
}

/// 几个页码写成给人看的样子:三页以上连着的缩成一段,`1-20`、`2、3`。
String pageRanges(Iterable<int> numbers, String separator) {
  final all = numbers.toList()..sort();
  final out = <String>[];
  for (var i = 0; i < all.length;) {
    var j = i;
    while (j + 1 < all.length && all[j + 1] == all[j] + 1) {
      j++;
    }
    if (j - i >= 2) {
      out.add('${all[i]}-${all[j]}');
    } else {
      out.addAll([for (var k = i; k <= j; k++) '${all[k]}']);
    }
    i = j + 1;
  }
  return out.join(separator);
}

/// 行首的分段标注,例如「【主体】」。里面没有字的是 [freeMark]。
final _label = RegExp(r'^【([^】\n]{0,12})】[ \t]*', multiLine: true);

/// 脱离了分段的文字那一行的开头:它自己占一处,但不画成分段框,也没有标注。
const freeMark = '【】';

/// 回复正文里照成稿格式写的行(行首【标注】后面跟着提示词,或〔译〕行)去掉。
/// 模型有时把成稿在正文里再抄一遍,回复里已经有成稿卡片时这些行是重复的。
/// 「【主体】这段改了」这种在说话的行也会去掉,所以只在有成稿卡片时用。
String dropDraftLines(String prose) => prose
    .split('\n')
    .where((l) {
      final t = l.trimLeft();
      return !_zhLine.hasMatch(t) &&
          !RegExp(r'^【[^】\n]{1,12}】\s*\S').hasMatch(t);
    })
    .join('\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// 用户起的标注整理成 [_label] 认得的样子:去掉【】和换行,最多 12 个字。
String sectionLabel(String name) {
  final clean = name.replaceAll(RegExp(r'[【】\r\n]'), '').trim();
  return clean.length > 12 ? clean.substring(0, 12).trim() : clean;
}

/// 去掉每行开头的分段标注和中文对照行:它们只给人看,不进交付的提示词。
/// [atLineStart] 为 false 表示 [text] 是从一行中间开始的,开头那个【】不算标注。
String stripSectionLabels(String text, {bool atLineStart = true}) => text
    .replaceAll(_zhInBody, '')
    .replaceAllMapped(_label, (m) => m.start == 0 && !atLineStart ? m[0]! : '');

/// 只去掉中文对照行,标注留着(给模型看同系列别的页时用:对照占一半字数,模型用不上)。
String stripGlossLines(String text) => text.replaceAll(_zhInBody, '');

/// 成稿一栏文字里的一段:[start] 是标注的开头,[textStart] 是标注后面正文的开头,
/// [textEnd] 是提示词正文的末尾,[end] 是这段的末尾(含中文对照,不含和下一段之间的换行)。
/// [zh] 是中文对照,没有就是空串。
typedef SectionSpan = ({
  String label,
  int start,
  int textStart,
  int textEnd,
  int end,
  String zh,
});

/// 英文后面括号里只有中日文的注释:`Si (小葱)`。
final _hanNote = RegExp(
  r'(?<=[A-Za-z0-9.])\s*[(（]\s*[぀-ヿ一-鿿]'
  r'[぀-ヿ一-鿿·・、,，\s]*[)）]',
);

/// 去掉英文提示词里 `Si (小葱)` 这样的中文注释(用户反馈:模型把角色的中文名夹进了提示词,
/// 只靠系统提示管不住)。引号里的是要画出来的字,不动;〔译〕行和整行都是中文的不动。
// ponytail: 只管括号里的。不带括号直接写「小葱 stands」的认不出来,靠 Skill 里的要求。
String stripHanNotes(String text) => text
    .split('\n')
    .map((line) {
      if (line.startsWith(zhMark) || _isHan(line)) return line;
      return line.replaceAllMapped(_hanNote, (m) {
        final quotes = RegExp('["“”]').allMatches(line.substring(0, m.start));
        return quotes.length.isOdd ? m[0]! : '';
      });
    })
    .join('\n');

/// 布局 JSON 的描述和角色卡做同样的清理;name(给人看的)和 text(要画出来的字)不动。
String _cleanLayoutJson(String json) {
  final Object? read;
  try {
    read = jsonDecode(json);
  } on FormatException {
    return json;
  }
  if (read is! Map) return json;
  Object? clean(Object? v) => v is String ? stripHanNotes(v) : v;
  Map<dynamic, dynamic> caption(Map<dynamic, dynamic> m) => {
    ...m,
    if (m.containsKey('caption')) 'caption': clean(m['caption']),
  };
  final summary = read['summary'];
  final items = read['items'];
  final next = jsonEncode({
    ...read,
    if (summary is Map)
      'summary': {
        ...caption(summary),
        if (summary['cast'] is Map)
          'cast': (summary['cast'] as Map).map((k, v) => MapEntry(k, clean(v))),
      },
    if (items is List)
      'items': [for (final i in items) i is Map ? caption(i) : i],
  });
  // 没东西可清时原样留着,不把模型排好的版式改掉。
  return next == jsonEncode(read) ? json : next;
}

/// 局部改布局的几项:描述、换上去的字、角色卡里的同样清理,别的不动。
String _cleanEditJson(String json) {
  final Object? read;
  try {
    read = jsonDecode(json);
  } on FormatException {
    return json;
  }
  Object? clean(Object? v, [String key = '']) => switch (v) {
    final List l => [for (final e in l) clean(e)],
    final Map m => {
      for (final MapEntry(key: k, :value) in m.entries)
        k: clean(value, key == 'cast' ? 'cast.' : '$k'),
    },
    final String s when const {'caption', 'with', 'cast.'}.contains(key) =>
      stripHanNotes(s),
    _ => v,
  };
  final next = jsonEncode(clean(read));
  return next == jsonEncode(read) ? json : next;
}

final _editBlock = RegExp(r'(<edit-layout\b[^>]*>)([\s\S]*?)(</edit-layout>)');
final _draftBlock = RegExp(r'(<draft\b[^>]*>)([\s\S]*?)(</draft>)');
final _layoutBlock = RegExp(r'(<layout\b[^>]*>)([\s\S]*?)(</layout>)');

/// 给程序看的标签(带「-」的和下面几个)的开头,连同属性。普通的 HTML 标签不算。
final _tagHead = RegExp(
  r'<(?:draft|layout|layers|storyboard|[a-z]+(?:-[a-z]+)+)\s[^<>\n]*>',
);

/// 一个属性:直引号的、别种引号的、没引号的。
final _anyAttr = RegExp(
  r'''([a-z]+)\s*=\s*(?:"[^"\n]*"|["“”„‟″＂「『]([^"“”„‟″＂「」『』]*)["“”„‟″＂」』]|['‘’]([^'‘’]*)['‘’]|([^\s"“”„‟″＂「」『』'‘’<>=]+))''',
);

/// 标签里的属性一律换成直引号,后面拆标签的只认这一种(2026-12-27 用户反馈:DeepSeek 把复制页的标签
/// 写成 `<draft page=“8-10” copy=“系列 7”>`,程序不认,页没复制,标签还露在回复里)。
String straightTags(String reply) => reply.replaceAllMapped(
  _tagHead,
  (tag) => tag[0]!.replaceAllMapped(_anyAttr, (m) {
    final value = m[2] ?? m[3] ?? m[4];
    return value == null ? m[0]! : '${m[1]}="$value"';
  }),
);

/// 回复说完后,把标签的引号理直([straightTags]),清理里面每一份 `<draft>` 和 `<layout>`。
/// 写 Skill、Preset 的回复只理引号:它正文里的例子不是成稿。
String cleanReplyPrompts(String raw) {
  final reply = straightTags(raw);
  if (reply.contains('<new-skill') || reply.contains('<new-preset')) {
    return reply;
  }
  return reply
      .replaceAllMapped(
        _draftBlock,
        (m) => '${m[1]}${stripHanNotes(m[2]!)}${m[3]}',
      )
      .replaceAllMapped(
        _layoutBlock,
        (m) => '${m[1]}\n${_cleanLayoutJson(m[2]!.trim())}\n${m[3]}',
      )
      .replaceAllMapped(
        _editBlock,
        (m) => '${m[1]}\n${_cleanEditJson(m[2]!.trim())}\n${m[3]}',
      );
}

final _wordOrHan = RegExp(r'[a-z]{5,}|[一-鿿]{2,}');
final _han = RegExp(r'[一-鿿]');

/// 一段提示词的词:英文取 5 个字母以上的(with、hair 这种到处都有),中文两个字两个字地取。
Set<String> _promptWords(String text) => {
  for (final m in _wordOrHan.allMatches(text.toLowerCase()))
    if (_han.hasMatch(m[0]!))
      for (var i = 0; i + 2 <= m[0]!.length; i++) m[0]!.substring(i, i + 2)
    else
      m[0]!,
};

/// [text] 是一串逗号隔开的标签(不是句子):至少 [minParts] 段,平均每段不超过 3.5 个词。
bool isTagStyle(String text, {int minParts = 4}) {
  final parts = text.split(',');
  return parts.length >= minParts &&
      text.trim().split(RegExp(r'\s+')).length / parts.length <= 3.5;
}

bool _isHan(String text) =>
    _han.allMatches(text).length * 3 >
    text.replaceAll(RegExp(r'\s'), '').length;

/// 整篇重写的 [next] 是不是和 [current] 已经不是一张画:写法相同(都是标签或都是句子、
/// 语言相同),用词却几乎不重合。转标签、翻译虽然也整篇变,但写法变了,不算。
/// [newImage] 是用户这次发了图:这时门槛放宽,用词一半以上还在才算同一张画
/// (照图改发色、服装时大部分词不变;照新图复刻时词大多换了,角色、风格的词还会留一些)。
// ponytail: 按用词估的。同一张画换一套说法、或两张画碰巧用词相近时会认错;
// 认错的后果只是多开一页,或者照旧提出待确认改动,都不丢东西。
bool looksLikeAnotherPicture(
  String current,
  String next, {
  bool newImage = false,
}) {
  final a = stripSectionLabels(current), b = stripSectionLabels(next);
  if (isTagStyle(a) != isTagStyle(b) || _isHan(a) != _isHan(b)) return false;
  final x = _promptWords(a), y = _promptWords(b);
  if (x.length < _minPromptWords || y.length < _minPromptWords) return false;
  final smaller = x.length < y.length ? x.length : y.length;
  return x.intersection(y).length / smaller <
      (newImage ? _samePictureWithImage : _samePictureOverlap);
}

const _minPromptWords = 8;
const _samePictureOverlap = 0.25;
const _samePictureWithImage = 0.5;

/// 按行首的标注把一栏文字切成几段;一个标注都没有时返回空列表。
/// 第一个标注前面的文字自成一段(标注为空串)。
List<SectionSpan> sectionSpans(String text) {
  final marks = _label.allMatches(text).toList();
  if (marks.isEmpty) return const [];
  SectionSpan span(String label, int start, int textStart, int end) {
    final at = text.substring(textStart, end).indexOf('\n$zhMark');
    final textEnd = at < 0 ? end : textStart + at;
    return (
      label: label,
      start: start,
      textStart: textStart,
      textEnd: textEnd,
      end: end,
      zh: at < 0 ? '' : text.substring(textEnd + 1 + zhMark.length, end),
    );
  }

  final first = marks.first.start;
  return [
    if (first > 0 && text.substring(0, first).trim().isNotEmpty)
      span('', 0, 0, first - 1),
    for (final (i, m) in marks.indexed)
      span(
        m[1]!.trim(),
        m.start,
        m.end,
        i + 1 < marks.length ? marks[i + 1].start - 1 : text.length,
      ),
  ];
}

/// 让 [base] 里标注为 [label] 的那一段变得和 [target] 里的一样,别的段不动:
/// 两边都有就换成 [target] 的;只有 [target] 有就加进来,位置跟着 [target] 里的先后;
/// 只有 [base] 有就删掉。逐段采纳、逐段驳回都靠它。
String applySection(String base, String target, String label) {
  final theirs = sectionSpans(target);
  final pieces = [
    for (final s in sectionSpans(base))
      (label: s.label, text: base.substring(s.start, s.end)),
  ];
  final mine = pieces.indexWhere((p) => p.label == label);
  final at = theirs.indexWhere((s) => s.label == label);
  if (at < 0) {
    if (mine >= 0) pieces.removeAt(mine);
  } else {
    final piece = (
      label: label,
      text: target.substring(theirs[at].start, theirs[at].end),
    );
    if (mine >= 0) {
      pieces[mine] = piece;
    } else {
      // 插在 [target] 里排它前面、这边也有的最近那一段后面;找不到就放最前。
      var slot = 0;
      for (var k = at - 1; k >= 0 && slot == 0; k--) {
        slot = pieces.indexWhere((p) => p.label == theirs[k].label) + 1;
      }
      pieces.insert(slot, piece);
    }
  }
  return pieces.map((p) => p.text).join('\n');
}

/// [text] 的每一行(空行不算)是不是都已经在 [body] 里了。
bool containsLines(String body, String text) {
  final have = body.split('\n').toSet();
  return text.split('\n').every((l) => l.trim().isEmpty || have.contains(l));
}

/// 一段的短名,显示在引用标签上:有标注用标注,没有就截开头一小截。
String sectionTitle(String section) {
  final m = _label.matchAsPrefix(section);
  final label = m?[1]?.trim() ?? '';
  if (label.isNotEmpty) return label;
  final text = m == null ? section : section.substring(m.end);
  return text.length > 12 ? '${text.substring(0, 12)}…' : text;
}

/// 流式生成时 [tag] 可能只到了一半(比如 `<dra`),先不显示出来。
String _withoutPartial(String text, String tag) {
  for (var n = tag.length - 1; n > 0; n--) {
    if (text.endsWith(tag.substring(0, n))) {
      return text.substring(0, text.length - n);
    }
  }
  return text;
}

/// 把回复里新写的 Skill(整篇 SKILL.md)拆出来;没有时 skill 为 null。
/// [complete] 为 false 表示结束标签还没到(还在生成,或被停在半路)。
/// 拆剩下的 [prose] 再交给 [splitDraft]:Skill 正文里举例用的 `<draft>` 不能被当成成稿。
/// 新写的 Preset(`<new-preset>`)同理,也从 [prose] 里拆掉,要它的用 [splitNewPreset]。
({String prose, String? skill, bool complete}) splitNewSkill(String reply) {
  final skill = _splitMade(reply, 'new-skill');
  return (
    prose: _splitMade(skill.prose, 'new-preset').prose,
    skill: skill.text,
    complete: skill.complete,
  );
}

/// 回复里新写的 Preset(开头一段 `---` 包着的 name / base / temperature,后面是系统提示)。
({String prose, String? text, bool complete}) splitNewPreset(String reply) =>
    _splitMade(reply, 'new-preset');

({String prose, String? text, bool complete}) _splitMade(
  String reply,
  String tag,
) {
  final open = '<$tag>';
  final close = '</$tag>';
  final end = reply.lastIndexOf(close);
  // 开始标签要独占一行的开头,而且取结束标签前最近的那个:
  // 模型在前面的话里提到这个标签时,不会被当成开头。
  // 前面垫一个换行后,找到的换行位置正好就是标签在 [reply] 里的位置。
  final start = '\n$reply'.lastIndexOf('\n$open', end < 0 ? reply.length : end);
  if (start < 0) {
    return (prose: _withoutPartial(reply, open), text: null, complete: false);
  }
  final from = start + open.length;
  final closed = end >= from;
  var inner =
      (closed
              ? reply.substring(from, end)
              : _withoutPartial(reply.substring(from), close))
          .trim();
  // 有的模型会把整篇再套一层代码块。
  if (inner.startsWith('```')) {
    final firstBreak = inner.indexOf('\n');
    inner = firstBreak < 0 ? '' : inner.substring(firstBreak + 1);
    if (inner.trimRight().endsWith('```')) {
      inner = inner.trimRight();
      inner = inner.substring(0, inner.length - 3);
    }
    inner = inner.trim();
  }
  return (
    prose: [
      reply.substring(0, start).trim(),
      if (closed) reply.substring(end + close.length).trim(),
    ].where((s) => s.isNotEmpty).join('\n\n'),
    text: inner,
    complete: closed,
  );
}

/// 把一条回复拆成给人看的话和其中的新成稿;没有成稿时 draft 为 null。
/// 回复里有好几份时取最后一份,要全部的用 [splitDrafts]。
({String prose, AgentDraft? draft}) splitDraft(String reply) {
  final (:prose, :drafts) = splitDrafts(reply);
  return (prose: prose, draft: drafts.lastOrNull);
}

/// 把一条回复拆成给人看的话和其中的每一份新成稿(一份去一页)。
/// 只有最后一份可能是不完整的(还在生成,或被停在半路)。
/// [tag] 换成 [showPromptTag] 时拆的是只给用户看的提示词,写法相同。
({String prose, List<AgentDraft> drafts}) splitDrafts(
  String reply, {
  String tag = 'draft',
}) {
  final open0 = _openOf(tag);
  final close = '</$tag>';
  final prose = <String>[];
  final drafts = <AgentDraft>[];
  var pos = 0;
  while (true) {
    final end = reply.indexOf(close, pos);
    final rest = reply.substring(pos, end < 0 ? reply.length : end);
    // 取离结束标签最近的那个开头:模型在前面的话里提到这个标签时,不会被当成成稿的开头。
    final open = open0.allMatches(rest).lastOrNull;
    if (open == null) {
      prose.add(end < 0 ? rest.replaceFirst(_halfOf(tag), '') : rest);
      if (end < 0) break;
      pos = end + close.length;
      continue;
    }
    prose.add(rest.substring(0, open.start));
    final inner = rest.substring(open.end);
    final sections = _draftSections(
      end < 0 ? _withoutPartial(inner, close) : inner,
    );
    final flags = (open[1] ?? '')
        .replaceAll(_attr, '')
        .trim()
        .split(RegExp(r'\s+'));
    final delete = flags.contains('delete');
    final attrs = {
      for (final a in _attr.allMatches(open[1] ?? '')) a[1]!: a[2]!.trim(),
    };
    final move = attrs['move'] ?? attrs['copy'];
    if (sections.isNotEmpty || end < 0 || delete || move != null) {
      drafts.add(
        AgentDraft(
          // 删页、挪页的里面写了什么都不算。
          sections: delete || move != null ? const [] : sections,
          complete: end >= 0,
          page: attrs['page'],
          name: attrs['name'],
          series: attrs['series'],
          replace: flags.contains('replace'),
          delete: delete,
          move: move,
          copy: move != null && attrs['move'] == null,
          from: attrs['from'],
          total: int.tryParse(attrs['total'] ?? ''),
          only: {
            for (final l in (attrs['only'] ?? '').split(RegExp('[,，、]')))
              if (l.trim().isNotEmpty) l.trim(),
          },
        ),
      );
    }
    if (end < 0) break;
    pos = end + close.length;
  }
  return (
    prose: prose.map((s) => s.trim()).where((s) => s.isNotEmpty).join('\n\n'),
    drafts: List.unmodifiable(drafts),
  );
}

/// 选项的开始标签:`<options>` 是挑一个,`<options multi>` 是可以勾好几个,
/// `<options sections>` 是从成稿的各段里勾:界面自己读出当前页的各段,标签里可以不写。
final _optionsOpen = RegExp(r'<options(?:\s+(multi|sections|form))?\s*>');
const _optionsHalves = [
  '<options multi>',
  '<options sections>',
  '<options form>',
];
const _optionsClose = '</options>';

/// 一张问卷最多几个选项(6 组 × 4 个,多出来的不显示)。
const _maxFormOptions = 24;

/// 模型有时会顺手加上列表符号或序号。
final _optionMark = RegExp(r'^(?:[-*•]|\d+[.、)])\s*');

/// 选项里的分类小标题:`# 风格`。
final _optionHeading = RegExp(r'^#+\s*(.+)$');

/// 回复里给用户点的选项。[sections] 为真时是挑成稿里的哪几段(也算多选)。
/// [headings] 是分类小标题:排在第几个选项前面 → 标题(多选和问卷才画)。
/// [form] 为真时是一张问卷(`<options form>`):每个小标题下面单选一个,一次交。
typedef AskedOptions = ({
  String prose,
  List<String> options,
  Map<int, String> headings,
  bool multi,
  bool sections,
  bool form,
});

/// 把回复里给用户点的选项拆出来:一行一个,显示成按钮,点了就当成用户的回答发出去。
/// [multi] 为真时是多选:勾上几个(或全选)再一起发。
/// 没写完(还在生成、被停在半路)的不算,免得按钮一个个蹦出来又变。
AskedOptions splitOptions(String reply) {
  final open = _optionsOpen.allMatches(reply).lastOrNull;
  if (open == null) {
    return (
      prose: _optionsHalves.fold(reply, _withoutPartial),
      options: const [],
      headings: const {},
      multi: false,
      sections: false,
      form: false,
    );
  }
  final start = open.start;
  final from = open.end;
  final form = open[1] == 'form';
  final multi = open[1] != null && !form;
  final sections = open[1] == 'sections';
  final end = reply.indexOf(_optionsClose, from);
  final prose = [
    reply.substring(0, start).trim(),
    if (end >= 0) reply.substring(end + _optionsClose.length).trim(),
  ].where((s) => s.isNotEmpty).join('\n\n');
  if (end < 0) {
    return (
      prose: prose,
      options: const [],
      headings: const {},
      multi: multi,
      sections: sections,
      form: form,
    );
  }
  final options = <String>[];
  final headings = <int, String>{};
  for (final raw in reply.substring(from, end).split('\n')) {
    final line = raw.trim().replaceFirst(_optionMark, '');
    if (line.isEmpty) continue;
    final heading = _optionHeading.firstMatch(line);
    if (heading != null) {
      headings[options.length] = heading[1]!;
    } else if (options.length <
        (form
            ? _maxFormOptions
            : multi
            ? 12
            : 6)) {
      options.add(line);
    }
  }
  return (
    multi: multi,
    sections: sections,
    form: form,
    prose: prose,
    options: List.unmodifiable(options),
    headings: Map.unmodifiable(headings),
  );
}

/// 给每道题多加一个「让 AI 自己决定」([label] 是这句话):单选加在最后,
/// 表单里每道题各加一个;多选、挑成稿的段不加;模型自己已经给了这种选项的也不加。
AskedOptions withAiChoice(AskedOptions asked, String label) {
  if (asked.options.isEmpty || asked.sections || asked.multi) return asked;
  bool has(Iterable<String> options) => options.any(
    (o) => o == label || RegExp('自己决定|自己決定|你决定|你決定|AI 决定|AI 決定').hasMatch(o),
  );
  if (!asked.form) {
    return has(asked.options)
        ? asked
        : (
            prose: asked.prose,
            options: List.unmodifiable([...asked.options, label]),
            headings: asked.headings,
            multi: asked.multi,
            sections: asked.sections,
            form: asked.form,
          );
  }
  // 表单:headings 的键是这道题第一个选项的下标,一题一题重排。
  final starts = asked.headings.keys.toList()..sort();
  if (starts.isEmpty || starts.first != 0) starts.insert(0, 0);
  final options = <String>[];
  final headings = <int, String>{};
  for (final (i, start) in starts.indexed) {
    final end = i + 1 < starts.length ? starts[i + 1] : asked.options.length;
    final group = asked.options.sublist(start, end);
    if (asked.headings[start] case final h?) headings[options.length] = h;
    options.addAll(group);
    if (group.isNotEmpty && !has(group)) options.add(label);
  }
  return (
    prose: asked.prose,
    options: List.unmodifiable(options),
    headings: Map.unmodifiable(headings),
    multi: asked.multi,
    sections: asked.sections,
    form: asked.form,
  );
}

/// 成稿标签里的文字按行拆成几段。
List<DraftSection> _draftSections(String inner) {
  final sections = <DraftSection>[];
  for (final raw in inner.replaceAll(_zhInline, '\n').split('\n')) {
    final line = raw.trim();
    // 有的模型会顺手套一层代码块。
    if (line.isEmpty || line.startsWith('```')) continue;
    final m = _label.matchAsPrefix(line);
    final z = _zhLine.matchAsPrefix(line);
    String join(String a, String b) => a.isEmpty ? b : '$a $b';
    if (m != null) {
      sections.add((label: m[1]!.trim(), text: line.substring(m.end), zh: ''));
    } else if (sections.isEmpty) {
      sections.add((label: '', text: line, zh: ''));
    } else if (z != null || sections.last.zh.isNotEmpty) {
      // 中文对照,以及它后面折下来的行。
      final last = sections.removeLast();
      final more = z == null ? line : line.substring(z.end);
      sections.add((
        label: last.label,
        text: last.text,
        zh: join(last.zh, more),
      ));
    } else {
      // 没有标注的行接在上一段后面。
      final last = sections.removeLast();
      sections.add((label: last.label, text: join(last.text, line), zh: ''));
    }
  }
  return List.unmodifiable(sections);
}

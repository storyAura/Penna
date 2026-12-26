import 'dart:convert';

/// 角色的一套服装:名字和这套衣服的提示词。提示词可以拆成部件(见 [outfitParts])。
typedef CharacterOutfit = ({String name, String prompt});

/// 一套服装里的一件:「上」「中」「下」「全身」或用户起的名字,和它的提示词。
typedef OutfitPart = ({String name, String text});

/// 「通用」这张卡的名字:放大家都能穿的衣服,没有长相(2026-12-26 用户要求)。
const sharedCard = '通用';

final _part = RegExp(r'【([^】\n]{1,40})】');

/// 一套服装拆成的几件(2026-12-26 用户要求按需分上、中、下):写成「【上】…【下】…」的照先后
/// 一件一个;没拆的整套算一件,名字是空的。
List<OutfitPart> outfitParts(String prompt) {
  final marks = _part.allMatches(prompt).toList();
  final head = prompt.substring(0, marks.firstOrNull?.start).trim();
  return [
    if (head.isNotEmpty || marks.isEmpty) (name: '', text: head),
    for (final (i, m) in marks.indexed)
      (
        name: m[1]!.trim(),
        text: prompt
            .substring(m.end, marks.elementAtOrNull(i + 1)?.start)
            .trim(),
      ),
  ];
}

/// [outfitParts] 反过来。
String joinOutfit(Iterable<OutfitPart> parts) =>
    [for (final p in parts) p.name.isEmpty ? p.text : '【${p.name}】${p.text}']
        .join(' ');

/// 几段词接成一句:前一段没有标点收尾的补逗号。
String joinPhrases(Iterable<String> parts) {
  final out = StringBuffer();
  for (final p in parts.map((s) => s.trim())) {
    if (p.isEmpty) continue;
    if (out.isNotEmpty) {
      out.write(RegExp(r'[.!?。,，;]$').hasMatch('$out') ? ' ' : ', ');
    }
    out.write(p);
  }
  return '$out';
}

/// 不带部件标记的整套服装:出图、交给工作区的 Agent 时用。
String flatOutfit(String prompt) =>
    joinPhrases(outfitParts(prompt).map((p) => p.text));

/// 整个长相:性别、年龄接上特征;特征里已经写了的不重复。
String looksOf(String gender, String age, String traits) => joinPhrases([
  for (final s in [gender, age])
    if (!traits.toLowerCase().contains(s.trim().toLowerCase())) s,
  traits,
]);

/// 角色的性别、年龄(2026-12-26 用户要求),和原创角色的设定(2026-12-11 用户要求,
/// 给以后的角色创作工作台打底):是不是原创、性格、口癖、配色。
typedef CharacterPersona = ({
  String gender,
  String age,
  bool original,
  String personality,
  String catchphrase,
  String palette,
});

/// 没有设定。
const noPersona = (
  gender: '',
  age: '',
  original: false,
  personality: '',
  catchphrase: '',
  palette: '',
);

/// 一个角色的内容(不含编号、图、时间)。[prompt] 是「特征」(长相),
/// [clothing] 是默认的穿着(服装 1,[clothingName] 是它的名字),
/// [outfits] 是另几套服装(JSON 里的 Clothing-2、Clothing-3…)。
/// [custom] 是「用户自定义」:照官方立绘转成的英文描述(2026-12-10 用户要求),
/// 写提示词时优先于特征和默认服装;[tag] 是它挂着的内置角色(Danbooru 名),没有是空串。
/// [persona] 是原创角色的设定。
typedef CharacterEntry = ({
  String name,
  String ip,
  String alias,
  String intro,
  String prompt,
  String clothing,
  String clothingName,
  List<CharacterOutfit> outfits,
  String custom,
  String tag,
  CharacterPersona persona,
});

/// 角色的标准 JSON 写法:导出、导入、Agent 存角色、存盘都用它。
/// Name、ip、Traits、Clothing 总是写;Alias、Intro、Clothing-name、Clothing-N、Clothing-N-name、
/// Custom、Tag、Gender、Age、Original、Personality、Catchphrase、Palette 有才写。
Map<String, Object> characterToJson(CharacterEntry c) => {
  'Name': c.name,
  'ip': c.ip,
  if (c.alias.isNotEmpty) 'Alias': c.alias,
  if (c.intro.isNotEmpty) 'Intro': c.intro,
  if (c.persona.gender.isNotEmpty) 'Gender': c.persona.gender,
  if (c.persona.age.isNotEmpty) 'Age': c.persona.age,
  'Traits': c.prompt,
  'Clothing': c.clothing,
  if (c.clothingName.isNotEmpty) 'Clothing-name': c.clothingName,
  for (final (i, o) in c.outfits.indexed) ...{
    'Clothing-${i + 2}': o.prompt,
    if (o.name.isNotEmpty) 'Clothing-${i + 2}-name': o.name,
  },
  if (c.custom.isNotEmpty) 'Custom': c.custom,
  if (c.tag.isNotEmpty) 'Tag': c.tag,
  if (c.persona.original) 'Original': true,
  if (c.persona.personality.isNotEmpty) 'Personality': c.persona.personality,
  if (c.persona.catchphrase.isNotEmpty) 'Catchphrase': c.persona.catchphrase,
  if (c.persona.palette.isNotEmpty) 'Palette': c.persona.palette,
};

final _outfitKey = RegExp(r'^clothing-(\d+)$');

/// 从一个 JSON 对象读出角色;键不分大小写,值是数组的拼成逗号隔开的一串。
/// 不是对象、没有名字或没有特征的返回 null([sharedCard] 不用写特征)。
CharacterEntry? characterFromJson(Object? json) {
  if (json is! Map) return null;
  final m = {
    for (final e in json.entries) '${e.key}'.trim().toLowerCase(): e.value,
  };
  String text(String key) => switch (m[key]) {
    final String v => v.trim(),
    final num v => '$v',
    final List v => v.whereType<String>().map((s) => s.trim()).join(', '),
    _ => '',
  };
  final slots = [
    for (final k in m.keys)
      if (_outfitKey.firstMatch(k) case final hit?)
        if (int.parse(hit[1]!) >= 2) int.parse(hit[1]!),
  ]..sort();
  final entry = (
    name: text('name'),
    ip: text('ip'),
    alias: text('alias'),
    intro: text('intro'),
    prompt: text('traits'),
    clothing: text('clothing'),
    clothingName: text('clothing-name'),
    outfits: List<CharacterOutfit>.unmodifiable([
      for (final n in slots)
        if ((name: text('clothing-$n-name'), prompt: text('clothing-$n'))
            case final o when o.name.isNotEmpty || o.prompt.isNotEmpty)
          o,
    ]),
    custom: text('custom'),
    tag: text('tag'),
    persona: (
      gender: text('gender'),
      age: text('age'),
      original: switch (m['original']) {
        final bool v => v,
        final String v => const {'true', 'yes', '是', '原创'}.contains(v.trim()),
        _ => false,
      },
      personality: text('personality'),
      catchphrase: text('catchphrase'),
      palette: text('palette'),
    ),
  );
  return entry.name.isEmpty || entry.prompt.isEmpty && entry.name != sharedCard
      ? null
      : entry;
}

/// 读一段 JSON 文字:一个角色对象、角色数组,或 {"characters": [...]};
/// 外面包着 ``` 代码块也认。读不出 JSON 抛 [FormatException],其中不合格的条目跳过。
List<CharacterEntry> parseCharacters(String text) {
  final body = text
      .trim()
      .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
      .replaceFirst(RegExp(r'\s*```$'), '');
  final json = jsonDecode(body);
  final list = switch (json) {
    final List l => l,
    {'characters': final List l} => l,
    final Map one => [one],
    _ => const [],
  };
  return [for (final c in list) ?characterFromJson(c)];
}

/// 导出成文件的那段文字:角色数组,缩进两格。
String exportCharacters(Iterable<CharacterEntry> cards) =>
    const JsonEncoder.withIndent('  ')
        .convert([for (final c in cards) characterToJson(c)]);

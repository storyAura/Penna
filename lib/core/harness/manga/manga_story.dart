import 'dart:convert';

import '../../../l10n/l10n.dart';
import 'manga_story_blocks.dart';

export 'manga_story_blocks.dart';

/// 漫画分镜「故事」模式(实验性功能「创意生成」,2026-12-19 用户要求;同一天改版,
/// 样子是用户从三张样稿里挑的 A「积木卡片」):一句想法 → 第 1 步故事设定(一块块拼)→
/// 第 2 步大故事(一整篇)→ 第 3 步故事流程(几场戏、每页画什么)→
/// 第 4 步分页分格(写成 `<storyboard>`,放进分镜)。每步停下来给用户看、改,点「下一步」才写下一步。
/// Agent 交前三步用 `<manga-story>`(不叫 story:拆半截标签时 `<story` 会对上 `<storyboard`)。
const mangaStoryTag = 'manga-story';

/// 篇幅的几个选项(页);0 是由 Agent 定。
const mangaStoryLengths = [4, 8, 16, 0];

/// 拿存过的大故事写新的:几种用法(存中文原文,显示时 `tr`)。
const mangaStoryModes = ['续写', '改编', '同世界新故事'];

/// 故事里的一个人:名字、身份、性格和想要什么。
typedef MangaRole = ({String name, String role, String want});

/// 大故事的一段:小标题和正文。
typedef MangaPart = ({String title, String text});

/// 从哪个存过的故事来的:[mode] 是 [mangaStoryModes] 里的一种。
typedef MangaStoryBase = ({String mode, String title, String text});

/// 故事流程里的一场戏。[pages] 是它的每一页画什么(至少一页),第几页由前面几场的页数算出来。
/// [part] 是对应大故事的第几段(从 1 数,0 是没对上)。
class MangaScene {
  const MangaScene({
    this.beat = '',
    this.title = '',
    this.place = '',
    this.cast = '',
    this.events = '',
    this.mood = '',
    this.pages = const [''],
    this.climax = false,
    this.note = '',
    this.part = 0,
  });

  /// 起、承、转、合这类;[place] 是时间地点,[events] 发生什么,[mood] 情绪从什么到什么,
  /// [note] 翻页钩子这类提醒。
  final String beat, title, place, cast, events, mood, note;
  final List<String> pages;
  final bool climax;
  final int part;

  List<String> get castNames => [
    for (final n in cast.split(RegExp('[、,,/]')))
      if (n.trim().isNotEmpty) n.trim(),
  ];

  MangaScene copyWith({
    String? beat,
    String? title,
    String? place,
    String? cast,
    String? events,
    String? mood,
    List<String>? pages,
    bool? climax,
    String? note,
    int? part,
  }) => MangaScene(
    beat: beat ?? this.beat,
    title: title ?? this.title,
    place: place ?? this.place,
    cast: cast ?? this.cast,
    events: events ?? this.events,
    mood: mood ?? this.mood,
    pages: List.unmodifiable(pages ?? this.pages),
    climax: climax ?? this.climax,
    note: note ?? this.note,
    part: part ?? this.part,
  );

  Map<String, Object?> toJson() => {
    'beat': beat,
    'title': title,
    'place': place,
    'cast': cast,
    'events': events,
    'mood': mood,
    'pages': pages,
    if (climax) 'climax': true,
    if (note.isNotEmpty) 'note': note,
    if (part > 0) 'part': part,
  };

  static MangaScene? fromJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => _text(j[k], 800);
    final written = [
      for (final p in (j['pages'] is List ? j['pages'] as List : const []).take(
        60,
      ))
        _text(p is Map ? p['text'] ?? p['note'] : p, 400),
    ];
    // 旧的只写了从第几页到第几页:照页数留空页。
    final from = j['from'], to = j['to'];
    final count = from is int && to is int ? (to - from + 1).clamp(1, 60) : 1;
    final part = j['part'];
    return MangaScene(
      beat: _text(j['beat'], 8),
      title: s('title'),
      place: s('place'),
      cast: s('cast'),
      events: s('events'),
      mood: s('mood'),
      pages: List.unmodifiable(
        written.isEmpty ? List.filled(count, '') : written,
      ),
      climax: j['climax'] == true,
      note: s('note'),
      part: part is int && part > 0 ? part : 0,
    );
  }
}

/// 用户说过的一句修改要求:改的是第几步、原话。
typedef MangaWish = ({int step, String text});

/// 一部作品的故事。[step] 是写到了第几步(0 还没开始,1 设定,2 大故事,3 流程,4 分镜)。
class MangaStory {
  const MangaStory({
    this.idea = '',
    this.length = 8,
    this.base,
    this.blocks = defaultMangaBlocks,
    this.cast = const [],
    this.parts = const [],
    this.scenes = const [],
    this.step = 0,
    this.wishes = const [],
    this.flowOld = false,
  });

  /// 用户的一句话或故事;[length] 篇幅(页,0 是由 Agent 定);[base] 是拿哪个旧故事写的。
  final String idea;
  final int length;
  final MangaStoryBase? base;

  /// 第 1 步:一块块设定和角色。
  final List<MangaBlock> blocks;
  final List<MangaRole> cast;

  /// 第 2 步:大故事分几段。
  final List<MangaPart> parts;

  /// 第 3 步:几场戏。
  final List<MangaScene> scenes;
  final int step;

  /// 用户说过的修改要求和改的是第几步,先说的在前;写后面的步骤时一起交给 Agent
  /// (2026-12-19 用户要求)。
  final List<MangaWish> wishes;

  /// 流程排好之后大故事又改过:流程还是照旧的那版排的。
  final bool flowOld;

  /// 流程排了几页(没有场景时是篇幅)。
  int get pageCount => scenes.isEmpty
      ? length
      : scenes.fold(0, (sum, s) => sum + s.pages.length);

  /// 第 [i] 场是第几页到第几页(从 1 数)。
  ({int from, int to}) pagesOf(int i) {
    final from =
        1 + scenes.take(i).fold<int>(0, (sum, s) => sum + s.pages.length);
    return (from: from, to: from + scenes[i].pages.length - 1);
  }

  /// 第 [page] 页(从 1 数)是第几场的;流程里没有是 null。
  int? sceneAt(int page) {
    var end = 0;
    for (final (i, s) in scenes.indexed) {
      end += s.pages.length;
      if (page <= end) return i;
    }
    return null;
  }

  /// 大故事一整篇的字(复制、存档、给 Agent 看都用它)。
  String get fullText => [
    for (final p in parts)
      [p.title, p.text].where((t) => t.trim().isNotEmpty).join('\n'),
  ].where((t) => t.isNotEmpty).join('\n\n');

  /// 大故事多少字(不算空白)。
  int get wordCount => parts.fold(
    0,
    (sum, p) => sum + p.text.replaceAll(RegExp(r'\s'), '').length,
  );

  bool get hasFull => parts.any((p) => p.text.trim().isNotEmpty);

  /// 有东西可写了:有想法、有旧故事,或设定里写了哪怕一项(2026-12-19 用户反馈:
  /// 什么都没写也能点「开始」)。
  bool get hasSeed =>
      idea.trim().isNotEmpty ||
      base != null ||
      cast.any((c) => c.name.trim().isNotEmpty) ||
      blocks.any((b) => !b.isEmpty);

  /// 第 [n] 步有内容了没有(按内容看,自己手写的也算)。
  bool done(int n) => switch (n) {
    1 => cast.isNotEmpty || blocks.any((b) => !b.isEmpty),
    2 => hasFull,
    3 => scenes.isNotEmpty,
    _ => step >= 4,
  };

  /// 能不能请 Agent 写第 [n] 步:前面得先有东西。旧文件没有大故事但有流程,也能接着分页。
  bool canWrite(int n) => switch (n) {
    1 || 2 => hasSeed,
    3 => hasFull,
    _ => scenes.isNotEmpty,
  };

  /// 设定里空着的几块(请 Agent 补的就是它们)。
  List<String> get blanks => [
    if (!cast.any((c) => c.name.trim().isNotEmpty)) '角色',
    for (final b in blocks)
      if (b.isEmpty) b.name,
  ];

  MangaStory copyWith({
    String? idea,
    int? length,
    MangaStoryBase? Function()? base,
    List<MangaBlock>? blocks,
    List<MangaRole>? cast,
    List<MangaPart>? parts,
    List<MangaScene>? scenes,
    int? step,
    List<MangaWish>? wishes,
    bool? flowOld,
  }) => MangaStory(
    idea: idea ?? this.idea,
    length: length ?? this.length,
    base: base == null ? this.base : base(),
    blocks: List.unmodifiable(blocks ?? this.blocks),
    cast: List.unmodifiable(cast ?? this.cast),
    parts: List.unmodifiable(parts ?? this.parts),
    scenes: List.unmodifiable(scenes ?? this.scenes),
    step: step ?? this.step,
    wishes: List.unmodifiable(wishes ?? this.wishes),
    flowOld: flowOld ?? this.flowOld || parts != null && this.scenes.isNotEmpty,
  );

  /// 记下用户改第 [n] 步时说的话。太长的截断,只留最近的 20 条。
  MangaStory withWish(int n, String text) {
    final next = [...wishes, (step: n, text: _text(text, 500))];
    return copyWith(
      wishes: next.length > 20 ? next.sublist(next.length - 20) : next,
    );
  }

  /// 换掉同名的一块,没有就接在后面。
  MangaStory withBlock(MangaBlock b) => copyWith(
    blocks: blocks.any((x) => x.name == b.name)
        ? [for (final x in blocks) x.name == b.name ? b : x]
        : [...blocks, b],
  );

  /// 换掉第 [i] 场。
  MangaStory withScene(int i, MangaScene scene) =>
      withScenes([...scenes.take(i), scene, ...scenes.skip(i + 1)]);

  /// 用户改了场次、页数:篇幅跟着流程走(由 Agent 定的不动)。
  MangaStory withScenes(List<MangaScene> next) {
    final s = copyWith(scenes: next);
    return length == 0 || next.isEmpty ? s : s.copyWith(length: s.pageCount);
  }

  /// 把第 [scene] 场的第 [page] 页往前([dir] 是 -1)或往后挪一页;到头了就挪进隔壁那场。
  /// 挪不动(到头了、这场只剩一页)返回 null。
  MangaStory? movePage(int scene, int page, int dir) {
    final pages = [...scenes[scene].pages], to = page + dir;
    final moved = pages.removeAt(page);
    if (to >= 0 && to <= pages.length) {
      pages.insert(to, moved);
      return withScene(scene, scenes[scene].copyWith(pages: pages));
    }
    final next = scene + dir;
    if (pages.isEmpty || next < 0 || next >= scenes.length) return null;
    final other = scenes[next].pages;
    return withScenes([
      for (final (i, s) in scenes.indexed)
        if (i == scene)
          s.copyWith(pages: pages)
        else if (i == next)
          s.copyWith(pages: dir < 0 ? [...other, moved] : [moved, ...other])
        else
          s,
    ]);
  }

  // 草稿可能还不足以让 Agent 开始写,但已经有用户改过的篇幅、积木或角色。
  bool get isEmpty =>
      step == 0 &&
      length == 8 &&
      !hasSeed &&
      cast.isEmpty &&
      parts.isEmpty &&
      scenes.isEmpty &&
      wishes.isEmpty &&
      blocks.length == defaultMangaBlocks.length &&
      blocks.indexed.every((e) => e.$2.name == defaultMangaBlocks[e.$1].name);

  Map<String, Object?> toJson() => {
    'idea': idea,
    'length': length,
    if (base case final b?)
      'base': {'mode': b.mode, 'title': b.title, 'text': b.text},
    'blocks': [for (final b in blocks) b.toJson()],
    'cast': [
      for (final c in cast) {'name': c.name, 'role': c.role, 'want': c.want},
    ],
    'parts': [
      for (final p in parts) {'title': p.title, 'text': p.text},
    ],
    'scenes': [for (final s in scenes) s.toJson()],
    'step': step,
    if (wishes.isNotEmpty)
      'wishes': [
        for (final w in wishes) {'step': w.step, 'text': w.text},
      ],
    if (flowOld) 'flowOld': true,
  };

  static MangaStory fromJson(Object? j) {
    if (j is! Map) return const MangaStory();
    String s(String k) => j[k] is String ? j[k] as String : '';
    final length = j['length'];
    final step = j['step'] is int ? j['step'] as int : 0;
    final base = j['base'];
    // 第一版的故事没有积木和大故事:三项设定搬成积木,步数往后挪一步。
    final old = j['blocks'] is! List;
    return MangaStory(
      idea: s('idea'),
      length: length is int ? length.clamp(0, 99) : 8,
      base: base is Map && base['text'] is String
          ? (
              mode: '${base['mode'] ?? mangaStoryModes.first}',
              title: '${base['title'] ?? ''}',
              text: base['text'] as String,
            )
          : null,
      blocks: old
          ? [
              for (final b in defaultMangaBlocks)
                b.copyWith(
                  text: switch (b.name) {
                    '主题' => s('theme'),
                    '冲突' => s('conflict'),
                    '结局' => s('ending'),
                    _ => '',
                  },
                ),
            ]
          : _withFixed(_blocks(j['blocks'])),
      cast: _cast(j['cast'] ?? j['characters'], draft: true),
      parts: _parts(j['parts']),
      scenes: List.unmodifiable([
        for (final x in j['scenes'] as List? ?? const [])
          ?MangaScene.fromJson(x),
      ]),
      step: (old && step >= 2 ? step + 1 : step).clamp(0, 4),
      wishes: List.unmodifiable([
        if (j['wishes'] case final List list)
          for (final w in list.take(20))
            if (w is Map && w['step'] is int && _text(w['text'], 500) != '')
              (step: w['step'] as int, text: _text(w['text'], 500)),
      ]),
      flowOld: j['flowOld'] == true,
    );
  }
}

String _text(Object? v, int max) {
  final t = v is String ? v.trim() : (v is List ? v.join('、') : '');
  return t.length > max ? t.substring(0, max) : t;
}

List<MangaBlock> _blocks(Object? j) => [
  if (j is List)
    for (final b in j.take(40)) ?MangaBlock.fromJson(b),
];

/// 固定的几块少了就补在前面。
List<MangaBlock> _withFixed(List<MangaBlock> blocks) => List.unmodifiable([
  for (final k in mangaBlockKinds)
    if (k.fixed && !blocks.any((b) => b.name == k.name)) MangaBlock(k.name),
  ...blocks,
]);

/// 角色:一个个对象;写成一段字的(第一版)一行一个「名字 · 身份、性格」。
List<MangaRole> _cast(Object? j, {bool draft = false}) => List.unmodifiable([
  if (j is List)
    for (final c in j.take(20))
      if (c is Map && (draft || _text(c['name'], 40).isNotEmpty))
        (
          name: _text(c['name'], 40),
          role: _text(c['role'], 200),
          want: _text(c['want'], 400),
        ),
  if (j is String)
    for (final line in j.split('\n').take(20))
      if (line.trim().isNotEmpty)
        (
          name: line.split('·').first.trim(),
          role: '',
          want: line.split('·').skip(1).join('·').trim(),
        ),
]);

List<MangaPart> _parts(Object? j) => List.unmodifiable([
  if (j is List)
    for (final p in j.take(40))
      if (p is Map)
        (title: _text(p['title'], 60), text: _text(p['text'], 8000)),
]);

/// 大故事是长文字,模型常在 JSON 的字符串里直接换行:读之前换成 `\n`。
Object? _decode(String raw) {
  final out = StringBuffer();
  var inside = false, escaped = false;
  for (final c
      in raw
          .trim()
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .split('')) {
    if (inside && !escaped && c.codeUnitAt(0) < 0x20) {
      out.write(switch (c) {
        '\n' => r'\n',
        '\t' => r'\t',
        _ => '',
      });
      continue;
    }
    if (c == '"' && !escaped) inside = !inside;
    escaped = inside && c == r'\' && !escaped;
    out.write(c);
  }
  try {
    return jsonDecode('$out');
  } on FormatException {
    return null;
  }
}

/// 读 `<manga-story>` 的 JSON 并放进 [story];读不了是 null。[title] 是 Agent 给的作品名,
/// [step] 是写的哪一步。只写了要改的:设定按名字换,`at` 是只换第几段、第几场。
({MangaStory story, String title, String note, int step})? applyStoryReply(
  MangaStory story,
  String json,
) {
  final j = _decode(json);
  if (j is! Map) return null;
  final step = j['step'];
  // 改前面的步骤不把后面写好的当成没写。
  int reached(int n) => story.step > n ? story.step : n;
  ({MangaStory story, String title, String note, int step}) out(
    MangaStory s,
    String note,
  ) => (
    story: s.copyWith(step: reached(step as int)),
    title: _text(j['title'], 60),
    note: note,
    step: step,
  );
  // 只换第几个:对不上的不放。
  List<T>? splice<T>(List<T> old, List<T> fresh) {
    if (j['at'] == null) return fresh;
    final at = j['at'];
    if (at is! int || at < 1 || at > old.length) return null;
    return [...old.take(at - 1), ...fresh, ...old.skip(at)];
  }

  switch (step) {
    case 1:
      final blocks = _blocks(j['blocks']);
      final cast = _cast(j['cast']);
      if (blocks.isEmpty && cast.isEmpty) return null;
      var next = cast.isEmpty ? story : story.copyWith(cast: cast);
      for (final b in blocks) {
        next = next.withBlock(b);
      }
      return out(next, tr('写好了故事设定'));
    case 2:
      final fresh = _parts(j['parts']);
      if (!fresh.any((p) => p.text.isNotEmpty)) return null;
      final parts = splice(story.parts, fresh);
      if (parts == null) return null;
      final next = story.copyWith(parts: parts);
      return out(
        next,
        j['at'] == null
            ? tr('写好了大故事:{0} 段 · {1} 字', [parts.length, next.wordCount])
            : tr('改好了大故事第 {0} 段', [j['at'] as int]),
      );
    case 3:
      final fresh = [
        for (final x
            in (j['scenes'] is List ? j['scenes'] as List : const []).take(40))
          ?MangaScene.fromJson(x),
      ];
      if (fresh.isEmpty) return null;
      final scenes = splice(story.scenes, fresh);
      if (scenes == null) return null;
      final next = j['at'] == null
          ? story.copyWith(scenes: scenes, flowOld: false)
          : story.withScenes(scenes);
      return out(
        next,
        j['at'] == null
            ? tr('排好了故事流程:{0} 场 · {1} 页', [scenes.length, next.pageCount])
            : tr('改好了第 {0} 场', [j['at'] as int]),
      );
    default:
      return null;
  }
}

/// 拿存过的故事 [old] 写新的:角色照旧,设定按 [mode] 留下还用得上的,别的空出来。
MangaStory storyFrom(MangaStory old, String title, String mode) {
  // 新的一篇要重新想的几块;改编是同一个故事换讲法,都先留着。
  const renewed = {'主题', '冲突', '结局', '伏笔', '转折', '关键道具', '标志性画面'};
  return MangaStory(
    length: old.length,
    base: (mode: mode, title: title, text: old.fullText),
    cast: old.cast,
    blocks: List.unmodifiable([
      for (final b in old.blocks)
        mode != '改编' && renewed.contains(b.name) ? MangaBlock(b.name) : b,
    ]),
  );
}

/// 系统提示里的【故事】:用户改过的样子,Agent 以它为准。
String mangaStoryView(MangaStory s) {
  if (s.isEmpty) return '';
  final lines = [
    '【故事】(用户在「故事」里看到、改过的样子,以这里为准;写到第 ${s.step} 步)',
    if (s.idea.trim().isNotEmpty) '用户的想法:${s.idea.trim()}',
    '篇幅:${s.length == 0 ? '由你定' : '${s.length} 页'}',
    // 旧故事只在写设定、大故事时用得上。
    if (s.base case final b? when s.scenes.isEmpty)
      '原来的故事(这次是「${b.mode}」)「${b.title}」:\n${_text(b.text, 8000)}',
    '设定:',
    '- 角色:${s.cast.isEmpty ? '(空)' : ''}',
    for (final c in s.cast)
      '  ${[c.name, c.role, c.want].where((t) => t.trim().isNotEmpty).join(' · ')}',
    for (final b in s.blocks) '- ${b.line}',
    if (s.hasFull) ...[
      '大故事:',
      for (final (i, p) in s.parts.indexed)
        '第 ${i + 1} 段 ${p.title}\n${p.text}',
    ],
    if (s.scenes.isNotEmpty) ...[
      '流程:',
      for (final (i, c) in s.scenes.indexed) ...[
        '第 ${i + 1} 场 [${c.beat}] ${c.title}${c.climax ? ' · 高潮' : ''}'
            '${c.part > 0 ? ' · 对应大故事第 ${c.part} 段' : ''}',
        '  时间地点:${c.place};出场:${c.cast};情绪:${c.mood}',
        '  发生什么:${c.events}${c.note.isEmpty ? '' : '\n  提醒:${c.note}'}',
        for (final (k, p) in c.pages.indexed)
          '  第 ${s.pagesOf(i).from + k} 页:${p.isEmpty ? '(没写)' : p}',
      ],
    ],
  ];
  return lines.join('\n');
}

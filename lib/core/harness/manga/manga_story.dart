import 'dart:convert';

import '../../../l10n/l10n.dart';

/// 漫画分镜「故事」模式(实验性功能「创意生成」,2026-12-19 用户要求,样子是用户从三张样稿里挑的 B):
/// 一句话或一个故事 → 第 1 步故事设定 → 第 2 步故事流程(几场戏、各占哪几页)→
/// 第 3 步分页分格(写成 `<storyboard>`,放进分镜)。每步停下来给用户看、改,点「下一步」才写下一步。
/// Agent 交前两步用 `<manga-story>`(不叫 story:拆半截标签时 `<story` 会对上 `<storyboard`)。
const mangaStoryTag = 'manga-story';

/// 篇幅的几个选项(页);0 是由 Agent 定。
const mangaStoryLengths = [4, 8, 16, 0];

/// 故事流程里的一场戏。[from]、[to] 是第几页到第几页(从 1 数)。
class MangaScene {
  const MangaScene({
    this.beat = '',
    this.title = '',
    this.place = '',
    this.cast = '',
    this.events = '',
    this.mood = '',
    this.from = 1,
    this.to = 1,
    this.climax = false,
    this.note = '',
  });

  /// 起、承、转、合这类;[place] 是时间地点,[events] 发生什么,[mood] 情绪从什么到什么,
  /// [note] 翻页钩子这类提醒。
  final String beat, title, place, cast, events, mood, note;
  final int from, to;
  final bool climax;

  MangaScene copyWith({
    String? beat,
    String? title,
    String? place,
    String? cast,
    String? events,
    String? mood,
    int? from,
    int? to,
    bool? climax,
    String? note,
  }) => MangaScene(
    beat: beat ?? this.beat,
    title: title ?? this.title,
    place: place ?? this.place,
    cast: cast ?? this.cast,
    events: events ?? this.events,
    mood: mood ?? this.mood,
    from: from ?? this.from,
    to: to ?? this.to,
    climax: climax ?? this.climax,
    note: note ?? this.note,
  );

  Map<String, Object?> toJson() => {
    'beat': beat,
    'title': title,
    'place': place,
    'cast': cast,
    'events': events,
    'mood': mood,
    'from': from,
    'to': to,
    if (climax) 'climax': true,
    if (note.isNotEmpty) 'note': note,
  };

  static MangaScene? fromJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => _text(j[k], 400);
    final from = _page(j['from']) ?? 1;
    return MangaScene(
      beat: _text(j['beat'], 8),
      title: s('title'),
      place: s('place'),
      cast: s('cast'),
      events: _text(j['events'], 1000),
      mood: s('mood'),
      from: from,
      to: (_page(j['to']) ?? from).clamp(from, 999),
      climax: j['climax'] == true,
      note: s('note'),
    );
  }
}

/// 一部作品的故事。[step] 是写到了第几步(0 还没开始,1 设定,2 流程,3 分镜)。
class MangaStory {
  const MangaStory({
    this.idea = '',
    this.length = 8,
    this.theme = '',
    this.characters = '',
    this.conflict = '',
    this.ending = '',
    this.structure = '',
    this.scenes = const [],
    this.step = 0,
  });

  /// 用户的一句话或故事;[length] 篇幅(页,0 是由 Agent 定)。
  final String idea;
  final int length;

  /// 第 1 步:主题、角色(一行一个)、冲突、结局。
  final String theme, characters, conflict, ending;

  /// 第 2 步:结构(起承转合、三幕)和几场戏。
  final String structure;
  final List<MangaScene> scenes;
  final int step;

  /// 流程排到第几页(没有场景时是篇幅)。
  int get pageCount => scenes.isEmpty
      ? length
      : scenes.map((s) => s.to).reduce((a, b) => a > b ? a : b);

  MangaStory copyWith({
    String? idea,
    int? length,
    String? theme,
    String? characters,
    String? conflict,
    String? ending,
    String? structure,
    List<MangaScene>? scenes,
    int? step,
  }) => MangaStory(
    idea: idea ?? this.idea,
    length: length ?? this.length,
    theme: theme ?? this.theme,
    characters: characters ?? this.characters,
    conflict: conflict ?? this.conflict,
    ending: ending ?? this.ending,
    structure: structure ?? this.structure,
    scenes: List.unmodifiable(scenes ?? this.scenes),
    step: step ?? this.step,
  );

  /// 换掉第 [i] 场。
  MangaStory withScene(int i, MangaScene scene) =>
      copyWith(scenes: [...scenes.take(i), scene, ...scenes.skip(i + 1)]);

  bool get isEmpty => step == 0 && idea.isEmpty;

  Map<String, Object?> toJson() => {
    'idea': idea,
    'length': length,
    'theme': theme,
    'characters': characters,
    'conflict': conflict,
    'ending': ending,
    'structure': structure,
    'scenes': [for (final s in scenes) s.toJson()],
    'step': step,
  };

  static MangaStory fromJson(Object? j) {
    if (j is! Map) return const MangaStory();
    String s(String k) => j[k] is String ? j[k] as String : '';
    final length = j['length'];
    final step = j['step'];
    return MangaStory(
      idea: s('idea'),
      length: length is int ? length.clamp(0, 99) : 8,
      theme: s('theme'),
      characters: s('characters'),
      conflict: s('conflict'),
      ending: s('ending'),
      structure: s('structure'),
      scenes: List.unmodifiable([
        for (final x in j['scenes'] as List? ?? const [])
          ?MangaScene.fromJson(x),
      ]),
      step: step is int ? step.clamp(0, 3) : 0,
    );
  }
}

String _text(Object? v, int max) {
  final t = v is String ? v.trim() : (v is List ? v.join('、') : '');
  return t.length > max ? t.substring(0, max) : t;
}

int? _page(Object? v) => v is int && v > 0 ? v.clamp(1, 999) : null;

/// 读 `<manga-story>` 的 JSON 并放进 [story];读不了是 null。[title] 是 Agent 给的作品名。
({MangaStory story, String title, String note})? applyStoryReply(
  MangaStory story,
  String json,
) {
  final Object? j;
  try {
    j = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (j is! Map) return null;
  final title = _text(j['title'], 60);
  if (j['step'] == 1) {
    return (
      story: story.copyWith(
        theme: _text(j['theme'], 400),
        characters: _text(j['characters'], 2000),
        conflict: _text(j['conflict'], 600),
        ending: _text(j['ending'], 600),
        step: 1,
      ),
      title: title,
      note: tr('写好了故事设定'),
    );
  }
  final scenes = [
    for (final x in (j['scenes'] as List? ?? const []).take(40))
      ?MangaScene.fromJson(x),
  ];
  if (j['step'] != 2 || scenes.isEmpty) return null;
  return (
    story: story.copyWith(
      structure: _text(j['structure'], 20),
      scenes: scenes,
      step: 2,
    ),
    title: title,
    note: tr('排好了故事流程:{0} 场 · {1} 页', [
      scenes.length,
      scenes.map((s) => s.to).reduce((a, b) => a > b ? a : b),
    ]),
  );
}

/// 系统提示里的【故事】:用户改过的样子,Agent 以它为准。
String mangaStoryView(MangaStory s) {
  if (s.isEmpty) return '';
  final lines = [
    '【故事】(用户在「故事」里看到、改过的样子,以这里为准;写到第 ${s.step} 步)',
    if (s.idea.isNotEmpty) '用户的想法:${s.idea}',
    '篇幅:${s.length == 0 ? '由你定' : '${s.length} 页'}',
    if (s.step >= 1) ...[
      '主题:${s.theme}',
      '角色:\n${s.characters}',
      '冲突:${s.conflict}',
      '结局:${s.ending}',
    ],
    if (s.step >= 2) ...[
      '结构:${s.structure}',
      for (final (i, c) in s.scenes.indexed)
        '第 ${i + 1} 场 [${c.beat}] ${c.title} · 第 ${c.from}–${c.to} 页'
            '${c.climax ? ' · 高潮' : ''}\n'
            '  时间地点:${c.place};出场:${c.cast};情绪:${c.mood}\n'
            '  发生什么:${c.events}${c.note.isEmpty ? '' : '\n  提醒:${c.note}'}',
    ],
  ];
  return lines.join('\n');
}

/// 点「开始」「重写这一步」「下一步」时发进对话的话。
String mangaStoryRequest(MangaStory s, int step) => switch (step) {
  1 => tr('故事创作 · 第 1 步「故事设定」:{0}\n篇幅:{1}', [
    s.idea,
    s.length == 0 ? tr('由你定') : tr('{0} 页', [s.length]),
  ]),
  2 => tr('故事创作 · 第 2 步「故事流程」:照故事设定排成几场戏,分到各页。'),
  _ => tr('故事创作 · 第 3 步「分页分格」:照故事流程一页页写出分镜。'),
};

/// 分镜 Agent 系统提示里的写法(功能开着时)。参考:ハコ書き(先排场景再画分镜)、
/// 起承转合 / 三幕、高潮在三分之二处、翻页揭晓、McCloud 的格间转场、心理活动要变成看得见的动作。
const mangaStoryGuide =
    '【故事创作】用户可以在「故事」里分三步创作漫画:故事设定 → 故事流程 → 分页分格。'
    '用户的消息以「故事创作 · 第 N 步」开头时只写那一步,写完用一两句话说写了什么,停下等用户看、改;'
    '不要接着写下一步,也不要先问问题(缺的自己补)。【故事】里是用户改过的样子,以它为准。\n'
    '第 1 步 故事设定:从用户的想法里提炼,在回复最后写\n'
    '<$mangaStoryTag>{"step": 1, "title": "作品名", "theme": "一句话主题", '
    '"characters": "每行一个:名字 · 身份、性格、想要什么", '
    '"conflict": "主角想要什么、挡着的是什么", "ending": "结局落在哪"}</$mangaStoryTag>\n'
    '第 2 步 故事流程:照设定排成几场戏,在回复最后写\n'
    '<$mangaStoryTag>{"step": 2, "structure": "起承转合", "scenes": [{"beat": "起", "title": "场景名", '
    '"place": "时间 · 地点", "cast": "出场的人", "events": "发生什么", "mood": "好奇 → 心跳", '
    '"from": 1, "to": 2, "climax": false, "note": "第 2 页末格留钩子"}]}</$mangaStoryTag>\n'
    '- 短篇(8 页以内)用起承转合,四场左右;更长的用三幕(铺垫、对抗、解决),场数随篇幅加。'
    '高潮放在大约三分之二处,标 climax。\n'
    '- 每场写清时间地点、出场的人、发生什么、情绪从什么变到什么、占第几到第几页;'
    '场与场的页连着排,最后一页等于篇幅。\n'
    '- 漫画只能画看得见的东西:心里想的写成表情、动作或一句台词;交代背景的长段落拆进对话和画面里。\n'
    '- 揭晓、反转放在翻页后的第一格,前一页最后一格留钩子(写进 note)。\n'
    '第 3 步 分页分格:照流程一页页写 <storyboard>,每一页都写,characters 写全设定里的角色。'
    '平稳的段落一页五六格;情绪最高的一格画大(emphasis 80 以上),高潮那页格数少一些;'
    '相邻的格多用同一场景里换个看点(人 → 手 → 窗外)接上,换时间地点时先用全景交代;'
    '台词只留推进剧情的,一格最多两个气泡。';

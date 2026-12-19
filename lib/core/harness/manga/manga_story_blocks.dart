/// 故事设定里的一块块「积木」(2026-12-19 用户要求:设定能自己拼,有几块是固定的)。
library;

/// 一种积木:名字和选项存中文原文(显示时 `tr`,在 l10n_test 的清单里)。
/// [options] 是能点选的词;[ends] 是滑块两头的词(有它就是滑块,0–100)。
/// [fixed] 的总在,拿不掉。
typedef MangaBlockKind = ({
  String name,
  String hint,
  List<String> options,
  List<String> ends,
  bool fixed,
});

MangaBlockKind _kind(
  String name,
  String hint, {
  List<String> options = const [],
  List<String> ends = const [],
  bool fixed = false,
}) => (name: name, hint: hint, options: options, ends: ends, fixed: fixed);

final mangaBlockKinds = <MangaBlockKind>[
  _kind('主题', '这个故事想说什么', fixed: true),
  _kind('冲突', '主角想要什么,什么挡着', fixed: true),
  _kind('结局', '故事落在哪里', options: ['温暖', '遗憾', '反转', '开放', '悲剧'], fixed: true),
  _kind(
    '基调',
    '整体的气氛',
    options: ['清新', '治愈', '搞笑', '热血', '浪漫', '悬疑', '压抑', '恐怖'],
  ),
  _kind('时代与地点', '什么年代、在哪里、什么季节'),
  _kind('节奏', '', ends: ['舒缓', '紧凑']),
  _kind(
    '题材',
    '哪一类故事',
    options: ['日常', '校园', '恋爱', '冒险', '奇幻', '科幻', '推理', '古风', '都市'],
  ),
  _kind('世界观', '这个世界和现实哪里不一样'),
  _kind('人物关系', '谁和谁是什么关系,会怎么变'),
  _kind('反派与阻力', '谁或什么在和主角作对'),
  _kind('关键道具', '推动剧情的东西'),
  _kind('伏笔', '先埋下什么,到哪里揭开'),
  _kind('转折', '哪一刻情况变了'),
  _kind('回忆', '过去发生过什么'),
  _kind('视角', '跟着谁看', options: ['主角视角', '旁观者', '多人轮换', '全知旁白']),
  _kind('台词风格', '说话的样子', options: ['少台词', '口语', '文艺', '吐槽', '多旁白']),
  _kind('画面风格', '画出来的样子', options: ['黑白网点', '赛璐璐', '水彩', '厚涂', '复古']),
  _kind('色调', '整部的颜色', options: ['暖色', '冷色', '低饱和', '高对比', '黑白']),
  _kind('标志性画面', '一定要有的那一幕'),
  _kind('不要出现', '要避开的内容'),
];

/// 名字对上的那种积木;自定义的是 null。
MangaBlockKind? mangaBlockKind(String name) =>
    mangaBlockKinds.where((k) => k.name == name).firstOrNull;

/// 设定里的一块:点选的词、写的字、滑块的值(0–100,没动过是 null)。
class MangaBlock {
  const MangaBlock(
    this.name, {
    this.tags = const [],
    this.text = '',
    this.level,
  });

  final String name, text;
  final List<String> tags;
  final int? level;

  bool get isEmpty => tags.isEmpty && text.trim().isEmpty && level == null;

  MangaBlock copyWith({List<String>? tags, String? text, int? level}) =>
      MangaBlock(
        name,
        tags: List.unmodifiable(tags ?? this.tags),
        text: text ?? this.text,
        level: level ?? this.level,
      );

  /// 给 Agent 看的一行(空着的写「(空)」)。
  String get line {
    final ends = mangaBlockKind(name)?.ends ?? const [];
    final parts = [
      if (tags.isNotEmpty) tags.join('、'),
      if (level != null)
        ends.length == 2 ? '$level(0 ${ends[0]},100 ${ends[1]})' : '$level',
      if (text.trim().isNotEmpty) text.trim(),
    ];
    return '$name:${parts.isEmpty ? '(空)' : parts.join(';')}';
  }

  Map<String, Object?> toJson() => {
    'name': name,
    if (tags.isNotEmpty) 'tags': tags,
    if (text.isNotEmpty) 'text': text,
    if (level != null) 'level': level,
  };

  static MangaBlock? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    final name = (j['name'] as String).trim();
    if (name.isEmpty || name.length > 20) return null;
    final level = j['level'];
    final text = j['text'];
    return MangaBlock(
      name,
      tags: List.unmodifiable([
        for (final t in (j['tags'] is List ? j['tags'] as List : const []).take(
          12,
        ))
          if (t is String && t.trim().isNotEmpty && t.length <= 20) t.trim(),
      ]),
      text: text is! String
          ? ''
          : text.length > 1200
          ? text.substring(0, 1200)
          : text,
      level: level is num ? level.round().clamp(0, 100) : null,
    );
  }
}

/// 新故事自带的几块:固定的三块,加上基调、时代与地点、节奏(能拿掉)。
const defaultMangaBlocks = [
  MangaBlock('主题'),
  MangaBlock('冲突'),
  MangaBlock('结局'),
  MangaBlock('基调'),
  MangaBlock('时代与地点'),
  MangaBlock('节奏'),
];

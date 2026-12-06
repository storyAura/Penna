/// SillyTavern 发来的剧情在主聊天里的那条消息:写法([storyAsk])和拆法([parseStoryAsk])。
/// 对话里把它画成来源卡片(`chat_story_card.dart`),写给模型的要求不显示。
library;

/// 消息开头的记号,认它就知道是 SillyTavern 发来的。
const storyAskMark = '【SillyTavern 发来的一段剧情】';

const _contextHead = '【背景】\n';
const _askHead = '【用户的话】\n';
const _storyHead = '【剧情】\n';

/// 发进主聊天的话(发给模型的,不翻译)。[ask] 是剧情前用户发的那句话(2026-12-06 用户要求:
/// 先弄清用户想看什么,再参考剧情)。各段里的 HTML 标签(状态栏、折叠块)去掉,留文字。
String storyAsk(String story, String context, {String ask = ''}) => [
  '$storyAskMark给它配一张插画:'
      '${ask.trim().isEmpty ? '' : '先看【用户的话】,弄清用户想看到什么,再'}'
      '读懂剧情,挑最有画面感的那一刻,直接写成稿放进眼前这一页并出图。'
      '不用问我,不接着写剧情,不另起系列。背景和剧情里写了角色的外貌、服装就照着写。',
  if (context.trim().isNotEmpty) '$_contextHead${_plain(context)}',
  if (ask.trim().isNotEmpty) '$_askHead${_plain(ask)}',
  '$_storyHead${_plain(story)}',
].join('\n\n');

/// 拆回背景、用户的话和剧情(没有的是空串);不是 [storyAsk] 写的消息返回 null。
({String context, String ask, String story})? parseStoryAsk(String text) {
  if (!text.startsWith(storyAskMark)) return null;
  final at = {
    for (final h in [_contextHead, _askHead, _storyHead])
      h: text.indexOf('\n\n$h'),
  };
  if (at[_storyHead]! < 0) return null;
  // 每段到下一段的标题为止(三段的先后是固定的)。
  String part(String head) {
    final start = at[head]!;
    if (start < 0) return '';
    final ends = [
      for (final i in at.values)
        if (i > start) i,
    ];
    final end = ends.isEmpty
        ? text.length
        : ends.reduce((a, b) => a < b ? a : b);
    return text.substring(start + 2 + head.length, end).trim();
  }

  return (
    context: part(_contextHead),
    ask: part(_askHead),
    story: part(_storyHead),
  );
}

String _plain(String text) => text
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
    .trim();

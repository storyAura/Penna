/// SillyTavern 发来的剧情在主聊天里的那条消息:写法([storyAsk])和拆法([parseStoryAsk])。
/// 对话里把它画成来源卡片(`chat_story_card.dart`),写给模型的要求不显示。
library;

/// 消息开头的记号,认它就知道是 SillyTavern 发来的。
const storyAskMark = '【SillyTavern 发来的一段剧情】';

const _contextHead = '【背景】\n';
const _storyHead = '【剧情】\n';

/// 发进主聊天的话(发给模型的,不翻译)。故事和背景里的 HTML 标签(状态栏、折叠块)去掉,留文字。
String storyAsk(String story, String context) => [
  '$storyAskMark给它配一张插画:读懂剧情,挑最有画面感的那一刻,'
      '直接写成稿放进眼前这一页并出图。不用问我,不接着写剧情,不另起系列。'
      '背景和剧情里写了角色的外貌、服装就照着写。',
  if (context.trim().isNotEmpty) '$_contextHead${_plain(context)}',
  '$_storyHead${_plain(story)}',
].join('\n\n');

/// 拆回背景和剧情;不是 [storyAsk] 写的消息返回 null。
({String context, String story})? parseStoryAsk(String text) {
  if (!text.startsWith(storyAskMark)) return null;
  final s = text.indexOf('\n\n$_storyHead');
  if (s < 0) return null;
  final c = text.indexOf('\n\n$_contextHead');
  return (
    context: c < 0 || c > s
        ? ''
        : text.substring(c + 2 + _contextHead.length, s).trim(),
    story: text.substring(s + 2 + _storyHead.length).trim(),
  );
}

String _plain(String text) => text
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
    .trim();

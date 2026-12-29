import 'package:flutter/foundation.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/providers/llm_http.dart';
import '../../../core/harness/thinking.dart';
import '../../../l10n/l10n.dart';

/// Agent 提的一份工作流改动:改哪个工作流([flow] 是它的 id)、改哪几处、到哪一步了。
typedef FlowEditNote = ({String flow, List<String> changes, String state});

/// [FlowEditNote.state]:等用户点头、改了、用户不要、改了又撤销。
const flowEditAsk = 'ask',
    flowEditDone = 'done',
    flowEditNo = 'no',
    flowEditBack = 'back';

/// 发出时决定图片范围。连续点选沿用上一问，工具回执不算新一轮。
enum ChatImageScope { history, turn, followUp }

/// 只改请求副本；不读旧图文件，不丢文本附件，也不改变消息下标。
List<ChatMessage> chatImageHistory(List<ChatMessage> history) {
  final start = history.lastIndexWhere(
    (m) => m.fromUser && !m.tool && m.imageScope != ChatImageScope.followUp,
  );
  if (start <= 0 || history[start].imageScope != ChatImageScope.turn) {
    return history;
  }
  List<ChatMessage>? copy;
  for (var i = 0; i < start; i++) {
    final m = history[i];
    final n = m.attachments.where((a) => a.isImage).length;
    if (n == 0) continue;
    copy ??= history.toList();
    copy[i] = m.copyWith(
      text: [if (m.text.isNotEmpty) m.text, '[历史图片 $n 张，本轮未附上]'].join('\n'),
      attachments: [
        for (final a in m.attachments)
          if (!a.isImage) a,
      ],
    );
  }
  return copy ?? history;
}

@immutable
class ChatMessage {
  const ChatMessage({
    required this.fromUser,
    required this.text,
    required this.time,
    this.toolSummary,
    this.toolDetails = const [],
    this.failed = false,
    this.stopped = false,
    this.by,
    this.skillIds = const [],
    this.attachments = const [],
    this.requestImages,
    this.imageScope = ChatImageScope.history,
    this.quote,
    this.tool = false,
    this.usage,
    this.otherReplies = const [],
    this.replyAt = 0,
    this.cut,
    this.images = const [],
    this.thinking = '',
    this.took,
    this.reviewer,
    this.flowEdit,
  });

  /// 这条回复提的工作流改动(`<edit-workflow>`,画成卡片);没提是 null。
  final FlowEditNote? flowEdit;

  /// 这条是图片自检测里看图的模型说的([reviewerSelf] / [reviewerOther]);别的消息是 null。
  /// 它算一条程序写的消息([tool]),界面上单独一行,用看图的模型的名字说话。
  final String? reviewer;

  /// 这条回复从发出请求到说完用了多久;还在写、旧存档里没记的是 null。
  final Duration? took;

  /// 模型的思考(`<think>` 或开头的「思考过程:」,见 `splitThinking`):回复说完时从
  /// [text] 里拆出来,界面上折起来;不发给模型,拆标签也看不到它。
  final String thinking;

  /// 这条回复让 ComfyUI 出的图(文件路径,在「设置 → ComfyUI」的图片位置里)。
  /// 只给用户看,不发给模型。
  final List<String> images;

  /// 这条回复没写完的原因;写完了、接口没说时是 null。
  final LlmCut? cut;

  /// 重新回复时另存的那几份:每份是这条消息后面的全部内容(可能带着查资料的几轮)。
  /// 不含眼前显示的那一份,它排在 [replyAt] 这个位置。
  final List<List<ChatMessage>> otherReplies;
  final int replyAt;

  /// 这条回复用了多少 token(接口报了才有)。
  final LlmUsage? usage;

  /// 这条不是用户写的,是程序替模型查回来的资料(标签搜索结果)。
  /// 发给模型时和用户消息一样走,界面上只显示成一行可展开的记录。
  final bool tool;

  /// 用户发这条消息时选中的那段成稿(带标注);这轮只讨论它。
  final String? quote;

  /// 这条回复是被用户打断的,可能只有半截。
  final bool stopped;

  /// 用户发这条消息时用 @ 引用的 Skill。
  final List<String> skillIds;

  /// 用户随这条消息附上的图片和文本文件。
  final List<Attachment> attachments;
  final ChatImageScope imageScope;

  /// 这份回复对应的请求图片，按请求顺序共享字节，不写入存档，也不当成用户附件重发。
  final List<Attachment>? requestImages;

  ChatMessage withRequestImages(LlmRequest request, {bool omitted = false}) {
    final images = [
      for (final group in request.images.values)
        for (final image in group)
          if (image.mime.startsWith('image/')) image,
    ];
    if (images.isEmpty && !omitted && requestImages == null) return this;
    String name(int i, String mime) {
      final ext = imageMimes.keys
          .where((k) => imageMimes[k] == mime)
          .firstOrNull;
      final label = tr('图片 {0}', [i + 1]);
      return ext == null ? label : '$label.$ext';
    }

    return copyWith(
      requestImages: List.unmodifiable([
        for (final (index, image) in images.indexed)
          Attachment.image(
            name: name(index, image.mime),
            mime: image.mime,
            bytes: image.bytes,
          ),
      ]),
    );
  }

  final bool fromUser;
  final String text;
  final DateTime time;
  final String? toolSummary;
  final List<String> toolDetails;

  /// 这条回复以出错告终;不再作为历史发给模型。
  final bool failed;

  /// 这条回复出自哪个模型(显示名)。
  final String? by;

  ChatMessage copyWith({
    String? text,
    bool? failed,
    bool? stopped,
    String? by,
    String? toolSummary,
    List<String>? toolDetails,
    LlmUsage? usage,
    List<List<ChatMessage>>? otherReplies,
    int? replyAt,
    LlmCut? cut,
    List<String>? images,
    List<Attachment>? requestImages,
    List<Attachment>? attachments,
    String? thinking,
    Duration? took,
    FlowEditNote? flowEdit,

    /// 为真时去掉 [cut](接着写的时候:这条又在写了)。
    bool uncut = false,
  }) => ChatMessage(
    fromUser: fromUser,
    text: text ?? this.text,
    time: time,
    failed: failed ?? this.failed,
    stopped: stopped ?? this.stopped,
    by: by ?? this.by,
    skillIds: skillIds,
    attachments: attachments ?? this.attachments,
    imageScope: imageScope,
    requestImages: requestImages ?? this.requestImages,
    quote: quote,
    tool: tool,
    toolSummary: toolSummary ?? this.toolSummary,
    toolDetails: toolDetails ?? this.toolDetails,
    usage: usage ?? this.usage,
    otherReplies: otherReplies ?? this.otherReplies,
    replyAt: replyAt ?? this.replyAt,
    cut: uncut ? null : cut ?? this.cut,
    images: images ?? this.images,
    thinking: thinking ?? this.thinking,
    took: took ?? this.took,
    reviewer: reviewer,
    flowEdit: flowEdit ?? this.flowEdit,
  );

  /// 存盘用。给了 [files] 才存附件(另存成文件,这里只记文件名)。
  Map<String, dynamic> toJson({AttachmentFiles? files}) => {
    if (files != null && attachments.isNotEmpty)
      'attachments': [for (final a in attachments) files.put(a)],
    'fromUser': fromUser,
    'text': text,
    'time': time.toIso8601String(),
    if (failed) 'failed': true,
    if (stopped) 'stopped': true,
    'by': ?by,
    if (skillIds.isNotEmpty) 'skillIds': skillIds,
    'quote': ?quote,
    if (tool) 'tool': true,
    if (imageScope != ChatImageScope.history) 'imageScope': imageScope.name,
    'toolSummary': ?toolSummary,
    if (usage case final u?)
      'usage': {'input': u.input, 'cached': u.cached, 'output': u.output},
    'cut': ?cut?.name,
    if (images.isNotEmpty) 'images': images,
    if (thinking.isNotEmpty) 'thinking': thinking,
    if (took case final t?) 'tookMs': t.inMilliseconds,
    'reviewer': ?reviewer,
    if (flowEdit case final e?)
      'flowEdit': {'flow': e.flow, 'changes': e.changes, 'state': e.state},
    if (otherReplies.isNotEmpty) ...{
      'otherReplies': [
        for (final reply in otherReplies)
          [for (final m in reply) m.toJson(files: files)],
      ],
      'replyAt': replyAt,
    },
  };

  /// 附件的文件没了的就不带上。
  factory ChatMessage.fromJson(
    Map<String, dynamic> j, {
    AttachmentFiles? files,
  }) => ChatMessage(
    attachments: files == null
        ? const []
        : List.unmodifiable([
            for (final a in (j['attachments'] as List?) ?? const [])
              ?files.get(a),
          ]),
    fromUser: j['fromUser'] as bool,
    text: j['text'] as String,
    time: DateTime.parse(j['time'] as String),
    failed: j['failed'] == true,
    stopped: j['stopped'] == true,
    by: j['by'] as String?,
    skillIds: List.unmodifiable(((j['skillIds'] as List?) ?? const []).cast()),
    quote: j['quote'] as String?,
    tool: j['tool'] == true,
    imageScope:
        ChatImageScope.values.asNameMap()[j['imageScope']] ??
        ChatImageScope.history,
    toolSummary: j['toolSummary'] as String?,
    usage: switch (j['usage']) {
      {'input': final int i, 'cached': final int c, 'output': final int o} => (
        input: i,
        cached: c,
        output: o,
      ),
      _ => null,
    },
    otherReplies: List.unmodifiable([
      for (final reply in (j['otherReplies'] as List?) ?? const [])
        List<ChatMessage>.unmodifiable([
          for (final m in reply as List)
            ChatMessage.fromJson(m as Map<String, dynamic>, files: files),
        ]),
    ]),
    replyAt: j['replyAt'] as int? ?? 0,
    flowEdit: switch (j['flowEdit']) {
      {
        'flow': final String flow,
        'changes': final List changes,
        'state': final String state,
      } =>
        (
          flow: flow,
          changes: List<String>.unmodifiable(changes.map((c) => '$c')),
          state: state,
        ),
      _ => null,
    },
    cut: LlmCut.values.asNameMap()[j['cut']],
    images: List.unmodifiable(((j['images'] as List?) ?? const []).cast()),
    thinking: j['thinking'] as String? ?? '',
    took: switch (j['tookMs']) {
      final int ms => Duration(milliseconds: ms),
      _ => null,
    },
    reviewer: j['reviewer'] as String?,
  );
}

/// 一条回复只写了半截(到了上限、被拦、断线、中途出错、写到一半被停了):返回写好的那部分,
/// 「接着写」时原样发回去,只让模型写后面的(2026-11-13 用户要求)。不是这种时是 null。
String? partialReply(ChatMessage m) {
  if (m.fromUser || m.tool) return null;
  if (m.cut == null && !m.failed && !m.stopped) return null;
  var text = m.text;
  if (m.failed) {
    // 出错时原因接在文字后面(换行加「[出错] …」),去掉它。
    final mark = tr('{0}\n[出错] {1}', ['', '']);
    final at = text.lastIndexOf(mark);
    if (at < 0) return null;
    text = text.substring(0, at);
  }
  return text.trim().isEmpty ? null : text;
}

/// 重新回复时从哪条消息后面重来:最后一条查询结果也算,查过的资料不用再查一遍
/// (转区域控制、本地反推再跑一次还会多出东西)。这一轮已经另存过回复时,
/// 回到存着它们的那一条:新的回复可能又查了几轮,这时最后一条已经往后挪了。
int replyAnchor(List<ChatMessage> messages) {
  final ask = messages.lastIndexWhere((m) => m.fromUser && !m.tool);
  if (ask >= 0) {
    for (var i = ask; i < messages.length; i++) {
      if (messages[i].otherReplies.isNotEmpty) return i;
    }
  }
  return messages.lastIndexWhere((m) => m.fromUser);
}

/// 第几份(从 0 数)、一共几份;只有一份时是 null。
({int at, int total})? replyPager(List<ChatMessage> messages) {
  final at = replyAnchor(messages);
  if (at < 0 || messages[at].otherReplies.isEmpty) return null;
  final anchor = messages[at];
  return (at: anchor.replyAt, total: anchor.otherReplies.length + 1);
}

/// 全部几份回复,按先后排,眼前这份也在里面。
List<List<ChatMessage>> _allReplies(List<ChatMessage> messages, int at) {
  final anchor = messages[at];
  return [
    ...anchor.otherReplies.take(anchor.replyAt),
    messages.sublist(at + 1),
    ...anchor.otherReplies.skip(anchor.replyAt),
  ];
}

/// 要重新回复时的上文:眼前这份回复收起来,新写的排在最后。
/// 出错的、一个字没写就停了的不留。还没有可以回复的消息时是 null。
// ponytail: 只有最新一轮能翻;发了下一条之后,旧的几份还存着但翻不到了,
// 因为换掉中间的回复,后面的对话就对不上了。要翻得做成分支。
List<ChatMessage>? retryHistory(List<ChatMessage> messages) {
  final at = replyAnchor(messages);
  if (at < 0) return null;
  final all = [
    for (final reply in _allReplies(messages, at))
      if (reply.isNotEmpty && !reply.last.failed && reply.last.text.isNotEmpty)
        reply,
  ];
  return [
    ...messages.take(at),
    messages[at].copyWith(
      otherReplies: List.unmodifiable(all),
      replyAt: all.length,
    ),
  ];
}

/// 换成第 [index] 份回复(从 0 数)。
List<ChatMessage> showReply(List<ChatMessage> messages, int index) {
  final at = replyAnchor(messages);
  if (at < 0) return messages;
  final all = _allReplies(messages, at);
  if (index < 0 || index >= all.length) return messages;
  return [
    ...messages.take(at),
    messages[at].copyWith(
      otherReplies: List.unmodifiable([
        for (final (i, reply) in all.indexed)
          if (i != index) reply,
      ]),
      replyAt: index,
    ),
    ...all[index],
  ];
}

/// 用户改了第 [index] 条消息后的上文:它后面的都不要了,附件、引用的 Skill 和段照旧。
/// 算一条新消息,所以时间是 [time],另存的回复也不带。不是用户自己写的消息时是 null。
List<ChatMessage>? editedHistory(
  List<ChatMessage> messages,
  int index,
  String text,
  DateTime time,
) {
  if (index < 0 || index >= messages.length) return null;
  final m = messages[index];
  if (!m.fromUser || m.tool) return null;
  return [
    ...messages.take(index),
    ChatMessage(
      fromUser: true,
      text: text,
      time: time,
      skillIds: m.skillIds,
      attachments: m.attachments,
      imageScope: m.imageScope,
      quote: m.quote,
    ),
  ];
}

/// 对话里显示的一行:一条消息,加上写它之前查标签的那几次记录。
typedef ChatRow = ({int index, ChatMessage message, List<ChatMessage> lookups});

/// 把查标签的中间步骤收起来:查了几轮,都列在最后那条回复上面,不各占一行。
/// 只是为了要查标签而发的那条回复(后面紧跟着查询结果)不显示。
List<ChatRow> foldLookups(List<ChatMessage> messages) {
  final rows = <ChatRow>[];
  var lookups = const <ChatMessage>[];
  for (final (i, m) in messages.indexed) {
    if (m.tool && m.reviewer == null) {
      lookups = [...lookups, m];
    } else if (m.fromUser ||
        i + 1 == messages.length ||
        !messages[i + 1].tool ||
        messages[i + 1].reviewer != null) {
      rows.add((index: i, message: m, lookups: lookups));
      lookups = const [];
    }
  }
  return rows;
}

/// 一场对话的名字:用户说的第一句话的第一行;还没说话就是「新对话」。
String chatTitle(List<ChatMessage> messages) {
  final first = messages
      .where((m) => m.fromUser && !m.tool && m.text.trim().isNotEmpty)
      .firstOrNull;
  if (first == null) return messages.isEmpty ? tr('新对话') : tr('未命名');
  return first.text.trim().split('\n').first;
}

/// 这些消息,连同重新回复时另存的那几份([ChatMessage.otherReplies])。
Iterable<ChatMessage> withOtherReplies(List<ChatMessage> messages) sync* {
  for (final m in messages) {
    yield m;
    for (final reply in m.otherReplies) {
      yield* withOtherReplies(reply);
    }
  }
}

/// 一场收起来的对话。
typedef ChatSession = ({String id, List<ChatMessage> messages});

/// 这场对话最后一次说话的时刻;一句都没有时用编号(开始的时刻)。
DateTime chatTime(ChatSession c) =>
    c.messages.lastOrNull?.time ??
    DateTime.fromMicrosecondsSinceEpoch(int.tryParse(c.id) ?? 0);

/// 历史列表的顺序:最近说过话的在前(用户反馈:以前按收起的先后排,
/// 显示的却是开始的时刻,看着乱)。
List<ChatSession> byRecent(Iterable<ChatSession> chats) => List.unmodifiable(
  chats.toList()..sort((a, b) => chatTime(b).compareTo(chatTime(a))),
);

/// 历史提示词里的一条:当时的成稿(带分段标注)。
typedef PromptRecord = ({DateTime time, String text});

/// 回复说完(或出错停下):把模型的思考从正文里拆到 [ChatMessage.thinking],
/// 之后拆标签、交成稿、发回给模型的都只是正文。
ChatMessage settleThinking(ChatMessage m) {
  // 回复到这里就说完了(或停了、出错了):顺手记下用了多久。
  final timed = m.took == null
      ? m.copyWith(took: DateTime.now().difference(m.time))
      : m;
  final s = splitThinking(timed.text);
  if (s.thinking.isEmpty) return timed;
  return timed.copyWith(
    text: s.rest,
    thinking: [m.thinking, s.thinking].where((t) => t.isNotEmpty).join('\n\n'),
  );
}

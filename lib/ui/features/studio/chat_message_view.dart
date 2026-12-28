import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/characters/character_dict.dart';
import '../../../core/harness/characters/official_art.dart' show findArtTag;
import '../../../core/harness/chat_peek.dart';
import '../../../core/harness/comfyui.dart' show isVideoFile, splitGenerate;
import '../../../core/harness/draft_block.dart';
import '../../../core/harness/layout.dart';
import '../../../core/harness/local/local_tools.dart';
import '../../../core/harness/manga/manga_script.dart' show storyboardTag;
import '../../../core/harness/manga/manga_story.dart' show mangaStoryTag;
import '../../../core/harness/mcp/mcp_tools.dart';
import '../../../core/harness/notebook_tags.dart';
import '../../../core/harness/soul_tags.dart';
import '../../../core/harness/story_ask.dart';
import '../../../core/harness/llm_log.dart';
import '../../../core/harness/piercing_document.dart';
import '../../../core/harness/providers/llm_http.dart' show LlmCut;
import '../../../core/harness/tags/tag_search.dart';
import '../../../core/harness/thinking.dart';
import '../../../core/harness/web_search.dart';
import '../../../data/services/config_service.dart';
import '../../../data/services/skill_store.dart';
import '../../../data/services/soul_store.dart';
import '../../core/series_tint.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'attachment_view.dart';
import 'chat_art_card.dart';
import 'chat_flow_card.dart';
import 'comfy_progress_view.dart';
import 'comfy_video_tile.dart';
import 'layout_card.dart';
import 'markdown_text.dart';
import 'mention.dart';
import 'option_pick.dart';
import 'skill_card.dart';
import 'soul_notice.dart';
import 'studio_view_model.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';

part 'chat_message_bits.dart';
part 'chat_message_timing.dart';
part 'chat_prompt_card.dart';
part 'chat_review.dart';
part 'chat_story_card.dart';

/// ComfyUI 出的图在回复下面显示多高。
const _generatedHeight = 280.0;

/// 工具记录里的一行:压成一行,太长的截掉。
String _preview(String text) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length > 80 ? '${line.substring(0, 80)}…' : line;
}

String _clock(DateTime t) =>
    [t.hour, t.minute, t.second].map((n) => '$n'.padLeft(2, '0')).join(':');

/// 回复里那份新成稿和左侧成稿的关系。
enum DraftStatus {
  /// 还没放过去,或放过去后成稿又被改了。
  ready,

  /// 已经放过去,等用户在左侧采纳或驳回。
  pending,

  /// 左侧现在就是这份。
  applied,
}

/// 用户自己打的最后一条(能就地改的那种);没有是 -1。
/// 查标签那几条、看图意见、SillyTavern 发来的剧情卡片都不算。
int lastAskIndex(List<ChatMessage> messages) => messages.lastIndexWhere(
  (m) =>
      m.fromUser &&
      !m.tool &&
      m.reviewer == null &&
      parseStoryAsk(m.text) == null,
);

/// 对话时间线里的一条消息。
class ChatMessageView extends StatelessWidget {
  const ChatMessageView({
    super.key,
    required this.message,
    required this.onAdoptDraft,
    required this.draftStatus,
    this.streaming = false,
    this.onRetry,
    this.onContinue,
    this.pager,
    this.onShowReply,
    this.onEdit,
    this.editAsk,
    this.onEditAsk,
    this.isLast = true,
    this.skillNames = const [],
    this.agentAvatar = '',
    this.userAvatar = '',
    this.userSkills = const [],
    this.onAddSkill,
    this.presets,
    this.onAdoptLayout,
    this.onFindArt,
    this.flowEdits,
    this.onOpenLayout,
    this.lookups = const [],
    this.onOption,
    this.onReuseAttachment,
    this.draftSections = const [],
    this.comfy,
    this.soul,
    this.onGenerate,
    this.reviewTint = 0,
  });

  /// 图片自检测的字用第几种颜色(`reviewTints`)。
  final int reviewTint;

  /// 当前页成稿的各段(标注 + 提示词开头)。回复问"转哪几段"时直接从这里列。
  final List<PickItem> draftSections;

  /// 出图的进度:这条回复要的图正在出时显示在它下面。
  final ComfyRunner? comfy;

  /// PennaSoul:这条回复记了东西时,下面出「已加入 PennaSoul 记录」(能撤销)。
  final SoulStore? soul;

  /// 点了「出图」:回复下面的(null,用出图标签里的提示词)或成稿卡片上的(那份成稿)。
  /// 为 null 时没有这些按钮(区域控制的对话)。
  final void Function(String? prompt)? onGenerate;

  /// 用户点了回复里的一个选项;为 null 时选项只是灰的(不是最后一条回复,或正在生成)。
  final ValueChanged<String>? onOption;

  /// 看大图时点了「附到输入框」:把那张图加进输入框的附件。
  final ValueChanged<Attachment>? onReuseAttachment;

  /// 写这条回复之前查标签的那几次记录,合成一块显示。
  final List<ChatMessage> lookups;

  /// 用户已有的 Skill,用来判断回复里新写的那个加没加进去。
  final List<UserSkill> userSkills;

  /// 把回复里新写的 Skill(整篇 SKILL.md)加进用户的 Skills。
  final ValueChanged<String>? onAddSkill;

  /// 回复里新写的 Preset 加进哪份设置;为 null 时不画 Preset 卡片(副聊天不写 Preset)。
  final ConfigService? presets;

  /// 把回复里的布局 JSON 再放到区域控制工作台上。
  final ValueChanged<String>? onAdoptLayout;

  /// 回复里的 `<find-art>名字</find-art>`:弹出找立绘的窗口,存上了返回 true。
  /// 实验性功能「找官方立绘」关着时不给,卡片也不画。
  final Future<bool> Function(String name)? onFindArt;

  /// 画 Agent 提的工作流改动(`FlowEditCard`)要它;不给就不画。
  final StudioViewModel? flowEdits;

  /// 切到区域控制工作台;只在主工作区的对话里有。
  final VoidCallback? onOpenLayout;

  /// 两边头像的图片路径;空串用默认头像。
  final String agentAvatar;
  final String userAvatar;

  /// 这条消息用 @ 引用的 Skill 的名字。
  final List<String> skillNames;

  final ChatMessage message;

  /// 把回复里的一份新成稿放到左侧它该去的那一页。
  final ValueChanged<AgentDraft> onAdoptDraft;
  final DraftStatus Function(String text) draftStatus;

  /// 这条回复还在生成。
  final bool streaming;

  /// 非空时显示「重新回复」;只给最后一条回复。
  final VoidCallback? onRetry;

  /// 非空时显示「接着写」:这条回复只写了半截,留着它让模型从断开处接着写。
  final VoidCallback? onContinue;

  /// 重新回复留下了几份时给这个,回复下面出现翻页;只给最后一条回复。
  final ({int at, int total})? pager;
  final ValueChanged<int>? onShowReply;

  /// 改好用户消息再发一次,见 [_UserBubble.onEdit]。
  final bool Function(String text)? onEdit;

  /// 给最后那条用户消息:数字一变就换成输入框(回复下面点了「修改上一条」)。
  final ValueNotifier<int>? editAsk;

  /// 非空时回复下面显示「修改上一条」;只给最后一条回复。
  final VoidCallback? onEditAsk;

  /// 这是对话的最后一条。
  final bool isLast;

  /// 写这条回复之前联网搜过的话,列出搜了什么;有失败的要说出来。
  Widget? _webBlock() {
    final webs = [for (final l in lookups) ...webSearchesIn(l.text)];
    if (webs.isEmpty) return null;
    final failed = webs.where((w) => w.result.failed).length;
    return _ToolBlock(
      icon: failed > 0 ? Icons.error_outline : Icons.language,
      iconColor: failed > 0 ? PennaColors.diffDelText : null,
      summary: failed > 0
          ? tr('联网搜索失败 · {0} / {1} 次', [failed, webs.length])
          : tr('已联网搜索 · {0} 次', [webs.length]),
      details: [
        for (final w in webs)
          tr('「{0}」:{1}', [
            w.query,
            _preview(
              w.result.failed ? tr('搜索失败:{0}', [w.result.text]) : w.result.text,
            ),
          ]),
      ],
    );
  }

  /// 写这条回复前加载了哪些技能(用户要求:用到哪个技能要显示出来)。
  Widget? _skillsBlock() {
    final names = {for (final l in lookups) ...skillsLoadedIn(l.text)};
    if (names.isEmpty) return null;
    return _ToolBlock(
      icon: Icons.auto_stories_outlined,
      summary: tr('已使用技能 · {0}', [names.join(tr('、'))]),
      details: const [],
    );
  }

  /// 这条回复出的图;正在出时是进度条。
  /// 写了出图标签([asked])的回复下面:没在出图时是「出图」按钮
  /// (设成手动确认时要点它才出;出过了是「再出一张」)。
  List<Widget> _images(bool asked) {
    final runner = comfy;
    return [
      if (message.images.any((p) => !isVideoFile(p))) ...[
        const SizedBox(height: 10),
        AttachmentStrip(
          attachments: [
            for (final p in message.images)
              if (!isVideoFile(p)) comfyImageAttachment(p),
          ],
          onReuse: onReuseAttachment,
          height: _generatedHeight,
          blur: true,
        ),
      ],
      if (message.images.any(isVideoFile)) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in message.images.where(isVideoFile))
              ComfyVideoTile(path: p, height: _generatedHeight * 0.6),
          ],
        ),
      ],
      if (runner != null && !streaming)
        ListenableBuilder(
          listenable: runner,
          builder: (context, _) =>
              runner.owner == message.time ||
                  runner.laneJobFor(message.time) != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ComfyProgressRow(
                    runner: runner,
                    job: runner.laneJobFor(message.time),
                  ),
                )
              : runner.aheadOf(message.time) != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ComfyQueuedRow(runner: runner, owner: message.time),
                )
              : asked && onGenerate != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PennaButton(
                      label: message.images.isEmpty ? tr('出图') : tr('再出一张'),
                      icon: Icons.brush_outlined,
                      background: PennaColors.primary,
                      foreground: Colors.white,
                      // 正在出别的图时也能点:排进队列。
                      onPressed: () => onGenerate!(null),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
    ];
  }

  /// Agent 回复的正文:说的话、新成稿卡片,生成完后再加一排操作。
  List<Widget> _reply(BuildContext context) {
    final m = message;
    // 先拆新 Skill:它正文里举例用的成稿标签不能被当成成稿。
    // 出图标签由程序交给 ComfyUI,聊天里只留进度和出好的图。
    // 穿甲弹文档模式的 <document> 只是一层包装,里面的标签照常认。
    // 模型的思考先拆掉(说完时已拆进 m.thinking;这里管正在写的和旧存档里的),
    // 收成一块默认折起来,里面引用的标签不当真。
    final think = splitThinking(stripDocumentMarks(m.text), done: !streaming);
    final thinking = [
      m.thinking,
      think.thinking,
    ].where((t) => t.isNotEmpty).join('\n\n');
    final generate = splitGenerate(think.rest);
    // 换工作流的标签也由程序做,结果记在回复的记录上。
    final model = splitToolTag(
      splitToolTag(
        // 先拆 storyboard 再拆 manga-story(故事模式的设定、流程,放进「故事」那一栏)。
        splitToolTag(
          splitToolTag(generate.prose, storyboardTag).prose,
          mangaStoryTag,
        ).prose,
        comfyWorkflowTag,
      ).prose,
      comfySetTag,
    );
    // 记事本的两个标签:读的走工具循环,存的说完才存,都不显示。
    // PennaSoul 的两个标签同样说完才做,记了的在下面另画提示条。
    // 外接工具(MCP)的调用由程序做,正在写的那条上只提示在调哪些。
    final mcp = splitMcpCalls(model.prose);
    // 改工作流的三个标签:看的、找的走工具循环,改动说完画成卡片。
    final flowed = splitToolTag(
      splitToolTag(
        splitPeek(mcp.prose, readWorkflowTag).prose,
        findNodesTag,
      ).prose,
      editWorkflowTag,
    );
    final souled = splitSoul(flowed.prose);
    // 找立绘的卡片:说完才画,点开由用户挑图。
    final art = splitToolTag(souled.prose, findArtTag);
    final peeked = splitToolTag(
      splitSaveNote(
        splitPeek(splitPeek(art.prose, readSideChat).prose, readMainChat).prose,
      ).prose,
      readNotebookTag,
    ).prose;
    final tools = splitLocalTools(
      splitCharacterTags(
        splitTagSearch(
          splitToolTag(
            splitToolTag(
              splitToolTag(
                splitToolTag(peeked, webSearchTag).prose,
                loadSkillTag,
              ).prose,
              poseRefTag,
            ).prose,
            readSeriesTag,
          ).prose,
        ).prose,
      ).prose,
    );
    final asking = splitAskLayout(tools.prose).prose;
    final made = splitNewSkill(asking);
    final newSkill = made.skill;
    final madePreset = presets == null ? null : splitNewPreset(asking);
    final newPreset = madePreset?.text;
    final laid = splitLayout(made.prose);
    // 一条回复可以排好几张:写完的各一张卡片,还在写的那张接在最后。
    final layouts = [
      for (final l in splitLayouts(made.prose)) l.json,
      if (!laid.complete && laid.json != null) laid.json!,
    ];
    // 透视、灯光标签由程序放到画板上,聊天里只留回复上那一笔记录。
    // 每道题都多一个「让 AI 自己决定」:不想挑的时候一点就过。
    final asked = withAiChoice(
      splitOptions(
        splitLighting(splitPerspective(splitLayers(laid.prose).prose).prose)
            .prose,
      ),
      tr('让 AI 决定'),
    );
    // 挑成稿里的段:直接列当前页的各段。模型自己列出的多选项正好全是段名时也照此显示。
    late final labels = {for (final s in draftSections) s.label};
    final bySection =
        draftSections.isNotEmpty &&
        (asked.sections ||
            asked.multi &&
                asked.options.isNotEmpty &&
                asked.options.every(labels.contains));
    final picks = bySection
        ? draftSections
        : [for (final option in asked.options) (label: option, detail: '')];
    // 只给用户看的提示词先拆:它和成稿写法一样,各画一张提示词卡片,不自动放进成稿。
    final shown = splitDrafts(asked.prose, tag: showPromptTag);
    final views = shown.drafts;
    final split = splitDrafts(shown.prose);
    // 删页的不画卡片:删了哪几页记在回复的工具记录上。
    final drafts = [
      for (final d in split.drafts)
        if (!d.delete) d,
    ];
    final deletes = split.drafts.length > drafts.length;
    // 有成稿卡片时,正文里照成稿格式抄的那几行是重复的,只在卡片里显示(用户反馈:没在部件里)。
    final prose = drafts.isEmpty && views.isEmpty
        ? split.prose
        : dropDraftLines(split.prose);
    // 复制出去的是能直接用的:标注和中文对照不带。
    final copyable = [
      prose,
      for (final view in views) stripSectionLabels(view.text),
      for (final draft in drafts) stripSectionLabels(draft.text),
    ].where((s) => s.isNotEmpty).join('\n\n');
    // 标签写完就在搜了,搜完这一条回复才收起来;没人替它搜时,回复一结束就不显示。
    final searching = streaming
        ? splitToolTag(peeked, webSearchTag).queries
        : const <String>[];
    // 写了 <load-skill> 到正文取回来之间。
    final loading = streaming
        ? splitToolTag(peeked, loadSkillTag).queries
        : const <String>[];
    return [
      if (thinking.isNotEmpty) ...[
        _ThinkingBlock(text: thinking, live: streaming && think.rest.isEmpty),
        const SizedBox(height: 10),
      ],
      if (loading.isNotEmpty) ...[
        _ToolBlock(
          icon: Icons.auto_stories_outlined,
          summary: tr('正在加载技能 · {0}', [loading.join(tr('、'))]),
          details: const [],
        ),
        const SizedBox(height: 10),
      ],
      if (streaming && mcp.calls.isNotEmpty) ...[
        _ToolBlock(
          icon: Icons.extension_outlined,
          summary: tr('正在调用外接工具 · {0}', [
            mcp.calls.map((c) => c.tool).join(tr('、')),
          ]),
          details: const [],
        ),
        const SizedBox(height: 10),
      ],
      if (searching.isNotEmpty) ...[
        _ToolBlock(
          icon: Icons.language,
          summary: tr('正在联网搜索'),
          details: searching,
        ),
        const SizedBox(height: 10),
      ],
      if (prose.isNotEmpty)
        RichProse(prose, style: _bodyStyle)
      else if (streaming &&
          drafts.isEmpty &&
          views.isEmpty &&
          newSkill == null &&
          newPreset == null &&
          laid.json == null)
        TypingDots(since: m.time)
      else if (drafts.isEmpty &&
          views.isEmpty &&
          !deletes &&
          newSkill == null &&
          newPreset == null &&
          laid.json == null &&
          picks.isEmpty &&
          !generate.asked &&
          model.queries.isEmpty &&
          !m.stopped)
        // 以前只画一个省略号:模型写了程序没接住的标签时,用户看不出发生了什么。
        _RawReply(m.text),
      // 只给看的提示词一份一张卡片。
      for (final (i, view) in views.indexed) ...[
        if (prose.isNotEmpty || i > 0) const SizedBox(height: 10),
        PopIn(
          child: _PromptCard(
            draft: view,
            writing: streaming && i == views.length - 1,
            status: draftStatus(view.text),
            onAdopt: () => onAdoptDraft(view),
            onGenerate: onGenerate == null
                ? null
                : () => onGenerate!(stripSectionLabels(view.text)),
          ),
        ),
      ],
      // 一份成稿一张卡片;分了页的各去各的页。
      for (final (i, draft) in drafts.indexed) ...[
        if (prose.isNotEmpty || views.isNotEmpty || i > 0)
          const SizedBox(height: 10),
        PopIn(
          child: _DraftCard(
            draft: draft,
            // 只有最后一份可能还在写。
            writing: streaming && i == drafts.length - 1,
            status: draftStatus(draft.text),
            onAdopt: () => onAdoptDraft(draft),
            onGenerate: onGenerate == null
                ? null
                : () => onGenerate!(stripSectionLabels(draft.text)),
          ),
        ),
      ],
      if (newSkill != null) ...[
        if (prose.isNotEmpty || drafts.isNotEmpty) const SizedBox(height: 10),
        PopIn(
          child: NewSkillCard(
            text: newSkill,
            complete: made.complete,
            writing: streaming,
            userSkills: userSkills,
            onAdd: () => onAddSkill?.call(newSkill),
          ),
        ),
      ],
      if (newPreset != null) ...[
        if (prose.isNotEmpty || drafts.isNotEmpty || newSkill != null)
          const SizedBox(height: 10),
        PopIn(
          child: NewPresetCard(
            text: newPreset,
            complete: madePreset!.complete,
            writing: streaming,
            service: presets!,
          ),
        ),
      ],
      for (final (i, json) in layouts.indexed) ...[
        if (i > 0 || prose.isNotEmpty || drafts.isNotEmpty || newSkill != null)
          const SizedBox(height: 10),
        PopIn(
          child: LayoutCard(
            json: json,
            complete: laid.complete || i < layouts.length - 1,
            writing: streaming && !laid.complete && i == layouts.length - 1,
            onAdopt: onAdoptLayout == null ? null : () => onAdoptLayout!(json),
            onOpen: onOpenLayout,
          ),
        ),
      ],
      if (flowEdits != null && !streaming && message.flowEdit != null) ...[
        const SizedBox(height: 10),
        PopIn(
          child: FlowEditCard(vm: flowEdits!, message: message),
        ),
      ],
      ..._images(generate.asked),
      if (onFindArt case final find? when !streaming)
        for (final name in {...art.queries}) ...[
          const SizedBox(height: 10),
          PopIn(
            child: FindArtCard(name: name, onOpen: () => find(name)),
          ),
        ],
      if (soul != null && !streaming && souled.remember.isNotEmpty) ...[
        const SizedBox(height: 10),
        PopIn(
          child: SoulNotice(soul: soul!, notes: souled.remember),
        ),
      ],
      // 给用户点的选项:点一下就当成他的回答发出去。
      // 这条回复已经把成稿写出来了就不显示:没有什么还要他先点头的。
      // 问挑哪几段,当前页却一段都没有:说一声,让用户自己打字回答。
      if (picks.isEmpty && asked.sections && !streaming && drafts.isEmpty) ...[
        const SizedBox(height: 8),
        Text(
          tr('当前页没有分段'),
          style: TextStyle(fontSize: 11.5, color: PennaColors.slate400),
        ),
      ],
      if (picks.isNotEmpty && !streaming && drafts.isEmpty) ...[
        const SizedBox(height: 10),
        if (asked.form && !bySection)
          PopIn(
            child: FormPick(
              options: asked.options,
              headings: asked.headings,
              onSubmit: onOption,
            ),
          )
        else if (asked.multi || bySection)
          PopIn(
            child: MultiPick(
              items: picks,
              headings: bySection ? const {} : asked.headings,
              onSubmit: onOption,
            ),
          )
        else
          PopIn(
            child: SinglePick(options: asked.options, onPick: onOption),
          ),
      ],
      if (!streaming) ...[
        const SizedBox(height: 6),
        PopIn(
          // 副聊天的浮窗窄,放不下时折到下一行。
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (m.stopped) ...[
                Icon(
                  Icons.stop_circle_outlined,
                  size: 13,
                  color: PennaColors.slate400,
                ),
                const SizedBox(width: 4),
                Text(
                  tr('已停止'),
                  style: TextStyle(fontSize: 11, color: PennaColors.slate400),
                ),
                const SizedBox(width: 8),
              ],
              if (m.cut case final cut?) _CutNote(cut),
              if (pager case (:final at, :final total)?)
                if (onShowReply case final show?)
                  _ReplyPager(
                    at: at,
                    total: total,
                    onShow: show,
                    onRetry: onRetry,
                  ),
              if (copyable.isNotEmpty)
                PennaButton(
                  label: tr('复制回复'),
                  icon: Icons.content_copy,
                  background: Colors.transparent,
                  foreground: PennaColors.slate500,
                  onPressed: () => copyWithToast(context, copyable, tr('已复制')),
                ),
              if (onContinue != null)
                PennaButton(
                  label: tr('接着写'),
                  icon: Icons.play_arrow_outlined,
                  tooltip: tr('留着写好的部分,从断开处接着写'),
                  background: Colors.transparent,
                  foreground: PennaColors.primary,
                  onPressed: onContinue,
                ),
              if (onEditAsk != null)
                PennaButton(
                  label: tr('修改上一条'),
                  icon: Icons.edit_outlined,
                  background: Colors.transparent,
                  foreground: PennaColors.slate500,
                  onPressed: onEditAsk,
                ),
              if (onRetry != null)
                PennaButton(
                  label: tr('重新回复'),
                  icon: Icons.refresh,
                  background: Colors.transparent,
                  foreground: PennaColors.slate500,
                  onPressed: onRetry,
                ),
            ],
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.reviewer != null) {
      return _ReviewRow(
        message: m,
        streaming: streaming,
        avatar: agentAvatar,
        tint: reviewTintAt(reviewTint),
        onReuse: onReuseAttachment,
      );
    }
    final found = [
      for (final l in lookups)
        if (l.toolSummary != '') l,
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PennaAvatar(
          fromUser: m.fromUser,
          path: m.fromUser ? userAvatar : agentAvatar,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    m.fromUser ? tr('用户') : 'Penna Agent',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (m.by != null) ...[
                    const SizedBox(width: 8),
                    Flexible(child: _ModelTag(name: m.by!)),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    _clock(m.time),
                    style: TextStyle(fontSize: 11, color: PennaColors.slate400),
                  ),
                  // 这条回复花了多久:正在写时一秒一跳,写完后是记下的总数。
                  if (!m.fromUser &&
                      !m.tool &&
                      (streaming || m.took != null)) ...[
                    const SizedBox(width: 8),
                    streaming
                        ? Elapsed(since: m.time)
                        : Text(
                            elapsedLabel(m.took!),
                            style: TextStyle(
                              fontSize: 11,
                              color: PennaColors.slate400,
                            ),
                          ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              if (m.requestImages case final images?) ...[
                RequestImages(images: images, onReuse: onReuseAttachment),
                const SizedBox(height: 8),
              ],
              // 联网搜索单独一块,不和别的资料合并(用户要求搜了要提醒出来)。
              if (_skillsBlock() case final used?) ...[
                used,
                const SizedBox(height: 10),
              ],
              if (_webBlock() case final web?) ...[
                web,
                const SizedBox(height: 10),
              ],
              // 程序替模型查回来的资料:查了几轮都收在这一块里。
              // 只联网搜索的那一轮没有摘要,不算在里面。
              if (found.isNotEmpty) ...[
                _ToolBlock(
                  summary: found.length == 1
                      ? found.single.toolSummary ?? tr('查了资料')
                      : tr('查了资料 · {0} 次', [found.length]),
                  details: [for (final l in found) ...l.toolDetails],
                ),
                const SizedBox(height: 10),
              ],
              // 程序附给模型看的图(姿势参考):用户也要看到附了哪几张。
              if (m.requestImages == null &&
                  lookups.any((l) => l.attachments.isNotEmpty)) ...[
                AttachmentStrip(
                  attachments: [for (final l in lookups) ...l.attachments],
                  onReuse: onReuseAttachment,
                ),
                const SizedBox(height: 10),
              ],
              if (m.toolSummary != null) ...[
                _ToolBlock(summary: m.toolSummary!, details: m.toolDetails),
                const SizedBox(height: 10),
              ],
              if (m.attachments.isNotEmpty) ...[
                AttachmentStrip(
                  attachments: m.attachments,
                  onReuse: onReuseAttachment,
                ),
                if (m.text.isNotEmpty) const SizedBox(height: 6),
              ],
              if (m.fromUser)
                if (parseStoryAsk(m.text) case final s?)
                  _StoryCard(context: s.context, ask: s.ask, story: s.story)
                else
                  _UserBubble(
                    text: m.text,
                    isLast: isLast,
                    onEdit: onEdit,
                    editAsk: editAsk,
                  )
              else
                ..._reply(context),
              if (skillNames.isNotEmpty || m.quote != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (m.quote != null)
                      MentionChip(
                        name: sectionTitle(m.quote!),
                        prefix: tr('段 · '),
                      ),
                    for (final name in skillNames) MentionChip(name: name),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

part of 'chat_pane.dart';

// 副聊天的浮窗:盖在对话右边,底色半透明,看得见后面的对话;关掉不丢记录。
// 气泡和主聊天的是同一个 ChatMessageView,回复里的成稿一样放进工作区。

/// 浮窗底色的不透明度:后面的对话透得出来,字也看得清。
const _sideOpacity = 0.9;
const _sideWidth = 480.0;

/// 浮窗里的快捷操作最多露出几个,多的用两头的箭头翻。
const _maxSideQuickActions = 4;

/// 倒着排的列表从底下量位置:往上翻着看时,最新那条变高(正在写、图贴上来)
/// 会把眼前的内容往上顶走(2026-12-15 用户反馈)。排版时把长出来的高度补回位置上。
// ponytail: 上面旧消息变高(图片晚到)也会补,看着的内容会跳一下;要分清得量最新那条的高度。
class _KeepReading extends ScrollPhysics {
  const _KeepReading({super.parent});

  @override
  _KeepReading applyTo(ScrollPhysics? ancestor) =>
      _KeepReading(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    final at = super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
    // 贴着底(最新那条)时照常跟着长。
    if (oldPosition.pixels <= 40) return at;
    return at + newPosition.maxScrollExtent - oldPosition.maxScrollExtent;
  }
}

/// 副聊天穿甲弹菜单的几项:空串是关。
List<(String, String)> get _piercingModes => [
  ('', tr('关闭')),
  (piercingModePrompt, tr('提示词')),
  (piercingModeDocument, tr('文档')),
  (piercingModeTool, tr('工具调用')),
];

/// 副聊天的穿甲弹菜单:值 '' 是关,`m:模式` 换模式,`n:名字` 挑用哪一段。
/// 提示词、工具调用两种模式下面列出存下的各段;工具调用多一个「不用预设」(空名字)。
List<PopupMenuEntry<String>> _piercingMenu(AppConfig cfg) {
  final on = cfg.sidePiercing;
  final mode = cfg.sidePiercingMode;
  // 两种模式各是各的表;提示词模式没挑、或挑的删了时用的是第一段。
  final names = [
    for (final p
        in mode == piercingModeTool ? cfg.piercingToolSaved : cfg.piercingSaved)
      p.name,
  ];
  final picked = names.contains(cfg.sidePiercingName)
      ? cfg.sidePiercingName
      : mode == piercingModePrompt
      ? names.firstOrNull ?? ''
      : '';
  return [
    for (final (value, label) in _piercingModes)
      CheckedPopupMenuItem(
        value: value.isEmpty ? '' : 'm:$value',
        checked: value.isEmpty ? !on : on && mode == value,
        child: Text(label),
      ),
    if (on && mode != piercingModeDocument && (names.isNotEmpty))
      const PopupMenuDivider(),
    if (on && mode == piercingModeTool && names.isNotEmpty)
      CheckedPopupMenuItem(
        value: 'n:',
        checked: picked.isEmpty,
        child: Text(tr('不用预设')),
      ),
    if (on && mode != piercingModeDocument)
      for (final name in names)
        CheckedPopupMenuItem(
          value: 'n:$name',
          checked: name == picked,
          child: Text(name, overflow: TextOverflow.ellipsis),
        ),
  ];
}

/// 副聊天挑过 Preset(还在的)。
bool _ownPreset(AppConfig cfg) =>
    cfg.presets.any((p) => p.id == cfg.sidePresetId);

String _presetLabel(AppConfig cfg) =>
    _ownPreset(cfg) ? cfg.sidePreset.displayName : tr('跟主聊天');

List<PopupMenuEntry<String>> _presetMenu(AppConfig cfg) => [
  for (final (id, name) in [
    ('', tr('跟主聊天')),
    for (final p in cfg.presets) (p.id, p.displayName),
  ])
    PopupMenuItem(
      value: id,
      height: 34,
      padding: EdgeInsets.zero,
      child: _PresetMenuRow(
        name: name,
        selected: id == (_ownPreset(cfg) ? cfg.sidePresetId : ''),
      ),
    ),
];

/// 快捷操作那一排最右边的开关。
class _SideToggle extends StatelessWidget {
  const _SideToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PennaButton(
    label: tr('副聊天'),
    icon: Icons.forum_outlined,
    background: open ? PennaColors.primaryBg : PennaColors.slate100,
    foreground: open ? PennaColors.primary : null,
    borderColor: open ? PennaColors.primaryBorder : null,
    onPressed: onTap,
  );
}

class _SidePanel extends StatefulWidget {
  const _SidePanel({
    super.key,
    required this.chat,
    required this.pane,
    required this.config,
    required this.onClose,
    required this.onOpenSettings,
  });

  final SideChat chat;

  /// 主聊天那一栏:成稿卡片的「放到成稿」、状态,和主聊天的走同一套。
  final _ChatPaneState pane;
  final ConfigService config;
  final VoidCallback onClose;
  final VoidCallback onOpenSettings;

  @override
  State<_SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<_SidePanel> with _Attachments<_SidePanel> {
  final _input = TextEditingController();
  final _focus = FocusNode();

  /// 回复下面点了「修改上一条」:最后那条用户消息换成输入框。
  final _editAsk = ValueNotifier(0);

  @override
  ConfigService get _config => widget.config;
  @override
  FocusNode get _inputFocus => _focus;
  @override
  void _onImage(Attachment a) => widget.pane.widget.onImage?.call(a);

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _editAsk.dispose();
    super.dispose();
  }

  void _send() {
    final problem = widget.chat.send(_input.text, attachments: _attachments);
    if (problem != null) return showToast(context, problem, warn: true);
    _input.clear();
    setState(() => _attachments = const []);
  }

  /// 快捷操作:和主聊天一样接在输入框末尾,不替换已有的字。
  void _quick(String text) {
    final had = _input.text.trimRight();
    final next = had.isEmpty ? text : '$had $text';
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _focus.requestFocus();
  }

  /// Enter 发送,Shift+Enter 换行;输入法选字时不拦。Ctrl+V 能贴图片和文件。
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    _pasteOn(event);
    final isEnter =
        event is! KeyUpEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter);
    if (!isEnter ||
        HardwareKeyboard.instance.isShiftPressed ||
        _input.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) _send();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // 主聊天的工作台变了(成稿放进去了)卡片上的状态也要跟着变。
      listenable: Listenable.merge([
        widget.chat,
        widget.config,
        widget.pane.widget.vm,
      ]),
      builder: (context, _) {
        final rows = foldLookups(widget.chat.messages).reversed.toList();
        late final sections = widget.pane._draftSections;
        return Material(
          color: PennaColors.card.withValues(alpha: _sideOpacity),
          elevation: 6,
          shadowColor: Colors.black26,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: PennaColors.border),
          ),
          child: Column(
            children: [
              _head(),
              Divider(height: 1, color: PennaColors.border),
              Expanded(
                // 倒着排:新消息贴在底下,生成时不用自己滚。
                child: ListView.separated(
                  reverse: true,
                  physics: const _KeepReading(),
                  // 同主聊天:整场都排好版,总高度是量出来的;只排看得见的几条时
                  // 估出的总高度偏差大,拖滚动条会乱跳(用户反馈)。
                  scrollCacheExtent: const ScrollCacheExtent.pixels(1e6),
                  padding: const EdgeInsets.all(16),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 18),
                  itemBuilder: (_, i) => _row(rows[i], sections, last: i == 0),
                ),
              ),
              _composer(),
            ],
          ),
        );
      },
    );
  }

  Widget _head() {
    final config = widget.config;
    final cfg = config.config;
    final chain = cfg.sideChain;
    // 指定的模型被删了或关了,就当作按顺序。
    final pinned = chain.any((l) => l.id == cfg.sideLlmId)
        ? cfg.sideLlmId
        : null;
    // 读最新的设置:菜单开着时可能已经换过一次接口。
    void pick(String v) {
      final (id, model) = _llmPick(v);
      config.update(
        config.config.copyWith(sideLlmId: () => id, sideModel: () => model),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Row(
        children: [
          Icon(Icons.forum_outlined, size: 16, color: PennaColors.primary),
          const SizedBox(width: 6),
          Text(
            tr('副聊天'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: PopupMenuButton<String>(
              popUpAnimationStyle: Motion.menu(context),
              tooltip: tr('副聊天使用的模型'),
              position: PopupMenuPosition.under,
              onSelected: (v) {
                if (v == _manageModels) return widget.onOpenSettings();
                pick(v);
              },
              itemBuilder: (_) => _llmMenu(chain, pinned, pick),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      chain.isEmpty ? tr('未连接模型') : _llmLabel(chain.first),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: PennaColors.slate500,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down,
                    size: 14,
                    color: PennaColors.slate500,
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          // 副聊天自己的穿甲弹:关,或挑一种模式,再挑用哪一段(2026-11-26 用户要求
          // 和主聊天分开设;提示词、工具调用用的段各挑各的)。
          PopupMenuButton<String>(
            popUpAnimationStyle: Motion.menu(context),
            tooltip: tr('副聊天单独的穿甲弹'),
            position: PopupMenuPosition.under,
            onSelected: (v) => config.update(switch (v) {
              '' => cfg.copyWith(sidePiercing: false),
              // 换到工具调用默认不用预设(同设置页);提示词模式没挑时用第一段。
              _ when v.startsWith('m:') => cfg.copyWith(
                sidePiercing: true,
                sidePiercingMode: v.substring(2),
                sidePiercingName: v.substring(2) == piercingModeTool
                    ? ''
                    : null,
              ),
              _ => cfg.copyWith(sidePiercingName: v.substring(2)),
            }),
            itemBuilder: (_) => _piercingMenu(cfg),
            child: PennaChip(
              label: cfg.sidePiercing
                  ? tr('穿甲弹 · {0}', [
                      _piercingModes
                          .firstWhere((p) => p.$1 == cfg.sidePiercingMode)
                          .$2,
                    ])
                  : tr('穿甲弹'),
              selected: cfg.sidePiercing,
              onTap: null,
            ),
          ),
          IconButton(
            tooltip: tr('新对话'),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            onPressed: widget.chat.messages.isEmpty
                ? null
                : widget.chat.newChat,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          _history(),
          IconButton(
            tooltip: tr('关闭'),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            onPressed: widget.onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  /// 历史副聊天:点一场接着聊(眼前这场收进历史),叉掉是删。
  Widget _history() {
    final chat = widget.chat;
    final past = byRecent(chat.pastChats);
    return PopupMenuButton<String>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: tr('历史对话'),
      enabled: !chat.isStreaming && past.isNotEmpty,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(maxWidth: 320, maxHeight: 420),
      onSelected: chat.openChat,
      itemBuilder: (menu) => [
        for (final c in past)
          PopupMenuItem(
            value: c.id,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chatTitle(c.messages),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: PennaColors.slate700,
                        ),
                      ),
                      Text(
                        tr('{0} · {1} 条', [
                          shortTime(chatTime(c)),
                          c.messages.length,
                        ]),
                        style: TextStyle(
                          fontSize: 11,
                          color: PennaColors.slate400,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('删除这场对话'),
                  iconSize: 14,
                  visualDensity: VisualDensity.compact,
                  color: PennaColors.slate400,
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    chat.deleteChat(c.id);
                    Navigator.pop(menu);
                  },
                ),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(
          Icons.history,
          size: 16,
          color: past.isEmpty
              ? PennaColors.slate400.withValues(alpha: 0.4)
              : PennaColors.slate500,
        ),
      ),
    );
  }

  /// 和主聊天一样的气泡:成稿卡片、选项、工具记录都有;成稿放进工作区。
  /// 回复写着时前面那几条建好的样子,同主聊天的 `_frozen`。
  final _frozen = Map<ChatMessage, Widget>.identity();

  Widget _row(ChatRow row, List<PickItem> sections, {required bool last}) {
    if (!widget.chat.isStreaming) {
      _frozen.clear();
    } else if (!last) {
      return _frozen[row.message] ??= _rowView(row, sections, last: last);
    }
    return _rowView(row, sections, last: last);
  }

  Widget _rowView(ChatRow row, List<PickItem> sections, {required bool last}) {
    final chat = widget.chat;
    final pane = widget.pane;
    final vm = pane.widget.vm;
    final cfg = widget.config.config;
    return ChatMessageView(
      message: row.message,
      lookups: row.lookups,
      agentAvatar: cfg.agentAvatar,
      userAvatar: cfg.userAvatar,
      reviewTint: cfg.imageCheckTint,
      onAdoptDraft: (draft) => pane._adoptDraft(draft, null),
      draftStatus: pane._draftStatus,
      userSkills: vm.skills?.skills ?? const [],
      onAddSkill: pane._addSkill,
      onAdoptLayout: pane._adoptLayout,
      onFindArt: pane._findArt,
      onReuseAttachment: _reuse,
      comfy: vm.comfy,
      soul: vm.soulOn ? vm.soul : null,
      onGenerate: (prompt) => chat.generateReply(row.message, prompt: prompt),
      streaming: chat.isStreaming && last,
      onRetry: !chat.isStreaming && last && !row.message.fromUser
          ? _retry
          : null,
      pager: last && !row.message.fromUser ? replyPager(chat.messages) : null,
      onShowReply: chat.showReplyAt,
      isLast: last,
      onEdit: chat.isStreaming || !row.message.fromUser
          ? null
          : (text) => _edit(row.index, text),
      editAsk: row.index == lastAskIndex(chat.messages) ? _editAsk : null,
      onEditAsk:
          !chat.isStreaming &&
              last &&
              !row.message.fromUser &&
              lastAskIndex(chat.messages) >= 0
          ? () => _editAsk.value++
          : null,
      onOption: !chat.isStreaming && last ? _answer : null,
      draftSections: sections,
    );
  }

  void _retry() {
    final problem = widget.chat.regenerate();
    if (problem != null) showToast(context, problem, warn: true);
  }

  bool _edit(int index, String text) {
    final problem = widget.chat.editMessage(index, text);
    if (problem != null) showToast(context, problem, warn: true);
    return problem == null;
  }

  void _answer(String option) {
    final problem = widget.chat.send(option);
    if (problem != null) showToast(context, problem, warn: true);
  }

  /// 输入区和主聊天同一个样子:外框里上面打字,下面一排按钮,发送键在最右
  /// (2026-11-29 用户反馈太挤、圆环浮在半中间)。
  Widget _composer() {
    final streaming = widget.chat.isStreaming;
    final cfg = widget.config.config;
    final quick = cfg.quickActions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (quick.isNotEmpty) ...[
            _QuickActions(
              actions: quick,
              visible: _maxSideQuickActions,
              onTap: _quick,
            ),
            const SizedBox(height: 10),
          ],
          _ComposerFrame(
            focus: _focus,
            dragging: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_attachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (i, a) in _attachments.indexed)
                          AttachmentChip(
                            attachment: a,
                            onRemove: () => _removeAttachment(i),
                          ),
                      ],
                    ),
                  ),
                Focus(
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 2,
                    maxLines: 8,
                    style: const TextStyle(fontSize: 13.5, height: 1.5),
                    contextMenuBuilder: (context, state) => pennaTextMenu(
                      context,
                      state,
                      onPaste: _pasteAttachments,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: tr('问问工作区里的提示词'),
                      hintStyle: TextStyle(color: PennaColors.slate400),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Transform.translate(
                      offset: const Offset(-6, 0),
                      child: IconButton(
                        tooltip: tr('添加图片或文本文件'),
                        onPressed: _pickFiles,
                        color: PennaColors.slate500,
                        icon: const Icon(Icons.attach_file, size: 17),
                        style: _roundButton,
                      ),
                    ),
                    if (cfg.inputPolish.on)
                      Transform.translate(
                        offset: const Offset(-6, 0),
                        child: _PolishButton(
                          input: _input,
                          polish: (text) =>
                              widget.chat.main.polishInput(text, side: true),
                        ),
                      ),
                    Expanded(child: _options(cfg)),
                    if (widget.chat.meter case final m?) _ContextRing(meter: m),
                    Bouncy(
                      child: IconButton.filled(
                        tooltip: streaming ? tr('停止') : tr('发送'),
                        onPressed: streaming ? widget.chat.stop : _send,
                        icon: Icon(
                          streaming ? Icons.stop : Icons.arrow_upward,
                          size: 16,
                        ),
                        style: _roundButton.copyWith(
                          backgroundColor: WidgetStatePropertyAll(
                            PennaColors.text,
                          ),
                          foregroundColor: WidgetStatePropertyAll(
                            PennaColors.card,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static final _roundButton = IconButton.styleFrom(
    minimumSize: const Size.square(28),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  /// 思考强度(和主聊天是同一个设置)、副聊天自己的 Preset(2026-11-29 用户要求,不选就跟主聊天)。
  /// 放不下时思考强度只留图标,Preset 的名字截短。
  Widget _options(AppConfig cfg) => LayoutBuilder(
    builder: (context, box) {
      final compact =
          box.maxWidth <
          pennaButtonsWidth(context, [
            _thinkingLabel(cfg.thinking),
            _presetLabel(cfg),
          ]);
      return Row(
        children: [
          _ThinkingButton(
            level: cfg.thinking,
            compact: compact,
            onChanged: (level) => widget.config.update(
              widget.config.config.copyWith(thinking: level),
            ),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: PopupMenuButton<String>(
              popUpAnimationStyle: Motion.menu(context),
              tooltip: tr('副聊天单独的 Preset'),
              borderRadius: BorderRadius.circular(6),
              onSelected: (id) => widget.config.update(
                widget.config.config.copyWith(sidePresetId: id),
              ),
              itemBuilder: (_) => _presetMenu(widget.config.config),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tune, size: 14, color: PennaColors.slate500),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        _presetLabel(cfg),
                        overflow: TextOverflow.ellipsis,
                        style: pennaButtonText.copyWith(
                          color: PennaColors.slate500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

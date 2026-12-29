part of 'studio_view_model.dart';

/// 和 Agent 对话:发消息、流式回复、停止、重新运行,以及把回复里的成稿和 Skill 送出去。
extension StudioChat on StudioViewModel {
  /// 发送一条消息并开始流式回复。不能发送时返回给用户看的原因,成功返回 null。
  /// [skillIds] 是用户在输入框里用 @ 引用的 Skill,[attachments] 是附上的图片和文件,
  /// 它们的内容会随这条消息一起发出。
  String? send(
    String raw, {
    DateTime? now,
    List<String> skillIds = const [],
    List<Attachment> attachments = const [],
    bool followUp = false,
  }) {
    final text = raw.trim();
    if (text.isEmpty && attachments.isEmpty) return tr('请输入内容后再发送');
    final message = (
      text: text,
      skillIds: List<String>.unmodifiable(skillIds),
      attachments: List<Attachment>.unmodifiable(attachments),
      quote: _quote,
      imageScope: imageScopeFor(followUp),
    );
    // 正在生成:先排着,这条回复说完了自动发;也可以点「立刻发送」打断它。
    if (isStreaming) {
      _outbox = List.unmodifiable([..._outbox, message]);
      _quote = null;
      _changed();
      return null;
    }
    final problem = _post(message, now ?? DateTime.now());
    if (problem == null && _quote != null) {
      _quote = null;
      _changed();
    }
    return problem;
  }

  /// 这一问带哪些图。区域控制、漫画分镜、角色创作的参考图一直要用,不受「只发本轮图片」管。
  ChatImageScope imageScopeFor(bool followUp) {
    if (layoutOnly || benchOnly) return ChatImageScope.history;
    if (followUp) return ChatImageScope.followUp;
    return config.config.onlyTurnImages
        ? ChatImageScope.turn
        : ChatImageScope.history;
  }

  String? _post(QueuedMessage m, DateTime time) {
    _toolRounds = 0;
    _wakes = 0;
    _foundTags.clear();
    _seenCards.clear();
    final message = ChatMessage(
      fromUser: true,
      text: m.text,
      time: time,
      skillIds: m.skillIds,
      attachments: m.attachments,
      quote: m.quote,
      imageScope: m.imageScope,
    );
    noteSoulUses(message);
    // 新添加、还没列过工具的 MCP 服务在后台列一遍(都列过了什么也不做)。
    unawaited(mcp?.refresh());
    return _startReply([..._messages, message], time);
  }

  /// 把排着的第 [i] 条撤掉。
  void unqueue(int i) {
    if (i < 0 || i >= _outbox.length) return;
    _outbox = List.unmodifiable([..._outbox.take(i), ..._outbox.skip(i + 1)]);
    _changed();
  }

  /// 不等了:打断正在生成的回复,马上发排着的第 [i] 条。发不了时返回原因,它留在队里。
  String? sendQueuedNow(int i) {
    if (i < 0 || i >= _outbox.length) return null;
    stop();
    final problem = _post(_outbox[i], DateTime.now());
    if (problem == null) unqueue(i);
    return problem;
  }

  /// 一条回复说完了:队里有排着的就发下一条。发不了(比如模型被删了)就留在队里。
  void _sendNext() {
    if (_outbox.isEmpty || isStreaming || _disposed) return;
    if (_post(_outbox.first, DateTime.now()) == null) unqueue(0);
  }

  void quoteSection(String? section) {
    if (_quote == section) return;
    _quote = section;
    _changed();
  }

  /// 回复正常结束后,把里面那份完整的新成稿自动送到左侧,省得用户再点一次:
  /// 这轮讨论的是选中的一段就只换那段,否则换整篇。放不进去就算了,卡片上还能手动放。
  ///
  /// 成稿是空的时直接填进去(没有东西会被盖掉,不用确认);
  /// 已经有内容时只提出待确认改动,由用户采纳或驳回。
  /// 返回成稿写到了哪几页(`_pages` 的下标)。
  Set<int> _deliverDraft() {
    if (_messages.length < 2) return const {};
    // 中间可能隔着查标签的那几条,所以找用户自己发的最后一条。
    final ask = _messages.lastWhere(
      (m) => m.fromUser && !m.tool,
      orElse: () => _messages.first,
    );
    final quote = ask.quote;
    final all = splitDrafts(splitNewSkill(_messages.last.text).prose).drafts;
    // 用户说了只要看、别写进成稿:卡片留着,要时自己点「放到成稿」。
    if (wantsShowOnly(ask.text) && !_answeringReview) {
      if (all.isNotEmpty) _note(tr('只给你看,没有写进成稿'));
      return const {};
    }
    final drafts = [
      for (final d in all)
        if (d.writes) d,
    ];
    final edits = [
      for (final d in all)
        if (!d.writes && d.complete) d,
    ];
    // 照自检的意见改的:还是那张画,直接写进成稿。
    final fixing = _answeringReview;
    // 复制了页:眼前换到了复制出来的那几页,接着写的就是改它们。
    final copying = edits.any((d) => d.copy);
    final page = fixing || copying ? null : draftPageFor(drafts, ask);
    if (page != null) _note(movedDraftNote(page));
    // 一条回复可以有好几份,各去各的页;删页、挪页、新开页、起名、采纳在操作记录里合成一笔。
    // 写着时已经放上的那几份不再放;它们写到的页算在这条回复里。
    final early = _earlyDrafts;
    final written = <int>{..._earlyWritten};
    final problems = asAgentStep(written, () {
      if (fixing) acceptForReview(drafts);
      if (edits.isNotEmpty) {
        final made = editDraftPages(edits);
        made.notes.forEach(_note);
        // 没复制成:后面写的是给复制出来的页的,不能落到原来的页上。
        if (copying && !made.done) return const <String?>[];
      }
      final problems = [
        for (final draft in drafts.skip(early))
          if (draft.complete)
            placeDraft(
              draft.text,
              page: draft.page == null || fixing || copying
                  ? draft.page ?? page
                  : _checkedPage(draft, ask, written),
              replacing: fixing || copying ? null : quote,
              written: written,
              name: draft.name,
              seriesTitle: draft.series,
              replace: draft.replace,
            ),
      ];
      // 复制出来的页改了就改了:原来的还在,不用再确认一遍。
      if (fixing || copying) acceptPages(written);
      return problems;
    });
    // 放不上要说出来(以前悄悄丢掉了);系列满了时页签下面还会亮提醒。
    for (final problem in problems.nonNulls) {
      _note(tr('成稿没放上:{0}', [problem]));
    }
    showWritten(written);
    return written;
  }

  /// 回复还在写:前面已经写完、标了 `page` 的成稿先放到各自的页上(2026-12-10 用户要求)。
  /// 没标 `page` 的(可能要按「另一张画」新开页)、选了段讨论的、只给看的、照自检改的、
  /// 这条回复里有删页、挪页的,都等说完再由 [_deliverDraft] 一起放。
  // ponytail: 写到一半才出现的删页标签,删页时按的页码已经算上了先放的页;遇到了改成删页先做。
  void _deliverEarly() {
    if (_messages.length < 2) return;
    final ask = _messages.lastWhere(
      (m) => m.fromUser && !m.tool,
      orElse: () => _messages.first,
    );
    if (ask.quote != null || _answeringReview || wantsShowOnly(ask.text)) {
      return;
    }
    final text = cleanReplyPrompts(splitThinking(_messages.last.text).rest);
    final all = splitDrafts(splitNewSkill(text).prose).drafts;
    if (all.any((d) => !d.writes)) return;
    final ready = [
      for (final d
          in all
              .skip(_earlyDrafts)
              .takeWhile(
                (d) =>
                    d.complete &&
                    d.page != null &&
                    // 没看过原文就改的,等说完交回给它重写。
                    _blindIn(d, _focus) == null,
              ))
        d,
    ];
    if (ready.isEmpty) return;
    _earlyDrafts += ready.length;
    final written = _earlyWritten;
    final problems = asAgentStep(
      written,
      () => [
        for (final d in ready)
          placeDraft(
            d.text,
            page: _checkedPage(d, ask, written),
            written: written,
            name: d.name,
            seriesTitle: d.series,
            replace: d.replace,
          ),
      ],
    );
    for (final problem in problems.nonNulls) {
      _note(tr('成稿没放上:{0}', [problem]));
    }
  }

  /// [safePage],改放到新的一页时在回复上记一句。
  String? _checkedPage(AgentDraft draft, ChatMessage ask, Set<int> written) {
    final page = safePage(draft, ask, written);
    if (page != draft.page) _note(movedDraftNote(page));
    return page;
  }

  /// 成稿只写到了别的页(比如新开的一页):换过去,让用户看到刚写好的。
  /// 副聊天写的也走这里;正在生成时不换。
  void showWritten(Set<int> written) {
    if (written.isEmpty || written.contains(_page) || isStreaming) return;
    _show(written.last);
    _leftPage();
  }

  /// 回复里写完了一个新 Skill:直接加进用户的 Skills。
  /// 已经有同名的就不动,等用户在卡片上点替换,免得把他原来的盖掉。
  Future<void> _deliverSkill() async {
    final store = skills;
    if (store == null || _messages.isEmpty) return;
    final made = splitNewSkill(_messages.last.text);
    if (made.skill == null || !made.complete) return;
    try {
      final id = parseSkill(made.skill!, fallbackName: '').id;
      if (store.skills.any((s) => s.id == id)) return;
      await store.addText(made.skill!);
      if (!_disposed) _changed();
    } on SkillException {
      // 加不了的原因卡片上会显示。
    }
  }

  /// 回复里写完了一个新 Preset:直接加进 Preset 列表(不换过去,卡片上点「使用」才换)。
  /// 已经有同名的就不动,等用户在卡片上点替换。
  void _deliverPreset() {
    if (_messages.isEmpty) return;
    final made = splitNewPreset(_messages.last.text);
    if (made.text == null || !made.complete) return;
    final cfg = config.config;
    final preset = presetFromText(
      made.text!,
      all: cfg.presets,
      fallback: cfg.activePreset,
    );
    if (preset == null || cfg.presets.any((p) => p.id == preset.id)) return;
    config.update(cfg.copyWith(presets: [...cfg.presets, preset]));
  }

  /// 重新回复:眼前这份回复收起来(还能翻回去),把最后一条用户消息原样再发一次。
  /// 不能回复时返回给用户看的原因,成功返回 null。
  String? regenerate({DateTime? now}) {
    if (isStreaming) return tr('正在生成,请先停止当前回复');
    final history = retryHistory(_messages);
    if (history == null) return tr('还没有可以重新回复的消息');
    _toolRounds = 0;
    _wakes = 0;
    _foundTags.clear();
    _seenCards.clear();
    return _startReply(history, now ?? DateTime.now());
  }

  /// 最后一条回复只写了半截时,写好的那部分([partialReply]);否则 null。
  String? get partialLast =>
      _messages.isEmpty ? null : partialReply(_messages.last);

  /// 接着写:最后那条半截的回复留着,连同它一起发回去,只让模型写断开之后的部分,
  /// 写出来的接在后面(2026-11-13 用户要求)。不能接时返回原因。
  String? continueReply({DateTime? now}) {
    if (isStreaming) return tr('正在生成,请先停止当前回复');
    _toolRounds = 0;
    _wakes = 0;
    return _resume(now ?? DateTime.now());
  }

  /// 把最后那条半截的回复接着写下去(用户点「接着写」、程序自己接着写都走这里)。
  String? _resume(DateTime now) {
    final partial = partialLast;
    if (partial == null) return tr('这条回复已经写完了');
    final last = _messages.last;
    return _startReply(
      [
        ..._messages.take(_messages.length - 1),
        last.copyWith(
          text: partial,
          failed: false,
          stopped: false,
          uncut: true,
        ),
      ],
      now,
      resume: true,
    );
  }

  /// 翻到第 [index] 份回复。只换对话里显示的,成稿不动:要用旧回复里的成稿,点卡片上的按钮。
  void showReplyAt(int index) {
    if (isStreaming) return;
    _messages = List.unmodifiable(showReply(_messages, index));
    _changed();
  }

  /// 第 [index] 条用户消息改成 [raw] 再发一次,它后面的对话换成新的回复;
  /// 操作记录里能回到改之前。发不了时返回原因,什么都不变。
  String? editMessage(int index, String raw, {DateTime? now}) {
    if (isStreaming) return tr('正在生成,请先停止当前回复');
    final text = raw.trim();
    final time = now ?? DateTime.now();
    final history = editedHistory(_messages, index, text, time);
    if (history == null) return tr('这条消息不能编辑');
    if (text.isEmpty && history.last.attachments.isEmpty) {
      return tr('请输入内容后再发送');
    }
    final before = _snapshot();
    _toolRounds = 0;
    _wakes = 0;
    _foundTags.clear();
    _seenCards.clear();
    final problem = _startReply(history, time);
    if (problem == null) {
      _log(tr('编辑了一条消息({0})', [_here]), before: before);
      _changed();
    }
    return problem;
  }

  /// 以 [history](最后一条是用户消息)为上文开始一条新的流式回复。
  /// [resume] 时 [history] 最后一条是写了半截的回复:请模型接着写,写的接在它后面。
  String? _startReply(
    List<ChatMessage> history,
    DateTime time, {
    bool resume = false,
  }) {
    final cfg = config.config;
    final chain = _usable(chatChain);
    if (chain.isEmpty) return tr('请先在设置里添加模型并填写模型名称');
    _aimDesign();
    // 在这个系列里说话就算用过它(自动归档看的是多久没用)。
    _touchSeries();

    // 出错的、被停在开头的空回复不算历史,有的接口会拒收空内容(没看成的自检也不算);
    // 写了半截才出错的留下写好的部分(去掉出错原因),模型知道自己写到了哪。
    final scoped = chatImageHistory(history);
    final omitted = !identical(scoped, history);
    final sent = [
      for (final m in scoped)
        if (m.fromUser && m.reviewer == null || !m.failed && m.text.isNotEmpty)
          m
        else if (partialReply(m) case final part?)
          m.copyWith(text: part),
    ];
    // 用户这次的话里提到的角色,先替模型查好,接在那条消息后面(查工具那几轮也一直带着)。
    final (:ask, text: auto, :note) = autoLookupFor(sent);
    // 这句话说到的几部分,画板上、成稿里现在的原文也一起接上
    // (见 [StudioLayoutParts]、[StudioDraftParts])。
    final last = sent.where((m) => m.fromUser && !m.tool).lastOrNull;
    final focus = _focus = draftFocus(sent);
    final said = focus?.text ?? _saidParts(sent);
    final fresh = StudioLayoutParts.freshPartsFrom(sent);
    final notes = [?note, ?StudioDraftParts.noteOf(focus)];
    _messages = List.unmodifiable([
      ...history,
      if (!resume)
        ChatMessage(
          fromUser: false,
          text: '',
          time: time,
          toolSummary: notes.isEmpty ? null : notes.join(' · '),
        ),
    ]);
    if (!resume) {
      _earlyDrafts = 0;
      _earlyWritten = {};
    }
    final preset = cfg.activePreset;
    final enabled = _sentSkills(cfg);
    final requests = _requests(
      cfg,
      chain,
      preset,
      [
        {
          'role': 'system',
          'content': '${_systemFor(cfg, preset, focus)}\n\n$thinkRule',
        },
        for (final (i, m) in sent.indexed)
          {
            'role': m.fromUser ? 'user' : 'assistant',
            'content': switch ([
              _withReferences(m, enabled),
              if (identical(m, ask)) auto,
              if (identical(m, last)) said,
            ].where((s) => s.isNotEmpty).join('\n\n')) {
              final _ when !m.fromUser => _resent(
                sent,
                i,
                brief: focus != null && i < fresh,
              ),
              final text when m.tool && i < fresh => forgetParts(text),
              // 布局页里刚发的这条带着参考图:就在这里提醒画布多大,
              // 模型看了图常照图的比例写宽高(系统提示里说了也会忘)。
              final text
                  when layoutOnly &&
                      i == sent.length - 1 &&
                      m.attachments.any((a) => a.isImage) =>
                '$text${_canvasReminder()}',
              final text => text,
            },
          },
        if (resume) {'role': 'user', 'content': _continuePrompt},
      ],
      images: _imagesOf(sent),
      codexSpeed: layoutOnly || benchOnly ? '' : cfg.codexSpeed,
      document: cfg.piercing,
      tools: true,
      onUsage: (u) {
        _liveUsageAt = _messages.last.time;
        _updateReply((m) => m.copyWith(usage: u));
      },
      onCut: (cut) => _updateReply((m) => m.copyWith(cut: cut)),
    );
    _reply =
        streamWithFailover(
          sameVendor: config.config.failover == failoverProvider,
          retries: config.config.llmRetries,
          requests,
          (request) {
            if (omitted ||
                request.images.isNotEmpty ||
                _messages.last.requestImages != null) {
              _updateReply(
                (m) => m.withRequestImages(request, omitted: omitted),
              );
            }
            return this.streamChat(request);
          },
          // 还在等的时候也标上正在问哪个模型,轮换到哪一个看得见。
          onTrying: (name) => _updateReply((m) => m.copyWith(by: name)),
        ).listen(
          (delta) {
            _updateReply((m) => m.copyWith(text: m.text + delta));
            // 一份成稿的结束标签到了:写完一页就放一页,不等整条回复说完。
            if (delta.contains('>') && !layoutOnly && !benchOnly) {
              _deliverEarly();
            }
          },
          onError: (Object e) {
            _updateReply((m) {
              final t = settleThinking(m);
              return t.copyWith(
                text: tr('{0}\n[出错] {1}', [t.text, e]),
                failed: true,
              );
            });
            _finishReply();
            // 写了半截才断线:自己接着写,不等用户点。
            if (_autoContinue()) return;
            _sendNext();
          },
          onDone: () {
            _finishReply();
            // 思考拆出去:后面拆标签的只看正文,思考里引用的标签不会被当真。
            _updateReply((m) {
              final t = settleThinking(m);
              return t.copyWith(text: cleanReplyPrompts(t.text));
            });
            // 写到上限、断线了:自己接着写完再交货(交半截会交两遍)。
            if (_autoContinue()) return;
            // 模型要先查标签:查完它会接着写,成稿等那一条。
            if (_searchTags()) return;
            // 布局页的对话只往布局画板上放,不碰成稿。
            if (mangaOnly) _deliverManga();
            if (makerOnly) _deliverMaker();
            if (!layoutOnly && !benchOnly) {
              final written = _deliverDraft();
              _checkTags();
              // 成稿放好之后再出图:标签里没写提示词时用的是这页放好的成稿。
              // 要换工作流的先换,换不成就不出图。
              _deliverComfy(written);
              _deliverFlowEdit();
            }
            _deliverCharacters();
            _deliverNotes();
            _deliverSoul();
            // 透视在 _deliverLayout 里先放(没有布局时它自己放)。
            _deliverLayout();
            _deliverLayers();
            // 放在布局后面:换布局时灯光照旧,这条回复写的灯光才不会被盖回去。
            _deliverLighting();
            // 区域控制那边:布局放到画板上之后再出图(用的是画板交出去的 JSON)。
            if (layoutOnly) _deliverComfy();
            unawaited(_deliverSkill());
            _deliverPreset();
            // 程序自检出问题(人物块对不上角色卡、转来的任务没交出布局):
            // 叫醒 Agent 接着改,改完那一条再发排着的消息。
            if (_fixLayout() || _checkHandoff()) return;
            _sendNext();
          },
          cancelOnError: true,
        );
    _changed();
    return null;
  }

  /// 停止当前回复,保留已生成的部分。
  void stop() {
    if (!isStreaming) return;
    if (_toolBusy) {
      // 正在查标签:作废这一次,查回来的结果不要了。
      _toolRun++;
      _toolBusy = false;
      _updateReply((m) => m.copyWith(stopped: true));
      return;
    }
    unawaited(_reply!.cancel());
    _reply = null;
    _updateReply((m) => m.copyWith(stopped: true));
    final last = _messages.last;
    llmLog.add(
      LlmEventKind.stopped,
      last.by ?? '',
      last.text.isEmpty ? tr('还没出字就停了') : tr('写到一半停了'),
    );
  }

  /// 只问 [llm] 接口的 [model] 一次,等它说完,不换后备模型(本地反推页的 LLM 反推用)。
  /// 失败时抛 [LlmException]。
  Future<String> askModel(
    LlmProfile llm,
    String model,
    List<Map<String, String>> messages, {
    Map<int, List<LlmImage>> images = const {},
  }) {
    final cfg = config.config;
    return streamWithFailover(
      sameVendor: config.config.failover == failoverProvider,
      retries: config.config.llmRetries,
      _requests(
        cfg,
        [llm.copyWith(model: model)],
        cfg.activePreset,
        messages,
        images: images,
      ),
      this.streamChat,
    ).join();
  }

  /// 没填模型名称的接口发出去也只会报错,直接跳过。
  List<LlmProfile> _usable(List<LlmProfile> chain) => [
    for (final l in chain)
      if (l.models.isNotEmpty) l,
  ];
}

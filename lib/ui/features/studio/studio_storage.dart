part of 'studio_view_model.dart';

/// 存盘与读回、对话历史、历史提示词。
extension StudioStorage on StudioViewModel {
  /// 读回上次的工作台。文件读不了时改名留底,从空白开始。
  Future<void> load() async {
    final file = saveFile;
    if (file == null || !await file.exists()) return;
    try {
      restore(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
      _files?.sweep();
    } on Object catch (e) {
      debugPrint(tr('读取工作台失败:{0}', [e.runtimeType]));
      try {
        final stamp = DateTime.now().millisecondsSinceEpoch;
        await file.rename('${file.path}.bad-$stamp');
      } on FileSystemException catch (e) {
        debugPrint(tr('给工作台文件留底失败:{0}', [e.message]));
      }
    }
  }

  /// 要存盘的全部内容。待确认的改动和没发出去的引用不存;
  /// 存盘时(有 [saveFile])顺带把消息附件写成文件。
  Map<String, dynamic> toJson() => {
    ..._pagesJson(),
    'translation': ?_translation,
    'translationBy': ?_translationBy,
    'chatId': _chatId,
    // 已经不在历史里的就不用记了。
    'closedTabs': [
      for (final c in _archive)
        if (_closedTabs.contains(c.id)) c.id,
    ],
    ..._chatJson(_messages),
    'chats': [for (final c in _archive) _chatJson(c.messages, id: c.id)],
    'prompts': [
      for (final p in _promptLog)
        {'time': p.time.toIso8601String(), 'text': p.text},
    ],
    if (_side.now case final c?) 'sideChat': _sessionJson(c),
    'sideChats': [for (final c in _side.past) _sessionJson(c)],
  };

  String? _stampFor(ChatMessage reply) =>
      _targetOf(reply) == mangaTarget ? manga!.targetStamp : null;

  // 翻页时各版回复会换位置,把目标跟着中断的那条消息存,不能借用当前版的。
  Map<String, dynamic> _alternateJson(ChatMessage message) {
    final data = message.toJson(files: _files, encodeAlternate: _alternateJson);
    if (partialReply(message) != null) data['mangaTarget'] = _stampFor(message);
    return data;
  }

  ChatMessage _readAlternate(Map<String, dynamic> data) {
    final message = ChatMessage.fromJson(
      data,
      files: _files,
      decodeAlternate: _readAlternate,
    );
    if (partialReply(message) != null &&
        manga!.matchesTarget(data['mangaTarget'])) {
      _rememberTarget(message, mangaTarget);
    }
    return message;
  }

  // null 表示保存时分镜已经变了,和没有这个字段的旧存档区分开。
  Map<String, dynamic> _chatJson(List<ChatMessage> chat, {String? id}) => {
    'id': ?id,
    'messages': [
      for (final m in chat)
        m.toJson(
          files: _files,
          encodeAlternate: mangaOnly ? _alternateJson : null,
        ),
    ],
    if (mangaOnly && chat.isNotEmpty && partialReply(chat.last) != null)
      'mangaTarget': _stampFor(chat.last),
  };

  /// 副聊天要存的:建好了问它要最新的,还没建就是读回来的那份。
  ({ChatSession? now, List<ChatSession> past}) get _side =>
      side?.saved ?? sideSaved;

  Map<String, dynamic> _sessionJson(ChatSession c) => {
    'id': c.id,
    'messages': [for (final m in c.messages) m.toJson(files: _files)],
  };

  /// 用 [toJson] 存下的内容换掉当前的工作台。格式不对时抛异常,什么都不改。
  void restore(Map<String, dynamic> j) {
    List<ChatMessage> messages(Object? list, {bool main = false}) =>
        List.unmodifiable([
          for (final m in (list as List?) ?? const [])
            ChatMessage.fromJson(
              m as Map<String, dynamic>,
              files: _files,
              decodeAlternate: main && mangaOnly ? _readAlternate : null,
            ),
        ]);
    List<ChatMessage> chat(Map data, {bool active = false}) {
      final items = messages(data['messages'], main: true);
      if (!mangaOnly || items.isEmpty || partialReply(items.last) == null) {
        return items;
      }
      // 作品先于对话读回。旧存档没有标记,只认关窗时打开的这场对话。
      final matches = data.containsKey('mangaTarget')
          ? manga!.matchesTarget(data['mangaTarget'])
          : active;
      if (matches) _rememberTarget(items.last, mangaTarget);
      return items;
    }

    List<Block> blocksOf(Object? list) => List.unmodifiable([
      for (final b in (list as List?) ?? const [])
        (text: b['text'] as String, pinned: b['pinned'] as bool),
    ]);
    // 旧版只有一页,成稿直接存在 blocks 里。
    final pages = List<DraftPage>.unmodifiable([
      for (final p in (j['pages'] as List?) ?? const [])
        _newPage(
          p['series'] as int,
          name: (p['name'] as String?) ?? '',
          blocks: blocksOf(p['blocks']),
        ),
      if (j['pages'] == null) _newPage(0, blocks: blocksOf(j['blocks'])),
    ]);
    final seriesNames = Map<int, String>.unmodifiable({
      for (final e in ((j['seriesNames'] as Map?) ?? const {}).entries)
        int.parse(e.key as String): e.value as String,
    });
    if (pages.isEmpty) throw const FormatException('没有页');
    final page = ((j['page'] as int?) ?? 0).clamp(0, pages.length - 1);
    // 旧存档里别的系列各有一场对话:都收进对话历史(不占标签)。
    final fromSeries = <ChatSession>[
      for (final c in ((j['seriesChats'] as Map?) ?? const {}).values)
        (id: c['id'] as String, messages: messages(c['messages'])),
    ];
    final current = chat(j, active: true);
    final archive = List<ChatSession>.unmodifiable([
      for (final c in (j['chats'] as List?) ?? const [])
        (id: c['id'] as String, messages: chat(c)),
      ...fromSeries,
    ]);
    ChatSession session(Object? c) =>
        (id: (c as Map)['id'] as String, messages: messages(c['messages']));
    final sideNow = j['sideChat'] == null ? null : session(j['sideChat']);
    final sidePast = List<ChatSession>.unmodifiable([
      for (final c in (j['sideChats'] as List?) ?? const []) session(c),
    ]);
    final prompts = List<PromptRecord>.unmodifiable([
      for (final p in (j['prompts'] as List?) ?? const [])
        (time: DateTime.parse(p['time'] as String), text: p['text'] as String),
    ]);
    final translation = j['translation'] as String?;
    final translationBy = j['translationBy'] as String?;
    final chatId = (j['chatId'] as String?) ?? _newId();
    final closedTabs = Set<String>.unmodifiable([
      ...((j['closedTabs'] as List?) ?? const []).cast<String>(),
      for (final c in fromSeries) c.id,
    ]);
    final batch = clampBatch(j['batch']);
    final seriesBatch = {
      for (final e in ((j['seriesBatch'] as Map?) ?? const {}).entries)
        int.parse(e.key as String): clampBatch(e.value),
    };
    // 以前的存档没记哪个系列什么时候用过:都按现在算,不会一升级就被归档。
    final loadedAt = DateTime.now().millisecondsSinceEpoch;
    final used = (j['seriesUsed'] as Map?) ?? const {};
    final seriesUsed = {
      for (final p in pages)
        p.series: switch (used['${p.series}']) {
          final int at => at,
          _ => loadedAt,
        },
    };
    final seriesPinned = Set<int>.unmodifiable({
      for (final s in (j['seriesPinned'] as List?) ?? const [])
        if (s is int) s,
    });
    _outboxes.clear();
    _pageOrderChanged();
    _pages = pages;
    _page = page;
    _batch = batch;
    _seriesBatch = seriesBatch;
    _seriesNames = seriesNames;
    _seriesUsed = seriesUsed;
    _seriesPinned = seriesPinned;
    _blocks = pages[page].blocks;
    _pending = null;
    _queued = const [];
    _translation = translation;
    _translationBy = translationBy;
    _chatId = chatId;
    _closedTabs = closedTabs;
    _messages = current;
    _archive = archive;
    _sideNow = sideNow;
    _sidePast = sidePast;
    _promptLog = prompts;
    _pageEpoch++;
    _changed();
  }

  /// 以前的对话,新的在前;不含正在进行的这一场。最多留 [_maxChats] 场。
  List<ChatSession> get pastChats => _archive;

  /// 收起当前对话,开一场新的。生成中不能换,返回 false。
  bool newChat() => _switchChat(null);

  /// 收起当前对话,接着聊以前的某一场。
  bool openChat(String id) => _switchChat(id);

  bool _switchChat(String? id) {
    if (isStreaming) return false;
    final next = _archive.where((c) => c.id == id).firstOrNull;
    if (id != null && next == null) return false;
    _archive = List.unmodifiable(
      [
        if (_messages.isNotEmpty) (id: _chatId, messages: _messages),
        for (final c in _archive)
          if (c.id != id) c,
      ].take(_maxChats),
    );
    _chatId = next?.id ?? _newId();
    _messages = next?.messages ?? const [];
    _quote = null;
    if (next == null) _resetBatch();
    _pruneOutboxes();
    // 重新打开的对话又占一个标签。
    _closedTabs = Set.unmodifiable({..._closedTabs}..remove(_chatId));
    _changed();
    return true;
  }

  /// 标签行上的对话,按开始的先后排(编号就是开始的时刻),所以换来换去位置不动:
  /// 眼前这场,加上历史里没被关掉标签的那些。
  List<ChatSession> get chatTabs => <ChatSession>[
    (id: _chatId, messages: _messages),
    for (final c in _archive)
      if (!_closedTabs.contains(c.id)) c,
  ]..sort((a, b) => a.id.compareTo(b.id));

  /// 关掉一个对话的标签:对话还在历史里,能从那里再打开;要真删得去历史里删。
  /// 关的是眼前这场时,换到另一个开着的标签上(没有就开一场新的)。生成中关不了眼前这场。
  bool closeChat(String id) {
    if (id == _chatId) {
      if (isStreaming) return false;
      final next = _archive
          .where((c) => !_closedTabs.contains(c.id))
          .firstOrNull;
      if (!_switchChat(next?.id)) return false;
    }
    _closedTabs = Set.unmodifiable({..._closedTabs, id});
    _changed();
    return true;
  }

  /// 删掉一场对话。删的是眼前这场时,换到最近的另一场上(没有就开一场新的);
  /// 生成中删不了眼前这场,返回 false。
  bool deleteChat(String id) {
    final before = _snapshot();
    if (id == _chatId) {
      if (isStreaming) return false;
      final next = _archive.firstOrNull;
      _archive = List.unmodifiable(_archive.skip(1));
      _chatId = next?.id ?? _newId();
      _messages = next?.messages ?? const [];
      _quote = null;
      if (next == null) _resetBatch();
    } else {
      _archive = List.unmodifiable(_archive.where((c) => c.id != id));
    }
    _outboxes.remove(id);
    _closedTabs = Set.unmodifiable(
      {..._closedTabs}
        ..remove(id)
        ..remove(_chatId),
    );
    _log(tr('删除一场对话'), before: before);
    _changed();
    return true;
  }

  /// 把当前成稿记进历史提示词;和最新一条一样就不重复记。
  void recordPrompt({DateTime? now}) {
    final text = labeledPrompt;
    if (text.trim().isEmpty ||
        _promptLog.isNotEmpty && _promptLog.first.text == text) {
      return;
    }
    _promptLog = List.unmodifiable(
      [
        (time: now ?? DateTime.now(), text: text),
        ..._promptLog,
      ].take(_maxPrompts),
    );
    _changed();
  }

  void deletePrompt(PromptRecord record) {
    _promptLog = List.unmodifiable(_promptLog.where((p) => p != record));
    _changed();
  }

  /// 把一条历史提示词放回成稿:成稿是空的直接填,有内容就等用户确认。
  /// 不能放时返回给用户看的原因。
  // ponytail: 记录里含当时的固定区文字;现在还有固定区时放回来会重复,
  // 要处理的话得把记录按块存而不是存成一整段。
  String? restorePrompt(PromptRecord record, {String? title}) {
    title ??= tr('历史提示词');
    final wasEmpty = body.trim().isEmpty;
    final before = _snapshot();
    final problem = proposeDraft(record.text, merge: false, title: title);
    if (problem == null) {
      _log(tr('把「{0}」放回 {1}', [title, _here]), before: before);
    }
    if (problem == null && wasEmpty) acceptDiff();
    return problem;
  }

  /// 档案库里已有的那份(同名的,或「名字 2」这样编号的)有这个系列每一页的正文,一字不差,
  /// 就不再存(只改了页名、顺序不算;2026-11-25 用户定的)。写入失败返回 null。
  ({int total, int saved, String category})? storeSeries(
    int s,
    ArchiveStore store,
  ) {
    final all = promptsOf(s);
    final name = seriesName(s);
    if (all.isEmpty) return (total: 0, saved: 0, category: name);
    final versions = <String, Set<String>>{};
    final numbered = RegExp('^${RegExp.escape(name)} (?:[2-9]|[1-9][0-9]+)\$');
    for (final e in store.entries) {
      if (e.kind == archivePrompt &&
          (e.category == name || numbered.hasMatch(e.category))) {
        (versions[e.category] ??= {}).add(e.text);
      }
    }
    for (final version in versions.entries) {
      if (all.every((p) => version.value.contains(p.text))) {
        return (total: all.length, saved: 0, category: version.key);
      }
    }
    var category = name;
    for (var n = 2; versions.containsKey(category); n++) {
      category = '$name $n';
    }
    final ids = store.addPages(all, category: category);
    if (ids == null) return null;
    for (final (i, id) in ids.indexed) {
      final image = comfy.latestFor(
        stripSectionLabels(all[i].text),
        any: false,
      );
      if (image != null) unawaited(archivePreview(store, id, image));
    }
    return (total: all.length, saved: ids.length, category: category);
  }

  /// 把档案库里的一整个系列放回工作台:另起一个叫 [name] 的系列,[pages] 里一条一页,
  /// 照给的先后排。每页的名字取存档标题里「 · 」后面那一截。放不了返回原因。
  String? restoreSeries(
    String name,
    List<({String title, String text, DateTime time})> pages,
  ) {
    if (pages.isEmpty) return tr('这个系列是空的');
    if (isStreaming) return tr('正在生成,稍后再试');
    // 没有字的页跳过(放不回来);一页有字的都没有就不放。
    pages = [
      for (final p in pages)
        if (p.text.trim().isNotEmpty) p,
    ];
    if (pages.isEmpty) return tr('这个系列是空的');
    for (final (i, p) in pages.indexed) {
      final problem = addPage(newSeries: i == 0);
      if (problem != null) return problem;
      if (i == 0) renameSeries(series, name);
      final placed = restorePrompt((time: p.time, text: p.text), title: name);
      if (placed != null) return placed;
      final cut = p.title.indexOf(' · ');
      if (cut >= 0) renamePage(pageIndex, p.title.substring(cut + 3).trim());
    }
    // 回到这个系列的第一页。
    final first = this.pages.indexWhere((p) => p.series == series);
    if (first >= 0) openPage(first);
    return null;
  }
}

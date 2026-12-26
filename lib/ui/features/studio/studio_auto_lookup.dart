part of 'studio_view_model.dart';

/// 有的模型(DeepSeek 这类)不照 Skill 先 `<search-character>` / `<search-tags>`,
/// 凭记忆就写。两道补救:用户的话里提到了角色库里的角色,程序先替它查好、接在这条消息后面;
/// 系统提示最后再钉一条短的「先查再写」(模型对最后读到的话最上心)。
/// 副聊天也用这里的:它自己没有查询的那段工具循环,查标签、查角色借主聊天的([lookupFor])。
extension StudioAutoLookup on StudioViewModel {
  /// 一条消息最多替模型查几个角色。
  static const _maxAuto = 3;

  /// [message] 里提到的角色(用户自己存的、内置的),名字 → 查到的结果。
  /// 一个也没认出来时是空的。
  Map<String, List<CharacterHit>> _mentioned(ChatMessage message) {
    final text = message.text;
    if (text.trim().isEmpty) return const {};
    final out = <String, List<CharacterHit>>{};
    // 用户自己存的排前面,同一个叫法默认就是它。「通用」是平常说话也会用的词,不当人名。
    final own = [
      for (final c in characters?.find(text) ?? const <CharacterCard>[])
        if (c.name != sharedCard) c,
    ];
    for (final card in own) {
      if (out.length < _maxAuto) out[card.name] = findCharacters(card.name);
    }
    final seen = {
      for (final hits in out.values)
        for (final h in hits) h.name,
    };
    // 自己存的角色的名字和别名先从句子里挖掉,内置库只认剩下的:
    // 「艾玛」是自己存的樱羽艾玛,不再另算一个 emma (project moon)(用户反馈)。
    var rest = text;
    for (final card in own) {
      for (final n in [card.name, ...CharacterStore.aliasesOf(card)]) {
        if (n.trim().isNotEmpty) {
          rest = rest.replaceAll(
            RegExp(RegExp.escape(n.trim()), caseSensitive: false),
            ' ',
          );
        }
      }
    }
    for (final name in _mentions?.inText(rest, limit: _maxAuto) ?? const []) {
      if (out.length >= _maxAuto || seen.contains(name)) continue;
      final hit = characterDict!.byName(name)!;
      final hits = characterDict!.withForms([hit], perHit: 6);
      out[name] = hits;
      seen.addAll(hits.map((h) => h.name));
    }
    return out;
  }

  /// 用户最后这句是不是在交上一条回复里的问卷(一行一项的「项目:选的」,和问卷的项目对得上);
  /// 是的话返回问卷前他提要求的那一句,不是就返回 null(问了问卷却另说别的事不算)。
  ChatMessage? _answeredBrief(List<ChatMessage> sent) {
    final end = sent.lastIndexWhere((m) => m.fromUser && !m.tool);
    if (end < 2 || sent[end - 1].fromUser || sent[end - 1].failed) return null;
    final form = splitOptions(sent[end - 1].text);
    if (!form.form || form.options.isEmpty) return null;
    final fields = [
      if (!form.headings.containsKey(0)) '',
      for (final entry in form.headings.entries)
        if (entry.key < form.options.length) entry.value,
    ];
    final lines = sent[end].text.split(RegExp(r'\r?\n'));
    if (fields.length != lines.length) return null;
    for (final (i, title) in fields.indexed) {
      if (title.isEmpty &&
          fields.length == 1 &&
          !form.options.contains(lines[i]) &&
          lines[i] != '你定') {
        return null;
      }
      final prefix = title.isEmpty ? '' : '$title:';
      if (!lines[i].startsWith(prefix) ||
          lines[i].substring(prefix.length).trim().isEmpty) {
        return null;
      }
    }
    return sent.take(end - 1).where((m) => m.fromUser && !m.tool).lastOrNull;
  }

  /// [sent] 里最后一条用户消息提到的角色:查好的结果接在那条消息后面([ask]、[text]),
  /// 回复上记一笔([note],没查就是 null)。
  ///
  /// 最后一句是在交问卷时,要查的是问卷前那句要求里的角色(用户反馈:交完问卷角色的
  /// 提示词就不在请求里了);问卷里改选了别的角色就查新的,模型自己已经查过的不重复给。
  ({ChatMessage? ask, String text, String? note}) autoLookupFor(
    List<ChatMessage> sent,
  ) {
    final current = sent.where((m) => m.fromUser && !m.tool).lastOrNull;
    if (current == null) return (ask: null, text: '', note: null);
    final direct = _mentioned(current);
    final brief = direct.isEmpty ? _answeredBrief(sent) : null;
    final ask = brief ?? current;
    final found = brief == null ? direct : _missingCharacters(brief, sent);
    if (found.isEmpty) return (ask: ask, text: '', note: null);
    // 用户点了上一条回复里的选项:这句就是回答(用户反馈:选了「小葱(用户自存设定)」,
    // 又查出同名的两个,模型照着「先问是哪一个」又问了一遍)。
    final last = sent.take(sent.indexOf(ask)).where((m) => !m.tool).lastOrNull;
    final answering =
        last != null && !last.fromUser && last.text.contains('<options');
    return (
      ask: ask,
      text:
          '【程序已按用户这句话里的名字查了角色库】下面这几个不用再查;'
          '和用户说的对不上的就不用管,别的角色照样先用 <search-character> 查。\n'
          '${answering ? '用户这句话是在回答你上一条用 <options> 问的问题:照用户选的写,同名的不要再问。\n' : ''}'
          '${_describePeople(found)}',
      note: tr('已按名字查了角色库:{0}', [found.keys.join(tr('、'))]),
    );
  }

  Map<String, List<CharacterHit>> _missingCharacters(
    ChatMessage brief,
    List<ChatMessage> sent,
  ) {
    final results = sent.skip(sent.indexOf(brief) + 1).where((m) => m.tool);
    final missing = <String, List<CharacterHit>>{};
    for (final entry in _mentioned(brief).entries) {
      final hits = entry.value
          .where((hit) => !results.any((m) => hasCharacterResult(m.text, hit)))
          .toList();
      if (hits.isNotEmpty) missing[entry.key] = hits;
    }
    return missing;
  }

  /// 系统提示最后那一条:先查再写。关掉的 Skill、没接上的工具不提。
  String _lookupFirstPrompt(AppConfig cfg) {
    final people = characters != null || characterDict != null;
    final tags =
        !cfg.disabledSkills.contains('danbooru-tags') && tagSearch != null;
    if (!people && !tags) return '';
    return [
      '【先查再写】查询由程序替你执行,你只要在回复里写出标签,程序查完会把结果交还给你,再接着写。'
          '不要说"我查不了",也不要凭记忆补。',
      if (people)
        '- 用户提到具体的角色(动漫、游戏、VTuber 里的,或他自己存的),'
            '${layoutOnly ? '【本系列角色卡】里没有他,' : ''}而这一轮还没有它的'
            '【角色库查询结果】时:这条回复只写 <search-character>名字</search-character>'
            '(一个角色一个),不写 <draft>。',
      if (tags)
        '- 要写成 Danbooru 标签、或用到拿不准的标签时:先只写 <search-tags>关键词</search-tags>,'
            '拿到【标签搜索结果】再写 <draft>。',
    ].join('\n');
  }

  /// 给副聊天的那一条「先查再写」。
  String get lookupGuide => _lookupFirstPrompt(config.config);

  /// 几组关键词一起查标签:在线搜索一次就要十几秒,排着队查太久。
  /// 查不了的那组如实告诉模型,它会换个办法。
  Future<Map<String, TagSearchResult>> _findTags(List<String> asked) async {
    final found = await Future.wait([
      for (final query in asked)
        () async {
          try {
            return await tagSearch!(query);
          } on Object {
            return (hits: const <TagHit>[], source: '搜索失败');
          }
        }(),
    ]);
    return {for (final (i, query) in asked.indexed) query: found[i]};
  }

  /// 系统提示里的【联网搜索】;关着或没有能搜的接口时不提。
  String get webSearchGuide =>
      webSearchChain(config.config).isEmpty ? '' : webSearchPrompt;

  /// 回复里要联网搜的东西;关着或没有能搜的接口时是空的。
  List<String> _webQueries(String prose) =>
      webSearchChain(config.config).isEmpty
      ? const []
      : splitToolTag(prose, webSearchTag).queries.take(_maxWebQueries).toList();

  bool wantsWebSearch(String reply) =>
      _webQueries(splitNewSkill(reply).prose).isNotEmpty;

  /// 联网搜索:用能搜的接口(不一定是写回复的这个)查好,见 [searchInTurn]。
  // ponytail: 用户点停止时这里不掐断,搜完的结果丢掉就是,最多多花一次搜索的钱。
  Future<Map<String, WebResult>> _searchWeb(List<String> asked) async {
    if (asked.isEmpty) return const {};
    final found = await Future.wait(asked.map(_searchOne));
    return {for (final (i, query) in asked.indexed) query: found[i]};
  }

  Future<WebResult> _searchOne(String query) {
    final cfg = config.config;
    return searchInTurn(
      webSearchChain(cfg),
      (llm) => streamWithFailover(
        sameVendor: cfg.failover == failoverProvider,
        retries: cfg.llmRetries,
        _requests(
          cfg,
          [llm],
          cfg.activePreset,
          [
            {'role': 'system', 'content': webSearchSystem},
            {'role': 'user', 'content': query},
          ],
          piercing: '',
          webSearch: true,
        ),
        this.streamChat,
      ),
    );
  }

  /// 副聊天的回复里写了 `<search-tags>` / `<search-character>` / `<web-search>`:
  /// 照主聊天的查法查好,拼成交还给模型的那段话([text])和记在那一步上的一句([note])。
  /// 没有要查的返回 null。`<reverse-image>` / `<download-model>` 也在这跑(用户反馈:
  /// 副聊天不会跑本地反推,DeepSeek 自己编了一串带置信度的标签当成 CL Tagger 的结果)。
  /// [image] 是副聊天里用户发的最新一张图,没有就用本地反推页上的;
  /// [focus] 是这一轮给它看过成稿的哪几段([StudioDraftParts])。
  Future<({String text, String note})?> lookupFor(
    String reply, {
    Attachment? image,
    DraftFocus? focus,
  }) async {
    final prose = splitNewSkill(reply).prose;
    final queries = tagSearch == null
        ? const <String>[]
        : splitTagSearch(prose).queries.take(_maxQueries).toList();
    final names = characters == null && characterDict == null
        ? const <String>[]
        : splitCharacterTags(prose).queries.take(_maxQueries).toList();
    final webs = _webQueries(prose);
    final calls = local == null
        ? const <LocalToolCall>[]
        : splitLocalTools(prose).calls.take(_maxLocalCalls).toList();
    final reads = layoutOnly || benchOnly ? null : _readSeries(prose);
    final parts = _readParts(prose, focus);
    if (queries.isEmpty &&
        names.isEmpty &&
        webs.isEmpty &&
        calls.isEmpty &&
        reads == null &&
        parts == null &&
        !_wantsMcp(prose)) {
      return null;
    }
    final called = await _callMcp(prose);
    final (results, web) = await (_findTags(queries), _searchWeb(webs)).wait;
    final people = {for (final name in names) name: findCharacters(name)};
    // 一个个跑:它们共用本地反推页上的图和选中的模型。
    final ran = <LocalToolResult>[];
    for (final call in calls) {
      ran.add(await local!.runTool(call, image ?? local!.image));
    }
    return (
      text: [
        if (results.isNotEmpty) formatTagResults(results),
        if (people.isNotEmpty) _describePeople(people),
        if (web.isNotEmpty) formatWebResults(web),
        if (ran.isNotEmpty) _localResults(ran),
        ?reads?.text,
        ?parts?.text,
        ?called?.text,
      ].join('\n\n'),
      // 联网搜索不写在这:界面从 [text] 里读出来,单独显示一块。
      note: [
        if (results.isNotEmpty)
          tr('查了 Danbooru 标签 · {0} 个', [
            results.values.expand((r) => r.hits).length,
          ]),
        if (people.isNotEmpty)
          tr('查了角色库 · {0} 个', [people.values.expand((h) => h).length]),
        for (final r in ran) r.note,
        ?reads?.note,
        ?parts?.note,
        ?called?.note,
      ].join(' · '),
    );
  }

  /// 副聊天的回复里有没有要程序替它做的查询([lookupFor] 管的那几种)。
  bool wantsLookup(String reply, [DraftFocus? focus]) =>
      splitTagSearch(reply).queries.isNotEmpty ||
      splitCharacterTags(reply).queries.isNotEmpty ||
      splitLocalTools(reply).calls.isNotEmpty ||
      splitToolTag(reply, readSeriesTag).queries.isNotEmpty ||
      splitToolTag(reply, readPartsTag).queries.isNotEmpty ||
      _blindParts(reply, focus).isNotEmpty ||
      _wantsMcp(reply) ||
      wantsWebSearch(reply);

  /// 副聊天、区域控制的系统提示里讲本地反推怎么用:没关掉「本地反推」时才有。
  String get localGuide =>
      local == null || config.config.disabledSkills.contains('local-reverse')
      ? ''
      : '${builtinSkillList.firstWhere((s) => s.id == 'local-reverse').body}'
            '\n\n${local!.agentPrompt}';
}

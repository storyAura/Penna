part of 'studio_view_model.dart';

/// 子代理排好(或没排成)的一页:[reply] 是它最后那条回复(没写成时也在,里面是它说的原因)。
typedef _LayoutWork = ({
  String reply,
  String thinking,
  String? by,
  String? note,
  bool ok,
  String? problem,
  Duration took,
});

/// 主工作区把排布局的活转给区域控制(`<ask-layout>`)。2026-11-29 用户反馈「速度慢问题多」,
/// 重做了一遍:
/// - 子代理在后台直接请求模型,不占区域控制那场对话(以前那边正在聊就转不过去);
/// - 一批几页时第 1 页先排,定下画风和角色卡,其余几页同时排(以前一页等一页);
/// - 排成了由程序写一句收尾,不再请主 Agent 多说一轮;要接着做事(出图)时标签上写 then;
/// - 没排成时把子代理说的原因交给主 Agent,不让它换个说法反复重转。
extension StudioDispatch on StudioViewModel {
  /// 挨个办 [asks];[canceled] 为真时不再往下做,也不往工作台上放。
  /// [onStep] 报排好了几页。[finished] 是全排好了、又不用 Agent 接着做事时程序写的收尾,
  /// 为 null 时要把 [results] 交给 Agent。
  Future<({List<LocalToolResult> results, String? finished})> _askLayouts(
    List<LayoutAsk> asks,
    Attachment? image, {
    required bool Function() canceled,
    void Function(int done, int total)? onStep,
  }) async {
    final agent = layoutAgent!;
    final board = agent.layout;
    if (board == null || asks.isEmpty) {
      return (results: const <LocalToolResult>[], finished: null);
    }
    final results = <LocalToolResult>[];
    final lines = <String>[];
    var failed = false;
    // 连着的、同名的算一组:排进区域控制的同一个系列。
    final groups = <List<LayoutAsk>>[];
    for (final ask in asks) {
      if (groups.isNotEmpty && groups.last.first.name == ask.name) {
        groups.last.add(ask);
      } else {
        groups.add([ask]);
      }
    }
    for (final group in groups) {
      await agent._idle();
      if (_disposed || canceled()) break;
      final target = agent._openHandoffSeries(group.first.name);
      var landed = 0;
      void land(LayoutAsk ask, ChatMessage message, _LayoutWork work) {
        final done = _landLayout(target, ask, message, work);
        results.add((text: done.text, note: done.note));
        if (done.line case final line?) {
          landed++;
          lines.add(line);
        } else {
          failed = true;
        }
        onStep?.call(results.length, asks.length);
      }

      ChatMessage messageOf(LayoutAsk ask) => ChatMessage(
        fromUser: true,
        text: '$handoffMark${_briefOf(ask)}',
        time: DateTime.now(),
        attachments: [?image],
      );
      // 第 1 页先排:画风、角色卡由它定下,后面几页才对得上。
      final first = messageOf(group.first);
      final firstWork = await agent._workLayout(
        agent._handoffSystem,
        first,
        canceled,
      );
      await agent._idle();
      if (_disposed || canceled()) break;
      land(group.first, first, firstWork);
      if (group.length > 1) {
        agent._openBlankIn(target);
        final system = agent._handoffSystem;
        // ponytail: 其余几页一起发(最多 5 个请求),接口限流时靠重试、换模型。
        final rest = [
          for (final ask in group.skip(1)) (ask: ask, message: messageOf(ask)),
        ];
        final works = await Future.wait([
          for (final r in rest) agent._workLayout(system, r.message, canceled),
        ]);
        for (final (i, r) in rest.indexed) {
          await agent._idle();
          if (_disposed || canceled()) break;
          land(r.ask, r.message, works[i]);
        }
      }
      // 一页都没排成:这次新开的系列不留着。
      if (landed == 0 && !agent.isStreaming) agent._dropBlankSeries(target);
    }
    if (_disposed || canceled()) return (results: results, finished: null);
    final silent =
        !failed &&
        results.length == asks.length &&
        !asks.any((a) => a.then) &&
        lines.isNotEmpty;
    return (
      results: results,
      finished: silent
          ? [
              tr('区域控制排好了 {0} 页:', [lines.length]),
              for (final l in lines) '- $l',
            ].join('\n')
          : null,
    );
  }

  /// 任务说明,标签上写了 page 的把那一页的成稿接在后面(Agent 不用自己抄一遍,省时间)。
  String _briefOf(LayoutAsk ask) {
    final n = int.tryParse(ask.page ?? '');
    if (n == null) return ask.brief;
    final page = [
      for (final p in pages)
        if (p.series == series) p,
    ].elementAtOrNull(n - 1);
    if (page == null) return ask.brief;
    final text = stripGlossLines(_joined(labels: true, blocks: page.blocks))
        .trim();
    return text.isEmpty
        ? ask.brief
        : '${ask.brief}\n\n【这一页的成稿】画面内容照它,要改的以上面的任务说明为准:\n$text';
  }

  /// 把子代理排好的一页放到区域控制(记进那边的对话),再把 JSON 放进眼前这个系列新开的一页。
  /// [line] 是写给用户的一行,没放成是 null。
  ({String text, String note, String? line}) _landLayout(
    int target,
    LayoutAsk ask,
    ChatMessage message,
    _LayoutWork work,
  ) {
    final agent = layoutAgent!;
    if (!work.ok) {
      final said = work.problem ?? _clip(work.reply, 400);
      return (
        text:
            '区域控制没排成「${ask.name}」,它说的是:$said\n'
            '照实告诉用户没排成和原因,不要换个说法再转一次;是任务说明缺东西就问用户。',
        note: tr('区域控制没写出布局'),
        line: null,
      );
    }
    agent._openBlankIn(target);
    final problem = agent._receiveWork(message, work);
    if (problem != null) {
      return (
        text: '区域控制写的布局没放上画板:$problem。照实告诉用户。',
        note: tr('区域控制没写出布局'),
        line: null,
      );
    }
    final board = agent.layout!;
    final count = board.layout.boxes.length;
    final size = '${board.layout.width}×${board.layout.height}';
    // 放进眼前这个系列新开的一页(眼前这页空着就用它),不另起系列:
    // 用户是在这个系列里聊的,聊完不该多出一个系列。
    final written = <int>{};
    final name = agent.pageName.isEmpty ? ask.name : agent.pageName;
    final failed = placeDraft(
      board.json,
      page: '新',
      name: name,
      written: written,
    );
    if (failed != null) {
      return (
        text: '布局写好了,在区域控制工作台上,但没能放进成稿区:$failed。照实告诉用户。',
        note: tr('布局没放进成稿:{0}', [failed]),
        line: null,
      );
    }
    final where = tr('「{0}」第 {1} 页', [
      seriesName(series),
      pageNumber(written.isEmpty ? _page : written.first),
    ]);
    return (
      text:
          '区域控制的 Agent 已排好布局($count 个框,画布 $size),JSON 已放进成稿区$where,'
          '区域控制工作台上也有一份。用一两句话告诉用户排了什么、放在哪里,再做他要你接着做的事。'
          '不要写 <layout>,也不要贴 JSON。',
      note: tr('区域控制排好了 · {0} 个框 · 已放进{1}', [count, where]),
      line: tr('{0} · {1} 个框 · {2},放在{3}', [
        name.isEmpty ? tr('未命名') : name,
        count,
        size,
        where,
      ]),
    );
  }

  // ↓ 下面几个在区域控制那场对话(`layoutAgent`)上调。

  /// 正在生成就等它说完(放布局、开页时不能正在生成)。
  Future<void> _idle() async {
    while (isStreaming && !_disposed) {
      final done = Completer<void>();
      // 一轮说完到下一轮之间会有一下子不在生成:等这一刻过去再看。
      void check() => scheduleMicrotask(() {
        if ((!isStreaming || _disposed) && !done.isCompleted) done.complete();
      });
      addListener(check);
      check();
      await done.future;
      if (!_disposed) removeListener(check);
    }
  }

  /// 给转来的这一批开一个系列并换过去,返回它的编号;
  /// 只有一张空白页、还没聊过时直接用它。
  int _openHandoffSeries(String name) {
    final blank = seriesLength == 1 && body.trim().isEmpty && _messages.isEmpty;
    if (!blank) addPage(newSeries: true);
    if (name.isNotEmpty && !_seriesNames.containsKey(series)) {
      renameSeries(series, name);
    }
    return series;
  }

  /// 换到 [target] 这个系列的空白页;没有就新开一页(系列被删了就另起一个)。
  void _openBlankIn(int target) {
    final all = pages;
    final i = all.indexWhere(
      (p) => p.series == target && p.blocks.every((b) => b.text.trim().isEmpty),
    );
    if (i >= 0) {
      openPage(i);
    } else if (all.any((p) => p.series == target)) {
      addPage(toSeries: target);
    } else {
      addPage(newSeries: true);
    }
  }

  void _dropBlankSeries(int target) {
    final mine = pages.where((p) => p.series == target).toList();
    if (mine.length == 1 &&
        seriesCount > 1 &&
        mine.single.blocks.every((b) => b.text.trim().isEmpty)) {
      removeSeries(target);
    }
  }

  /// 子代理的系统提示:区域控制那场对话的,加上转来的活的规矩。
  /// 不带 [thinkRule]:让模型先写一段思考要多花一半时间。
  String get _handoffSystem =>
      '${_layoutSystemPrompt(config.config, config.config.activePreset)}\n\n$_handoffRule';

  /// 子代理:在后台排一页,不动界面。查资料、断了接着写、没交布局补一次都在这里。
  Future<_LayoutWork> _workLayout(
    String system,
    ChatMessage ask,
    bool Function() canceled,
  ) async {
    final cfg = config.config;
    final chain = _usable(cfg.agentChain);
    final started = DateTime.now();
    final image = ask.attachments.where((a) => a.isImage).firstOrNull;
    final (ask: _, text: auto, :note) = autoLookupFor([ask]);
    final talk = <ChatMessage>[ask];
    final thoughts = <String>[];
    String? by;
    _LayoutWork result(String reply, {bool ok = false, String? problem}) => (
      reply: reply,
      thinking: thoughts.where((t) => t.isNotEmpty).join('\n\n'),
      by: by,
      note: note,
      ok: ok,
      problem: problem,
      took: DateTime.now().difference(started),
    );
    if (chain.isEmpty) return result('', problem: tr('请先在设置里添加模型并填写模型名称'));
    var lookups = 0, nudges = 0, resumes = 0;
    var head = '';
    while (true) {
      if (canceled()) return result('');
      final text = StringBuffer();
      try {
        final stream = streamWithFailover(
          sameVendor: cfg.failover == failoverProvider,
          retries: cfg.llmRetries,
          _requests(
            cfg,
            chain,
            cfg.activePreset,
            [
              {'role': 'system', 'content': system},
              for (final (i, m) in talk.indexed)
                {
                  'role': m.fromUser ? 'user' : 'assistant',
                  'content': !m.fromUser
                      ? m.text
                      : [
                          _withReferences(m, const {}),
                          if (i == 0 && auto.isNotEmpty) auto,
                          if (i == 0 && image != null) _canvasReminder().trim(),
                        ].join('\n\n'),
                },
            ],
            images: _imagesOf(talk),
            document: cfg.piercing,
            tools: true,
          ),
          this.streamChat,
          onTrying: (name) => by = name,
        );
        await for (final delta in stream) {
          if (canceled()) return result('');
          text.write(delta);
        }
      } on LlmException catch (e) {
        // 写到一半断线:下面接着写;一个字没写就算没成。
        if (text.isEmpty) return result('', problem: e.message);
      }
      if (canceled()) return result('');
      final split = splitThinking('$text');
      thoughts.add(split.thinking);
      final reply = cleanReplyPrompts('$head${split.rest}');
      final prose = splitNewSkill(reply).prose;
      if (splitLayout(prose).complete) return result(reply, ok: true);
      void say(String next) => talk
        ..add(ChatMessage(fromUser: false, text: reply, time: started))
        ..add(
          ChatMessage(fromUser: true, tool: true, text: next, time: started),
        );
      // 布局写了半截:从断开处接着写。
      if (prose.contains('<layout') && resumes < 1) {
        resumes++;
        say(_continuePrompt);
        head = reply;
        continue;
      }
      head = '';
      if (wantsLookup(reply) && lookups < 2) {
        lookups++;
        final found = await lookupFor(reply, image: image, canceled: canceled);
        if (found != null) {
          say(found.text);
          continue;
        }
      }
      if (nudges > 0 || reply.trim().isEmpty) return result(reply);
      nudges++;
      say(
        '【程序检查:没交出布局】这是主工作区转来的任务,用户不在这边,没人回答:'
        '要选的都按你推荐的定,直接给出一份完整的 <layout>;正文只写一句话。'
        '确实做不了就用一句话说明原因。',
      );
    }
  }

  /// 子代理的活记进这场对话,布局、透视、图层、灯光照常放到画板上(同 `onDone`)。
  /// 没放上时返回原因。
  String? _receiveWork(ChatMessage ask, _LayoutWork work) {
    final before = layout!.layout;
    _messages = List.unmodifiable([
      ..._messages,
      ask,
      ChatMessage(
        fromUser: false,
        text: work.reply,
        time: DateTime.now(),
        by: work.by,
        thinking: work.thinking,
        toolSummary: work.note,
        took: work.took,
      ),
    ]);
    _deliverLayout();
    if (identical(layout!.layout, before)) {
      _changed();
      return tr('布局读不了');
    }
    _deliverLayers();
    _deliverLighting();
    _changed();
    return null;
  }
}

/// 子代理的系统提示最后那一条:盖过前面「先问」「先查」的写法。
const _handoffRule =
    '【转来的任务】这是主工作区转来的活,用户不在这边看:不提问、不写选项,不写思考过程和规则自查,'
    '直接写一份完整的 <layout>,正文只写一句话。'
    '角色的长相、衣着任务说明里写了的就照它写,程序已经查好的也不用再查;'
    '只有点名的角色两处都没有特征时才写 <search-character>,要查的一次写齐。'
    '路人、只露出手或一部分身体的人不进角色卡:label 写 object,描述里写清长相。'
    '有角色卡的人物块,name 一定写成「角色卡上的名字·格号」。'
    '发来的图只参考画面内容、构图和风格,画布的横竖照任务说明,没写就不改;'
    '图里看得出透视的话,同时写 <perspective>。'
    '<layout> 只带 name="页名",不写 page 和 series:程序已经换到这一页了。';

String _clip(String s, int max) {
  final t = s.trim();
  return t.length > max ? '${t.substring(0, max)}…' : t;
}

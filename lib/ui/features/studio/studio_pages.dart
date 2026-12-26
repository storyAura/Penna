part of 'studio_view_model.dart';

/// 成稿的一页:一条独立的提示词。[series] 相同的页是一个系列,
/// Agent 写其中一页时看得到同系列的其他页。对话不跟着页和系列换(2026-11-29 用户要求)。
/// [name] 是这页的名字(可以没有),显示在页码后面。
typedef DraftPage = ({
  int series,
  String name,
  List<Block> blocks,
  DiffProposal? pending,
  List<DiffProposal> queued,
});

DraftPage _newPage(
  int series, {
  String name = '',
  List<Block> blocks = const [],
}) => (
  series: series,
  name: name,
  blocks: blocks,
  pending: null,
  queued: const [],
);

/// 标签上写的「另起一个系列」。
const _newSeriesPage = '新系列';

const DraftPage _blankPage = (
  series: 0,
  name: '',
  blocks: [],
  pending: null,
  queued: [],
);

/// 成稿分页。眼前这一页的内容就是 [StudioViewModel] 原来那几个字段
/// (`_blocks`、`_pending`、`_queued`),别的页收在 `_pages` 里,换页时对调。
/// 页码是系列里的第几页(每个系列都从 1 数),界面上和 Agent 嘴里都是这个数。
// ponytail: 生成回复期间不能换页、加页、删页、挪页(回复结束时成稿要送到"当前页");
// 要放开的话得在发消息时记下目标页,而不是到时候再看当前页。
extension StudioPages on StudioViewModel {
  // 系列和每个系列的页数都不限。以前系列最多 20 个,是页签条一层放 5 个、最多 4 层
  // 这个排法带来的;页签条改成只画眼前的系列以后,这个上限就没有理由了。

  /// 现在有几个系列。
  int get seriesCount => {for (final p in _pages) p.series}.length;

  /// 全部的页,按显示顺序;同系列的挨在一起。
  List<DraftPage> get pages => [
    for (final (i, p) in _pages.indexed) i == _page ? _livePage : p,
  ];

  /// 眼前这一页在全部页里排第几(从 0 数)。
  int get pageIndex => _page;

  /// 眼前这一页属于哪个系列。
  int get series => _pages[_page].series;

  /// 第 [i] 页是它那个系列里的第几页(从 1 数)。
  int pageNumber(int i) =>
      _pages.take(i + 1).where((p) => p.series == _pages[i].series).length;

  /// 一个系列的名字:用户或 Agent 起的,没起就是「系列 N」(N 是它排第几)。
  String seriesName(int s) {
    final named = _seriesNames[s];
    if (named != null) return named;
    final order = {for (final p in _pages) p.series}.toList();
    return tr('系列 {0}', [order.indexOf(s) + 1]);
  }

  /// 眼前这个系列有几页。
  int get seriesLength => _pages.where((p) => p.series == series).length;

  DraftPage get _livePage => (
    series: _pages[_page].series,
    name: _pages[_page].name,
    blocks: _blocks,
    pending: _pending,
    queued: _queued,
  );

  /// 把第 [i] 页摆到眼前;对话不动(2026-11-29 用户要求:以前换系列会换成那个系列的对话)。
  void _show(int i) {
    _pages = List.unmodifiable(pages);
    _page = i;
    final next = _pages[i];
    _blocks = next.blocks;
    _pending = next.pending;
    _queued = next.queued;
    // 换到哪个系列就算用过它(自动归档看的是多久没用)。
    _touchSeries();
  }

  /// 换页之后,只属于上一页的零碎状态作废。
  void _leftPage() {
    _pageEpoch++;
    _translation = null;
    _translationBy = null;
    _quote = null;
    bodySelection = null;
    _changed();
  }

  /// 换到第 [i] 页。不能换时返回给用户看的原因。
  String? openPage(int i) {
    if (i == _page || i < 0 || i >= _pages.length) return null;
    if (isStreaming) return tr('正在生成,稍后再换页');
    _show(i);
    _leftPage();
    return null;
  }

  /// 新开一页并换过去:默认加在眼前这个系列的最后;[toSeries] 指定加到哪个系列,
  /// [newSeries] 为真则另起一个系列。
  String? addPage({int? toSeries, bool newSeries = false}) {
    if (isStreaming) return tr('正在生成,稍后再加页');
    final before = _snapshot();
    final at = _insertPage(
      newSeries
          ? _pages.map((p) => p.series).reduce((a, b) => a > b ? a : b) + 1
          : toSeries ?? series,
    );
    _show(at);
    _log(
      newSeries ? tr('新建「{0}」', [seriesName(series)]) : tr('新增 {0}', [_here]),
      before: before,
    );
    _leftPage();
    return null;
  }

  /// 在 [inSeries] 这个系列的最后插一张空白页,返回它的下标。眼前这一页不变。
  int _insertPage(int inSeries) {
    final last = _pages.lastIndexWhere((p) => p.series == inSeries);
    final at = last < 0 ? _pages.length : last + 1;
    final current = pages;
    _pages = List.unmodifiable([
      ...current.take(at),
      _newPage(inSeries),
      ...current.skip(at),
    ]);
    if (at <= _page) _page++;
    return at;
  }

  /// 删掉第 [i] 页。
  String? removePage(int i) {
    if (i < 0 || i >= _pages.length) return null;
    if (isStreaming) return tr('正在生成,稍后再删');
    if (_pages.length == 1) return tr('只剩这一页了');
    _log(tr('删除 {0} · 第 {1} 页', [seriesName(_pages[i].series), pageNumber(i)]));
    // 先换到留下来的邻居上,再把这一页拿掉。
    if (i == _page) _show(i > 0 ? i - 1 : 1);
    final gone = _pages[i].series;
    final current = pages;
    _pages = List.unmodifiable([...current.take(i), ...current.skip(i + 1)]);
    if (i < _page) _page--;
    if (_pages.every((p) => p.series != gone)) _forgetSeries(gone);
    _leftPage();
    return null;
  }

  /// 删掉整个系列:它的每一页都删,对话不动。
  String? removeSeries(int s) {
    if (isStreaming) return tr('正在生成,稍后再删');
    final stay = _pages.indexWhere((p) => p.series != s);
    _log(tr('删除「{0}」', [seriesName(s)]));
    if (stay < 0) {
      // 这是最后一个系列:删完留一张空白页。
      _pages = List.unmodifiable([_newPage(s + 1)]);
      _page = 0;
      _blocks = const [];
      _pending = null;
      _queued = const [];
      _forgetSeries(s);
      _leftPage();
      return null;
    }
    if (series == s) _show(stay);
    final current = pages;
    // 眼前这页前面被删掉了几页,它就往前挪几位。
    final before = current.take(_page).where((p) => p.series == s).length;
    _pages = List.unmodifiable(current.where((p) => p.series != s));
    _page -= before;
    _forgetSeries(s);
    _leftPage();
    return null;
  }

  /// 让第 [i] 页脱离它的系列,自己成为一个新系列(排到最后)。
  /// 眼前就是这一页的话,人跟着它过去。
  String? detachPage(int i) {
    if (i < 0 || i >= _pages.length) return null;
    if (isStreaming) return tr('正在生成,稍后再试');
    final from = _pages[i].series;
    final mates = [
      for (final (k, p) in _pages.indexed)
        if (p.series == from && k != i) k,
    ];
    if (mates.isEmpty) return tr('这一页已经自成一个系列了');
    _log(tr('{0} · 第 {1} 页脱离系列', [seriesName(from), pageNumber(i)]));
    final follow = i == _page;
    // 先站到同系列的邻居上,这一页才好拿走。
    if (follow) _show(mates.first);
    final current = pages;
    final p = current[i];
    final fresh = current.map((p) => p.series).reduce((a, b) => a > b ? a : b);
    _pages = List.unmodifiable([
      ...current.take(i),
      ...current.skip(i + 1),
      (
        series: fresh + 1,
        name: p.name,
        blocks: p.blocks,
        pending: p.pending,
        queued: p.queued,
      ),
    ]);
    if (i < _page) _page--;
    if (follow) _show(_pages.length - 1);
    _leftPage();
    return null;
  }

  /// 一个系列已经没有页了:它的名字、单独定的出图张数不要了。
  void _forgetSeries(int s) {
    _seriesNames = Map.unmodifiable({
      for (final e in _seriesNames.entries)
        if (e.key != s) e.key: e.value,
    });
    _seriesUsed.remove(s);
    _seriesBatch.remove(s);
    _seriesPinned = Set.unmodifiable({..._seriesPinned}..remove(s));
  }

  /// 这个系列最后一次用到的时刻(毫秒时间戳);没记过算 0。
  int seriesUsedAt(int s) => _seriesUsed[s] ?? 0;

  /// 这个系列是不是固定的(固定的不自动归档)。
  bool seriesPinned(int s) => _seriesPinned.contains(s);

  void pinSeries(int s, {required bool on}) {
    if (on == _seriesPinned.contains(s)) return;
    _seriesPinned = Set.unmodifiable(
      on ? {..._seriesPinned, s} : ({..._seriesPinned}..remove(s)),
    );
    _changed();
  }

  /// 记下眼前这个系列刚刚用过(换到它、在它里面发消息时)。
  void _touchSeries([DateTime? now]) =>
      _seriesUsed[series] = (now ?? DateTime.now()).millisecondsSinceEpoch;

  /// 超过 [idle] 没用过的系列:眼前这个、固定的不算。给自动归档用。
  Set<int> staleSeries(Duration idle, {DateTime? now}) {
    final before = (now ?? DateTime.now())
        .subtract(idle)
        .millisecondsSinceEpoch;
    // 还没记过时间的系列(刚建的、Agent 另起的)从这一刻算起。
    final seen = DateTime.now().millisecondsSinceEpoch;
    return {
      for (final p in _pages)
        if (p.series != series &&
            !_seriesPinned.contains(p.series) &&
            _seriesUsed.putIfAbsent(p.series, () => seen) < before)
          p.series,
    };
  }

  /// 把第 [from] 页挪到第 [to] 页的位置上;只能在同一个系列里挪。
  String? movePage(int from, int to) {
    if (from == to || from < 0 || to < 0) return null;
    if (from >= _pages.length || to >= _pages.length) return null;
    if (isStreaming) return tr('正在生成,稍后再挪');
    if (_pages[from].series != _pages[to].series) return tr('只能在同一个系列里调顺序');
    _log(
      tr(
        '拖动 {0}:'
        '第 {1} 页 → 第 {2} 页',
        [seriesName(_pages[from].series), pageNumber(from), pageNumber(to)],
      ),
    );
    final moved = pages;
    moved.insert(to, moved.removeAt(from));
    _pages = List.unmodifiable(moved);
    // 眼前这页还是那一页,只是位置可能跟着变了。
    if (_page == from) {
      _page = to;
    } else if (from < _page && _page <= to) {
      _page--;
    } else if (to <= _page && _page < from) {
      _page++;
    }
    _changed();
    return null;
  }

  /// 给一个系列起名;空串就是改回「系列 N」。
  void renameSeries(int s, String name) {
    final clean = name.trim();
    if (clean == (_seriesNames[s] ?? '')) return;
    _log(
      tr('系列改名:{0} → {1}', [seriesName(s), clean.isEmpty ? tr('默认') : clean]),
    );
    final old = seriesName(s);
    _seriesNames = Map.unmodifiable({
      for (final e in _seriesNames.entries)
        if (e.key != s) e.key: e.value,
      if (clean.isNotEmpty) s: clean,
    });
    // 颜色是按名字记的:改了名,挑过的颜色跟着新名字走。
    final colors = config.config.seriesColors;
    if (colors[old] case final picked?) {
      config.update(
        config.config.copyWith(
          seriesColors: {
            for (final e in colors.entries)
              if (e.key != old) e.key: e.value,
            seriesName(s): picked,
          },
        ),
      );
    }
    _changed();
  }

  /// 给第 [i] 页起名;空串就是不要名字。
  void renamePage(int i, String name) {
    if (i < 0 || i >= _pages.length) return;
    final current = pages;
    final p = current[i];
    if (name.trim() == p.name) return;
    _log(
      tr(
        '{0} · 第 {1} 页改名:'
        '{2}',
        [
          seriesName(p.series),
          pageNumber(i),
          name.trim().isEmpty ? tr('去掉名字') : name.trim(),
        ],
      ),
    );
    _pages = List.unmodifiable([
      ...current.take(i),
      (
        series: p.series,
        name: name.trim(),
        blocks: p.blocks,
        pending: p.pending,
        queued: p.queued,
      ),
      ...current.skip(i + 1),
    ]);
    _changed();
  }

  /// 眼前这页的名字(Agent 写成稿时起的,或用户改的),存档案库时先填进名称。
  String get pageName => _pages[_page].name;

  /// 眼前这个系列每一页带标注的成稿(空白页不算),存档案库用。
  List<({String title, String text})> get seriesPrompts => promptsOf(series);

  /// 第 [s] 个系列里有字的每一页:页名和带标注的全文(存档案库、归档用)。
  List<({String title, String text})> promptsOf(int s) => [
    for (final (i, p) in pages.where((p) => p.series == s).indexed)
      if (p.blocks.any((b) => b.text.trim().isNotEmpty))
        (
          title: tr('第 {0} 页{1}', [
            i + 1,
            p.name.isEmpty ? '' : ' · ${p.name}',
          ]),
          text: _joined(labels: true, blocks: p.blocks),
        ),
  ];

  /// 第 [s] 个系列里有字的每一页交付出去的提示词,按页的先后(系列出图用)。
  List<String> finalPromptsOf(int s) => [
    for (final p in pages)
      if (p.series == s) _joined(labels: false, blocks: p.blocks),
  ].where((t) => t.trim().isNotEmpty).toList();

  /// 有哪些系列(按页的先后)。
  List<int> get seriesIds => [
    for (final (i, p) in _pages.indexed)
      if (i == 0 || _pages[i - 1].series != p.series) p.series,
  ];

  /// 一次删掉好几个系列(批量管理);删不了返回原因。
  String? removeSeriesMany(Iterable<int> ids) {
    for (final s in ids.toList()) {
      final problem = removeSeries(s);
      if (problem != null) return problem;
    }
    return null;
  }

  /// 暂时把第 [i] 页(和眼前这页同系列)摆到眼前做一件事,做完换回来。
  T _onPage<T>(int i, T Function() run) {
    if (i == _page) return run();
    final back = _page;
    _show(i);
    try {
      return run();
    } finally {
      _show(back);
      _changed();
    }
  }

  /// [page] 是成稿标签上写的页:null 是眼前这页,数字是这个系列里的第几页
  /// (还没有那一页就新开一页),别的(如「新」)也是新开一页。
  /// 返回它指的那一页的下标;去不了就返回原因。
  /// [written] 是这条回复已经写过的页:要新的一页时,眼前这页空着且没被写过就先用它。
  (int?, String?) _pageFor(String? page, Set<int> written) {
    if (page == null) return (_page, null);
    final mine = [
      for (final (i, p) in _pages.indexed)
        if (p.series == series) i,
    ];
    final n = int.tryParse(page);
    if (n != null && n >= 1 && n <= mine.length) return (mine[n - 1], null);
    // 刚另起的系列只有一张空白页,「新系列」指的就是它。
    if (page.contains('系列') && body.trim().isEmpty && _pending == null) {
      return (_page, null);
    }
    if (body.trim().isEmpty && _pending == null && !written.contains(_page)) {
      return (_page, null);
    }
    final before = _snapshot();
    final at = _insertPage(series);
    // 以前没记这一笔:撤掉后面的改名、采纳,新开的空白页还留着。
    _log(tr('新增 {0}', [_pageTitle(at)]), before: before);
    return (at, null);
  }

  /// 这份成稿是不是要另起一个系列:标签上写了 `page="新系列"`(换了主题)。
  /// 眼前这个系列还一个字都没有时不算:直接用它,不用另起。
  // ponytail: 只认模型明说的;它忘了写、只是换了个系列名时不另起
  // (系列名对不上也可能只是它随口改了名)。要更稳得让模型每次都报它写的是哪个系列。
  bool _wantsNewSeries(String? page) {
    return (page?.contains('系列') ?? false) &&
        pages.any(
          (p) =>
              p.series == series &&
              p.blocks.any((b) => b.text.trim().isNotEmpty),
        );
  }

  /// 另起一个系列并换过去,原来那个系列的页都留着。
  String? _startSeries(String title) {
    final before = _snapshot();
    final fresh =
        _pages.map((p) => p.series).reduce((a, b) => a > b ? a : b) + 1;
    final at = _insertPage(fresh);
    _pages = List.unmodifiable(pages);
    _page = at;
    _blocks = const [];
    _pending = null;
    _queued = const [];
    if (title.isNotEmpty) {
      _seriesNames = Map.unmodifiable({..._seriesNames, fresh: title});
    }
    _log(tr('新建「{0}」', [seriesName(fresh)]), before: before);
    _leftPage();
    return null;
  }

  /// 模型写了一份没带 page 的成稿,却把眼前这页整篇换成了另一张画时返回 `新`:
  /// 不盖掉,放到新的一页(用户反馈:换了参考图和角色,照样写进了原来的页)。其余情况返回 null。
  /// 只靠系统提示不够:模型常常不写 page。回答同一条消息只开一次,重新运行不会越开越多。
  String? draftPageFor(List<AgentDraft> drafts, ChatMessage ask) {
    final done = drafts.where((d) => d.complete).toList();
    if (done.length != 1 || done.first.page != null) return null;
    if (_namesNewSeries(done.first, ask, const {})) return _newSeriesPage;
    // 比时间不比对象:重新回复时这条消息会多存一份回复,对象换了。
    if (layoutOnly || ask.quote != null || ask.time == _newPageFor?.time) {
      return null;
    }
    if (!_isAnotherPicture(_page, done.first, ask)) return null;
    _newPageFor = ask;
    return '新';
  }

  /// 成稿 [draft] 标的页码能照着放吗:那一页上已经是另一张画时返回 `新`,不盖掉
  /// (2026-12-15 用户反馈:要新的一页,Agent 却写成 `<draft replace page="5">`,原来那页没了;
  /// 叫它恢复,又把别的系列的第 5 页写了回来)。用户点名要改那一页的照办;
  /// [written] 是这条回复写过的页,不查。
  /// 要的是新系列却写成了已有的页码时返回 [_newSeriesPage](见 [_namesNewSeries])。
  // ponytail: 重新回复时又写错页码会再开一页,不去找上次开的那页。
  String? safePage(AgentDraft draft, ChatMessage ask, Set<int> written) {
    if (_namesNewSeries(draft, ask, written)) return _newSeriesPage;
    final n = int.tryParse(draft.page ?? '');
    final mine = [
      for (final (i, p) in _pages.indexed)
        if (p.series == series) i,
    ];
    if (n == null || n < 1 || n > mine.length || layoutOnly) return draft.page;
    if (ask.quote != null || asksToChangePage(ask.text)) return draft.page;
    final at = mine[n - 1];
    return !written.contains(at) && _isAnotherPicture(at, draft, ask)
        ? '新'
        : draft.page;
  }

  /// [draft] 是另一个系列的开头,却没写 `page="新系列"`:它报的系列名和眼前这个系列的对不上,
  /// 用户又说了要新系列,或者第 1 页的页名也换了。照页码放会一页页盖到眼前的系列上
  /// (2026-12-25 用户反馈:「开个新系列,先写 20p」,Agent 写成 `page="1" series="另一个名字"`,
  /// 新的 20 页叠在了旧的 7 页上)。[written] 是这条回复写过的页:后面几页跟着第一页走。
  bool _namesNewSeries(AgentDraft draft, ChatMessage ask, Set<int> written) {
    final title = draft.series?.trim() ?? '';
    if (layoutOnly || title.isEmpty || ask.quote != null) return false;
    if (draft.page?.contains('系列') ?? false) return false;
    final here = _seriesNames[series]?.trim();
    if (title == here) return false;
    final first = pages.firstWhere((p) => p.series == series);
    if (promptsOf(series).isEmpty) return false;
    final n = int.tryParse(draft.page ?? '');
    if (asksForNewSeries(ask.text)) return n == 1 || written.isEmpty;
    final name = draft.name?.trim() ?? '';
    return here != null &&
        n == 1 &&
        name.isNotEmpty &&
        first.name.isNotEmpty &&
        name != first.name &&
        !asksToChangePage(ask.text);
  }

  /// 没照标签上写的页放时([draftPageFor]、[safePage] 换了地方),记在回复上的那一句。
  String movedDraftNote(String? page) =>
      page == _newSeriesPage ? tr('另起了一个系列') : tr('另一张画,放到了新的一页');

  /// [draft] 放到第 [at] 页会不会把那张画换成另一张:整篇重写(或写了好几段),用词又换了大半;
  /// 发了新参考图、还给它起了别的名字,也算(同一个姿势换角色,用词大多还在)。
  bool _isAnotherPicture(int at, AgentDraft draft, ChatMessage ask) {
    final page = pages[at];
    final old = page.blocks.map((b) => b.text).join();
    if (old.trim().isEmpty || page.blocks.any((b) => b.pinned)) return false;
    final name = draft.name?.trim() ?? '';
    final renamed =
        name.isNotEmpty &&
        page.name.isNotEmpty &&
        name != page.name &&
        !asksToChangePage(ask.text);
    final image = ask.attachments.any((a) => a.isImage);
    final whole = draft.replace || rewritesAllSections(old, draft.text);
    // 只写了一两段,或者页名没变:是在改那一页。
    if (!whole && !(renamed && draft.sections.length > 2)) return false;
    return (whole && renamed && image) ||
        looksLikeAnotherPicture(old, draft.text, newImage: image || renamed);
  }

  /// 把一份新成稿放到它该去的那一页:那页是空的直接填,有内容就提出待确认改动。
  /// [replacing] 只对眼前这页有用(用户选来讨论的那一段)。放不了时返回原因。
  /// [name] 是 Agent 给这页起的名字,[seriesTitle] 是它给这个系列起的名字;
  /// 已经有名字的不改。[replace] 为真时整篇换掉,不按标注并进去(固定区照旧留着)。
  String? placeDraft(
    String text, {
    String? page,
    String? replacing,
    Set<int>? written,
    String? name,
    String? seriesTitle,
    bool replace = false,
  }) {
    if (_wantsNewSeries(page)) {
      final failed = _startSeries(seriesTitle?.trim() ?? '');
      if (failed != null) return failed;
    }
    final (at, problem) = _pageFor(page, written ?? const {});
    if (at == null) return problem;
    written?.add(at);
    if (name != null && name.trim().isNotEmpty && _pages[at].name.isEmpty) {
      renamePage(at, name);
    }
    if (seriesTitle != null &&
        seriesTitle.trim().isNotEmpty &&
        !_seriesNames.containsKey(series)) {
      renameSeries(series, seriesTitle);
    }
    return _onPage(at, () {
      // 已经是这份了(比如重新运行得到一样的结果)就不用再提。
      if (containsLines(body, text)) return tr('成稿已经是这样了');
      final wasEmpty = body.trim().isEmpty;
      final failed = proposeDraft(
        text,
        replacing: page == null && !replace ? replacing : null,
        merge: !replace,
      );
      if (failed == null && wasEmpty) acceptDiff();
      return failed;
    });
  }

  /// 眼前这页或这个系列还没名字时,要 Agent 这次写 `<[tag]>` 时起上;都有名字时是空串。
  /// 用户反馈:写单页时常只剩「系列 N」和页码,存进档案库时名称是空的。
  String _namingNote(String tag) {
    final noPage = pageName.isEmpty;
    final noSeries = !_seriesNames.containsKey(series);
    if (!noPage && !noSeries) return '';
    final what = [if (noPage) '这一页', if (noSeries) '这个系列'].join('和');
    final attrs = [
      if (noPage) 'name="页名"',
      if (noSeries) 'series="系列名"',
    ].join(' ');
    return '【还没起名】$what还没有名字:这次写 <$tag> 时一定带上 $attrs'
        '(用户存进档案库时当名称)。$_namingRule';
  }

  /// 发给 Agent 看的同系列其他页;只有一页时是空串。
  /// 前后共 [AppConfig.contextPages] 页内的给全文(去掉中文对照,0 是全给),
  /// 再远的只列页码和名字,Agent 要看时写 `<read-series>`。
  /// [brief] 是用户只改一处的那一轮(见 [StudioDraftParts]):全都只列名字,要看写 `<read-parts>`。
  /// 用户反馈:一个系列 71 页、全文约 28 万字每次都发,新对话也被旧页的角色带偏。
  /// ponytail: 按页码远近取,不看内容是否相关;要更准再按角色名挑。
  String _siblingPages({bool brief = false}) {
    final here = pageNumber(_page);
    final pages = this.pages;
    final half = config.config.contextPages ~/ 2;
    final near = <String>[];
    final far = <String>[];
    for (final (i, p) in pages.indexed) {
      if (i == _page || p.series != series) continue;
      final n = pageNumber(i);
      final title = '第 $n 页${p.name.isEmpty ? '' : '(${p.name})'}';
      if (!brief && (half == 0 || (n - here).abs() <= half)) {
        near.add(
          '$title:\n${stripGlossLines(p.blocks.map((b) => b.text).join()).trim()}',
        );
      } else {
        far.add(title);
      }
    }
    if (near.isEmpty && far.isEmpty) return '';
    return [
      '【分页】成稿区现在有好几页,每页是一条独立的提示词,各画各的。'
          '【当前成稿】是第 $here 页。',
      if (near.isNotEmpty)
        '相邻的几页如下;用户说要和它们一致(同一角色、场景、画风)时才照着来,'
            '否则以用户这次说的为准:\n${near.join('\n\n')}',
      if (far.isNotEmpty)
        '同系列还有:${far.join('、')}。${brief ? '要看哪一页的哪几段,照【局部修改】写上 page 来读。' : '要看它们的全文(用户要和整个系列一致、要你通看一遍时)'
                  '写 <$readSeriesTag>${seriesName(series)}</$readSeriesTag>。'}',
    ].join('\n');
  }

  Map<String, dynamic> _pagesJson() => {
    'pages': [
      for (final p in pages)
        {
          'series': p.series,
          if (p.name.isNotEmpty) 'name': p.name,
          'blocks': [
            for (final b in p.blocks) {'text': b.text, 'pinned': b.pinned},
          ],
        },
    ],
    'page': _page,
    'seriesNames': {for (final e in _seriesNames.entries) '${e.key}': e.value},
    'seriesUsed': {for (final e in _seriesUsed.entries) '${e.key}': e.value},
    'seriesPinned': [..._seriesPinned],
    if (_batch != 1) 'batch': _batch,
    if (_seriesBatch.isNotEmpty)
      'seriesBatch': {
        for (final e in _seriesBatch.entries) '${e.key}': e.value,
      },
  };
}

part of 'studio_view_model.dart';

/// 页签多选后的批量操作、跨系列拖动(2026-11-11 用户要求:Shift 多选,右键批量改名、
/// 出图、建立系列、删除;按住拖到别的系列的页上就挪过去)。下标都是 `_pages` 的下标。
extension StudioPageBatch on StudioViewModel {
  /// 把 [from] 这几页按原来的先后挪到第 [to] 页前面([after] 是后面),并归进它的系列;
  /// 一个系列的页都挪走了,它的对话收进历史。眼前这页被挪走时人跟着它过去。
  String? movePages(Iterable<int> from, int to, {bool after = false}) {
    final moving = {
      for (final i in from)
        if (i >= 0 && i < _pages.length && i != to) i,
    };
    if (moving.isEmpty || to < 0 || to >= _pages.length) return null;
    if (isStreaming) return tr('正在生成,稍后再挪');
    final target = _pages[to].series;
    // 只是同系列里挪一页:走原来那条,记录写得具体些。
    if (moving.length == 1 && _pages[moving.single].series == target) {
      return movePage(moving.single, to);
    }
    _log(tr('挪 {0} 页到「{1}」', [moving.length, seriesName(target)]));
    final follow = moving.contains(_page);
    // 先站到不挪的那一页上,眼前这页才好拿走。
    if (follow) _show(to);
    final current = pages;
    final here = current[_page];
    final anchor = current[to];
    final moved = [
      for (final i in moving.toList()..sort())
        (
          series: target,
          name: current[i].name,
          blocks: current[i].blocks,
          pending: current[i].pending,
          queued: current[i].queued,
        ),
    ];
    final gone = {for (final i in moving) current[i].series};
    final rest = [
      for (final (k, p) in current.indexed)
        if (!moving.contains(k)) p,
    ];
    rest.insertAll(
      rest.indexWhere((p) => identical(p, anchor)) + (after ? 1 : 0),
      moved,
    );
    _pages = List.unmodifiable(rest);
    _page = rest.indexWhere((p) => identical(p, here));
    for (final s in gone) {
      if (_pages.every((p) => p.series != s)) _forgetSeries(s);
    }
    if (follow) _show(_pages.indexWhere((p) => identical(p, moved.first)));
    _leftPage();
    return null;
  }

  /// 这几页一起另起一个系列(排到最后,对话从空白开始)。眼前这页在里面时人跟过去。
  String? groupPages(Iterable<int> which) {
    final picked = {
      for (final i in which)
        if (i >= 0 && i < _pages.length) i,
    };
    if (picked.isEmpty) return null;
    if (isStreaming) return tr('正在生成,稍后再试');
    final stay = [
      for (var i = 0; i < _pages.length; i++)
        if (!picked.contains(i)) i,
    ].firstOrNull;
    if (stay == null) return tr('至少留一页在原来的系列');
    _log(tr('{0} 页建立系列', [picked.length]));
    final fresh =
        _pages.map((p) => p.series).reduce((a, b) => a > b ? a : b) + 1;
    final follow = picked.contains(_page);
    if (follow) _show(stay);
    final current = pages;
    final here = current[_page];
    final moved = [
      for (final i in picked.toList()..sort())
        (
          series: fresh,
          name: current[i].name,
          blocks: current[i].blocks,
          pending: current[i].pending,
          queued: current[i].queued,
        ),
    ];
    final gone = {for (final i in picked) current[i].series};
    _pages = List.unmodifiable([
      for (final (k, p) in current.indexed)
        if (!picked.contains(k)) p,
      ...moved,
    ]);
    _page = _pages.indexWhere((p) => identical(p, here));
    for (final s in gone) {
      if (_pages.every((p) => p.series != s)) _forgetSeries(s);
    }
    if (follow) _show(_pages.indexWhere((p) => identical(p, moved.first)));
    _leftPage();
    return null;
  }

  /// 删掉这几页;删完一页不剩时留一张空白页。
  String? removePages(Iterable<int> which) {
    final picked = {
      for (final i in which)
        if (i >= 0 && i < _pages.length) i,
    }.toList()..sort();
    if (picked.isEmpty) return null;
    if (isStreaming) return tr('正在生成,稍后再删');
    if (picked.length == _pages.length) return tr('至少留一页');
    return _asOneStep((_) => tr('删除 {0} 页', [picked.length]), () {
      // 从后往前删,前面的下标才不会变。
      for (final i in picked.reversed) {
        final problem = removePage(i);
        if (problem != null) return problem;
      }
      return null;
    });
  }

  /// 把 [copies] 这几页原样加到 [into] 这个系列的最后(null 是另起一个系列),换到第一张上;
  /// 返回它的下标。那个系列只有一张空白页(刚新建的)时顶掉它,不在前面留一张空的。
  int _insertCopies(List<DraftPage> copies, int? into) {
    final before = _snapshot();
    final current = pages;
    final to =
        into ??
        current.map((p) => p.series).reduce((a, b) => a > b ? a : b) + 1;
    final last = current.lastIndexWhere((p) => p.series == to);
    final empty =
        last >= 0 &&
        current.where((p) => p.series == to).length == 1 &&
        current[last].pending == null &&
        current[last].blocks.every((b) => b.text.trim().isEmpty);
    final at = last < 0
        ? current.length
        : empty
        ? last
        : last + 1;
    _pages = List.unmodifiable([
      ...current.take(at),
      for (final p in copies)
        (
          series: to,
          name: p.name,
          blocks: p.blocks,
          pending: p.pending,
          queued: p.queued,
        ),
      ...current.skip(empty ? at + 1 : at),
    ]);
    if (empty && at == _page) {
      // 眼前就是那张空白页:它已经没了,直接摆上复制来的第一张。
      _blocks = _pages[at].blocks;
      _pending = _pages[at].pending;
      _queued = _pages[at].queued;
    } else if (at <= _page) {
      _page += copies.length - (empty ? 1 : 0);
    }
    _show(at);
    _log(tr('复制 {0} 页到「{1}」', [copies.length, seriesName(to)]), before: before);
    _leftPage();
    return at;
  }

  /// [p] 里只留 [only] 这几段(见 [AgentDraft.only]);一段都没有时是 null。
  DraftPage? _onlySections(DraftPage p, Set<String> only) {
    if (only.isEmpty || layoutOnly) return p;
    final blocks = <Block>[];
    for (final b in p.blocks) {
      final text = pickSections(b.text, only);
      if (text.isEmpty) continue;
      blocks.add((text: blocks.isEmpty ? text : '\n$text', pinned: b.pinned));
    }
    if (blocks.isEmpty) return null;
    return _newPage(p.series, name: p.name, blocks: List.unmodifiable(blocks));
  }

  /// 档案库里叫 [name] 的那个系列,一条一页;没有就是空的。
  List<DraftPage> _storedPages(String name) => [
    for (final e in archive?.entries ?? const <ArchiveEntry>[])
      if (e.kind == (layoutOnly ? archiveLayout : archivePrompt) &&
          e.category.toLowerCase() == name.toLowerCase())
        _newPage(
          0,
          name: storedPageName(e.title),
          blocks: List.unmodifiable([(text: e.text, pinned: false)]),
        ),
  ];

  /// Agent 写的删页(`<draft page="N" delete>`)、挪页(`<draft page="1-20" move="新系列" series="名字">`)
  /// 和复制页(把 `move` 写成 `copy`),页的内容都不动。页码是眼前这个系列的(写了 `from` 就是那个系列的),
  /// 都按动手之前数:先全换成下标,再一样一样做,有一个对不上就都不做([done] 是 false)。
  /// 复制完眼前就换到复制出来的第一页:同一条回复里接着写的页码是那边的。
  /// [notes] 是记在回复上的几句话。
  // ponytail: 同一条回复里又删、挪又写时,写的页码按做完之后数。
  ({List<String> notes, bool done}) editDraftPages(Iterable<AgentDraft> edits) {
    // 「系列7」就是「系列 7」:空格、大小写不算。
    String bare(String name) =>
        name.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    int? idOf(String title) =>
        seriesIds.where((s) => bare(seriesName(s)) == bare(title)).firstOrNull;
    final numberOf = [for (var i = 0; i < _pages.length; i++) pageNumber(i)];
    // 去同一个地方的几个标签并成一次;键是新系列或那个系列的名字,挪的还分从哪个系列来。
    final moves = <({int from, String title, bool fresh}), Set<int>>{};
    final copies =
        <
          ({String title, bool fresh}),
          ({List<DraftPage> pages, List<int> numbers})
        >{};
    final gone = <int>{};
    for (final d in edits) {
      final from = d.from == null ? series : idOf(d.from!);
      // 工作区里没有就找档案库的:存着的那份不动,只复制出来。
      final stored = from == null ? _storedPages(d.from!) : const <DraftPage>[];
      final mine = [
        for (final (i, p) in _pages.indexed)
          if (p.series == from) i,
      ];
      final count = from == null ? stored.length : mine.length;
      final numbers = d.page == null
          ? {
              if (d.from == null)
                numberOf[_page]
              else
                for (var n = 1; n <= count; n++) n,
            }
          : pageNumbers(d.page!, count);
      final copying = !d.delete && (d.copy || from == null);
      final picked = [
        for (final n in (numbers ?? const {}).toList()..sort())
          if (copying)
            ?_onlySections(
              from == null ? stored[n - 1] : pages[mine[n - 1]],
              d.only,
            ),
      ];
      final why = count == 0 || (d.delete && from == null)
          ? tr('没有找到系列:{0}', [d.from!])
          : numbers == null
          ? tr('没有第 {0} 页', [d.page ?? ''])
          : copying && picked.isEmpty
          ? tr('没有这几段:{0}', [d.only.join(tr('、'))])
          : null;
      if (why != null) {
        return (
          notes: [
            d.delete
                ? tr('页没删掉:{0}', [why])
                : copying
                ? tr('页没复制:{0}', [why])
                : tr('页没挪走:{0}', [why]),
          ],
          done: false,
        );
      }
      if (d.delete) {
        gone.addAll({for (final n in numbers!) mine[n - 1]});
        continue;
      }
      final fresh = RegExp(r'^新(?:的)?(?:系列)?$').hasMatch(d.move!);
      final title = fresh ? d.series ?? '' : d.move!;
      if (copying) {
        final to = copies.putIfAbsent((
          title: title,
          fresh: fresh,
        ), () => (pages: [], numbers: []));
        to.pages.addAll(picked);
        to.numbers.addAll(numbers!);
      } else {
        moves
            .putIfAbsent((from: from!, title: title, fresh: fresh), () => {})
            .addAll({for (final n in numbers!) mine[n - 1]});
      }
    }
    String numbersOf(Iterable<int> at) =>
        pageRanges(at.map((i) => numberOf[i]), tr('、'));

    final notes = <String>[];
    // 原来的下标 → 现在的下标:每做一样,后面几样的位置跟着变。
    var now = {for (var i = 0; i < _pages.length; i++) i: i};
    for (final MapEntry(key: (:title, :fresh), value: made) in copies.entries) {
      final target = fresh || title.isEmpty ? null : idOf(title);
      final count = _pages.length;
      final at = _insertCopies(made.pages, target);
      if (target == null && title.isNotEmpty) renameSeries(series, title);
      final more = _pages.length - count;
      now = {
        for (final MapEntry(key: i, value: k) in now.entries)
          // 少一页:原来在这里的空白页被顶掉了。
          if (k != at || more == made.pages.length) i: k < at ? k : k + more,
      };
      notes.add(
        tr('第 {0} 页复制到了「{1}」', [
          pageRanges(made.numbers, tr('、')),
          seriesName(series),
        ]),
      );
    }
    for (final MapEntry(key: (:from, :title, :fresh), value: at)
        in moves.entries) {
      // 一页被点名挪去两处时算前一处的。
      at.removeWhere((i) => !now.containsKey(i));
      if (at.isEmpty) continue;
      final picked = {for (final i in at) now[i]!};
      final target = fresh || title.isEmpty ? null : idOf(title);
      final all = _pages.indexed.every(
        (p) => p.$2.series != from || picked.contains(p.$1),
      );
      final String? problem;
      int? to;
      if (target == from) {
        problem = tr('这几页已经在「{0}」里', [title]);
      } else if (target != null) {
        to = _pages.lastIndexWhere((p) => p.series == target);
        problem = movePages(picked, to, after: true);
      } else if (all) {
        // 整个系列都挪去新系列:就是给它换个名字。
        problem = title.isEmpty ? tr('这几页已经自成一个系列了') : null;
        if (problem == null) renameSeries(from, title);
      } else {
        problem = groupPages(picked);
        if (problem == null && title.isNotEmpty) {
          renameSeries(_pages.last.series, title);
        }
      }
      if (problem != null) {
        notes.add(tr('页没挪走:{0}', [problem]));
        continue;
      }
      final stay = target == null && all;
      now = {
        for (final MapEntry(key: i, value: k) in now.entries)
          if (!at.contains(i))
            i:
                k -
                (stay ? 0 : picked.where((x) => x < k).length) +
                (to != null && k > to ? picked.length : 0),
      };
      final went = target ?? (stay ? from : _pages.last.series);
      notes.add(tr('第 {0} 页挪到了「{1}」', [numbersOf(at), seriesName(went)]));
    }
    // 又要挪又要删的那几页已经挪走了,不删。
    final left = gone.where(now.containsKey).toList();
    if (left.isNotEmpty) {
      final problem = removePages([for (final i in left) now[i]!]);
      notes.add(
        problem == null
            ? tr('删除了第 {0} 页', [numbersOf(left)])
            : tr('页没删掉:{0}', [problem]),
      );
    }
    return (notes: notes, done: true);
  }

  /// 批量改名:按先后起成「名字 1」「名字 2」…;[base] 是空的就都去掉名字。
  void renamePages(Iterable<int> which, String base) {
    final picked = which.toList()..sort();
    final clean = base.trim();
    _asOneStep((_) => tr('{0} 页改名', [picked.length]), () {
      for (final (n, i) in picked.indexed) {
        renamePage(i, clean.isEmpty ? '' : '$clean ${n + 1}');
      }
    });
  }

  /// 把 [which] 这几页按页的先后排进出图队列(空白页跳过),返回排了几张。
  /// [via] 见 [ComfyQueue.generate]。
  /// [proposed] 为真时还在等确认的改动也算进去(Agent 刚写的那几页,见 [StudioDraft.proposedPromptOf])。
  int generatePages(Iterable<int> which, {String? via, bool proposed = false}) {
    var queued = 0;
    for (final i in which.toList()..sort()) {
      if (i >= _pages.length) continue;
      final shot = shotOf(i);
      if (shot == null) continue;
      queued += queuePrompt(
        proposed && !layoutOnly ? proposedPromptOf(i) : shot.prompt,
        size: shot.size,
        s: _pages[i].series,
        via: via,
      );
    }
    return queued;
  }

  /// 一条回复里的 [drafts] 现在在哪几页(`pages` 的下标):先按内容找,眼前这个系列优先;
  /// 放好之后用户又改过的对不上内容,就按页码在同一个系列里找。都不在了是空的。
  List<int> pagesOfDrafts(List<AgentDraft> drafts) {
    final all = pages;
    bool holds(DraftPage p, String text) =>
        containsLines(p.blocks.map((b) => b.text).join(), text) ||
        containsLines(
          [?p.pending, ...p.queued].map((d) => d.added).join('\n'),
          text,
        );
    final order = [
      for (final here in [true, false])
        for (final (i, p) in all.indexed)
          if ((p.series == series) == here) i,
    ];
    final found = <int>{};
    final rest = <AgentDraft>[];
    for (final d in drafts) {
      final at = order
          .where((i) => !found.contains(i) && holds(all[i], d.text))
          .firstOrNull;
      at == null ? rest.add(d) : found.add(at);
    }
    if (found.isNotEmpty) {
      final home = all[found.first].series;
      final mine = [
        for (final (i, p) in all.indexed)
          if (p.series == home) i,
      ];
      for (final d in rest) {
        final n = int.tryParse(d.page ?? '');
        if (n != null && n >= 1 && n <= mine.length) found.add(mine[n - 1]);
      }
    }
    return found.toList()..sort();
  }

  /// 第 [s] 个系列有内容、能出图的页(`pages` 的下标),按页的先后。
  List<int> shotsInSeries(int s) => [
    for (final (i, p) in _pages.indexed)
      if (p.series == s && shotOf(i) != null) i,
  ];

  /// 第 [i] 页出图交出去的:工作台是整条提示词;区域控制是那页布局交出去的 JSON
  /// 和画布尺寸(2026-12-09 用户要求区域控制也能右键出图、系列出图)。空白页是 null。
  ({String prompt, ComfySize? size})? shotOf(int i) {
    final board = layout;
    if (layoutOnly && board != null) {
      final d = board.defaultSize;
      final l = i == _page
          ? board.layout
          : StudioLayoutPages._layoutOf(
              _pages[i].blocks.map((b) => b.text).join(),
              Layout(width: d.width, height: d.height),
            );
      if (l.isEmpty) return null;
      return (
        prompt: board.exportJson(l),
        size: (width: l.width, height: l.height),
      );
    }
    final prompt = finalPromptOf(i);
    return prompt.trim().isEmpty ? null : (prompt: prompt, size: null);
  }

  /// 第 [s] 个系列的全套提示词拼成一份文字(2026-12-25 用户要求能导出),空白页跳过;
  /// 一页有字的都没有时是空串。默认只有提示词,和出图交出去的一样;
  /// [sections] 为真时是 Markdown,带分段标注和译文(区域控制的页是 JSON,没有这一种)。
  String exportSeries(int s, {bool sections = false}) {
    final rows = [
      for (final (i, p) in pages.indexed)
        if (p.series == s)
          if (shotOf(i) case final shot?)
            (
              name: tr('第 {0} 页{1}', [
                pageNumber(i),
                p.name.isEmpty ? '' : ' · ${p.name}',
              ]),
              text: sections
                  ? _joined(labels: true, blocks: p.blocks)
                  : shot.prompt,
            ),
    ];
    return rows.isEmpty
        ? ''
        : seriesText(seriesName(s), rows, marked: sections);
  }

  /// 第 [s] 个系列存成能再导入的系列文件(`series_file.dart`),空白页跳过。
  SeriesFile seriesFile(int s) => (
    name: seriesName(s),
    kind: layoutOnly ? archiveLayout : archivePrompt,
    pages: [
      for (final p in pages)
        if (p.series == s)
          if (_joined(labels: true, blocks: p.blocks) case final text
              when text.trim().isNotEmpty)
            (name: p.name, text: text),
    ],
  );

  /// 把一份系列文件放成新的一个系列。不是这边的那一类、放不了时返回原因。
  String? openSeriesFile(SeriesFile file) {
    if (file.kind != (layoutOnly ? archiveLayout : archivePrompt)) {
      return switch (file.kind) {
        archivePrompt => tr('这份是提示词的系列,在工作台导入'),
        archiveLayout => tr('这份是区域控制的系列,在区域控制工作台导入'),
        _ => tr('这份是漫画的,在档案库导入'),
      };
    }
    final name = file.name.isEmpty ? tr('导入的系列') : file.name;
    if (layoutOnly) {
      return receiveLayouts(
        [
          for (final p in file.pages)
            Layout.fromJson(jsonDecode(p.text) as Map<String, dynamic>),
        ],
        name: name,
        pageNames: [for (final p in file.pages) p.name],
      );
    }
    return restoreSeries(name, [
      for (final p in file.pages)
        (title: ' · ${p.name}', text: p.text, time: DateTime.now()),
    ]);
  }

  /// 第 [i] 页交付出去的提示词(出图用)。
  String finalPromptOf(int i) => i == _page
      ? finalPrompt
      : _joined(labels: false, blocks: _pages[i].blocks);
}

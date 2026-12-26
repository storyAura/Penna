part of 'studio_view_model.dart';

/// 区域控制工作台的分页:那场对话(`layoutOnly`)借用成稿的分页和系列(见 [StudioPages]),
/// 每一页的成稿就是一张布局(`Layout.toJson` 的 JSON,空白页是空串)。
/// 画板([StudioViewModel.layout])摆的是眼前这一页:换页时把那页的布局摆上去,
/// 画板上改了什么(拖框、Agent 放布局)写回眼前这页。
extension StudioLayoutPages on StudioViewModel {
  /// 眼前这一页存着的布局 JSON。
  String get _pageText => _blocks.map((b) => b.text).join();

  /// 页 → 画板:眼前这页的布局和画板上次对上的不一样(换了页、回滚、读档)就摆上去。
  /// 头一回对的时候眼前这页还空着,而画板上有东西(旧版只有一张画板),就把画板收进这页。
  void _syncBoard() {
    final board = layout;
    if (board == null) return;
    final text = _pageText;
    if (text == _boardText) return;
    if (_boardText == null && text.trim().isEmpty) return _pullBoard();
    _boardText = text;
    final d = board.defaultSize;
    board.replace(_layoutOf(text, Layout(width: d.width, height: d.height)));
  }

  /// 画板 → 页:画板变了就写进眼前这页。只在页从空变成有、或从有变成空、
  /// 或记了一笔操作时通知界面(页签、操作记录要变样);拖框时每一帧都在变,
  /// 其余的只排一次存盘。画板标了这是哪一步操作([LayoutBoard.mark])就记进操作记录,
  /// 拖动时只有第一帧带着它。
  void _pullBoard() {
    final board = layout!;
    final action = board.takeAction();
    final cast = board.takeCast();
    final l = board.layout;
    final d = board.defaultSize;
    // 空白页只在是默认尺寸时存成空串;改过尺寸、先填了角色卡的空白页也记着。
    final blank =
        l.isEmpty &&
        l.cast.isEmpty &&
        l.width == d.width &&
        l.height == d.height;
    final text = blank ? '' : jsonEncode(l.toJson());
    if (text == _boardText) return;
    _boardText = text;
    final was = _pageText;
    if (text == was) return;
    // 要在改之前记:顺手拍下的是这页原来的样子,回滚就回到这里。
    if (action != null) _log(tr('{0}({1})', [action, _here]));
    _blocks = text.isEmpty
        ? const []
        : List.unmodifiable([(text: text, pinned: false)]);
    if (cast != null) _shareCast(cast, l.cast);
    if (action != null || was.isEmpty != text.isEmpty) return _changed();
    _scheduleSave();
  }

  /// 一页存着的布局;空白页(或读不了)是一张空画布,尺寸用 [now] 的(新页默认尺寸)。
  static Layout _layoutOf(String text, Layout now) {
    final blank = Layout(width: now.width, height: now.height);
    if (text.trim().isEmpty) return blank;
    try {
      return Layout.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } on Object {
      return blank;
    }
  }

  /// 回复里写了布局(`<layout>`):放到布局画板上,并在这条回复上记一笔。
  /// 区域控制那场对话里按标签上的 `page` 放到该去的页(另起系列、新开一页),
  /// 并换到那一页,用户一眼就看得到。读不了的不记:这一栏前面是个对勾,
  /// 读不了由布局卡片自己标红。
  void _deliverLayout() {
    if (layout == null || _messages.isEmpty) return;
    final placed = placeLayout(
      splitNewSkill(_messages.last.text).prose,
      keep: _layoutKeep,
      // 透视先放:3D 视图里它会转镜头,框和体块要照转好的镜头立起来。
      // 后放的话已立好的体块跟着镜头一转,框挪了位置、人物也转成侧身。
      first: _deliverPerspective,
    );
    if (placed == null) return _deliverPerspective();
    if (placed.isNotEmpty) _note(placed);
  }

  /// 把 [reply] 里完整的 `<layout>` 放到画板上(区域控制那边照 `page` 换页),
  /// 返回记在回复上的一句;没写完、读不了是 null,放不上的原因也在那一句里。
  /// [first] 在真正放布局之前调。副聊天写的布局也走这里。
  String? placeLayout(
    String reply, {
    LayoutKeep keep = LayoutKeep.none,
    VoidCallback? first,
  }) {
    // 复制、挪、删整页的标签和成稿那边一样(见 [editDraftPages]);复制完画板就是复制出来的第一页。
    final edits = [
      if (layoutOnly)
        for (final d in splitDrafts(reply).drafts)
          if (!d.writes && d.complete) d,
    ];
    if (edits.isEmpty && !hasLayoutIn(reply)) return null;
    // 新开页、起名、摆框在操作记录里合成一笔。
    final at = <int>{};
    return asAgentStep(at, () {
      final moved = edits.isEmpty ? null : editDraftPages(edits);
      final lost = moved?.done == false && edits.any((d) => d.copy);
      final note = lost ? null : _placeLayout(reply, keep: keep, first: first);
      at.add(_page);
      return moved == null ? note : [...moved.notes, ?note].join(' / ');
    });
  }

  String? _placeLayout(
    String reply, {
    required LayoutKeep keep,
    VoidCallback? first,
  }) {
    if (layout == null || !hasLayoutIn(reply)) return null;
    final edited = _expandEdits(reply);
    final all = splitLayouts(edited.reply);
    final notes = <String>[
      if (edited.changed > 0) tr('局部改了 {0} 处', [edited.changed]),
      if (_editProblems.isNotEmpty) tr('{0} 处没改成', [_editProblems.length]),
    ];
    if (all.isEmpty) return notes.join(' · ');
    var placed = false;
    for (final (i, made) in all.indexed) {
      // 一条回复排了好几张:后面没写 page 的各开新的一页,不盖掉前一张。
      final page = i > 0 && made.page == null && layoutOnly ? '新' : made.page;
      final note = _placeOne(
        (json: made.json, page: page, name: made.name, series: made.series),
        keep: keep,
        first: placed ? null : first,
      );
      if (note == null) continue;
      placed = true;
      if (note.isNotEmpty) notes.add(note);
    }
    return placed ? notes.join(' / ') : null;
  }

  /// 回复里的局部改(`<edit-layout>`)照眼前这页换成整份的 `<layout>`,后面走同一条路;
  /// 没做成的记进 [_editProblems],由 [_fixLayout] 让 Agent 改。
  ({String reply, int changed}) _expandEdits(String reply) {
    _editProblems = const [];
    final (:prose, :edits) = splitEditLayout(reply);
    if (edits.isEmpty) return (reply: reply, changed: 0);
    if (splitLayout(reply).complete) {
      _editProblems = const ['同一条回复里已经有完整的 <layout>,<edit-layout> 没有执行'];
      return (reply: prose, changed: 0);
    }
    final out = StringBuffer(prose);
    final problems = <String>[];
    var changed = 0;
    for (final e in edits) {
      final ops = parseLayoutEdits(e.spec);
      if (ops == null) {
        problems.add('<edit-layout> 里的 JSON 读不了');
        continue;
      }
      // 写了页码就在那一页上改;没写、要新开一页的照眼前这页改。
      final page = RegExp(r'page\s*=\s*"(\d+)"').firstMatch(e.attrs)?[1];
      final base = _layoutAt(page) ?? layout!.layout;
      final done = patchLayout(base, ops, ratio: layout!.byRatio);
      problems.addAll(done.problems);
      if (done.changed == 0) continue;
      changed += done.changed;
      out.write('\n<layout${e.attrs}>${done.json}</layout>');
    }
    _editProblems = List.unmodifiable(problems);
    return (reply: '$out', changed: changed);
  }

  /// 放一张布局(见 [_placeLayout]);读不了是 null,放不上的原因在返回的那一句里。
  String? _placeOne(
    ({String json, String? page, String? name, String? series}) made, {
    required LayoutKeep keep,
    VoidCallback? first,
  }) {
    final board = layout!;
    final json = made.json;
    final l0 = board.layout;
    // 先看读不读得了,免得读不了还白开一页。
    if (parseMossLayout(json, width: l0.width, height: l0.height) == null) {
      return null;
    }
    final where = layoutOnly
        ? _layoutPageFor(made.page, name: made.name, title: made.series)
        : null;
    if (where != null && where.problem != null) {
      return tr('布局没放上:{0}', [where.problem!]);
    }
    first?.call();
    final before = (board.layout.width, board.layout.height);
    final lost = castMissing(board.layout);
    final style = _seriesStyle;
    final cast = _seriesCast;
    // 先接上本系列的角色卡(新的一页是空的),Agent 写的(新角色、换装)盖在上面。
    if (cast.keys.any((k) => !board.layout.cast.containsKey(k))) {
      board.setCast(cast);
    }
    if (!board.apply(json, keep: keep)) return '';
    // Agent 没写画风的也接上本系列的。
    if (board.layout.style.trim().isEmpty && style.isNotEmpty) {
      board.setSummary(style: style);
    }
    _fillCards(cast.keys.toSet());
    _castProblems = castMissing(board.layout).difference(lost);
    final l = board.layout;
    final clipped = board.fixes.where((f) => f.clipped).length;
    final dropped = board.fixes.length - clipped;
    return [
      tr('已放到区域控制工作台 · {0} 个框', [l.boxes.length]),
      if (where?.moved ?? false)
        tr('「{0}」第 {1} 页', [seriesName(series), pageNumber(_page)]),
      if ((l.width, l.height) != before)
        tr('画布换成 {0}×{1}', [l.width, l.height]),
      if (board.refit case final r?)
        tr('按画布比例摆放:{0}×{1} → {2}×{3}', [r.width, r.height, l.width, l.height]),
      if (clipped > 0) tr('{0} 个超出画布,已截掉', [clipped]),
      if (dropped > 0) tr('{0} 个读不了,已去掉', [dropped]),
      if (castMisses(l) case final m when m.isNotEmpty)
        tr('{0} 个人物块没对上角色卡', [m.length]),
      if (_castProblems.isNotEmpty) tr('{0} 个变量角色卡里没有', [_castProblems.length]),
    ].join(' · ');
  }

  /// 这条回复交出的布局里有人物块对不上角色卡、局部改有几处没改成时,程序自己让 Agent
  /// 改一次(算一轮工具),不等出图时特征串了才发现。返回是否接手了。
  bool _fixLayout() {
    final board = layout;
    if (board == null || _toolRounds >= _maxToolRounds) return false;
    if (!hasLayoutIn(splitNewSkill(_messages.last.text).prose)) return false;
    final failed = _editProblems;
    final misses = castMisses(board.layout);
    final lost = _castProblems;
    if (misses.isEmpty && failed.isEmpty && lost.isEmpty) return false;
    _toolRounds++;
    // 要改的那几处,原文一起给。
    final l = board.layout;
    final at = layoutPartsAsked(
      [for (final f in failed) ?RegExp(r'^第 \d+ 项\((.+?)\)').firstMatch(f)?[1]]
          .join(','),
      l,
    ).parts;
    final originals = describeLayoutParts(l, (
      style: at.style,
      caption: at.caption,
      cast: const {},
      boxes: {
        ...at.boxes,
        for (final (i, b) in l.boxes.indexed)
          if (misses.contains(b) || lost.any(b.caption.contains)) i,
      },
    ), ratio: board.byRatio);
    final names = misses
        .map((b) => '「${b.name.isEmpty ? '(没起名)' : b.name}」')
        .join('、');
    final time = DateTime.now();
    final problem = _startReply([
      ..._messages,
      ChatMessage(
        fromUser: true,
        tool: true,
        time: time,
        text: [
          if (failed.isNotEmpty)
            '【程序检查:有几处没改成】刚写的 <edit-layout> 里这几项没执行,其余的已经改到画板上了:\n'
                '${failed.map((f) => '- $f').join('\n')}\n'
                '照画板现在的原文,只把这几项重新写一个 <edit-layout>;改好了的不要再写一遍。正文只写一句话。',
          if (lost.isNotEmpty)
            '【程序检查:角色卡里没有】描述里写了 ${lost.join('、')},【本系列角色卡】里没有,程序换不出内容。'
                '用 <edit-layout> 改成卡里有的变量;真是新的角色、新的衣服,就在 summary 的 "cast" 里补上。正文只写一句话。',
          if (misses.isNotEmpty)
            '【程序检查:角色卡没对上】刚交出的布局里,人物块 $names 的名字对不上【本系列角色卡】'
                '(现有:${board.layout.cast.keys.join('、')}),程序没法给它们接上角色卡,出图时特征会串到别人身上。'
                '用 <edit-layout> 改好这几块:已有角色卡的人,name 改成那张卡的名字(「名字·格号」);'
                '新出场的角色在 summary 的 "cast" 里各加一张卡,长相照角色库查到的写,和别人分得开;'
                '一个人物块只放一个角色;路人这类不进角色卡的,label 改成 object。正文只写一句话。',
          if (originals.isNotEmpty) '画板现在的原文:\n$originals',
        ].join('\n\n'),
        toolSummary: [
          if (failed.isNotEmpty) tr('{0} 处没改成,已让 Agent 重写', [failed.length]),
          if (lost.isNotEmpty) tr('{0} 个变量角色卡里没有,已让 Agent 改', [lost.length]),
          if (misses.isNotEmpty)
            tr('{0} 个人物块没对上角色卡,已让 Agent 补上', [misses.length]),
        ].join(' · '),
      ),
    ], time);
    if (problem != null) {
      _updateReply(
        (m) => m.copyWith(
          text: tr('{0}\n[出错] {1}', [m.text, problem]),
          failed: true,
        ),
      );
    }
    return true;
  }

  /// 这条回复答的是哪句话:「按视角改描述」「估体块」时只收那一样(见 [LayoutKeep])。
  LayoutKeep get _layoutKeep {
    final asked = _messages.lastWhere(
      (m) => m.fromUser && !m.tool,
      orElse: () => _messages.last,
    );
    return asked.fromUser ? layoutKeepFor(asked.text) : LayoutKeep.none;
  }

  /// 照 `<layout>` 标签上的 page / series / name 定好放到哪一页并换过去
  /// (同 [placeDraft])。[moved] 是换了页或另起了系列。
  ({bool moved, String? problem}) _layoutPageFor(
    String? page, {
    String? name,
    String? title,
  }) {
    final from = _page;
    if (_wantsNewSeries(page)) {
      final failed = _startSeries(title?.trim() ?? '');
      if (failed != null) return (moved: false, problem: failed);
    }
    final (at, problem) = _pageFor(page, {});
    if (at == null) return (moved: false, problem: problem);
    if (at != _page) {
      _show(at);
      _leftPage();
    }
    final pageName = name?.trim() ?? '';
    if (pageName.isNotEmpty && _pages[_page].name.isEmpty) {
      renamePage(_page, pageName);
    }
    final seriesTitle = title?.trim() ?? '';
    if (seriesTitle.isNotEmpty && !_seriesNames.containsKey(series)) {
      renameSeries(series, seriesTitle);
    }
    return (moved: _page != from || page != null, problem: null);
  }

  /// 接在带参考图的那条用户消息后面(只发给模型,不存):画布多大、只能怎么写宽高。
  String _canvasReminder() {
    final l = layout?.layout;
    if (l == null) return '';
    final (w, h) = (l.width, l.height);
    return '\n\n(程序提示:画布是 $w×$h。参考图只看画面内容和横竖,不照它的比例:'
        '<layout> 的 width / height 写 $w×$h'
        '${w == h ? '' : ',用户要横竖对调时写 $h×$w'};'
        '照这张图的构图排时,bbox 直接在参考图上量 0–1000 的比例([x_min, y_min, x_max, y_max],'
        '"bbox_coord_space" 写 "ref1000",程序换算到画布):图里每样东西都要框上(小字、日期、标志也算),'
        '大小贴着图里的实际轮廓,不缩小、不往中间挪,贴边或被边裁掉的那一边写 0 或 1000;'
        '${layout!.byRatio ? '' : '只借图里的元素、不照它构图时才用画布像素。'}'
        '排框之前先照图把关系看清:谁在前、谁挡着谁、各挡住哪部分;哪些东西被画面的边裁掉;'
        '机位高低和俯仰、透视线往哪收;各元素之间的大小比例。框照这些摆(有遮挡的地方框要重叠,'
        '被裁掉的贴着画面边),前后写进 layer,透视写 <perspective>,'
        '这些关系还要写进 summary.caption 和每块的 caption。)';
  }

  /// 在最后一条回复的记录上添一笔。
  void _note(String text) => _updateReply(
    (m) => m.copyWith(toolSummary: [?m.toolSummary, text].join(' · ')),
  );

  /// 别的页面交过来几张布局(漫画分镜一个系列的各页):另起一个系列、一张一页放上去,
  /// 换到第 [open] 张;用户原来的页不动;那边只有一张空白页、还没聊过时直接用它。
  /// 放不了返回原因。
  /// [pageNames] 是各页的名字(没有的不起名)。
  String? receiveLayouts(
    List<Layout> ls, {
    String name = '',
    int open = 0,
    List<String> pageNames = const [],
  }) {
    final board = layout;
    if (!layoutOnly || board == null || ls.isEmpty) return null;
    if (isStreaming) return tr('区域控制的 Agent 正在忙,等它说完再试');
    final blank = seriesLength == 1 && body.trim().isEmpty && messages.isEmpty;
    if (!blank) {
      final problem = addPage(newSeries: true);
      if (problem != null) return problem;
    }
    if (name.isNotEmpty) renameSeries(series, name);
    final first = _page;
    for (final (i, l) in ls.indexed) {
      if (i > 0) {
        final problem = addPage();
        if (problem != null) return problem;
      }
      board.replace(l);
      if (i < pageNames.length) renamePage(_page, pageNames[i]);
    }
    return openPage(first + open.clamp(0, ls.length - 1));
  }

  /// 把一份布局 JSON 放到布局画板上(聊天里布局卡片上的按钮),放进眼前这一页。
  /// 读不了返回 false。
  bool adoptLayout(String json) => layout?.apply(json) ?? false;

  /// 本系列定下的画风:眼前这页的,没有就取同系列别的页的。换了系列就不算。
  String get _seriesStyle {
    final here = layout?.layout.style.trim() ?? '';
    if (here.isNotEmpty) return here;
    for (final (i, p) in pages.indexed) {
      if (i == _page || p.series != series) continue;
      final text = p.blocks.map((b) => b.text).join();
      final style = _layoutOf(text, const Layout()).style.trim();
      if (style.isNotEmpty) return style;
    }
    return '';
  }

  /// 本系列每一页的角色卡合在一起,同名的以眼前这页的为准。
  Map<String, String> get _seriesCast => {
    for (final (i, p) in pages.indexed)
      if (i != _page && p.series == series)
        ..._layoutOf(p.blocks.map((b) => b.text).join(), const Layout()).cast,
    ...?layout?.layout.cast,
  };

  /// 本系列的画风怎么写:定了就沿用,没定就让 Agent 反推一段写进 summary.style。
  static String _stylePrompt(String style) => style.isEmpty
      ? '【本系列画风】还没定。这次写 <layout> 时在 summary 里加一个 "style":'
            '照用户给的参考图或描述反推画风,写成一段 40 到 100 词的英文,只写画风,不写画面内容:'
            '媒介和画法、线条、上色方式、明暗和光的处理、质感,最后一句 "Palette: …" 列出四五个主色。'
            '程序把它记在这个系列上,之后同系列的每一张都沿用它,画风才统一。'
      : '【本系列画风】已定,程序会把它放在每张布局的整体描述前面:\n$style\n'
            '继续这个系列时 <layout> 里不写 "style",也不要在 caption 里改写画风;'
            '用户明说要换画风、发了新的参考图要照它做,或另起新系列(page="新系列")时,'
            '才在 summary 里写一个新的 "style"。';

  /// 告诉区域控制的 Agent 有哪些页、眼前是哪一页;同系列的别的页只列名字和各块。
  String get _layoutPagesPrompt {
    final others = [
      for (final (i, p) in pages.indexed)
        if (i != _page && p.series == series)
          '第 ${pageNumber(i)} 页${p.name.isEmpty ? '' : '「${p.name}」'}:'
              '${_layoutOf(p.blocks.map((b) => b.text).join(), const Layout()).boxes.map((b) => b.name.isEmpty ? b.label : b.name).join('、')}',
    ];
    return '【分页】区域控制工作台分系列、分页(系列和每个系列的页数都不限),'
        '每页是一张独立的布局,【布局画板】摆的是眼前这一页。'
        '【当前系列】「${seriesName(series)}」,共 $seriesLength 页,眼前是第 ${pageNumber(_page)} 页'
        '${_pages[_page].name.isEmpty ? '' : '「${_pages[_page].name}」'}。'
        '${others.isEmpty ? '' : '同系列的其他页(各块的名字):\n${others.join('\n')}'}'
        '\n${_stylePrompt(_seriesStyle)}'
        '\n${_castPrompt(_seriesCast)}';
  }
}

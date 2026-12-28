part of 'studio_view_model.dart';

/// 页签多选后的批量操作、跨系列拖动(2026-11-11 用户要求:Shift 多选,右键批量改名、
/// 出图、建立系列、删除;按住拖到别的系列的页上就挪过去)。下标都是 `_pages` 的下标。
extension StudioPageBatch on StudioViewModel {
  /// 把几页按原顺序挪到目标页前。菜单选系列时给的是最后一页,排到它后面。
  String? movePages(Iterable<int> from, int to, {bool append = false}) {
    if (to < 0 || to >= _pages.length) return null;
    final moving = _validPages(from)..remove(to);
    if (moving.isEmpty) return null;
    if (isStreaming) return tr('正在生成,稍后再挪');
    final target = _pages[to].series;
    if (moving.length == 1 && _pages[moving.single].series == target) {
      return movePage(moving.single, to);
    }
    _log(tr('挪 {0} 页到「{1}」', [moving.length, seriesName(target)]));
    _relocate(moving, target, append ? to + 1 : to);
    return null;
  }

  /// 选中的页另起一个系列,排到最后。
  String? groupPages(Iterable<int> which) {
    final picked = _validPages(which);
    if (picked.isEmpty) return null;
    if (isStreaming) return tr('正在生成,稍后再试');
    if (picked.length == _pages.length) return tr('至少留一页在原来的系列');
    _log(tr('{0} 页建立系列', [picked.length]));
    _relocate(
      picked,
      _pages.map((p) => p.series).reduce(max) + 1,
      _pages.length,
    );
    return null;
  }

  Set<int> _validPages(Iterable<int> which) => {
    for (final i in which)
      if (i >= 0 && i < _pages.length) i,
  };

  // 按原下标搬运,内容相同的页也能分清。Dart 记录不能用 identical 认页。
  void _relocate(Set<int> picked, int target, int before) {
    final current = pages;
    final order = [
      for (var i = 0; i < current.length; i++)
        if (!picked.contains(i)) i,
    ];
    final at = before - picked.where((i) => i < before).length;
    order.insertAll(at, picked.toList()..sort());
    final gone = {for (final i in picked) current[i].series};
    for (final i in picked) {
      final p = current[i];
      current[i] = (
        series: target,
        name: p.name,
        blocks: p.blocks,
        pending: p.pending,
        queued: p.queued,
      );
    }
    _pageOrderChanged();
    _page = order.indexOf(_page);
    _pages = List.unmodifiable([for (final i in order) current[i]]);
    gone.removeAll(_pages.map((p) => p.series));
    gone.forEach(_forgetSeries);
    _touchSeries();
    _leftPage();
  }

  /// 删掉这几页,至少保留一页。
  String? removePages(Iterable<int> which) {
    final picked = _validPages(which).toList()..sort();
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

  /// 批量改名:按先后起成「名字 1」「名字 2」…;[base] 是空的就都去掉名字。
  void renamePages(Iterable<int> which, String base) {
    final picked = _validPages(which).toList()..sort();
    final clean = base.trim();
    _asOneStep((_) => tr('{0} 页改名', [picked.length]), () {
      for (final (n, i) in picked.indexed) {
        renamePage(i, clean.isEmpty ? '' : '$clean ${n + 1}');
      }
    });
  }

  /// 把 [which] 这几页按页的先后排进出图队列(空白页跳过),返回排了几张。
  /// [via] 见 [ComfyQueue.generate]。
  int generatePages(Iterable<int> which, {String? via}) {
    var queued = 0;
    for (final i in _validPages(which).toList()..sort()) {
      final shot = shotOf(i);
      if (shot == null) continue;
      queued += queuePrompt(
        shot.prompt,
        size: shot.size,
        s: _pages[i].series,
        via: via,
      );
    }
    return queued;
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

  /// 第 [i] 页交付出去的提示词(出图用)。
  String finalPromptOf(int i) => i == _page
      ? finalPrompt
      : _joined(labels: false, blocks: _pages[i].blocks);
}

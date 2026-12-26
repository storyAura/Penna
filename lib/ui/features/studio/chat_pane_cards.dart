part of 'chat_pane.dart';

/// 回复里各种卡片上的按钮做什么(主聊天、副聊天共用):放成稿、系列出图、找立绘、放布局。
extension _Cards on _ChatPaneState {
  /// [replacing] 是这条回复讨论的那一段成稿;为 null 表示换整篇。
  void _adoptDraft(AgentDraft draft, String? replacing) {
    final problem = widget.vm.placeDraft(
      draft.text,
      page: draft.page,
      replacing: replacing,
      replace: draft.replace,
    );
    showToast(context, problem ?? tr('已放到左侧'), warn: problem != null);
  }

  /// 收纳盒上的「全部放到成稿」:几页一起放,操作记录里合成一笔。
  void _adoptDrafts(List<AgentDraft> drafts) {
    final vm = widget.vm;
    final written = <int>{};
    final problem = vm.asAgentStep(
      written,
      () => [
        for (final d in drafts)
          vm.placeDraft(
            d.text,
            page: d.page,
            written: written,
            name: d.name,
            seriesTitle: d.series,
            replace: d.replace,
          ),
      ].nonNulls.firstOrNull,
    );
    showToast(context, problem ?? tr('已放到左侧'), warn: problem != null);
  }

  /// 收纳盒上的「系列出图」:这条回复写的那几页按顺序出。
  void _generateDrafts(List<AgentDraft> drafts) {
    final which = widget.vm.pagesOfDrafts(drafts);
    if (which.isEmpty) {
      return showToast(context, tr('这几页已经不在成稿区了'), warn: true);
    }
    unawaited(generateSeries(context, widget.vm, which, proposed: true));
  }

  /// 回复里的找立绘卡片:按名字找到角色,弹窗挑图存进角色库(实验性功能「找官方立绘」
  /// 开着才给,关着时卡片不画)。
  Future<bool> Function(String name)? get _findArt =>
      !widget.config.config.officialArt
      ? null
      : (name) async {
          final vm = widget.vm;
          final store = vm.characters;
          final target = findArtTarget(name, store, vm.characterDict);
          if (store == null || target == null) {
            showToast(context, tr('角色库里没有「{0}」', [name]), warn: true);
            return false;
          }
          return findOfficialArt(
            context,
            store: store,
            config: widget.config,
            describe: vm.describeCharacterArt,
            card: target.card,
            hit: target.hit,
          );
        };

  void _adoptLayout(String json) {
    final ok = widget.vm.adoptLayout(json);
    showToast(context, ok ? tr('已放到布局画板') : tr('布局读不了'), warn: !ok);
  }

  DraftStatus _draftStatus(String text) {
    final vm = widget.vm;
    // 成稿可能送到了同系列的别的页,所以这个系列的每一页都看一眼。
    // 只改了其中几段的成稿是并进去的,所以按行看它在不在,而不是找整段。
    final mine = vm.pages.where((p) => p.series == vm.series);
    bool waiting(DraftPage p) => containsLines(
      [?p.pending, ...p.queued].map((d) => d.added).join('\n'),
      text,
    );
    if (mine.any((p) => p.pending != null && waiting(p))) {
      return DraftStatus.pending;
    }
    return mine.any(
          (p) => containsLines(p.blocks.map((b) => b.text).join(), text),
        )
        ? DraftStatus.applied
        : DraftStatus.ready;
  }
}

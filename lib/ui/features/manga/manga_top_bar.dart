part of 'manga_page.dart';

/// 顶栏(2026-12-19 用户反馈「上方太多按钮」后收成几个菜单):故事里是模型和穿甲弹、撤销、故事库、保存故事;
/// 分镜里「纸张 · 方向」「显示」两个菜单在左,保存、「交出去」「出图」在右。
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.board,
    required this.story,
    required this.onSave,
    required this.onExport,
    required this.onToLayout,
    required this.onToStudio,
    required this.onGenerate,
    required this.onSaveStory,
    required this.onLibrary,
    required this.tools,
  });

  final MangaBoard board;

  /// 「创意生成」开着:标题旁有「故事 / 分镜」切换。
  final bool story;
  final VoidCallback onSave, onExport, onToLayout, onToStudio;
  final VoidCallback onSaveStory, onLibrary;

  /// 写故事用的模型和穿甲弹;开始页上已经有了,从第一步起才放在这里。
  final Widget tools;

  /// 这几页交给区域控制排好就出图。
  final void Function(List<int> pages) onGenerate;

  @override
  Widget build(BuildContext context) {
    final writing = story && board.storyMode;
    return PennaBar(
      color: PennaColors.card,
      leading: [
        Icon(Icons.auto_stories_outlined, size: 15, color: PennaColors.primary),
        const SizedBox(width: 6),
        Text(
          tr('漫画分镜工作台'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 14),
        if (story) _ModeSwitch(board: board),
        if (writing && board.storyView > 0) ...[
          const SizedBox(width: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: tools,
          ),
        ],
        if (!writing) ...[
          if (story) const SizedBox(width: 10),
          _pageMenu(context),
          const SizedBox(width: 6),
          _viewMenu(context),
        ],
      ],
      children: [
        IconButton(
          tooltip: tr('撤销'),
          iconSize: 17,
          icon: const Icon(Icons.undo),
          onPressed: board.canUndo ? board.undo : null,
        ),
        IconButton(
          tooltip: tr('重做'),
          iconSize: 17,
          icon: const Icon(Icons.redo),
          onPressed: board.canRedo ? board.redo : null,
        ),
        const SizedBox(width: 4),
        if (writing) ...[
          PennaButton(
            label: tr('故事库'),
            icon: Icons.local_library_outlined,
            background: Colors.transparent,
            foreground: PennaColors.slate500,
            onPressed: onLibrary,
          ),
          PennaButton(
            label: tr('保存故事'),
            icon: Icons.save_outlined,
            background: Colors.transparent,
            foreground: PennaColors.slate500,
            onPressed: board.story.hasSeed || board.story.hasFull
                ? onSaveStory
                : null,
          ),
        ] else ...[
          PennaButton(
            label: tr('保存'),
            icon: Icons.save_outlined,
            tooltip: tr('整部作品存进档案库'),
            borderColor: PennaColors.border,
            onPressed: onSave,
          ),
          const SizedBox(width: 6),
          _menu<VoidCallback>(
            context,
            label: tr('交出去'),
            icon: Icons.outbound_outlined,
            onSelected: (run) => run(),
            items: [
              _item(onToLayout, tr('交给区域控制'), tr('整页一张图:摆好格框交给区域控制的 Agent 写完')),
              _item(onToStudio, tr('交给工作台'), tr('整页一张多格漫画:让工作台的 Agent 写提示词')),
              _item(onExport, tr('导出 PNG')),
            ],
          ),
          const SizedBox(width: 6),
          _generate(context),
        ],
      ],
    );
  }

  /// 「出图」:只有一页时直接出,不止一页时先挑出这一页还是整个系列。
  Widget _generate(BuildContext context) {
    final pages = board.project.pages.length;
    final here = board.pageIndex;
    Widget button(VoidCallback onPressed, {bool more = false}) => PennaButton(
      label: more ? '${tr('出图')} ▾' : tr('出图'),
      icon: Icons.brush_outlined,
      tooltip: more ? null : tr('交给区域控制排好后出图'),
      background: PennaColors.primary,
      foreground: Colors.white,
      onPressed: onPressed,
    );
    if (pages == 1) return button(() => onGenerate([here]));
    return PopupMenuButton<bool>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: tr('交给区域控制排好后出图'),
      position: PopupMenuPosition.under,
      onSelected: (all) =>
          onGenerate(all ? [for (var i = 0; i < pages; i++) i] : [here]),
      itemBuilder: (_) => [
        _item(false, tr('出第 {0} 页', [here + 1])),
        _item(true, tr('系列出图'), tr('每页交给区域控制排好后出图')),
      ],
      child: IgnorePointer(child: button(() {}, more: true)),
    );
  }

  /// 纸张大小、新页默认、阅读方向。
  Widget _pageMenu(BuildContext context) {
    final page = board.page;
    final paper = mangaPapers.entries
        .where(
          (e) =>
              mmToUm(e.value.$1) == page.width &&
              mmToUm(e.value.$2) == page.height,
        )
        .firstOrNull
        ?.key;
    final size = (width: page.width, height: page.height);
    return _menu<VoidCallback>(
      context,
      label:
          '${paper ?? '${page.width ~/ 1000}×${page.height ~/ 1000} mm'}'
          ' · ${page.rtl ? tr('日式') : tr('从左往右')}',
      icon: Icons.description_outlined,
      tooltip: tr('纸张和阅读方向'),
      onSelected: (run) => run(),
      items: [
        for (final MapEntry(key: k, value: (w, h)) in mangaPapers.entries)
          _check(
            () => board.setPaper(mmToUm(w), mmToUm(h)),
            '$k  $w×$h mm'
            '${board.defaultPaper == (width: mmToUm(w), height: mmToUm(h)) ? ' · ${tr('默认')}' : ''}',
            k == paper,
          ),
        PopupMenuItem(
          value: board.setDefaultPaper,
          height: 34,
          enabled: board.defaultPaper != size,
          child: Text(tr('设为新页默认'), style: const TextStyle(fontSize: 12.5)),
        ),
        const PopupMenuDivider(),
        _check(() => board.setRtl(true), tr('日式 · 从右往左'), page.rtl),
        _check(() => board.setRtl(false), tr('从左往右'), !page.rtl),
      ],
    );
  }

  /// 画布上画什么:人偶、动线。
  Widget _viewMenu(BuildContext context) => _menu<VoidCallback>(
    context,
    label: tr('显示'),
    icon: Icons.visibility_outlined,
    onSelected: (run) => run(),
    items: [
      _check(
        () => board.setView(figures: !board.showFigures),
        tr('人偶'),
        board.showFigures,
        tr('格里画人偶草图;关掉只写字'),
      ),
      _check(
        () => board.setView(flow: !board.showFlow),
        tr('动线'),
        board.showFlow,
        tr('按阅读顺序连起各格'),
      ),
    ],
  );

  /// 点开是菜单的描边按钮。
  Widget _menu<T>(
    BuildContext context, {
    required String label,
    required IconData icon,
    required ValueChanged<T> onSelected,
    required List<PopupMenuEntry<T>> items,
    String? tooltip,
  }) => PopupMenuButton<T>(
    popUpAnimationStyle: Motion.menu(context),
    tooltip: tooltip ?? label,
    position: PopupMenuPosition.under,
    onSelected: onSelected,
    itemBuilder: (_) => items,
    child: IgnorePointer(
      child: PennaButton(
        label: '$label ▾',
        icon: icon,
        borderColor: PennaColors.border,
        onPressed: () {},
      ),
    ),
  );

  Widget _text(String label, String? hint) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(fontSize: 12.5)),
      if (hint != null)
        Text(hint, style: TextStyle(fontSize: 11, color: PennaColors.slate500)),
    ],
  );

  PopupMenuItem<T> _item<T>(T value, String label, [String? hint]) =>
      PopupMenuItem(
        value: value,
        height: hint == null ? 34 : 46,
        child: _text(label, hint),
      );

  PopupMenuEntry<VoidCallback> _check(
    VoidCallback run,
    String label,
    bool on, [
    String? hint,
  ]) => CheckedPopupMenuItem(
    value: run,
    checked: on,
    height: hint == null ? 34 : 46,
    child: _text(label, hint),
  );
}

/// 「故事 / 分镜」:两段连在一起的切换。
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.board});

  final MangaBoard board;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: PennaColors.slate100,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (story, label) in [(true, tr('故事')), (false, tr('分镜'))])
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => board.setStoryMode(story),
            child: AnimatedContainer(
              duration: Motion.base,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: board.storyMode == story ? PennaColors.card : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: board.storyMode == story
                      ? PennaColors.primary
                      : PennaColors.slate500,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

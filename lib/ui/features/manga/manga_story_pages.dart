part of 'manga_story_view.dart';

/// 第 4 步:一页一张缩略图;点一页,右边是它的每一格,能改这页讲什么、让 Agent 改、去分镜改。
extension _PagesPage on _MangaStoryViewState {
  Widget _pages() {
    final pages = board.project.pages;
    final open = _page == null || _page! >= pages.length ? null : _page;
    return LayoutBuilder(
      builder: (context, box) {
        final wall = open == null ? box.maxWidth : box.maxWidth - 330;
        final columns = (wall / 190).floor().clamp(1, 6);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  // 图按 A5 的比例,下面留两行字。
                  mainAxisExtent:
                      ((wall - (columns - 1) * 10) / columns - 18) * 1.42 + 78,
                ),
                itemCount: pages.length,
                itemBuilder: (_, i) => _pageCard(i, pages[i], i == open),
              ),
            ),
            if (open != null) ...[
              const SizedBox(width: 10),
              SizedBox(width: 320, child: _pageDetail(open, pages[open])),
            ],
          ],
        );
      },
    );
  }

  /// 这一页在流程里是哪一场(没有流程时不写)。
  String _sceneOf(int page) {
    final i = story.sceneAt(page + 1);
    return i == null ? '' : _sceneName(i, story.scenes[i]);
  }

  Widget _pageHead(int i) {
    final scene = story.sceneAt(i + 1);
    return Row(
      children: [
        if (scene != null) ...[_Dot(scene), const SizedBox(width: 6)],
        Text(
          'P${i + 1}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _sceneOf(i),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
        ),
        Text(
          tr('{0} 格', [board.project.pages[i].panels.length]),
          style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
        ),
      ],
    );
  }

  Widget _pageCard(int i, MangaPage page, bool open) => Material(
    color: PennaColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(
        color: open ? PennaColors.primary : PennaColors.border,
        width: open ? 2 : 1,
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _look(() => _page = open ? null : i),
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomPaint(
                painter: MangaPainter(
                  page: page,
                  characters: board.project.characters,
                  overlays: false,
                  pad: 3,
                ),
              ),
            ),
            const SizedBox(height: 6),
            _pageHead(i),
            const SizedBox(height: 2),
            SizedBox(
              height: 34,
              child: Text(
                page.note.isEmpty ? tr('(没写这一页讲什么)') : page.note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: page.note.isEmpty ? PennaColors.slate400 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _pageDetail(int i, MangaPage page) => PennaCard(
    radius: 11,
    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _pageHead(i)),
            _smallIcon(Icons.close, tr('关闭'), () => _look(() => _page = null)),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Field(
                  key: ValueKey('note.$i'),
                  value: page.note,
                  hint: tr('这一页画什么'),
                  onChanged: (v) => board.setPageNote(i, v),
                ),
                const SizedBox(height: 8),
                for (final (k, id) in readingOrder(page).indexed)
                  _panelLine(k, page.panels[id]!),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            PennaButton(
              label: tr('让 Agent 改这页'),
              icon: Icons.edit_outlined,
              foreground: PennaColors.primary,
              borderColor: PennaColors.primaryBorder,
              onPressed: widget.busy
                  ? null
                  : () => _change(tr('第 {0} 页的分镜', [i + 1])),
            ),
            PennaButton(
              label: tr('去分镜改'),
              icon: Icons.auto_stories_outlined,
              borderColor: PennaColors.border,
              onPressed: () {
                board.showPage(i);
                board.setStoryMode(false);
              },
            ),
          ],
        ),
      ],
    ),
  );

  Widget _panelLine(int k, MangaPanel p) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.all(9),
    decoration: BoxDecoration(
      color: PennaColors.slate50,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            tr('第 {0} 格', [k + 1]),
            if (p.framing.isNotEmpty) tr(p.framing),
            if (p.angle.isNotEmpty) tr(p.angle),
          ].join(' · '),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        if (p.action.isNotEmpty)
          Text(p.action, style: const TextStyle(fontSize: 12, height: 1.5)),
        for (final l in p.lines)
          Text(
            [l.speaker, l.text].where((t) => t.isNotEmpty).join(':'),
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: PennaColors.slate500,
            ),
          ),
      ],
    ),
  );
}

part of 'manga_story_view.dart';

/// 第 3 步:上面一条各场的长短,左边对照大故事,右边一场一张卡,点开的那场逐项改、加页。
extension _FlowPage on _MangaStoryViewState {
  int get _openScene =>
      story.scenes.isEmpty ? 0 : _scene.clamp(0, story.scenes.length - 1);

  /// 在眼前这场后面加一场,对应大故事的下一段。
  void _addScene() {
    final scenes = story.scenes;
    final at = scenes.isEmpty ? 0 : _openScene + 1;
    final before = at == 0 ? 0 : scenes[at - 1].part;
    _set(
      story.withScenes([
        ...scenes.take(at),
        MangaScene(part: before < story.parts.length ? before + 1 : before),
        ...scenes.skip(at),
      ]),
    );
    _look(() => _scene = at);
  }

  /// 把第 [i] 场和隔壁换个位置。
  void _moveScene(int i, int dir) {
    final scenes = [...story.scenes], to = i + dir;
    if (to < 0 || to >= scenes.length) return;
    scenes.insert(to, scenes.removeAt(i));
    _set(story.withScenes(scenes));
    _look(() => _scene = to);
  }

  Widget _flow() => LayoutBuilder(
    builder: (context, box) {
      final compare = _compare && story.hasFull && box.maxWidth >= 680;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _timeline(),
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (compare) ...[
                  SizedBox(
                    width: (box.maxWidth * 0.3).clamp(220, 340),
                    child: _comparePane(),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_compare && story.hasFull)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: PennaButton(
                                label: tr('对照大故事'),
                                icon: Icons.menu_book_outlined,
                                borderColor: PennaColors.border,
                                onPressed: () => _look(() => _compare = true),
                              ),
                            ),
                          ),
                        if (story.scenes.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Text(
                              tr('还没有场景'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: PennaColors.slate400),
                            ),
                          ),
                        for (final (i, s) in story.scenes.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: i == _openScene
                                ? _sceneForm(i, s)
                                : _sceneRow(i, s),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  /// 各场一块,宽度按页数;高潮描一圈琥珀色,眼前那场描自己的颜色。
  Widget _timeline() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, s) in story.scenes.indexed)
        Expanded(
          flex: s.pages.length,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Material(
              color: _tintOf(i).withValues(alpha: 0.18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: i == _openScene
                    ? BorderSide(color: _tintOf(i), width: 2)
                    : s.climax
                    ? BorderSide(color: PennaColors.amber, width: 1.5)
                    : BorderSide.none,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _look(() => _scene = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _sceneName(i, s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [_pageRange(i), if (s.climax) tr('高潮')].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      if (story.scenes.isEmpty) const Spacer(),
      _AddChip(label: tr('加一场'), onTap: _addScene),
    ],
  );

  String _pageRange(int i) {
    final (:from, :to) = story.pagesOf(i);
    return from == to ? 'P$from' : 'P$from–$to';
  }

  String _sceneName(int i, MangaScene s) => [
    s.beat,
    s.title.isEmpty ? tr('第 {0} 场', [i + 1]) : s.title,
  ].where((t) => t.isNotEmpty).join(' · ');

  /// 左边的大故事:眼前那场对应的那段铺一层它的颜色;点一段翻到对应的场。
  Widget _comparePane() {
    final scenes = story.scenes;
    final open = scenes.isEmpty ? null : scenes[_openScene];
    return PennaCard(
      radius: 11,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 6),
              Expanded(child: _label(tr('大故事'))),
              _smallIcon(
                Icons.chevron_left,
                tr('收起'),
                () => _look(() => _compare = false),
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, p) in story.parts.indexed)
                    GestureDetector(
                      onTap: () {
                        final at = scenes.indexWhere((s) => s.part == i + 1);
                        if (at >= 0) _look(() => _scene = at);
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                          color: open?.part == i + 1
                              ? _tintOf(_openScene).withValues(alpha: 0.18)
                              : null,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${i + 1}. ${p.title}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              p.text,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.7,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 没点开的一场:一行。
  Widget _sceneRow(int i, MangaScene s) => Material(
    color: PennaColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
      side: BorderSide(color: PennaColors.border),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => _look(() => _scene = i),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            _Dot(i),
            const SizedBox(width: 9),
            Text(
              _sceneName(i, s),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.events.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: PennaColors.slate500),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              _pageRange(i),
              style: TextStyle(fontSize: 12, color: PennaColors.slate500),
            ),
            Icon(Icons.expand_more, size: 16, color: PennaColors.slate400),
          ],
        ),
      ),
    ),
  );

  /// 点开的那场:每一项都能改。
  Widget _sceneForm(int i, MangaScene s) {
    void put(MangaScene next, [String? what]) =>
        _set(story.withScene(i, next), what == null ? null : 'scene.$i.$what');
    return PennaCard(
      radius: 11,
      borderColor: _tintOf(i),
      padding: const EdgeInsets.fromLTRB(13, 8, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _Dot(i),
                  Text(
                    tr('第 {0} 场', [i + 1]),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _pageRange(i),
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
                  PennaChip(
                    label: tr('高潮'),
                    selected: s.climax,
                    onTap: () => put(s.copyWith(climax: !s.climax)),
                  ),
                  if (story.parts.isNotEmpty) _partMenu(s, put),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PennaButton(
                    label: tr('让 Agent 改这场'),
                    icon: Icons.edit_outlined,
                    foreground: PennaColors.primary,
                    borderColor: PennaColors.primaryBorder,
                    onPressed: widget.busy
                        ? null
                        : () => _change(tr('第 {0} 场「{1}」', [i + 1, s.title])),
                  ),
                  const SizedBox(width: 4),
                  _smallIcon(
                    Icons.arrow_upward,
                    tr('往前挪一场'),
                    i > 0 ? () => _moveScene(i, -1) : null,
                  ),
                  _smallIcon(
                    Icons.arrow_downward,
                    tr('往后挪一场'),
                    i < story.scenes.length - 1 ? () => _moveScene(i, 1) : null,
                  ),
                  _smallIcon(
                    Icons.delete_outline,
                    tr('删除这一场'),
                    () => _set(
                      story.withScenes([
                        ...story.scenes.take(i),
                        ...story.scenes.skip(i + 1),
                      ]),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              SizedBox(
                width: 64,
                child: _labeled(
                  tr('节拍'),
                  _Field(
                    value: s.beat,
                    hint: tr('起'),
                    onChanged: (v) => put(s.copyWith(beat: v), 'beat'),
                  ),
                ),
              ),
              Expanded(
                child: _labeled(
                  tr('场景'),
                  _Field(
                    value: s.title,
                    onChanged: (v) => put(s.copyWith(title: v), 'title'),
                  ),
                ),
              ),
              Expanded(
                child: _labeled(
                  tr('时间地点'),
                  _Field(
                    value: s.place,
                    onChanged: (v) => put(s.copyWith(place: v), 'place'),
                  ),
                ),
              ),
              Expanded(
                child: _labeled(
                  tr('情绪'),
                  _Field(
                    value: s.mood,
                    onChanged: (v) => put(s.copyWith(mood: v), 'mood'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _labeled(tr('出场'), _castChips(s, put)),
          const SizedBox(height: 10),
          _labeled(
            tr('发生什么'),
            _Field(
              value: s.events,
              minLines: 2,
              onChanged: (v) => put(s.copyWith(events: v), 'events'),
            ),
          ),
          const SizedBox(height: 10),
          _label(tr('每页画什么')),
          const SizedBox(height: 4),
          for (final (k, p) in s.pages.indexed) _pageRow(i, s, k, p, put),
          Align(
            alignment: Alignment.centerLeft,
            child: _AddChip(
              label: tr('加一页'),
              onTap: () => put(s.copyWith(pages: [...s.pages, ''])),
            ),
          ),
          const SizedBox(height: 10),
          _labeled(
            tr('翻页钩子'),
            _Field(
              value: s.note,
              hint: tr('这场最后留什么悬念'),
              onChanged: (v) => put(s.copyWith(note: v), 'note'),
            ),
          ),
        ],
      ),
    );
  }

  /// 这场对应大故事的哪一段。
  Widget _partMenu(MangaScene s, void Function(MangaScene, [String?]) put) {
    String name(int n) => n == 0 ? tr('没对上') : tr('大故事第 {0} 段', [n]);
    return PopupMenuButton<int>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: tr('对应大故事的哪一段'),
      position: PopupMenuPosition.under,
      onSelected: (v) => put(s.copyWith(part: v)),
      itemBuilder: (_) => [
        for (var n = 0; n <= story.parts.length; n++)
          CheckedPopupMenuItem(
            value: n,
            checked: n == s.part,
            height: 34,
            child: Text(
              n == 0 ? name(0) : '$n. ${story.parts[n - 1].title}',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
      ],
      child: PennaChip(
        label: name(s.part <= story.parts.length ? s.part : 0),
        selected: false,
        onTap: null,
      ),
    );
  }

  /// 出场的人:设定里的角色点一下加减,「+」加别的人。
  Widget _castChips(MangaScene s, void Function(MangaScene, [String?]) put) {
    final on = s.castNames;
    void set(List<String> names) => put(s.copyWith(cast: names.join('、')));
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final n in {
          for (final c in story.cast)
            if (c.name.trim().isNotEmpty) c.name.trim(),
          ...on,
        })
          PennaChip(
            label: n,
            selected: on.contains(n),
            onTap: () => set(
              on.contains(n)
                  ? [
                      for (final x in on)
                        if (x != n) x,
                    ]
                  : [...on, n],
            ),
          ),
        _AddChip(
          label: '',
          onTap: () async {
            final name = await askName(context, tr('出场'), '', hint: '');
            final n = name?.trim() ?? '';
            if (n.isNotEmpty && !on.contains(n)) set([...on, n]);
          },
        ),
      ],
    );
  }

  /// 一页画什么;箭头往前往后挪,到头了挪进隔壁那场。
  Widget _pageRow(
    int i,
    MangaScene s,
    int k,
    String text,
    void Function(MangaScene, [String?]) put,
  ) {
    final back = story.movePage(i, k, -1), forward = story.movePage(i, k, 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              'P${story.pagesOf(i).from + k}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: PennaColors.primary,
              ),
            ),
          ),
          Expanded(
            child: _Field(
              value: text,
              hint: tr('这一页画什么'),
              onChanged: (v) => put(
                s.copyWith(
                  pages: [...s.pages.take(k), v, ...s.pages.skip(k + 1)],
                ),
                'page.$k',
              ),
            ),
          ),
          const SizedBox(width: 4),
          _smallIcon(
            Icons.arrow_upward,
            tr('往前挪一页'),
            back == null ? null : () => _set(back),
          ),
          _smallIcon(
            Icons.arrow_downward,
            tr('往后挪一页'),
            forward == null ? null : () => _set(forward),
          ),
          _smallIcon(
            Icons.close,
            tr('删除这一页'),
            s.pages.length < 2
                ? null
                : () => put(
                    s.copyWith(
                      pages: [...s.pages.take(k), ...s.pages.skip(k + 1)],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

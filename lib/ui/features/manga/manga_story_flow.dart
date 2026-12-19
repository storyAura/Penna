part of 'manga_story_view.dart';

/// 第 3 步:上面一条各场的长短,中间是眼前那场(每页一张大卡),底下一行大故事能展开对照。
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
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _timeline(),
        const SizedBox(height: 10),
        Expanded(
          child: story.scenes.isEmpty
              ? Center(
                  child: Text(
                    tr('还没有场景'),
                    style: TextStyle(color: PennaColors.slate400),
                  ),
                )
              : _sceneForm(_openScene, story.scenes[_openScene]),
        ),
        if (story.hasFull) ...[
          const SizedBox(height: 10),
          _comparePane(box.maxHeight * 0.4),
        ],
      ],
    ),
  );

  /// 各场一道色条,长短按页数;眼前那场字大、条粗,高潮带星。
  Widget _timeline() => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (final (i, s) in story.scenes.indexed)
        Expanded(
          flex: s.pages.length,
          child: Tooltip(
            message: '${_sceneName(i, s)} · ${_pageRange(i)}',
            waitDuration: const Duration(milliseconds: 600),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _look(() => _scene = i),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 2, 4, 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _sceneName(i, s),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: i == _openScene ? 14 : 12,
                              fontWeight: i == _openScene
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: i == _openScene
                                  ? PennaColors.text
                                  : PennaColors.slate500,
                            ),
                          ),
                        ),
                        if (s.climax)
                          Icon(Icons.star, size: 12, color: PennaColors.amber),
                      ],
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: Motion.of(context, Motion.base),
                      height: i == _openScene ? 9 : 5,
                      decoration: BoxDecoration(
                        color: _tintOf(i)
                            .withValues(alpha: i == _openScene ? 1 : 0.45),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ],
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

  /// 底下的大故事:平时一行,是眼前那场对应的那段;展开是全文(最高 [height]),点一段翻到对应的场。
  Widget _comparePane(double height) {
    final scenes = story.scenes;
    final part = scenes.isEmpty ? 0 : scenes[_openScene].part;
    final now = part > 0 && part <= story.parts.length
        ? story.parts[part - 1]
        : null;
    return Container(
      decoration: BoxDecoration(
        color: PennaColors.slate100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _look(() => _compare = !_compare),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
              child: Row(
                children: [
                  _label(now == null ? tr('大故事') : tr('大故事第 {0} 段', [part])),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _compare || now == null
                          ? ''
                          : now.text.replaceAll(RegExp(r'\s+'), ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _compare ? tr('收起') : tr('展开'),
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
                  Icon(
                    _compare ? Icons.expand_more : Icons.expand_less,
                    size: 16,
                    color: PennaColors.slate500,
                  ),
                ],
              ),
            ),
          ),
          if (_compare)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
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
                          padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                          decoration: BoxDecoration(
                            color: part == i + 1 ? PennaColors.card : null,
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

  /// 眼前那场:名字和发生什么最大,时间地点这些是小格,每页一张卡。
  Widget _sceneForm(int i, MangaScene s) {
    void put(MangaScene next, [String? what]) =>
        _set(story.withScene(i, next), what == null ? null : 'scene.$i.$what');
    Widget tile(String name, String value, ValueChanged<String> onChanged) =>
        _Tile(
          name: name,
          child: _Field(value: value, boxed: false, onChanged: onChanged),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: PennaColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PennaColors.border),
        ),
        foregroundDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: _tintOf(i), width: 4)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Field(
                        value: s.title,
                        boxed: false,
                        hint: tr('场景'),
                        style: const TextStyle(
                          fontSize: 22,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                        ),
                        onChanged: (v) => put(s.copyWith(title: v), 'title'),
                      ),
                    ),
                    _quiet(
                      tr('让 Agent 改这场'),
                      Icons.edit_outlined,
                      widget.busy
                          ? null
                          : () => _change(tr('第 {0} 场「{1}」', [i + 1, s.title])),
                      strong: true,
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              '${tr('第 {0} 场', [i + 1])} · ${_pageRange(i)}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: PennaColors.slate500,
                              ),
                            ),
                          ),
                          PennaButton(
                            label: tr('高潮'),
                            icon: s.climax ? Icons.star : Icons.star_border,
                            background: Colors.transparent,
                            foreground: s.climax
                                ? PennaColors.lockText
                                : PennaColors.slate500,
                            onPressed: () => put(s.copyWith(climax: !s.climax)),
                          ),
                          if (story.parts.isNotEmpty) _partMenu(s, put),
                        ],
                      ),
                    ),
                    _smallIcon(
                      Icons.arrow_back,
                      tr('往前挪一场'),
                      i > 0 ? () => _moveScene(i, -1) : null,
                    ),
                    _smallIcon(
                      Icons.arrow_forward,
                      tr('往后挪一场'),
                      i < story.scenes.length - 1
                          ? () => _moveScene(i, 1)
                          : null,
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
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _Field(
                    value: s.events,
                    boxed: false,
                    hint: tr('发生什么'),
                    style: const TextStyle(fontSize: 15.5, height: 1.75),
                    onChanged: (v) => put(s.copyWith(events: v), 'events'),
                  ),
                ),
                const SizedBox(height: 10),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 76,
                        child: tile(
                          tr('节拍'),
                          s.beat,
                          (v) => put(s.copyWith(beat: v), 'beat'),
                        ),
                      ),
                      Expanded(
                        child: tile(
                          tr('时间地点'),
                          s.place,
                          (v) => put(s.copyWith(place: v), 'place'),
                        ),
                      ),
                      Expanded(
                        child: _Tile(
                          name: tr('出场'),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _castWords(s, put),
                          ),
                        ),
                      ),
                      Expanded(
                        child: tile(
                          tr('情绪'),
                          s.mood,
                          (v) => put(s.copyWith(mood: v), 'mood'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _grid(
                  columns: ((box.maxWidth - 90) / 250).floor().clamp(1, 4),
                  plus: _PlusTile(
                    tip: tr('加一页'),
                    onTap: () => put(s.copyWith(pages: [...s.pages, ''])),
                  ),
                  children: [
                    for (final (k, p) in s.pages.indexed)
                      _pageTile(i, s, k, p, put),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _label(tr('翻页钩子')),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Field(
                        value: s.note,
                        boxed: false,
                        hint: tr('这场最后留什么悬念'),
                        onChanged: (v) => put(s.copyWith(note: v), 'note'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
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
      child: IgnorePointer(
        child: _quiet(
          '${name(s.part <= story.parts.length ? s.part : 0)} ▾',
          null,
          () {},
        ),
      ),
    );
  }

  /// 出场的人:点开是设定里的角色,点一下加减,「+」加别的人。
  Widget _castWords(MangaScene s, void Function(MangaScene, [String?]) put) =>
      _Words(
        name: tr('出场'),
        translate: false,
        style: s.castNames.isEmpty
            ? null
            : TextStyle(color: PennaColors.text, fontWeight: FontWeight.w400),
        options: [
          for (final c in story.cast)
            if (c.name.trim().isNotEmpty) c.name.trim(),
        ],
        on: s.castNames,
        onChanged: (names) => put(s.copyWith(cast: names.join('、'))),
      );

  /// 一页画什么:页码最大;箭头往前往后挪,到头了挪进隔壁那场。
  Widget _pageTile(
    int i,
    MangaScene s,
    int k,
    String text,
    void Function(MangaScene, [String?]) put,
  ) {
    final back = story.movePage(i, k, -1), forward = story.movePage(i, k, 1);
    return _Hover(
      tools: [
        _smallIcon(
          Icons.arrow_back,
          tr('往前挪一页'),
          back == null ? null : () => _set(back),
        ),
        _smallIcon(
          Icons.arrow_forward,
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
      child: Container(
        constraints: const BoxConstraints(minHeight: 96),
        padding: const EdgeInsets.fromLTRB(14, 9, 12, 10),
        decoration: BoxDecoration(
          border: Border.all(color: PennaColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'P${story.pagesOf(i).from + k}',
              style: TextStyle(
                fontSize: 19,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: PennaColors.primary,
              ),
            ),
            _Field(
              value: text,
              boxed: false,
              hint: tr('这一页画什么'),
              style: const TextStyle(fontSize: 14),
              onChanged: (v) => put(
                s.copyWith(
                  pages: [...s.pages.take(k), v, ...s.pages.skip(k + 1)],
                ),
                'page.$k',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

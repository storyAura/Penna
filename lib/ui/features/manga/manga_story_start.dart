part of 'manga_story_view.dart';

/// 开始页:写想法、润色、选篇幅,或从存过的大故事开始。
extension _StartPage on _MangaStoryViewState {
  Widget _start() {
    final saved = savedStories(widget.archive);
    final base = story.base;
    // 放得下时整块上下居中(2026-12-19 用户要求往下放),放不下才滚。
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('想画一个什么故事?'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _ideaBox(base),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 10,
                    children: [
                      _lengthBar(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _quiet(
                            tr('自己拼设定'),
                            null,
                            () => board.viewStoryStep(1),
                          ),
                          const SizedBox(width: 8),
                          _GoButton(
                            label: tr('写故事设定'),
                            tip: story.hasSeed ? null : tr('先写一句想法'),
                            onPressed: story.hasSeed && !widget.busy
                                ? () {
                                    // 从头写:以前那个故事的要求不算了。
                                    if (story.wishes.isNotEmpty) {
                                      _set(story.copyWith(wishes: const []));
                                    }
                                    _ask(mangaStoryRequest(story, 1));
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (saved.isNotEmpty) ...[
                    const SizedBox(height: 30),
                    Row(
                      children: [
                        Expanded(child: _label(tr('从存过的故事开始'))),
                        _quiet(
                          tr('故事库'),
                          null,
                          () =>
                              showStoryLibrary(context, board, widget.archive),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          for (final s in saved.take(2))
                            Expanded(
                              child: StoryTile(
                                saved: s,
                                onUse: (mode) =>
                                    useStory(context, board, s, mode),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 写想法的大框:这一页最显眼的一块;底下一条是润色、模型、穿甲弹。
  Widget _ideaBox(MangaStoryBase? base) => Container(
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: PennaColors.primaryBorder, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (base != null) ...[_baseBar(base), const SizedBox(height: 8)],
              _Field(
                key: const ValueKey('story.idea'),
                value: story.idea,
                boxed: false,
                minLines: 4,
                hint: base == null
                    ? tr('一个女孩在天台捡到一封没署名的信……')
                    : tr('这次想讲什么?可以留空'),
                style: const TextStyle(fontSize: 16, height: 1.7),
                onChanged: (v) => _set(story.copyWith(idea: v), 'idea'),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: PennaColors.slate100,
            // 外框 16 减去描边 2,不盖住描边的圆角。
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(14),
            ),
          ),
          child: Row(
            children: [
              _polishIdea(),
              const SizedBox(width: 4),
              Flexible(child: widget.tools),
            ],
          ),
        ),
      ],
    ),
  );

  /// 篇幅:几个现成的页数连成一条,两头减、加一页。
  Widget _lengthBar() {
    final n = story.length;
    final lengths = {...mangaStoryLengths, n}.toList()
      // 0 是「由 Agent 定」,排在最后。
      ..sort((a, b) => (a == 0 ? 100 : a) - (b == 0 ? 100 : b));
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: PennaColors.slate100,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _smallIcon(
            Icons.remove,
            tr('少一页'),
            n > 1 ? () => _set(story.copyWith(length: n - 1)) : null,
          ),
          for (final v in lengths)
            InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => _set(story.copyWith(length: v)),
              child: AnimatedContainer(
                duration: Motion.base,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: v == n ? PennaColors.card : null,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  _lengthName(v),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: v == n ? FontWeight.w700 : FontWeight.w600,
                    color: v == n ? PennaColors.primary : PennaColors.slate500,
                  ),
                ),
              ),
            ),
          _smallIcon(
            Icons.add,
            tr('多一页'),
            n < 99 ? () => _set(story.copyWith(length: n + 1)) : null,
          ),
        ],
      ),
    );
  }

  Widget _polishIdea() => _polishButton(
    story.idea,
    mangaIdeaPolish,
    () => story.idea,
    (v) => _set(story.copyWith(idea: v)),
  );

  /// 「续写 · 无名信」和拿掉它的叉。
  Widget _baseBar(MangaStoryBase base) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
      decoration: BoxDecoration(
        color: PennaColors.storyBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PennaColors.storyBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_library_outlined,
            size: 14,
            color: PennaColors.story,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              [
                tr(base.mode),
                base.title,
              ].where((t) => t.isNotEmpty).join(' · '),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: PennaColors.story,
              ),
            ),
          ),
          _smallIcon(
            Icons.close,
            tr('不参考它了'),
            () => _set(story.copyWith(base: () => null)),
          ),
        ],
      ),
    ),
  );
}

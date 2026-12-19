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
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PennaCard(
                    radius: 14,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (base != null) ...[
                          _baseBar(base),
                          const SizedBox(height: 8),
                        ],
                        _Field(
                          key: const ValueKey('story.idea'),
                          value: story.idea,
                          boxed: false,
                          minLines: 5,
                          hint: base == null
                              ? tr('一个女孩在天台捡到一封没署名的信……')
                              : tr('这次想讲什么?可以留空'),
                          style: const TextStyle(fontSize: 14),
                          onChanged: (v) =>
                              _set(story.copyWith(idea: v), 'idea'),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final n in mangaStoryLengths)
                              PennaChip(
                                label: _lengthName(n),
                                selected: story.length == n,
                                onTap: () => _set(story.copyWith(length: n)),
                              ),
                            const SizedBox(width: 4),
                            _length(),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _polishIdea(),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: widget.tools,
                              ),
                            ),
                            const SizedBox(width: 6),
                            PennaButton(
                              label: tr('自己拼设定'),
                              icon: Icons.extension_outlined,
                              borderColor: PennaColors.border,
                              onPressed: () => board.viewStoryStep(1),
                            ),
                            const SizedBox(width: 6),
                            PennaButton(
                              label: tr('写故事设定'),
                              icon: Icons.arrow_forward,
                              background: PennaColors.primary,
                              foreground: Colors.white,
                              tooltip: story.hasSeed ? null : tr('先写一句想法'),
                              onPressed: story.hasSeed && !widget.busy
                                  ? () => _ask(mangaStoryRequest(story, 1))
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (saved.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(child: _label(tr('从存过的故事开始'))),
                        PennaButton(
                          label: tr('故事库'),
                          icon: Icons.local_library_outlined,
                          borderColor: PennaColors.border,
                          onPressed: () =>
                              showStoryLibrary(context, board, widget.archive),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final s in saved.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: StoryTile(
                          saved: s,
                          onUse: (mode) => useStory(context, board, s, mode),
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

part of 'manga_story_view.dart';

/// 第 2 步:大故事,一整篇分几段,每段能直接改、润色、让 Agent 改。
extension _FullPage on _MangaStoryViewState {
  void _setPart(int i, MangaPart p, [String? typing]) => _set(
    story.copyWith(
      parts: [...story.parts.take(i), p, ...story.parts.skip(i + 1)],
    ),
    typing,
  );

  Widget _full() {
    final parts = story.parts;
    return PennaCard(
      radius: 11,
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 16, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Field(
                        value: board.project.title,
                        boxed: false,
                        hint: tr('故事的名字'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                        onChanged: board.setTitle,
                      ),
                    ),
                    Text(
                      tr('{0} 字', [story.wordCount]),
                      style: TextStyle(
                        fontSize: 12,
                        color: PennaColors.slate500,
                      ),
                    ),
                    const SizedBox(width: 10),
                    PennaButton(
                      label: tr('存进故事库'),
                      icon: Icons.save_outlined,
                      borderColor: PennaColors.border,
                      onPressed: story.hasFull ? widget.onSave : null,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (parts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Text(
                      tr('还没有大故事'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: PennaColors.slate400),
                    ),
                  ),
                for (final (i, p) in parts.indexed) _part(i, p),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _AddChip(
                    label: tr('加一段'),
                    onTap: () => _set(
                      story.copyWith(parts: [...parts, (title: '', text: '')]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _part(int i, MangaPart p) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _Dot(i),
            const SizedBox(width: 8),
            Expanded(
              child: _Field(
                value: p.title,
                boxed: false,
                hint: tr('小标题'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
                onChanged: (v) =>
                    _setPart(i, (title: v, text: p.text), 'part.$i.title'),
              ),
            ),
            _polishButton(
              p.text,
              mangaPartPolish,
              () => i < story.parts.length ? story.parts[i].text : '',
              (v) => _setPart(i, (title: story.parts[i].title, text: v)),
            ),
            const SizedBox(width: 4),
            _smallIcon(
              Icons.edit_outlined,
              tr('让 Agent 改这一段'),
              widget.busy ? null : () => _change(tr('大故事第 {0} 段', [i + 1])),
            ),
            _smallIcon(
              Icons.close,
              tr('删除'),
              () => _set(
                story.copyWith(
                  parts: [...story.parts.take(i), ...story.parts.skip(i + 1)],
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 17, right: 8),
          child: _Field(
            value: p.text,
            boxed: false,
            hint: tr('这一段发生了什么'),
            style: const TextStyle(fontSize: 13.5, height: 1.85),
            onChanged: (v) =>
                _setPart(i, (title: p.title, text: v), 'part.$i.text'),
          ),
        ),
      ],
    ),
  );
}

/// 第 [i] 段、第 [i] 场的颜色点。
class _Dot extends StatelessWidget {
  const _Dot(this.i);

  final int i;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(color: _tintOf(i), shape: BoxShape.circle),
  );
}

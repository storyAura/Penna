part of 'manga_story_view.dart';

/// 积木的图标;自定义的用拼图。
IconData _blockIcon(String name) => switch (name) {
  '主题' => Icons.adjust,
  '冲突' => Icons.bolt,
  '结局' => Icons.flag_outlined,
  '基调' => Icons.music_note_outlined,
  '时代与地点' => Icons.place_outlined,
  '节奏' => Icons.speed,
  '题材' => Icons.category_outlined,
  '世界观' => Icons.public,
  '人物关系' => Icons.people_outline,
  '反派与阻力' => Icons.shield_outlined,
  '关键道具' => Icons.key_outlined,
  '伏笔' => Icons.visibility_outlined,
  '转折' => Icons.turn_right,
  '回忆' => Icons.history,
  '视角' => Icons.videocam_outlined,
  '台词风格' => Icons.chat_bubble_outline,
  '画面风格' => Icons.brush_outlined,
  '色调' => Icons.palette_outlined,
  '标志性画面' => Icons.photo_outlined,
  '不要出现' => Icons.block,
  _ => Icons.extension_outlined,
};

/// 第 1 步:一块块设定拼起来。想法和角色占整行,别的排两栏。
extension _SettingPage on _MangaStoryViewState {
  Widget _setting() => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 620 ? 2 : 1;
      const gap = SizedBox(height: 10, width: 10);
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _card(
              icon: Icons.lightbulb_outline,
              name: tr('想法'),
              trailing: [_polishIdea()],
              child: _Field(
                value: story.idea,
                boxed: false,
                hint: tr('一句话或一段故事'),
                onChanged: (v) => _set(story.copyWith(idea: v), 'idea'),
              ),
            ),
            gap,
            _castCard(box.maxWidth),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) gap,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, b) in story.blocks.indexed)
                          if (i % columns == c)
                            Padding(
                              key: ValueKey('block.${b.name}'),
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _block(b),
                            ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            _addBlocks(),
          ],
        ),
      );
    },
  );

  Widget _card({
    required IconData icon,
    required String name,
    required Widget child,
    List<Widget> trailing = const [],
  }) => PennaCard(
    radius: 11,
    padding: const EdgeInsets.fromLTRB(12, 8, 10, 11),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 30,
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: PennaColors.primaryBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(icon, size: 13, color: PennaColors.primary),
              ),
              const SizedBox(width: 7),
              Expanded(child: _label(name)),
              ...trailing,
            ],
          ),
        ),
        const SizedBox(height: 4),
        child,
      ],
    ),
  );

  Widget _block(MangaBlock b) {
    final kind = mangaBlockKind(b.name);
    final options = kind?.options ?? const <String>[];
    final ends = kind?.ends ?? const <String>[];
    return _card(
      icon: _blockIcon(b.name),
      name: tr(b.name),
      trailing: [
        _smallIcon(
          Icons.refresh,
          tr('让 Agent 写这一块'),
          widget.busy || !story.hasSeed
              ? null
              : () => _ask(mangaBlocksRequest([b.name], again: !b.isEmpty)),
        ),
        if (kind?.fixed ?? false)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              tr('固定'),
              style: TextStyle(fontSize: 11, color: PennaColors.slate400),
            ),
          )
        else
          _smallIcon(
            Icons.close,
            tr('拿掉这一块'),
            () => _set(
              story.copyWith(
                blocks: [
                  for (final x in story.blocks)
                    if (x.name != b.name) x,
                ],
              ),
            ),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (options.isNotEmpty || b.tags.isNotEmpty) ...[
            _tags(b, options),
            const SizedBox(height: 6),
          ],
          if (ends.length == 2)
            _LevelSlider(
              value: b.level,
              low: tr(ends[0]),
              high: tr(ends[1]),
              onChanged: (v) => _set(story.withBlock(b.copyWith(level: v))),
            )
          else
            _Field(
              value: b.text,
              boxed: false,
              hint: kind == null ? tr('写点什么') : tr(kind.hint),
              onChanged: (v) =>
                  _set(story.withBlock(b.copyWith(text: v)), 'block.${b.name}'),
            ),
        ],
      ),
    );
  }

  /// 能点选的词,最后一个「+」加自己的。
  Widget _tags(MangaBlock b, List<String> options) {
    void put(List<String> tags) =>
        _set(story.withBlock(b.copyWith(tags: tags)));
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final t in {...options, ...b.tags})
          PennaChip(
            label: tr(t),
            selected: b.tags.contains(t),
            onTap: () => put(
              b.tags.contains(t)
                  ? [
                      for (final x in b.tags)
                        if (x != t) x,
                    ]
                  : [...b.tags, t],
            ),
          ),
        _AddChip(
          label: '',
          onTap: () async {
            final name = await askName(context, tr(b.name), '', hint: '');
            final t = name?.trim() ?? '';
            if (t.isNotEmpty && !b.tags.contains(t)) put([...b.tags, t]);
          },
        ),
      ],
    );
  }

  Widget _castCard(double width) {
    final cast = story.cast;
    final columns = width >= 820
        ? 3
        : width >= 560
        ? 2
        : 1;
    final each = (width - 24 - (columns - 1) * 8) / columns;
    return _card(
      icon: Icons.face_outlined,
      name: tr('角色'),
      trailing: [
        PennaButton(
          label: tr('添加角色'),
          icon: Icons.add,
          borderColor: PennaColors.border,
          onPressed: () => _set(
            story.copyWith(cast: [...cast, (name: '', role: '', want: '')]),
          ),
        ),
      ],
      child: cast.isEmpty
          ? Text(
              tr('还没有角色'),
              style: TextStyle(fontSize: 12.5, color: PennaColors.slate400),
            )
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, c) in cast.indexed)
                  SizedBox(
                    width: each,
                    child: _RoleCard(
                      role: c,
                      tint: _tintOf(i),
                      onChanged: (r, what) => _set(
                        story.copyWith(
                          cast: [...cast.take(i), r, ...cast.skip(i + 1)],
                        ),
                        'cast.$i.$what',
                      ),
                      onRemove: () => _set(
                        story.copyWith(
                          cast: [...cast.take(i), ...cast.skip(i + 1)],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  /// 「加一块设定」:还没用上的积木,和自己起名的。
  Widget _addBlocks() {
    final used = {for (final b in story.blocks) b.name};
    void add(String name) => _set(story.withBlock(MangaBlock(name)));
    return PennaCard(
      radius: 11,
      color: Colors.transparent,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(tr('加一块设定')),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in mangaBlockKinds)
                if (!used.contains(k.name))
                  _AddChip(label: tr(k.name), onTap: () => add(k.name)),
              _AddChip(
                label: tr('自定义'),
                onTap: () async {
                  final name = await askName(
                    context,
                    tr('加一块设定'),
                    '',
                    hint: tr('比如:口头禅'),
                  );
                  final n = name?.trim() ?? '';
                  if (n.isEmpty || used.contains(n)) return;
                  add(n.length > 20 ? n.substring(0, 20) : n);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 带加号的小按钮([label] 是空串时只有加号)。
class _AddChip extends StatelessWidget {
  const _AddChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PennaButton(
    label: label,
    icon: Icons.add,
    background: Colors.transparent,
    foreground: PennaColors.slate500,
    borderColor: PennaColors.border,
    onPressed: onTap,
  );
}

/// 两头写着词的滑块;没动过的停在中间、颜色淡一点。松手才算一步。
class _LevelSlider extends StatefulWidget {
  const _LevelSlider({
    required this.value,
    required this.low,
    required this.high,
    required this.onChanged,
  });

  final int? value;
  final String low, high;
  final ValueChanged<int> onChanged;

  @override
  State<_LevelSlider> createState() => _LevelSliderState();
}

class _LevelSliderState extends State<_LevelSlider> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: PennaColors.slate500);
    return Row(
      children: [
        Text(widget.low, style: style),
        Expanded(
          child: Opacity(
            opacity: widget.value == null && _drag == null ? 0.45 : 1,
            child: Slider(
              max: 100,
              value: _drag ?? (widget.value ?? 50).toDouble(),
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                setState(() => _drag = null);
                widget.onChanged(v.round());
              },
            ),
          ),
        ),
        Text(widget.high, style: style),
      ],
    );
  }
}

/// 一个角色:名字、身份、性格和想要什么。
class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.tint,
    required this.onChanged,
    required this.onRemove,
  });

  final MangaRole role;
  final Color tint;

  /// 第二个是改的哪一项(连着打字合成一步撤销)。
  final void Function(MangaRole role, String what) onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final (:name, role: job, :want) = role;
    return PennaCard(
      radius: 10,
      color: PennaColors.slate50,
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              name.trim().isEmpty ? '?' : name.trim().characters.first,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              children: [
                _Field(
                  value: name,
                  boxed: false,
                  hint: tr('名字'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  onChanged: (v) =>
                      onChanged((name: v, role: job, want: want), 'name'),
                ),
                _Field(
                  value: job,
                  boxed: false,
                  hint: tr('身份、和主角的关系'),
                  style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  onChanged: (v) =>
                      onChanged((name: name, role: v, want: want), 'role'),
                ),
                _Field(
                  value: want,
                  boxed: false,
                  hint: tr('性格、想要什么'),
                  style: const TextStyle(fontSize: 12),
                  onChanged: (v) =>
                      onChanged((name: name, role: job, want: v), 'want'),
                ),
              ],
            ),
          ),
          _smallIcon(Icons.close, tr('删除'), onRemove),
        ],
      ),
    );
  }
}

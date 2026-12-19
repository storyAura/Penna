part of 'manga_story_view.dart';

/// 第 1 步:一块块设定拼起来,按轻重分大小:想法铺满整行、冲突最大,主题、结局、角色中等,
/// 其余是小格,还没加的只剩「+ 名字」。
extension _SettingPage on _MangaStoryViewState {
  Widget _setting() => LayoutBuilder(
    builder: (context, box) {
      const gap = SizedBox(height: 10, width: 10);
      final width = box.maxWidth;
      final main = {
        for (final b in story.blocks)
          if (mangaBlockKind(b.name)?.fixed ?? false) b.name: b,
      };
      final rest = [
        for (final b in story.blocks)
          if (!main.containsKey(b.name)) b,
      ];
      final conflict = _mainBlock(main['冲突'] ?? const MangaBlock('冲突'), 17);
      final others = [
        for (final b in main.values)
          if (b.name != '冲突') _mainBlock(b, 14),
      ];
      final columns = (width / 215).floor().clamp(1, 5);
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hero(),
            gap,
            if (width < 520)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [conflict, ...others],
              )
            else
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: conflict),
                    gap,
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [for (final o in others) Expanded(child: o)],
                      ),
                    ),
                  ],
                ),
              ),
            gap,
            _cast(width),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                for (var c = 0; c < columns; c++)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, b) in rest.indexed)
                          if (i % columns == c)
                            Padding(
                              key: ValueKey('block.${b.name}'),
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _Tile(
                                name: tr(b.name),
                                words: _blockWords(b),
                                tools: _blockTools(b),
                                child: _blockBody(b, 12.5),
                              ),
                            ),
                      ],
                    ),
                  ),
              ],
            ),
            _addBlocks(),
          ],
        ),
      );
    },
  );

  /// 故事的名字和想法:最大的一块。
  Widget _hero() => Container(
    padding: const EdgeInsets.fromLTRB(20, 13, 12, 15),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      gradient: LinearGradient(
        colors: [PennaColors.primaryBg, PennaColors.storyBg],
      ),
    ),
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
                  fontSize: 22,
                  height: 1.35,
                  fontWeight: FontWeight.w700,
                ),
                onChanged: board.setTitle,
              ),
            ),
            _polishIdea(),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: _Field(
            value: story.idea,
            boxed: false,
            hint: tr('一句话或一段故事'),
            style: const TextStyle(fontSize: 15.5, height: 1.65),
            onChanged: (v) => _set(story.copyWith(idea: v), 'idea'),
          ),
        ),
      ],
    ),
  );

  /// 主题、冲突、结局:白卡片,字按 [size]。冲突左边一道琥珀色。
  Widget _mainBlock(MangaBlock b, double size) {
    final lead = b.name == '冲突';
    return _Hover(
      key: ValueKey('block.${b.name}'),
      tools: _blockTools(b),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: PennaColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: PennaColors.border),
          ),
          foregroundDecoration: lead
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(color: PennaColors.amber, width: 4),
                  ),
                )
              : null,
          padding: EdgeInsets.fromLTRB(lead ? 18 : 14, 10, 12, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _headed(tr(b.name), _blockWords(b)),
              const SizedBox(height: 2),
              _blockBody(b, size, strong: lead),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _blockTools(MangaBlock b) => [
    _smallIcon(
      Icons.refresh,
      tr('让 Agent 写这一块'),
      widget.busy || !story.hasSeed
          ? null
          : () => _ask(mangaBlocksRequest([b.name], again: !b.isEmpty)),
    ),
    if (!(mangaBlockKind(b.name)?.fixed ?? false))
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
  ];

  /// 挑的词,跟在小标签后面;这种设定没有词可挑时是 null。
  Widget? _blockWords(MangaBlock b) {
    final options = mangaBlockKind(b.name)?.options ?? const <String>[];
    if (options.isEmpty && b.tags.isEmpty) return null;
    return _Words(
      name: tr(b.name),
      options: options,
      on: b.tags,
      style: const TextStyle(height: 1.3),
      onChanged: (tags) =>
          _set(story.withBlock(_blockNow(b).copyWith(tags: tags))),
    );
  }

  /// 一块设定的滑块或一段字。
  Widget _blockBody(MangaBlock b, double size, {bool strong = false}) {
    final kind = mangaBlockKind(b.name);
    final ends = kind?.ends ?? const <String>[];
    return ends.length == 2
        ? _LevelSlider(
            value: b.level,
            low: tr(ends[0]),
            high: tr(ends[1]),
            onChanged: (v) => _set(story.withBlock(b.copyWith(level: v))),
          )
        : _Field(
            value: b.text,
            boxed: false,
            hint: kind == null ? tr('写点什么') : tr(kind.hint),
            style: TextStyle(
              fontSize: size,
              fontWeight: strong && b.text.isNotEmpty ? FontWeight.w700 : null,
            ),
            onChanged: (v) =>
                _set(story.withBlock(b.copyWith(text: v)), 'block.${b.name}'),
          );
  }

  /// 挑词的菜单开着时这一块可能已经改过:拿最新的那份。
  MangaBlock _blockNow(MangaBlock b) =>
      story.blocks.where((x) => x.name == b.name).firstOrNull ?? b;

  /// 角色:一排中等的卡,最后一格是加号。
  Widget _cast(double width) {
    final cast = story.cast;
    void add() =>
        _set(story.copyWith(cast: [...cast, (name: '', role: '', want: '')]));
    if (cast.isEmpty) {
      return PennaCard(
        radius: 12,
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            _label(tr('角色')),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('还没有角色'),
                style: TextStyle(fontSize: 12.5, color: PennaColors.slate400),
              ),
            ),
            _quiet(tr('添加角色'), Icons.add, add),
          ],
        ),
      );
    }
    final columns = ((width - 54) / 280).floor().clamp(1, 4);
    return _grid(
      columns: columns,
      plus: _PlusTile(tip: tr('添加角色'), onTap: add),
      children: [
        for (final (i, c) in cast.indexed)
          _RoleCard(
            role: c,
            tint: _tintOf(i),
            onChanged: (r, what) => _set(
              story.copyWith(cast: [...cast.take(i), r, ...cast.skip(i + 1)]),
              'cast.$i.$what',
            ),
            onRemove: () => _set(
              story.copyWith(cast: [...cast.take(i), ...cast.skip(i + 1)]),
            ),
          ),
      ],
    );
  }

  /// 「加一块设定」:还没用上的积木写成一排小字,先露出几个。
  Widget _addBlocks() {
    final used = {for (final b in story.blocks) b.name};
    final left = [
      for (final k in mangaBlockKinds)
        if (!used.contains(k.name)) k.name,
    ];
    const first = 6;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final n in _moreBlocks ? left : left.take(first))
          _AddChip(
            label: tr(n),
            onTap: () => _set(story.withBlock(MangaBlock(n))),
          ),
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
            _set(
              story.withBlock(
                MangaBlock(n.length > 20 ? n.substring(0, 20) : n),
              ),
            );
          },
        ),
        if (left.length > first)
          _quiet(
            _moreBlocks ? tr('收起') : tr('更多'),
            _moreBlocks ? Icons.expand_less : Icons.expand_more,
            () => _look(() => _moreBlocks = !_moreBlocks),
          ),
      ],
    );
  }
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
    final style = TextStyle(fontSize: 11.5, color: PennaColors.slate500);
    return Row(
      children: [
        Text(widget.low, style: style),
        Expanded(
          child: Opacity(
            opacity: widget.value == null && _drag == null ? 0.45 : 1,
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 3,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 11),
              ),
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
        ),
        Text(widget.high, style: style),
      ],
    );
  }
}

/// 一个角色:名字最大,下面是身份、性格和想要什么。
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
    return _Hover(
      tools: [_smallIcon(Icons.close, tr('删除'), onRemove)],
      child: PennaCard(
        radius: 12,
        padding: const EdgeInsets.fromLTRB(13, 9, 12, 10),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              child: Text(
                name.trim().isEmpty ? '?' : name.trim().characters.first,
                style: const TextStyle(
                  fontSize: 18,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Field(
                    value: name,
                    boxed: false,
                    hint: tr('名字'),
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                    onChanged: (v) =>
                        onChanged((name: v, role: job, want: want), 'name'),
                  ),
                  _Field(
                    value: job,
                    boxed: false,
                    hint: tr('身份、和主角的关系'),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: PennaColors.slate500,
                    ),
                    onChanged: (v) =>
                        onChanged((name: name, role: v, want: want), 'role'),
                  ),
                  _Field(
                    value: want,
                    boxed: false,
                    hint: tr('性格、想要什么'),
                    style: const TextStyle(fontSize: 12.5, height: 1.4),
                    onChanged: (v) =>
                        onChanged((name: name, role: job, want: v), 'want'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

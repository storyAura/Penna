part of 'chat_message_view.dart';

// 一条回复一次写好几页成稿时的收纳盒(2026-12-26 用户选的样式 B「小方格」):一页一个小格,
// 点一格在格子下面看内容;下面是进度条和大约几点写完,写完有「系列出图」。

/// 还没写到的格子最多先画出来这么多个,免得一上来就是一长条空格子。
const _maxSlots = 40;

extension _DraftCards on ChatMessageView {
  /// 回复里的新成稿:只有一份时一张卡片,好几页的收进一个盒子。[prose] 是这条回复说的话。
  List<Widget> _draftCards(
    List<AgentDraft> drafts,
    String prose, {
    required bool first,
  }) {
    if (drafts.isEmpty) return const [];
    final total = plannedPages(drafts, ask: ask, prose: prose);
    final Widget card;
    if (drafts.length > 1 || streaming && total != null) {
      card = _DraftBox(
        drafts: drafts,
        writing: streaming,
        since: message.time,
        took: message.took,
        total: total,
        statusOf: draftStatus,
        onAdopt: onAdoptDraft,
        onAdoptAll: onAdoptDrafts,
        onGenerate: onGenerate,
        onGenerateAll: onGenerateDrafts,
      );
    } else {
      final draft = drafts.single;
      card = _DraftCard(
        draft: draft,
        writing: streaming,
        status: draftStatus(draft.text),
        onAdopt: () => onAdoptDraft(draft),
        onGenerate: onGenerate == null
            ? null
            : () => onGenerate!(stripSectionLabels(draft.text)),
      );
    }
    return [
      if (!first) const SizedBox(height: 10),
      // 带上键:写着写着前面多出、少掉一块时,盒子记着的进度和点开的那格不丢。
      PopIn(key: const ValueKey('drafts'), child: card),
    ];
  }
}

class _DraftBox extends StatefulWidget {
  const _DraftBox({
    required this.drafts,
    required this.writing,
    required this.since,
    required this.took,
    required this.total,
    required this.statusOf,
    required this.onAdopt,
    this.onAdoptAll,
    this.onGenerate,
    this.onGenerateAll,
  });

  final List<AgentDraft> drafts;
  final bool writing;

  /// 这条回复什么时候开始的、写完用了多久。
  final DateTime since;
  final Duration? took;

  /// 打算写几页(见 [plannedPages]);看不出来是 null。
  final int? total;
  final DraftStatus Function(String text) statusOf;
  final ValueChanged<AgentDraft> onAdopt;
  final ValueChanged<List<AgentDraft>>? onAdoptAll;
  final void Function(String? prompt)? onGenerate;
  final ValueChanged<List<AgentDraft>>? onGenerateAll;

  @override
  State<_DraftBox> createState() => _DraftBoxState();
}

class _DraftBoxState extends State<_DraftBox>
    with AutomaticKeepAliveClientMixin {
  final _pace = WritePace();
  bool _open = true;

  /// 点开的那一格;[_shown] 是下面那块里画的(收起的动画里还要用)。
  int? _picked;
  int _shown = 0;

  /// 写着时滚出去也留着:记着的快慢丢了就得重估。
  @override
  bool get wantKeepAlive => widget.writing;

  List<AgentDraft> get _drafts => widget.drafts;
  int get _done => _drafts.where((d) => d.complete).length;

  @override
  void initState() {
    super.initState();
    _see();
  }

  @override
  void didUpdateWidget(_DraftBox old) {
    super.didUpdateWidget(old);
    _see();
    if (old.writing != widget.writing) updateKeepAlive();
  }

  void _see() {
    if (widget.writing) {
      _pace.see(_done, DateTime.now(), since: widget.since);
    }
  }

  /// 第 [i] 份是第几页:标签上写了页码就用它,「新系列」「新」按先后数。
  int _number(int i) => int.tryParse(_drafts[i].page ?? '') ?? i + 1;

  void _pick(int i) => setState(() {
    _picked = _picked == i ? null : i;
    _shown = i;
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final total = widget.total;
    final series = _drafts.map((d) => d.series).nonNulls.firstOrNull ?? '';
    final count = widget.writing && total != null ? total : _drafts.length;
    final now = widget.writing && !_drafts.last.complete
        ? tr('正在写第 {0} 页', [_number(_drafts.length - 1)])
        : null;
    return AnimatedContainer(
      duration: Motion.base,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.writing
              ? PennaColors.primaryBorder
              : PennaColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(
            [if (series.isNotEmpty) series, ?now].join(' · '),
            tr('{0} 页新成稿', [count]),
          ),
          Fold(
            open: _open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _grid(),
                Fold(
                  open: _picked != null,
                  // 换看另一格时高度跟着滑过去。
                  child: AnimatedSize(
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.expand,
                    alignment: Alignment.topCenter,
                    child: _panel(_shown.clamp(0, _drafts.length - 1)),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: PennaColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
            child: widget.writing ? _Ticking(builder: _progress) : _finished(),
          ),
        ],
      ),
    );
  }

  Widget _head(String title, String rest) => InkWell(
    onTap: () => setState(() => _open = !_open),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (title.isNotEmpty) ...[
                    TextSpan(
                      text: title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: widget.writing ? '  /  ' : '  ·  ',
                      style: TextStyle(color: PennaColors.slate400),
                    ),
                  ],
                  TextSpan(
                    text: rest,
                    style: TextStyle(color: PennaColors.slate500),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _open ? tr('收起') : tr('展开'),
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
          AnimatedRotation(
            turns: _open ? 0 : 0.5,
            duration: Motion.of(context, Motion.base),
            child: Icon(
              Icons.expand_less,
              size: 18,
              color: PennaColors.slate500,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _grid() {
    final total = widget.writing ? widget.total ?? 0 : 0;
    final slots = [
      _drafts.length,
      total < _maxSlots ? total : _maxSlots,
    ].reduce((a, b) => a > b ? a : b);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 13),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 92,
        mainAxisExtent: 58,
        mainAxisSpacing: 7,
        crossAxisSpacing: 7,
      ),
      itemCount: slots,
      itemBuilder: (context, i) => i < _drafts.length
          ? _tile(i)
          : CustomPaint(
              painter: _DashedTile(PennaColors.border),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 7, 8, 7),
                child: Text(
                  '${_number(_drafts.length - 1) + i - _drafts.length + 1}',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    color: PennaColors.slate400,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _tile(int i) {
    final d = _drafts[i];
    final writing = widget.writing && !d.complete;
    final picked = _picked == i;
    final (icon, color) = switch (writing || !d.complete
        ? null
        : widget.statusOf(d.text)) {
      DraftStatus.applied => (Icons.check, PennaColors.accent),
      DraftStatus.pending => (Icons.hourglass_empty, PennaColors.slate400),
      _ when !writing && !d.complete => (
        Icons.error_outline,
        PennaColors.diffDelText,
      ),
      _ => (null, null),
    };
    return Material(
      color: writing ? PennaColors.primaryBg : PennaColors.slate50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: picked || writing ? PennaColors.primary : PennaColors.border,
          width: picked ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _pick(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 6, 7, 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_number(i)}',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: writing ? PennaColors.primary : null,
                      ),
                    ),
                  ),
                  if (icon != null) Icon(icon, size: 13, color: color),
                ],
              ),
              Expanded(
                child: Text(
                  _nameOf(d),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.25,
                    color: PennaColors.slate500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 没起页名的写第一段的开头。
  String _nameOf(AgentDraft d) =>
      d.name ?? d.sections.map((s) => s.text.trim()).firstOrNull ?? '';

  Widget _panel(int i) {
    final d = _drafts[i];
    final writing = widget.writing && !d.complete;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 13),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 12),
      decoration: BoxDecoration(
        color: PennaColors.slate50,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    '${_number(i)}',
                    if (d.name case final name? when name.isNotEmpty) name,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _DraftButtons(
                draft: d,
                writing: writing,
                status: widget.statusOf(d.text),
                onAdopt: () => widget.onAdopt(d),
                onGenerate: widget.onGenerate == null
                    ? null
                    : () => widget.onGenerate!(stripSectionLabels(d.text)),
              ),
            ],
          ),
          for (final s in d.sections) ...[
            const SizedBox(height: 8),
            _SectionBox(section: s),
          ],
        ],
      ),
    );
  }

  TextStyle get _grey => TextStyle(fontSize: 12, color: PennaColors.slate500);

  /// 正在写:第几页 / 几页、大约还要多久、几点写完,和一条进度条。
  Widget _progress(BuildContext context) {
    final total = widget.total;
    final now = DateTime.now();
    final left = total == null ? null : _pace.left(total, now);
    // 正在写的那页也算一点:按已经写了多少字对着前面几页的平均数。
    var part = 0.0;
    if (_done > 0 && !_drafts.last.complete) {
      final mean = _drafts.take(_done).fold(0, (n, d) => n + d.text.length);
      part = (_drafts.last.text.length * _done / (mean == 0 ? 1 : mean)).clamp(
        0.0,
        0.9,
      );
    }
    final spent = now.difference(widget.since);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              total == null
                  ? tr('已写完 {0} 页', [_done])
                  : tr('{0} / {1} 页', [_done, total]),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                left == null
                    ? ''
                    : tr('约 {0}后写完 · {1}', [
                        elapsedLabel(_round(left)),
                        _clock(now.add(left)).substring(0, 5),
                      ]),
                textAlign: TextAlign.end,
                // 窄的副聊天里折成两行,几点写完不能截掉。
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _grey,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween(end: total == null ? 0 : (_done + part) / total),
          duration: Motion.of(context, Motion.sheet),
          curve: Motion.swift,
          builder: (_, v, _) => LinearProgressIndicator(
            // 不知道一共几页:来回走的那种,只说明还在写。
            value: total == null ? null : v,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            color: PennaColors.primary,
            backgroundColor: PennaColors.slate100,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('已用 {0}', [
                  elapsedLabel(spent.isNegative ? Duration.zero : spent),
                ]),
                style: _grey,
              ),
            ),
            if (widget.onGenerateAll != null) _seriesButton(null),
          ],
        ),
      ],
    );
  }

  Widget _finished() {
    final whole = [
      for (final d in _drafts)
        if (d.complete) d,
    ];
    final ready = [
      for (final d in whole)
        if (widget.statusOf(d.text) == DraftStatus.ready) d,
    ];
    // 窄的副聊天里放不下时按钮折到下一行。
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(
          [
            tr('{0} 页', [whole.length]),
            if (widget.took case final took?)
              tr('用了 {0}', [elapsedLabel(took)]),
          ].join(' · '),
          style: _grey,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (ready.isNotEmpty && widget.onAdoptAll != null)
              PennaButton(
                label: tr('全部放到成稿'),
                icon: Icons.keyboard_double_arrow_left,
                borderColor: PennaColors.border,
                onPressed: () => widget.onAdoptAll!(ready),
              ),
            if (widget.onGenerateAll != null)
              _seriesButton(
                whole.isEmpty ? null : () => widget.onGenerateAll!(whole),
              ),
          ],
        ),
      ],
    );
  }

  Widget _seriesButton(VoidCallback? run) => PennaButton(
    label: tr('系列出图'),
    icon: Icons.burst_mode_outlined,
    tooltip: tr('这几页按顺序出图'),
    background: PennaColors.primary,
    foreground: Colors.white,
    onPressed: run,
  );
}

/// 半分钟以上的按 5 秒进位:一秒一跳的估数看着乱。
Duration _round(Duration d) =>
    d.inSeconds <= 30 ? d : Duration(seconds: (d.inSeconds / 5).round() * 5);

/// 还没写到的那一格:虚线框。
class _DashedTile extends CustomPainter {
  _DashedTile(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(9),
        ).deflate(0.5),
      );
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedTile old) => old.color != color;
}

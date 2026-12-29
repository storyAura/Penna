part of 'layout_page.dart';

/// 左边一栏:顶上一直是交出去的 JSON(不跟着滚),下面是整体描述和各块。
/// 各块像 PS 的图层面板:从上到下就是从前到后(序号 1 在最前),默认折叠成一行,
/// 按住把手上下拖换前后,点箭头展开改内容。
class _Properties extends StatelessWidget {
  const _Properties({
    required this.board,
    required this.config,
    required this.store,
    required this.dict,
    required this.onSwap,
    required this.onDrop,
    required this.onDiscuss,
    required this.onToDraft,
    required this.cardKey,
    required this.fieldFocus,
    required this.isOpen,
    required this.onToggle,
    required this.onMove,
    required this.onDelete,
  });

  final LayoutBoard board;

  /// 质量词存在设置里(所有布局共用)。
  final ConfigService config;

  /// 角色库:「我的」和内置的,填角色卡用。
  final CharacterStore? store;
  final CharacterDict? dict;

  /// 换角色:本系列每一页一起换(见 `StudioLayoutCast.swapCharacter`)。
  final void Function(String from, String to, String card) onSwap;

  /// 去掉几张角色卡,同样每一页一起(见 `StudioLayoutCast.dropCharacters`)。
  final ValueChanged<Set<String>> onDrop;

  /// 带着第几块去右边的对话里改。
  final ValueChanged<int> onDiscuss;
  final VoidCallback onToDraft;

  /// 第几块的卡片和它正文输入框的焦点:画布上点框、双击框时用。
  final GlobalKey Function(int) cardKey;
  final FocusNode Function(int) fieldFocus;

  /// 第几块展开着;点箭头切换。
  final bool Function(int) isOpen;
  final ValueChanged<int> onToggle;

  /// 拖着换前后:从第几个挪到第几个(按挪走之后的列表数)。
  final void Function(int from, int to) onMove;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    final count = board.layout.boxes.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          // 质量词改了 JSON 也跟着变。
          child: ListenableBuilder(
            listenable: config,
            builder: (context, _) =>
                _JsonCard(board: board, config: config, onToDraft: onToDraft),
          ),
        ),
        Expanded(
          // 外层不用 ListView:它不建看不见的卡片,画布上点了框就滚不过去。
          child: SmoothScroller(
            builder: (controller) => SingleChildScrollView(
              controller: controller,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SummaryCard(
                    board: board,
                    config: config,
                    store: store,
                    dict: dict,
                    onSwap: onSwap,
                    onDrop: onDrop,
                  ),
                  if (count > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
                      child: Text(
                        tr('图层'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ),
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: count,
                    // 给的落点已经按挪走之后的列表算好。
                    onReorderItem: onMove,
                    itemBuilder: (context, i) => Padding(
                      key: cardKey(i),
                      padding: const EdgeInsets.only(top: 8),
                      child: _BoxCard(
                        board: board,
                        index: i,
                        open: isOpen(i),
                        focus: fieldFocus(i),
                        onToggle: () => onToggle(i),
                        onDiscuss: () => onDiscuss(i),
                        onDelete: () => onDelete(i),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 一格右上角的小图标按钮。
Widget _fieldAction(IconData icon, String tip, VoidCallback? onTap) => Tooltip(
  message: tip,
  child: InkWell(
    borderRadius: BorderRadius.circular(4),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Icon(
        icon,
        size: 14,
        color: onTap == null ? PennaColors.border : PennaColors.slate500,
      ),
    ),
  ),
);

/// 描述里能插的变量:一个角色一个小按钮;卡分了部件的,点开挑是哪一件。
Map<String, List<String>> _castVars(Layout l) => {
  for (final MapEntry(key: name, value: card) in l.cast.entries)
    name: [
      if (card.contains('【'))
        for (final p in castPieces(name, card)) p.variable,
    ],
};

/// 复制这一格的内容;空着时点不动。描述里的角色变量由调用的地方先换成角色卡的内容
/// (2026-12-30 用户要求:粘到别处要能直接用)。
Widget _copyAction(BuildContext context, String text) => _fieldAction(
  Icons.copy,
  tr('复制'),
  text.trim().isEmpty ? null : () => copyWithToast(context, text, tr('已复制')),
);

/// 展开着朝上、收着朝下的小箭头,换的时候转过去。
Widget _chevron(BuildContext context, bool open, {Color? color}) =>
    AnimatedRotation(
      turns: open ? 0.5 : 0,
      duration: Motion.of(context, Motion.base),
      curve: Motion.expand,
      child: Icon(Icons.expand_more, size: 16, color: color),
    );

class _SummaryCard extends StatefulWidget {
  const _SummaryCard({
    required this.board,
    required this.config,
    required this.store,
    required this.dict,
    required this.onSwap,
    required this.onDrop,
  });

  final LayoutBoard board;
  final ConfigService config;
  final CharacterStore? store;
  final CharacterDict? dict;
  final void Function(String from, String to, String card) onSwap;
  final ValueChanged<Set<String>> onDrop;

  @override
  State<_SummaryCard> createState() => _SummaryCardState();
}

class _SummaryCardState extends State<_SummaryCard> {
  /// 几格都跟着内容长高(太长的先只露几行),整块也能收起来。
  bool _open = true;

  LayoutBoard get board => widget.board;
  ConfigService get config => widget.config;

  @override
  Widget build(BuildContext context) => PennaCard(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('整体'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Tooltip(
                  message: _open ? tr('收起') : tr('展开'),
                  child: _chevron(context, _open, color: PennaColors.slate500),
                ),
              ],
            ),
          ),
        ),
        Fold(open: _open, child: _fields(context)),
      ],
    ),
  );

  Widget _fields(BuildContext context) {
    final l = board.layout;
    final r = board.revision;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PennaField(
            label: tr('质量词'),
            value: config.config.layoutQuality,
            minLines: 1,
            maxLines: null,
            action: _copyAction(context, config.config.layoutQuality),
            onChanged: (v) =>
                config.update(config.config.copyWith(layoutQuality: v)),
          ),
          const SizedBox(height: 10),
          PennaField(
            key: ValueKey('style-$r'),
            label: tr('画风'),
            value: l.style,
            minLines: 2,
            maxLines: null,
            action: _copyAction(context, l.style),
            hint: tr('画法、线条、上色、配色'),
            onChanged: (v) => board.setSummary(style: v),
          ),
          const SizedBox(height: 10),
          _CastCards(
            // 上下几格换 key 重建时它留着,正在改的角色卡不会突然收起来。
            key: const ValueKey('cast'),
            board: board,
            store: widget.store,
            dict: widget.dict,
            onSwap: widget.onSwap,
            onDrop: widget.onDrop,
          ),
          const SizedBox(height: 10),
          PennaField(
            key: ValueKey('caption-$r'),
            label: tr('整体描述'),
            value: l.caption,
            minLines: 3,
            maxLines: null,
            vars: _castVars(l),
            action: _copyAction(context, fillCast(l.caption, l.cast)),
            hint: tr('画面整体的场景'),
            onChanged: (v) => board.setSummary(caption: v),
          ),
          const SizedBox(height: 10),
          PennaField(
            key: ValueKey('meta-$r'),
            label: tr('类型'),
            value: l.meta,
            hint: 'poster, illustration',
            onChanged: (v) => board.setSummary(meta: v),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in layoutCanvases)
                PennaChip(
                  label: c,
                  selected: l.canvas == c,
                  onTap: () => board.setSummary(canvas: c),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 图层面板里的一块:折叠时是一行(把手、序号、名字、前中后景、操作),
/// 展开后才是类别、前中后景、名字和描述这些输入。
class _BoxCard extends StatelessWidget {
  const _BoxCard({
    required this.board,
    required this.index,
    required this.open,
    required this.focus,
    required this.onToggle,
    required this.onDiscuss,
    required this.onDelete,
  });

  final LayoutBoard board;
  final int index;
  final bool open;

  /// 正文输入框的焦点:文字块是「文字内容」,别的是「这一块的描述」。
  final FocusNode focus;
  final VoidCallback onToggle;
  final VoidCallback onDiscuss;
  final VoidCallback onDelete;

  /// 输入框里改的是这一块最新的样子,不是画这张卡片时的。
  void _edit(LayoutBox Function(LayoutBox) change) =>
      board.updateBox(index, change(board.layout.boxes[index]));

  Widget _icon(
    IconData icon,
    String tip,
    VoidCallback? onPressed, {
    bool on = false,
    Widget? child,
  }) => IconButton(
    tooltip: tip,
    iconSize: 16,
    padding: EdgeInsets.zero,
    // 一行六个:比默认的窄一点,给名字留地方。
    constraints: const BoxConstraints.tightFor(width: 26, height: 30),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    color: on ? PennaColors.primary : null,
    icon: child ?? Icon(icon),
    onPressed: onPressed,
  );

  /// 折叠时那一行。[shown] 为假时这一块在画布上屏蔽着:名字变淡,眼睛是闭着的;
  /// 不写进提示词的再加一道删除线。
  Widget _header(BuildContext context, LayoutBox b, Color color, bool shown) =>
      Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Tooltip(
                message: tr('拖动换前后'),
                child: Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: PennaColors.slate400,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: color,
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.name.trim().isEmpty
                      ? layoutLabelName(b.label)
                      : b.name.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: shown && !b.muted ? null : PennaColors.slate400,
                    decoration: b.muted ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  layoutLayerName(b.layer),
                  style: TextStyle(fontSize: 11, color: PennaColors.slate500),
                ),
              ],
            ),
          ),
          // 转到镜头外的块在画布上本来就看不见,眼睛闭着、点不动。
          _icon(
            shown ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            b.offscreen
                ? tr('在镜头外')
                : shown
                ? tr('在画布上屏蔽')
                : tr('在画布上显示'),
            b.offscreen ? null : () => board.setHidden(index, shown),
          ),
          _icon(
            b.muted
                ? Icons.speaker_notes_off_outlined
                : Icons.speaker_notes_outlined,
            b.muted ? tr('写进提示词') : tr('不写进提示词'),
            () => board.setMuted(index, !b.muted),
            on: b.muted,
          ),
          _icon(
            b.locked ? Icons.lock : Icons.lock_open_outlined,
            b.locked ? tr('解锁') : tr('锁定(画布上拖不动)'),
            () => board.setLocked(index, !b.locked),
            on: b.locked,
          ),
          _icon(
            Icons.expand_more,
            open ? tr('收起') : tr('展开'),
            onToggle,
            child: _chevron(context, open),
          ),
          _icon(Icons.chat_bubble_outline, tr('讨论'), onDiscuss),
          _icon(Icons.close, tr('删除'), onDelete),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final b = board.layout.boxes[index];
    final r = board.revision;
    final selected = board.selected == index;
    final color = layoutBoxColor(index);
    return GestureDetector(
      onTap: () => board.select(index),
      child: PennaCard(
        padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
        borderColor: selected ? color : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, b, color, board.shown(index)),
            Fold(
              open: open,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                child: _details(context, b, r),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 换形状(记一笔操作);框不动,交出去的还是这个方框。
  void _setShape(LayoutBox b, LayoutShape? shape) {
    board.mark(tr('调整「{0}」的形状', [boxName(b, index)]));
    _edit((b) => b.copyWith(shape: () => shape));
  }

  /// 方框 / 椭圆 / 多边形;多边形再调顶点数(换成那么多边的正多边形)。
  Widget _shapeRow(LayoutBox b) {
    final s = b.shape;
    final n = s?.points.length ?? 0;
    return Row(
      children: [
        PennaChip(
          label: tr('方框'),
          selected: s == null,
          onTap: () => _setShape(b, null),
        ),
        const SizedBox(width: 4),
        PennaChip(
          label: tr('椭圆'),
          selected: s?.isEllipse ?? false,
          onTap: () => _setShape(b, const LayoutShape.ellipse()),
        ),
        const SizedBox(width: 4),
        PennaChip(
          label: tr('多边形'),
          selected: n > 0,
          onTap: n > 0 ? () {} : () => _setShape(b, LayoutShape.regular(5)),
        ),
        if (n > 0) ...[
          _icon(Icons.remove, tr('少一个顶点'), () {
            if (n > minShapePoints) _setShape(b, LayoutShape.regular(n - 1));
          }),
          Text('$n', style: const TextStyle(fontSize: 12)),
          _icon(Icons.add, tr('多一个顶点'), () {
            if (n < maxShapePoints) _setShape(b, LayoutShape.regular(n + 1));
          }),
        ],
      ],
    );
  }

  /// 展开后的那些输入。
  Widget _details(BuildContext context, LayoutBox b, int r) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          for (final label in layoutLabels) ...[
            PennaChip(
              label: layoutLabelName(label),
              selected: b.label == label,
              onTap: () => _edit((b) => b.copyWith(label: label)),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final layer in layoutLayers.reversed) ...[
            PennaChip(
              label: layoutLayerName(layer),
              selected: b.layer == layer,
              onTap: () => _edit((b) => b.copyWith(layer: layer)),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      const SizedBox(height: 6),
      _shapeRow(b),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          'x ${b.left}  y ${b.top}  ·  ${b.width}×${b.height}',
          style: TextStyle(fontSize: 11, color: PennaColors.slate500),
        ),
      ),
      PennaField(
        key: ValueKey('name-$r-$index'),
        label: tr('名字'),
        value: b.name,
        hint: tr('例如 主角、标题、背景山'),
        onChanged: (v) => _edit((b) => b.copyWith(name: v)),
      ),
      const SizedBox(height: 8),
      if (b.label == 'text') ...[
        PennaField(
          key: ValueKey('text-$r-$index'),
          label: tr('文字内容'),
          value: b.text,
          focusNode: focus,
          onChanged: (v) => _edit((b) => b.copyWith(text: v)),
        ),
        const SizedBox(height: 8),
      ],
      PennaField(
        key: ValueKey('box-$r-$index'),
        label: tr('这一块的描述'),
        value: b.caption,
        minLines: 3,
        maxLines: null,
        vars: _castVars(board.layout),
        action: _copyAction(context, fillCast(b.caption, board.layout.cast)),
        focusNode: b.label == 'text' ? null : focus,
        onChanged: (v) => _edit((b) => b.copyWith(caption: v)),
      ),
    ],
  );
}

/// 顶上 JSON 卡片里那段 JSON 最多这么高。
const _jsonMaxHeight = 240.0;

class _JsonCard extends StatelessWidget {
  const _JsonCard({
    required this.board,
    required this.config,
    required this.onToDraft,
  });

  final LayoutBoard board;

  /// 框的坐标怎么写存在设置里(所有布局共用)。
  final ConfigService config;
  final VoidCallback onToDraft;

  /// 把剪贴板里的一份布局 JSON 换到画板上(别处写好的、带名字的都行)。
  Future<void> _paste(BuildContext context) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!context.mounted) return;
    final ok = text.trim().isNotEmpty && board.apply(text);
    showToast(context, ok ? tr('已导入') : tr('剪贴板里没有布局 JSON'), warn: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final json = board.json;
    return PennaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              PennaButton(
                label: tr('复制'),
                icon: Icons.copy,
                onPressed: () => copyWithToast(context, json, tr('已复制')),
              ),
              PennaButton(
                label: tr('导入'),
                icon: Icons.content_paste,
                tooltip: tr('从剪贴板导入布局 JSON'),
                onPressed: () => _paste(context),
              ),
              PennaButton(
                label: tr('放到成稿'),
                icon: Icons.south_west,
                onPressed: onToDraft,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('框的坐标'),
                  style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
                ),
              ),
              Tooltip(
                message: tr('像素:从画布中心量,MOSS-Image 的写法\n比例:左上角 0,右下角 1000'),
                child: SegmentSwitch(
                  dense: true,
                  items: [(false, tr('像素')), (true, tr('比例'))],
                  selected: config.config.layoutRatio,
                  onChanged: (v) =>
                      config.update(config.config.copyWith(layoutRatio: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 一直在顶上:JSON 长了在自己的框里滚,不把下面各块挤没。
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _jsonMaxHeight),
            child: SingleChildScrollView(
              // 自己出的 JSON 一定读得出功能区。
              child: LayoutJsonView(
                text: json,
                regions: layoutJsonRegions(json)!,
                boxes: [
                  for (final (i, b) in board.layout.boxes.indexed)
                    if (!b.skipped) (index: i, name: b.name),
                ],
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 11.5,
                  height: 1.45,
                  color: PennaColors.slate700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

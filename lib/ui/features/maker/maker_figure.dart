import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../studio/design_card.dart';
import 'maker_board.dart';
import 'maker_doll.dart';
import 'maker_doll_paint.dart';

/// 人旁边的名牌,从上到下:手臂上面几块、手臂下面几块。
const _left = (
  ['base', 'hat', 'hair', 'gloves'],
  ['outer', 'inner', 'waist', 'bottom'],
);
const _right = (
  ['scene', 'eyes', 'face', 'neck'],
  ['hold', 'back', 'legs', 'shoes'],
);

/// 一次换好几格时的先后。
const _order = [
  'eyes',
  'face',
  'hair',
  'legs',
  'inner',
  'bottom',
  'waist',
  'shoes',
  'gloves',
  'outer',
  'neck',
  'back',
  'hat',
  'hold',
];

/// 中间的方块人(2026-12-24 换成用户出的素材):颜色、款式跟着选的词变,换上时弹一下;
/// 点身上哪一块、或点旁边的名牌,就打开那一格。
class MakerFigure extends StatefulWidget {
  const MakerFigure({super.key, required this.board});

  final MakerBoard board;

  @override
  State<MakerFigure> createState() => _MakerFigureState();
}

class _MakerFigureState extends State<MakerFigure>
    with SingleTickerProviderStateMixin {
  String? _hover;

  /// 图都备好了的小人;正在换上的那几格。
  Doll? _doll;
  DollChange? _change;
  late final _time = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s.isCompleted && mounted) setState(() => _change = null);
    });

  /// 眼前画的是哪个角色、照哪些词搭的。
  String? _id;
  Map<String, MakerPick>? _picks;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dress(again: true);
  }

  @override
  void didUpdateWidget(MakerFigure old) {
    super.didUpdateWidget(old);
    _dress();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  /// 换成眼前搭的样子:图先备好,再换上。[again] 是换了配色,没换衣服也重搭。
  Future<void> _dress({bool again = false}) async {
    final design = widget.board.design;
    if (!again && identical(design.picks, _picks)) return;
    _picks = design.picks;
    final images = DollImages.shared;
    final next = Doll(design, await images.arts());
    await images.ready(next);
    if (!mounted || !identical(_picks, design.picks)) return;
    final before = _doll, same = _id == design.id;
    final parts = before == null || !same
        ? const <String>[]
        : [
            // 从里往外、从下往上穿。
            for (final id in _order)
              if (before.looks[id] != next.looks[id]) id,
          ];
    final time = Motion.of(context, dollTime(parts.length));
    setState(() {
      _doll = next;
      _id = design.id;
      _change = parts.isEmpty || time == Duration.zero
          ? null
          : (before: before!, parts: parts);
    });
    if (_change != null) {
      _time
        ..duration = time
        ..forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final board = widget.board;
      final view = DollView(_doll ?? Doll.none, box.biggest);
      final armTop = view.y(dollArm.$1), armLow = view.y(dollArm.$2);
      final wide = (box.maxWidth / 2 - view.unit * 32).clamp(88.0, 190.0);
      Widget column(
        List<String> ids, {
        required bool right,
        required double top,
        required double bottom,
      }) => Positioned(
        left: right ? null : 0,
        right: right ? 0 : null,
        top: top,
        height: bottom - top,
        width: wide,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            for (final id in ids)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide),
                    child: _tag(makerPartById[id]!, right),
                  ),
                ),
              ),
          ],
        ),
      );
      return Stack(
        children: [
          Positioned.fill(
            child: MouseRegion(
              cursor: _hover == null
                  ? MouseCursor.defer
                  : SystemMouseCursors.click,
              onHover: (e) => _over(view.hit(e.localPosition)),
              onExit: (_) => _over(null),
              child: GestureDetector(
                onTapUp: (e) {
                  final part = view.hit(e.localPosition);
                  if (part != null) board.openPart(part);
                },
                child: CustomPaint(
                  painter: DollPainter(
                    view,
                    open: board.showing ? null : board.part.id,
                    hover: _hover,
                    change: _change,
                    time: _time,
                  ),
                ),
              ),
            ),
          ),
          column(_left.$1, right: false, top: 0, bottom: armTop - 6),
          column(_right.$1, right: true, top: 0, bottom: armTop - 6),
          column(
            _left.$2,
            right: false,
            top: armLow + 6,
            bottom: box.maxHeight,
          ),
          column(
            _right.$2,
            right: true,
            top: armLow + 6,
            bottom: box.maxHeight,
          ),
        ],
      );
    },
  );

  void _over(String? part) {
    if (part != _hover) setState(() => _hover = part);
  }

  Widget _tag(MakerPart part, bool right) {
    final board = widget.board, picks = board.design.picks;
    final text = partSummary(part, picks);
    final on = board.part.id == part.id && !board.showing;
    final colors = [
      for (final d in part.dims)
        if (d.swatch) ?makerHex(picks[d.id]?.hex),
    ];
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _over(part.id),
      onExit: (_) => _over(null),
      child: GestureDetector(
        onTap: () => board.openPart(part.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: on
                ? PennaColors.primaryBg
                : _hover == part.id
                ? PennaColors.slate100
                // 窄的时候会压在小人手里的东西上,垫一层底色才看得清。
                : PennaColors.bg.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: right
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                tr(part.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: text.isEmpty ? 12.5 : 11,
                  height: 1.3,
                  color: on ? PennaColors.primary : PennaColors.slate400,
                ),
              ),
              if (text.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in colors)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: MakerDot(color: c, size: 10),
                      ),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: PennaColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

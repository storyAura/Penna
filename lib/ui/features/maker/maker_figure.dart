import 'dart:math' as math;

import 'package:flutter/gestures.dart';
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
  ['base', 'hat', 'hair', 'gloves', 'outer'],
  ['inner', 'dress', 'waist', 'bottom'],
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
  'dress',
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
/// 点身上哪一块、或点旁边的名牌,就打开那一格;饰品能直接拖着挪,选中的滚轮放大缩小。
class MakerFigure extends StatefulWidget {
  const MakerFigure({super.key, required this.board});

  final MakerBoard board;

  @override
  State<MakerFigure> createState() => _MakerFigureState();
}

class _MakerFigureState extends State<MakerFigure>
    with SingleTickerProviderStateMixin {
  /// 鼠标底下的那一格,或那一件饰品。
  String? _hover;

  /// 正拖着的一件;成对的拖左边那只时横着反过来算,摆了姿势的先转回去。
  ({DollPiece piece, double side})? _drag;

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
  Map<String, MakerFit>? _fits;

  /// 正在选哪一格;挡着它、画成半透明的那几件(恢复时还要慢慢变回来,留着上一次的)。
  String? _open, _measured;
  Set<String> _faded = const {};
  bool _peek = false;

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
    final board = widget.board, design = board.design;
    final open = board.showing ? null : board.part.id;
    bool same() =>
        identical(design.picks, _picks) &&
        identical(design.fits, _fits) &&
        open == _open;
    if (!again && same()) return;
    _picks = design.picks;
    _fits = design.fits;
    _open = open;
    final images = DollImages.shared;
    final arts = await images.arts(), poses = await images.poses();
    // 拖着饰品走时不重新量谁挡着谁,免得一会儿淡一会儿不淡。
    final still = _drag != null && _measured == open;
    var next = Doll(design, arts, poses: poses, whole: open);
    await images.ready(next);
    if (!mounted || !same()) return;
    final faded = open == null || still ? _faded : DollView.covers(next, open);
    final peek = still ? _peek : open != null && faded.isNotEmpty;
    if (!peek) next = Doll(design, arts, poses: poses);
    final before = _doll;
    final parts = before == null || _id != design.id
        ? const <String>[]
        : [
            // 从里往外、从下往上穿。
            for (final part in _order)
              for (final id in {...before.looks.keys, ...next.looks.keys})
                if (id.split('.').first == part &&
                    before.looks[id] != next.looks[id])
                  id,
            // 换姿势、转视线:人轻轻一跳。
            if (before.stance != next.stance) 'scene',
          ];
    final time = Motion.of(context, dollTime(parts.length));
    setState(() {
      _doll = next;
      _peek = peek;
      _measured = open;
      if (peek) _faded = faded;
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
      final view = DollView(_doll ?? Doll.none, box.biggest, faded: _faded);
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
                  : partOfDim(_hover!) != null
                  ? SystemMouseCursors.move
                  : SystemMouseCursors.click,
              onHover: (e) {
                final on = view.at(e.localPosition);
                _over(on?.item ?? on?.part);
              },
              onExit: (_) => _over(null),
              child: Listener(
                onPointerSignal: (e) => _wheel(e, view),
                child: GestureDetector(
                  dragStartBehavior: DragStartBehavior.down,
                  onTapUp: (e) {
                    final on = view.at(e.localPosition);
                    if (on != null) board.openPart(on.part, item: on.item);
                  },
                  onPanStart: (e) => _grab(e.localPosition, view),
                  onPanUpdate: (e) => _pull(e.delta / view.unit),
                  onPanEnd: (_) => _drag = null,
                  onPanCancel: () => _drag = null,
                  child: TweenAnimationBuilder(
                    tween: Tween(end: _peek ? 1.0 : 0.0),
                    duration: Motion.of(context, Motion.base),
                    builder: (_, veil, _) => CustomPaint(
                      size: Size.infinite,
                      painter: DollPainter(
                        view,
                        open: board.showing
                            ? null
                            : board.item ?? board.part.id,
                        hover: _hover,
                        change: _change,
                        time: _time,
                        veil: veil,
                      ),
                    ),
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

  void _grab(Offset at, DollView view) {
    final on = view.at(at), item = on?.item;
    if (item == null) return;
    widget.board.openPart(on!.part, item: item);
    final other = at.dx < view.mid && on.art!.near != null;
    _drag = (piece: on, side: other ? -1 : 1);
  }

  void _pull(Offset by) {
    if (_drag == null) return;
    final (:piece, :side) = _drag!;
    final item = piece.item!, f = widget.board.design.fitOf(item);
    final way = piece.still(by) - piece.still(Offset.zero);
    widget.board.moveItem(item, (
      x: f.x + way.dx * side,
      y: f.y + way.dy,
      size: f.size,
      turn: f.turn,
      flip: f.flip,
    ));
  }

  /// 滚轮:鼠标停在选中的那件上时放大、缩小它。
  void _wheel(PointerSignalEvent e, DollView view) {
    final board = widget.board, item = board.item;
    if (e is! PointerScrollEvent ||
        item == null ||
        view.at(e.localPosition)?.item != item) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final f = board.design.fitOf(item);
      board.moveItem(item, (
        x: f.x,
        y: f.y,
        size: f.size * math.exp(-e.scrollDelta.dy / 1200),
        turn: f.turn,
        flip: f.flip,
      ));
    });
  }

  void _over(String? part) {
    if (part != _hover) setState(() => _hover = part);
  }

  Widget _tag(MakerPart part, bool right) {
    final board = widget.board, picks = board.design.picks;
    final text = partSummary(part, picks);
    final on = board.part.id == part.id && !board.showing;
    final hexes = [
      for (final d in part.dims)
        if (d.swatch) ?picks[d.id]?.hex,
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
                : _hover?.split('.').first == part.id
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
                    for (final hex in hexes)
                      if (makerHex(hex) case final color?)
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: MakerDot(
                            color: color,
                            low: makerHexLow(hex),
                            size: 10,
                          ),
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

/// 小人现在的样子,一小张(参考图里排第一)。
class DollThumb extends StatefulWidget {
  const DollThumb({super.key, required this.design});

  final CharacterDesign design;

  @override
  State<DollThumb> createState() => _DollThumbState();
}

class _DollThumbState extends State<DollThumb> {
  Doll? _doll;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(DollThumb old) {
    super.didUpdateWidget(old);
    if (!identical(old.design, widget.design)) _load();
  }

  Future<void> _load() async {
    final design = widget.design, images = DollImages.shared;
    final doll = Doll(design, await images.arts());
    await images.ready(doll);
    if (mounted && identical(design, widget.design)) {
      setState(() => _doll = doll);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => CustomPaint(
      size: box.biggest,
      painter: DollPainter(
        DollView(_doll ?? Doll.none, box.biggest, alone: true),
      ),
    ),
  );
}

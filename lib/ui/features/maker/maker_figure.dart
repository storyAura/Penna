import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../studio/design_card.dart';
import 'maker_board.dart';

/// 人形上每一块的位置(左、上、右、下,百分比):一个个方块排成 T 字站着的人。
/// 「背后」「整体」「画面」不在身上,放在四角。
const _blocks = <String, (double, double, double, double)>{
  'base': (0, 0, 27, 9),
  'scene': (73, 0, 100, 9),
  'hat': (35, 0, 65, 9),
  'hair': (35, 10, 65, 20),
  'eyes': (30, 21, 49.5, 30),
  'face': (50.5, 21, 70, 30),
  'neck': (37, 31, 63, 39),
  'gloves': (0, 40, 19, 51),
  'outer': (20, 40, 80, 51),
  'hold': (81, 40, 100, 51),
  'inner': (31, 52, 69, 62),
  'back': (74, 55, 100, 64),
  'waist': (31, 63, 69, 70),
  'bottom': (28, 71, 72, 81),
  'legs': (33, 82, 67, 90),
  'shoes': (30, 91, 70, 100),
};

/// 中间那个抽象的人形(2026-12-23 用户定的:不画人物形象,用方块):
/// 每块写部位名和选了什么,边上一条是颜色;点一块就打开那一格。
class MakerFigure extends StatelessWidget {
  const MakerFigure({super.key, required this.board});

  final MakerBoard board;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      return Stack(
        children: [
          for (final MapEntry(key: id, value: r) in _blocks.entries)
            Positioned(
              left: w * r.$1 / 100,
              top: h * r.$2 / 100,
              width: w * (r.$3 - r.$1) / 100,
              height: h * (r.$4 - r.$2) / 100,
              child: _Block(board: board, part: makerPartById[id]!),
            ),
        ],
      );
    },
  );
}

class _Block extends StatelessWidget {
  const _Block({required this.board, required this.part});

  final MakerBoard board;
  final MakerPart part;

  @override
  Widget build(BuildContext context) {
    final picks = board.design.picks;
    final text = partSummary(part, picks);
    final on = board.part.id == part.id && !board.showing;
    final colors = [
      for (final d in part.dims)
        if (d.swatch) ?makerHex(picks[d.id]?.hex),
    ];
    final name = Text(
      tr(part.name),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 11,
        height: 1.25,
        color: on ? PennaColors.primary : PennaColors.slate400,
      ),
    );
    return Tooltip(
      message: text.isEmpty ? '' : '${tr(part.name)} · $text',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => board.openPart(part.id),
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.base),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: on
                  ? PennaColors.primaryBg
                  : text.isEmpty
                  ? PennaColors.slate50
                  : PennaColors.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: on ? PennaColors.primary : PennaColors.border,
                width: on ? 1.6 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (colors.isNotEmpty)
                  SizedBox(
                    width: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final c in colors)
                          Expanded(child: ColoredBox(color: c)),
                      ],
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // 矮的一块只放得下一行:选了什么就写什么,没选写名字。
                        final low = box.maxHeight < 34;
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!low || text.isEmpty) name,
                            if (text.isNotEmpty)
                              Text(
                                text,
                                maxLines: box.maxHeight > 52 ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  color: PennaColors.text,
                                ),
                              ),
                          ],
                        );
                      },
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
}

import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// 回复里 Agent 写的角色设计(`<character-design>`):换了哪几格、写了哪些字、哪几张图的提示词。
/// 说完时已经放进眼前的角色,这里只列给用户看。
class DesignCard extends StatelessWidget {
  const DesignCard({super.key, required this.json, required this.writing});

  /// null 是还没写完(或被打断了)。
  final String? json;
  final bool writing;

  @override
  Widget build(BuildContext context) {
    final read = json == null
        ? null
        : applyDesignReply(const CharacterDesign(id: ''), json!);
    final title = read != null
        ? tr('角色设计')
        : writing
        ? tr('正在配')
        : json == null
        ? tr('没写完')
        : tr('角色设计读不了');
    return PennaCard(
      radius: 12,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: PennaColors.primary,
            ),
          ),
          if (read != null) ...[
            for (final part in makerParts)
              if (partSummary(part, read.design.picks) case final s
                  when s.isNotEmpty)
                _row(tr(part.name), s, [
                  for (final d in part.dims)
                    if (d.swatch) ?read.design.picks[d.id]?.hex,
                ]),
            if (read.moved.isNotEmpty)
              _row(
                tr('位置'),
                {for (final m in read.moved) tr(partOfDim(m)!.name)}
                    .join(tr('、')),
              ),
            for (final MapEntry(:key, :value) in makerTexts.entries)
              if (read.design.text(key) case final t when t.isNotEmpty)
                _row(tr(value), t),
            if (read.design.nl.isNotEmpty) _row(tr('英文描述'), read.design.nl),
            for (final s in read.shots)
              _row(
                tr(s.kind),
                s.idea.isEmpty ? s.prompt : '${s.idea}\n${s.prompt}',
              ),
          ],
        ],
      ),
    );
  }

  Widget _row(String name, String text, [List<String> hexes = const []]) =>
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 76,
              child: Text(
                name,
                style: TextStyle(fontSize: 12, color: PennaColors.slate400),
              ),
            ),
            for (final hex in hexes)
              if (makerHex(hex) case final color?)
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: 6),
                  child: MakerDot(
                    color: color,
                    low: makerHexLow(hex),
                    size: 11,
                  ),
                ),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: PennaColors.slate700),
              ),
            ),
          ],
        ),
      );
}

/// `#RRGGBB` → 颜色;渐变的(`#RRGGBB-#RRGGBB`)是上面那个;不是就是 null。
Color? makerHex(String? hex) {
  if (hex == null) return null;
  if (hex.length == 15 && hex[7] == '-') return makerHex(hex.substring(0, 7));
  if (hex.length != 7) return null;
  final n = int.tryParse(hex.substring(1), radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// 渐变下面那个颜色;不是渐变是 null。
Color? makerHexLow(String? hex) =>
    hex != null && hex.length == 15 ? makerHex(hex.substring(8)) : null;

/// 一个色点;[low] 是渐变下面那个颜色。
class MakerDot extends StatelessWidget {
  const MakerDot({super.key, required this.color, this.low, this.size = 14});

  final Color color;
  final Color? low;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      gradient: low == null
          ? null
          : LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, low!],
            ),
      shape: BoxShape.circle,
      border: Border.all(color: PennaColors.border),
    ),
  );
}

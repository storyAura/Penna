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
                _row(
                  tr(part.name),
                  s,
                  part.dims
                      .where((d) => d.swatch)
                      .map((d) => read.design.picks[d.id]?.hex ?? '')
                      .firstOrNull,
                ),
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
            for (final s in read.shots) _row(tr(s.kind), s.prompt),
          ],
        ],
      ),
    );
  }

  Widget _row(String name, String text, [String? hex]) => Padding(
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
        if (makerHex(hex) case final color?) ...[
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 6),
            child: MakerDot(color: color, size: 11),
          ),
        ],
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

/// `#RRGGBB` → 颜色;不是就是 null。
Color? makerHex(String? hex) {
  if (hex == null || hex.length != 7) return null;
  final n = int.tryParse(hex.substring(1), radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// 一个色点。
class MakerDot extends StatelessWidget {
  const MakerDot({super.key, required this.color, this.size = 14});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: PennaColors.border),
    ),
  );
}

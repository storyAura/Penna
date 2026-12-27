import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'theme.dart';

/// 一段的配色:底色、描边、标注的字。
typedef SectionTint = ({Color bg, Color border, Color text});

/// 分段框的配色,按段的先后轮着用;避开琥珀色,那是固定区的。
List<SectionTint> get sectionTints =>
    PennaColors.isDark ? _darkTints : _lightTints;

const _lightTints = <SectionTint>[
  (bg: Color(0xFFEFF6FF), border: Color(0xFFBFDBFE), text: Color(0xFF1D4ED8)),
  (bg: Color(0xFFECFDF5), border: Color(0xFFA7F3D0), text: Color(0xFF047857)),
  (bg: Color(0xFFF5F3FF), border: Color(0xFFDDD6FE), text: Color(0xFF6D28D9)),
  (bg: Color(0xFFFFF1F2), border: Color(0xFFFECDD3), text: Color(0xFFBE123C)),
  (bg: Color(0xFFECFEFF), border: Color(0xFFA5F3FC), text: Color(0xFF0E7490)),
  (bg: Color(0xFFFDF4FF), border: Color(0xFFF5D0FE), text: Color(0xFFA21CAF)),
];

const _darkTints = <SectionTint>[
  (bg: Color(0xFF172238), border: Color(0xFF2B4270), text: Color(0xFF93B4FF)),
  (bg: Color(0xFF12291F), border: Color(0xFF225A41), text: Color(0xFF6EE7B7)),
  (bg: Color(0xFF221B36), border: Color(0xFF45366E), text: Color(0xFFC4B5FD)),
  (bg: Color(0xFF2C171C), border: Color(0xFF64303A), text: Color(0xFFFDA4AF)),
  (bg: Color(0xFF10272C), border: Color(0xFF1F5560), text: Color(0xFF67E8F9)),
  (bg: Color(0xFF2A1830), border: Color(0xFF5D3266), text: Color(0xFFF0ABFC)),
];

/// 一段一个彩色小框,左上角是名字,样子同成稿的分段(2026-12-28 用户要求:
/// 角色卡、服装的部件别把「【上】」这种标记直接写在字里)。
class SectionBox extends StatelessWidget {
  const SectionBox({
    super.key,
    required this.label,
    required this.index,
    required this.child,
    this.onRemove,
  });

  final String label;

  /// 排第几,定用哪种颜色。
  final int index;
  final Widget child;

  /// 给了才有右上角的 ✕。
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final tint = sectionTints[index % sectionTints.length];
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
      decoration: BoxDecoration(
        color: tint.bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: tint.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tint.text,
                  ),
                ),
              ),
              if (onRemove != null)
                Tooltip(
                  message: tr('删除'),
                  child: InkWell(
                    onTap: onRemove,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close, size: 14, color: tint.text),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          child,
        ],
      ),
    );
  }
}

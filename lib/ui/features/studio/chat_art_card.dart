import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// 对话里 Agent 写了 `<find-art>名字</find-art>` 时画的卡片(2026-12-10 用户要求,
/// 实验性功能「找官方立绘」开着才有):点「打开」弹出找立绘的窗口,挑好存进角色库。
// ponytail: 存没存过只记在这张卡片上(不存盘),重开程序后又是「打开」。
class FindArtCard extends StatefulWidget {
  const FindArtCard({super.key, required this.name, required this.onOpen});

  final String name;

  /// 弹窗、存图;存上了返回 true。
  final Future<bool> Function() onOpen;

  @override
  State<FindArtCard> createState() => _FindArtCardState();
}

class _FindArtCardState extends State<FindArtCard> {
  var _saved = false, _open = false;

  Future<void> _tap() async {
    setState(() => _open = true);
    final saved = await widget.onOpen();
    if (mounted) {
      setState(() {
        _open = false;
        _saved = _saved || saved;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: PennaColors.border),
    ),
    child: Row(
      children: [
        Icon(
          _saved ? Icons.check_circle_outline : Icons.image_search_outlined,
          size: 18,
          color: _saved ? PennaColors.diffAddText : PennaColors.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('找官方立绘 · {0}', [widget.name]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                _saved ? tr('已存进角色库') : tr('挑一张存进角色库'),
                style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
              ),
            ],
          ),
        ),
        PennaButton(
          label: _saved ? tr('再找一次') : tr('打开'),
          icon: Icons.open_in_new,
          background: _saved ? null : PennaColors.primary,
          foreground: _saved ? null : Colors.white,
          borderColor: _saved ? PennaColors.border : null,
          onPressed: _open ? null : _tap,
        ),
      ],
    ),
  );
}

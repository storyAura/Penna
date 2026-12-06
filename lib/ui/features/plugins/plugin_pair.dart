import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';

/// 有程序来配对(SillyTavern 扩展点了「连接 Penna」)时问用户给不给对外接口的令牌。
/// 先把 Penna 的窗口提到最前:用户这时多半在浏览器里。
Future<bool> askPairDialog(
  BuildContext context,
  String origin,
  String name,
) async {
  try {
    await windowManager.show();
    await windowManager.focus();
  } on Object {
    // 拿不到窗口(测试里)就只弹框。
  }
  if (!context.mounted) return false;
  final who = name.length > 40 ? '${name.substring(0, 40)}…' : name;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        tr('「{0}」想连接 Penna', [who.isEmpty ? tr('本机程序') : who]),
        style: const TextStyle(fontSize: 16),
      ),
      content: SizedBox(
        width: 420,
        child: Text(
          [
            tr('允许后它拿到对外接口的令牌,能用 Penna 出图、读写成稿、在对话里发消息。'),
            if (origin.isNotEmpty) tr('来自 {0}', [origin]),
          ].join('\n'),
          style: TextStyle(fontSize: 13, color: PennaColors.slate700),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('拒绝')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('允许')),
        ),
      ],
    ),
  );
  return ok ?? false;
}

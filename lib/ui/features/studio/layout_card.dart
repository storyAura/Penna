import 'package:flutter/material.dart';

import '../../../core/harness/layout.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../../l10n/l10n.dart';

/// 回复里 Agent 写的一份布局(`<layout>`)。说完时已经自动放到区域控制工作台;
/// 用户之后又改了画板,点这里能再放一次。
class LayoutCard extends StatelessWidget {
  const LayoutCard({
    super.key,
    required this.json,
    required this.complete,
    required this.writing,
    this.onAdopt,
    this.onOpen,
  });

  final String json;
  final bool complete;
  final bool writing;
  final VoidCallback? onAdopt;

  /// 切到区域控制工作台去看;只在主工作区的对话里有。
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    // 这里只看读不读得了、有几个框。画布给得足够大:按真画布算时框不会被截掉,
    // 小了反而会把靠边的框截成零面积、少算几个。
    final parsed = writing || !complete
        ? null
        : parseMossLayout(json, width: _anyCanvas, height: _anyCanvas);
    final broken = complete && !writing && parsed == null;
    final color = broken ? PennaColors.diffDelText : PennaColors.primary;
    return PennaCard(
      radius: 12,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(
            broken ? Icons.error_outline : Icons.crop_free,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            // parsed 为 null 又不是读不了的,是被打断、没写完的。
            child: Text(
              writing
                  ? tr('正在写区域')
                  : broken
                  ? tr('布局读不了')
                  : parsed == null
                  ? tr('区域控制')
                  : tr('区域控制 · {0} 个框', [parsed.boxes.length]),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          if (onOpen != null && complete && !writing && !broken)
            PennaButton(
              label: tr('去区域控制工作台'),
              icon: Icons.open_in_new,
              onPressed: onOpen,
            ),
          PennaButton(
            label: writing || complete ? tr('放到区域控制工作台') : tr('不完整'),
            icon: Icons.keyboard_double_arrow_left,
            onPressed: writing || !complete || broken ? null : onAdopt,
          ),
        ],
      ),
    );
  }
}

/// 只为数框时用的画布边长:比哪种画布都大。
const _anyCanvas = 1 << 20;

/// 回复里 Agent 局部改布局的几处(`<edit-layout>`):一处一行,写改了哪一块的什么。
class LayoutEditCard extends StatelessWidget {
  const LayoutEditCard({super.key, required this.spec, this.onOpen});

  final String spec;

  /// 切到区域控制工作台去看;只在主工作区的对话里有。
  final VoidCallback? onOpen;

  static String _field(String key) => switch (key) {
    'caption' => tr('描述'),
    'bbox' => tr('位置'),
    'name' => tr('名字'),
    'layer' => tr('前后'),
    'label' => tr('类别'),
    'text' => tr('文字'),
    'shape' => tr('形状'),
    'body' => tr('体块'),
    'style' => tr('画风'),
    'cast' => tr('角色卡'),
    'meta' || 'canvas' => tr('类型'),
    _ => key,
  };

  @override
  Widget build(BuildContext context) {
    final edits = parseLayoutEdits(spec);
    if (edits == null) {
      return _line(Icons.error_outline, tr('改动读不了'), '', bad: true);
    }
    return PennaCard(
      radius: 12,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.edit_outlined, size: 16, color: PennaColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('改布局 · {0} 处', [edits.length]),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: PennaColors.primary,
                  ),
                ),
              ),
              if (onOpen != null)
                PennaButton(
                  label: tr('去区域控制工作台'),
                  icon: Icons.open_in_new,
                  onPressed: onOpen,
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (final e in edits) _edit(e),
        ],
      ),
    );
  }

  Widget _edit(Map<String, Object?> e) {
    final item = e['item'] is Map ? e['item'] as Map : e;
    final at = e['at'];
    final who = switch (at) {
      'summary' || '整体' => tr('整体'),
      final num n => tr('第 {0} 块', [n]),
      _ => '${at ?? item['name'] ?? ''}',
    };
    return switch (e['op']) {
      'add' => _line(Icons.add, tr('加上「{0}」', ['${item['name'] ?? ''}']), ''),
      'remove' => _line(Icons.remove, tr('删掉「{0}」', [who]), ''),
      'replace' => _line(
        Icons.find_replace,
        who,
        '${e['find'] ?? ''} → ${e['with'] ?? ''}',
      ),
      _ => _line(
        Icons.edit_outlined,
        who,
        {
          for (final k in e.keys)
            if (k != 'op' && k != 'at') _field(k),
        }.join(tr('、')),
      ),
    };
  }

  Widget _line(IconData icon, String who, String what, {bool bad = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                icon,
                size: 14,
                color: bad ? PennaColors.diffDelText : PennaColors.slate500,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              who,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                what,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: PennaColors.slate500),
              ),
            ),
          ],
        ),
      );
}

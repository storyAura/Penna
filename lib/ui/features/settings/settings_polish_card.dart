import 'package:flutter/material.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart' show titleStyle;

/// 挑一个模型:第一项是「和对话同一个模型」(选它时 [onPick] 收到两个 null),
/// 其余是启用的接口 × 各自的模型。图片自检测和提示词润色共用。
class LlmPicker extends StatelessWidget {
  const LlmPicker({
    super.key,
    required this.label,
    required this.config,
    required this.llmId,
    required this.model,
    required this.onPick,
    this.quiet = false,
  });

  final String label;
  final AppConfig config;
  final String? llmId, model;
  final void Function(String? llmId, String? model) onPick;

  /// 只有一行小字带个箭头,不带标题和边框。
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    // 菜单里的值:空的是跟对话一样,不然是「接口下标 模型下标」。
    final choices = <(String, String, String?, String?)>[
      ('', tr('和对话同一个模型'), null, null),
      for (final (i, l) in config.llms.indexed)
        if (l.enabled)
          for (final (k, m) in l.models.indexed)
            ('$i $k', '${l.name} · $m', l.id, m),
    ];
    final mine = choices.where((c) => c.$3 != null && c.$3 == llmId).toList();
    final now = mine.isEmpty
        ? choices.first
        : mine.where((c) => c.$4 == model).firstOrNull ?? mine.first;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!quiet) ...[
          Text(label, style: hintStyle),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: PopupMenuButton<String>(
            popUpAnimationStyle: Motion.menu(context),
            tooltip: label,
            position: PopupMenuPosition.under,
            onSelected: (v) {
              final c = choices.firstWhere((c) => c.$1 == v);
              onPick(c.$3, c.$4);
            },
            itemBuilder: (_) => [
              for (final c in choices)
                CheckedPopupMenuItem(
                  value: c.$1,
                  checked: c == now,
                  height: 34,
                  child: Text(c.$2, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
            child: quiet
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            now.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: pennaButtonText.copyWith(
                              color: PennaColors.slate500,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.expand_more,
                          size: 15,
                          color: PennaColors.slate500,
                        ),
                      ],
                    ),
                  )
                : PennaChip(
                    label: now.$2,
                    selected: now.$3 != null,
                    onTap: null,
                  ),
          ),
        ),
      ],
    );
  }
}

/// 「提示词润色」(2026-12-11 用户要求;2026-12-19 移出实验性功能,一直开着,放在「软件设置 → 对话」):
/// 用哪个模型、带不带穿甲弹、润色要求。
class InputPolishCard extends StatelessWidget {
  const InputPolishCard({super.key, required this.service});

  final ConfigService service;

  void _set(InputPolish p) =>
      service.update(service.config.copyWith(inputPolish: p));

  Future<void> _editPrompt(BuildContext context, InputPolish p) async {
    final text = await askName(
      context,
      tr('润色要求'),
      p.promptText,
      label: tr('润色要求'),
      hint: tr('留空使用内置要求'),
      maxLines: 18,
    );
    if (text == null) return;
    // 和内置的一字不差就不另存,内置的以后改了跟着变。
    final mine = text.trim() == defaultInputPolishPrompt.trim() ? '' : text;
    _set(service.config.inputPolish.copyWith(prompt: mine));
  }

  @override
  Widget build(BuildContext context) {
    final cfg = service.config;
    final p = cfg.inputPolish;
    final custom = p.prompt.trim().isNotEmpty;
    return PennaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('提示词润色'), style: titleStyle),
          Text(tr('发送前改写输入框里的内容'), style: hintStyle),
          const SizedBox(height: 10),
          LlmPicker(
            label: tr('润色的模型'),
            config: cfg,
            llmId: p.llmId,
            model: p.model,
            onPick: (id, model) =>
                _set(p.copyWith(llmId: () => id, model: () => model)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tr('穿甲弹'), style: hintStyle),
              PennaChip(
                label: tr('关闭'),
                selected: !p.piercing,
                onTap: () => _set(p.copyWith(piercing: false)),
              ),
              PennaChip(
                label: tr('按模型设置'),
                selected: p.piercing,
                onTap: () => _set(p.copyWith(piercing: true)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tr('润色要求'), style: hintStyle),
              PennaChip(
                label: custom ? tr('自定义') : tr('内置'),
                selected: custom,
                onTap: () => _editPrompt(context, p),
              ),
              if (custom)
                PennaButton(
                  label: tr('恢复内置'),
                  icon: Icons.restart_alt,
                  foreground: PennaColors.slate500,
                  onPressed: () => _set(p.copyWith(prompt: '')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

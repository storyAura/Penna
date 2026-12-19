import 'package:flutter/material.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_piercing.dart' show withPiercing;

/// 开关穿甲弹(侧栏的闪电、漫画「故事」里的按钮共用):眼前这个模式存了不止一段时弹菜单挑一段(2026-11-25 用户要求快速切换),
/// 否则直接开关。提示词和工具调用各挑各的表(工具调用多一个「不用预设」)。
Future<void> pickPiercing(BuildContext context, ConfigService config) async {
  final cfg = config.config;
  final tool = cfg.piercingMode == piercingModeTool;
  final list = switch (cfg.piercingMode) {
    piercingModePrompt => cfg.piercingSaved,
    piercingModeTool => cfg.piercingToolSaved,
    _ => const <PiercingPrompt>[],
  };
  if (list.length < (tool ? 1 : 2)) {
    config.update(cfg.copyWith(piercing: !cfg.piercing));
    // 文档、工具调用模式不填内容也能用。
    if (!cfg.piercing &&
        !cfg.piercingDocument &&
        !cfg.piercingTool &&
        cfg.piercingPrompt.trim().isEmpty) {
      showToast(context, tr('穿甲弹内容为空,在设置 → Preset 里填写'), warn: true);
    }
    return;
  }
  final box = context.findRenderObject()! as RenderBox;
  final off = tr('关闭穿甲弹');
  final none = tr('不用预设');
  final current = tool ? cfg.piercingToolName : cfg.piercingName;
  String label(String name, [String? shown]) =>
      cfg.piercing && name == current ? '✓ ${shown ?? name}' : shown ?? name;
  final picked = await popMenu(
    context,
    box.localToGlobal(Offset(0, box.size.height)),
    [
      if (tool) label('', none),
      for (final p in list) label(p.name),
      if (cfg.piercing) off,
    ],
  );
  if (picked == null || !context.mounted) return;
  final now = config.config;
  if (picked == off) {
    config.update(now.copyWith(piercing: false));
    return;
  }
  final name = picked.startsWith('✓ ') ? picked.substring(2) : picked;
  config.update(
    tool
        ? now.copyWith(
            piercing: true,
            piercingToolName: name == none ? '' : name,
          )
        : withPiercing(now, name).copyWith(piercing: true),
  );
}

/// 「穿甲弹:酒馆」「穿甲弹:关」。
String piercingTip(AppConfig cfg) => cfg.piercing
    ? tr('穿甲弹:{0}', [
        switch (cfg.piercingMode) {
          piercingModeTool when cfg.piercingToolName.isEmpty => tr('不用预设'),
          piercingModeTool => cfg.piercingToolName,
          _ when cfg.piercingName.isEmpty => tr('开'),
          _ => cfg.piercingName,
        },
      ])
    : tr('穿甲弹:关');

/// 「穿甲弹」小按钮:和侧栏的闪电是同一个开关。
class PiercingChip extends StatelessWidget {
  const PiercingChip({super.key, required this.config});

  final ConfigService config;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: piercingTip(config.config),
    child: PennaButton(
      label: tr('穿甲弹'),
      icon: config.config.piercing ? Icons.bolt : Icons.flash_off_outlined,
      background: Colors.transparent,
      foreground: config.config.piercing
          ? PennaColors.primary
          : PennaColors.slate500,
      onPressed: () => pickPiercing(context, config),
    ),
  );
}

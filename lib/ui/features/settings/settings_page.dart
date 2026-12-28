import 'package:flutter/material.dart';

import '../../../data/services/config_service.dart';
import '../../../data/services/soul_store.dart';
import '../../core/smooth_scroll.dart';
import '../../core/theme.dart';
import '../../core/tour_spot.dart';
import '../../core/widgets.dart';
import '../../../data/services/skill_store.dart';
import '../local/local_model.dart';
import '../studio/comfy_runner.dart';
import 'settings_agent_sections.dart';
import 'settings_app_section.dart';
import 'settings_comfy_section.dart';
import 'settings_extension_sections.dart';
import 'settings_llm_section.dart';
import 'settings_local_section.dart';
import 'settings_plugin_section.dart' show PluginsPage;
import 'settings_soul_section.dart';
import 'settings_translate_section.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';

typedef _Tab = ({IconData icon, String label});

List<_Tab> get _tabs => [
  (icon: Icons.hub_outlined, label: tr('API 管理')),
  (icon: Icons.translate, label: tr('翻译')),
  (icon: Icons.theater_comedy_outlined, label: 'Preset'),
  (icon: Icons.school_outlined, label: 'Skills'),
  (icon: Icons.science_outlined, label: tr('实验性功能')),
  (icon: Icons.tune, label: tr('参数与工具')),
  (icon: Icons.electrical_services, label: 'MCP'),
  (icon: Icons.extension_outlined, label: tr('插件')),
  (icon: Icons.brush_outlined, label: 'ComfyUI'),
  (icon: Icons.bolt_outlined, label: tr('快捷操作')),
  (icon: Icons.memory_outlined, label: tr('本地反推')),
  (icon: Icons.settings_applications_outlined, label: tr('软件设置')),
];

/// 设置页:左边分区导航,右边对应的表单。改动即时保存。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.service,
    required this.skills,
    required this.local,
    required this.comfy,
    required this.soul,
    this.onTutorial,
  });

  /// 左下角「教程」:从头走一遍新手教程。
  final VoidCallback? onTutorial;

  final ConfigService service;
  final SkillStore skills;
  final LocalModel local;
  final ComfyRunner comfy;
  final SoulStore soul;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _tab = 0;
  final _scroll = SmoothScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final tabs = _tabs;
    return Row(
      // 内容不满一屏时也贴着顶部,而不是被竖直居中。
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          // 英文的「Parameters & tools」「Local Interrogate」要这么宽(2026-11-13 用户反馈溢出)。
          width: 212,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: PennaColors.card,
            border: Border(right: BorderSide(color: PennaColors.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  tr('设置'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: TourSpot(
                    'settings.tabs',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, tab) in tabs.indexed)
                          _TabItem(
                            tab: tab,
                            selected: i == _tab,
                            onTap: () {
                              if (i == _tab) return;
                              _scroll.jumpTo(0);
                              setState(() => _tab = i);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.onTutorial case final start?)
                TourSpot(
                  'settings.tutorial',
                  child: _TabItem(
                    tab: (icon: Icons.emoji_people_outlined, label: tr('教程')),
                    selected: false,
                    onTap: start,
                  ),
                ),
              // 选中着就是召唤出来了,再点一下收回去。
              _TabItem(
                tab: (icon: Icons.auto_awesome_outlined, label: tr('召唤故事')),
                selected: service.config.mascot,
                onTap: () => service.update(
                  service.config.copyWith(mascot: !service.config.mascot),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(24),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                // API 管理、软件设置在右边另有一栏,放宽一些。
                constraints: BoxConstraints(
                  maxWidth: switch (_tab) {
                    0 => llmSectionMaxWidth,
                    _ when _tab == tabs.length - 1 => appSectionMaxWidth,
                    _ => 760,
                  },
                ),
                // 换分区时新内容弹入;key 不变时(同一分区内的改动)不重播。
                child: PopIn(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 => LlmSection(service: service),
                    1 => TranslateSection(service: service),
                    2 => PresetSection(service: service),
                    3 => SkillsSection(service: service, skills: widget.skills),
                    4 => ExperimentalSection(
                      service: service,
                      soul: widget.soul,
                    ),
                    5 => AbilitySection(service: service),
                    6 => McpSection(service: service),
                    7 => PluginsPage(service: service),
                    8 => ComfySection(service: service, runner: widget.comfy),
                    9 => QuickActionSection(service: service),
                    10 => LocalSection(service: service, local: widget.local),
                    _ => AppSection(service: service),
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? PennaColors.primary : PennaColors.slate700;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Bouncy(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.base),
              curve: Motion.swift,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: selected ? PennaColors.primaryBg : PennaColors.card,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  Icon(tab.icon, size: 16, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

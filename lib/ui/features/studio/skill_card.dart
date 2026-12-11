import 'package:flutter/material.dart';

import '../../../core/harness/preset_block.dart';
import '../../../data/services/config_service.dart';
import '../../../data/services/skill_store.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';

/// 回复里新写的 Skill:名字、简介、正文预览,和它在用户 Skills 里的状态。
/// 新名字的在回复结束时已经自动加进去了;同名的要用户点一下才替换。
class NewSkillCard extends StatelessWidget {
  const NewSkillCard({
    super.key,
    required this.text,
    required this.complete,
    required this.writing,
    required this.userSkills,
    required this.onAdd,
  });

  /// 整篇 SKILL.md。
  final String text;

  /// 结束标签到了;为 false 表示还在生成,或被停在半路。
  final bool complete;
  final bool writing;

  /// 用户已有的 Skill(不含内置的)。
  final List<UserSkill> userSkills;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    UserSkill? skill;
    try {
      skill = parseSkill(text, fallbackName: '');
    } on SkillException {
      // 还没写出正文,或者写坏了。
    }
    final existing = skill == null
        ? null
        : userSkills.where((s) => s.id == skill!.id).firstOrNull;
    final (label, icon, ready) = switch (null) {
      _ when writing => (tr('正在写'), Icons.edit_outlined, false),
      _ when !complete || skill == null => (
        tr('不完整'),
        Icons.error_outline,
        false,
      ),
      _ when existing == null => (tr('加入 Skills'), Icons.add, true),
      _
          when existing.body == skill.body &&
              existing.description == skill.description =>
        (tr('已加入 Skills'), Icons.check, false),
      _ => (tr('替换同名 Skill'), Icons.sync, true),
    };
    return _MadeCard(
      icon: Icons.school_outlined,
      title: skill == null ? tr('新 Skill') : tr('新 Skill · {0}', [skill.name]),
      label: label,
      buttonIcon: icon,
      ready: ready,
      onPressed: onAdd,
      description: skill?.description,
      body: skill?.body,
    );
  }
}

/// 回复里新写的 Preset:名字、系统提示预览,和它在 Preset 列表里的状态。
/// 新名字的在回复结束时已经自动加进去了;同名的要用户点一下才替换;加好了能点「使用」。
class NewPresetCard extends StatelessWidget {
  const NewPresetCard({
    super.key,
    required this.text,
    required this.complete,
    required this.writing,
    required this.service,
  });

  final String text;
  final bool complete;
  final bool writing;
  final ConfigService service;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final cfg = service.config;
      final preset = presetFromText(
        text,
        all: cfg.presets,
        fallback: cfg.activePreset,
      );
      final existing = preset == null
          ? null
          : cfg.presets.where((p) => p.id == preset.id).firstOrNull;
      final same =
          existing != null &&
          existing.systemPrompt == preset!.systemPrompt &&
          existing.temperature == preset.temperature;
      final (label, icon, ready, onPressed) = switch (null) {
        _ when writing => (tr('正在写'), Icons.edit_outlined, false, null),
        _ when !complete || preset == null => (
          tr('不完整'),
          Icons.error_outline,
          false,
          null,
        ),
        _ when existing == null || !same => (
          existing == null ? tr('加入 Preset') : tr('替换同名 Preset'),
          existing == null ? Icons.add : Icons.sync,
          true,
          () => service.update(
            existing == null
                ? cfg.copyWith(presets: [...cfg.presets, preset])
                : cfg.putPreset(preset),
          ),
        ),
        _ when cfg.activePreset.id != preset.id => (
          tr('使用'),
          Icons.play_arrow_outlined,
          true,
          () => service.update(cfg.copyWith(activePresetId: preset.id)),
        ),
        _ => (tr('正在使用'), Icons.check, false, null),
      };
      return _MadeCard(
        icon: Icons.tune,
        title: preset == null
            ? tr('新 Preset')
            : tr('新 Preset · {0}', [preset.name]),
        label: label,
        buttonIcon: icon,
        ready: ready,
        onPressed: onPressed ?? () {},
        body: preset?.systemPrompt,
      );
    },
  );
}

/// 新 Skill、新 Preset 卡片共用的样子:标题行带一个按钮,下面是简介和正文预览。
class _MadeCard extends StatelessWidget {
  const _MadeCard({
    required this.icon,
    required this.title,
    required this.label,
    required this.buttonIcon,
    required this.ready,
    required this.onPressed,
    this.description,
    this.body,
  });

  final IconData icon;
  final String title;
  final String label;
  final IconData buttonIcon;
  final bool ready;
  final VoidCallback onPressed;
  final String? description;
  final String? body;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.base,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ready ? PennaColors.primaryBorder : PennaColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: PennaColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: PennaColors.primary,
                  ),
                ),
              ),
              PennaButton(
                key: ValueKey(label),
                label: label,
                icon: buttonIcon,
                background: PennaColors.primary,
                foreground: Colors.white,
                onPressed: ready ? onPressed : null,
              ),
            ],
          ),
          if (description case final text?) ...[
            const SizedBox(height: 6),
            Text(
              text,
              style: TextStyle(fontSize: 12, color: PennaColors.slate700),
            ),
          ],
          if (body case final text?) ...[
            const SizedBox(height: 8),
            PennaCard(
              color: PennaColors.slate50,
              radius: 4,
              child: Text(
                text,
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: monoStyle.copyWith(fontSize: 11.5),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

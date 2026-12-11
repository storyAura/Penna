import '../plugins/plugin_api.dart';
import 'settings_plugin_section.dart';
import 'settings_art_card.dart';

import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/config_service.dart';
import '../../../data/services/soul_store.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/series_tint.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

/// 「设置 → 实验性功能」(2026-11-23 用户要求):还没定型的功能各一个开关,默认关。
/// 有 PennaSoul 和图片自检测;以后的实验性功能也加在这一页。
class ExperimentalSection extends StatelessWidget {
  const ExperimentalSection({
    super.key,
    required this.service,
    required this.soul,
  });

  final ConfigService service;
  final SoulStore soul;

  Future<void> _toggleSoul(BuildContext context, bool on) async {
    if (on &&
        !await confirmDelete(
          context,
          tr('开启 PennaSoul'),
          tr(
            'PennaSoul 会跨对话记住你明确要求记下的约定和偏好,之后每次对话自动交给 Agent。\n\n'
            '开启后可能出现的问题:\n'
            '· 约定会带进每一次对话,Agent 一律照办,写无关的画面时也可能被它带偏。\n'
            '· 偏好和常用角色会影响创作点子,点子可能反复围着同一类题材或角色。\n'
            '· 记下的内容可能不准确,把某一次画面里的服装、动作或情节当成长期喜好。\n'
            '· 工作台、区域控制、漫画分镜和副聊天共用同一份记录,一处记下处处生效。\n\n'
            '提示词出现跑偏时,回到这里关掉 PennaSoul,或删掉相关的记录。',
          ),
          action: tr('开启'),
        )) {
      return;
    }
    service.update(service.config.copyWith(soulOn: on));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final left = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ImageCheckCard(service: service),
          gap,
          OfficialArtCard(service: service),
          gap,
          ExperimentCard(
            title: 'PennaSoul',
            about: tr('跨对话保存用户明确要求记住的约定和偏好,以及常提到的角色。'),
            can: tr('约定自动带入之后的每次对话;偏好和常用角色用于生成对话点子。'),
            risk: tr(
              '约定作用于所有对话的提示词写法,可能把一次性的要求当成长期规则;工作台、区域控制、漫画分镜和副聊天共用同一份记录。',
            ),
            value: service.config.soulOn,
            onChanged: (v) => _toggleSoul(context, v),
            below: SoulSection(soul: soul),
          ),
        ],
      );
      // 插件(docs/plugin-spec.md;2026-12-03 用户要求放进实验性功能,默认关;
      // 2026-12-11 用户要求挪到右边一栏)。
      final plugins = activePlugins;
      final right = plugins == null
          ? null
          : ExperimentCard(
              title: tr('插件'),
              about: tr('载入第三方插件,扩展 Penna 的功能。'),
              can: tr(
                '插件可附带 Skill、Preset 和工作流,也可运行自带的程序,为出图、成稿和界面添加功能,或通过对外接口与其他软件联动。',
              ),
              risk: tr(
                '带程序的插件在本机运行,拥有与 Penna 相同的系统权限,请只安装可信来源的插件;插件出错可能影响出图和成稿。',
              ),
              value: plugins.on,
              onChanged: plugins.setOn,
              below: plugins.on ? PluginSection(service: service) : null,
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(tr('实验性功能'), tr('尚在试验')),
          LayoutBuilder(
            builder: (context, box) => right == null
                ? left
                : box.maxWidth < _twoColumnsAt
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [left, gap, right],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 20),
                      Expanded(child: right),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// 窗口够宽时插件放在右边一栏。
const _twoColumnsAt = 1000.0;

/// 实验性功能的一块(2026-12-11 用户要求能折叠、写清说明):标题和开关,点标题折起或展开;
/// 展开时是三行说明(是什么、能做什么、可能的负面影响)、它的设置,和卡片下面跟着的 [below]。
class ExperimentCard extends StatefulWidget {
  const ExperimentCard({
    super.key,
    required this.title,
    required this.about,
    required this.can,
    required this.risk,
    required this.value,
    required this.onChanged,
    this.children = const [],
    this.below,
  });

  final String title, about, can, risk;
  final bool value;
  final ValueChanged<bool> onChanged;
  final List<Widget> children;
  final Widget? below;

  @override
  State<ExperimentCard> createState() => _ExperimentCardState();
}

class _ExperimentCardState extends State<ExperimentCard> {
  // 默认折起;打开开关时展开,方便接着设。
  var _open = false;

  /// 一块说明(2026-12-11 用户从三张样稿里挑的「分色信息格」):图标 + 小标题,下面是正文。
  Widget _tile(
    IconData icon,
    String label,
    String text,
    Color background,
    Color accent, [
    Color? border,
  ]) => Container(
    margin: const EdgeInsets.only(top: 8, right: 8),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
      border: border == null ? null : Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.55,
            color: PennaColors.slate700,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final below = widget.below;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PennaCard(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => setState(() => _open = !_open),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            AnimatedRotation(
                              turns: _open ? 0 : -0.25,
                              duration: Motion.of(context, Motion.base),
                              curve: Motion.expand,
                              child: Icon(
                                Icons.expand_more,
                                size: 18,
                                color: PennaColors.slate400,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(widget.title, style: titleStyle),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Switch(
                    value: widget.value,
                    onChanged: (v) {
                      if (v) setState(() => _open = true);
                      widget.onChanged(v);
                    },
                  ),
                ],
              ),
              AnimatedSize(
                duration: Motion.of(context, Motion.base),
                curve: Motion.expand,
                alignment: Alignment.topCenter,
                child: _open
                    ? Padding(
                        padding: const EdgeInsets.only(left: 24, bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _tile(
                              Icons.info_outline,
                              tr('说明'),
                              widget.about,
                              PennaColors.slate50,
                              PennaColors.slate700,
                            ),
                            _tile(
                              Icons.auto_awesome_outlined,
                              tr('功能'),
                              widget.can,
                              PennaColors.primaryBg,
                              PennaColors.primary,
                            ),
                            _tile(
                              Icons.warning_amber_rounded,
                              tr('风险'),
                              widget.risk,
                              PennaColors.lock,
                              PennaColors.lockText,
                              PennaColors.lockBorder,
                            ),
                            if (widget.children.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ...widget.children,
                            ],
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
        if (_open && below != null) ...[gap, below],
      ],
    );
  }
}

/// 图片自检测(2026-11-29 用户要求):开关,和用哪个模型看图。
class _ImageCheckCard extends StatelessWidget {
  const _ImageCheckCard({required this.service});

  final ConfigService service;

  void _setTries(int n) => service.update(
    service.config.copyWith(imageCheckTries: n.clamp(1, maxImageCheckTries)),
  );

  @override
  Widget build(BuildContext context) {
    final cfg = service.config;
    // 菜单里的值:空的是跟对话一样,不然是「接口下标 模型下标」。
    final choices = <(String, String, String?, String?)>[
      ('', tr('和对话同一个模型'), null, null),
      for (final (i, l) in cfg.llms.indexed)
        if (l.enabled)
          for (final (k, m) in l.models.indexed)
            ('$i $k', '${l.name} · $m', l.id, m),
    ];
    final mine = choices.where((c) => c.$3 == cfg.imageCheckLlmId).toList();
    final now = !cfg.imageCheckOther || mine.isEmpty
        ? choices.first
        : mine.where((c) => c.$4 == cfg.imageCheckModel).firstOrNull ??
              mine.first;
    return ExperimentCard(
      title: tr('图片自检测'),
      about: tr('出图完成后,由看图模型对照提示词、参考图和角色设定检查画面。'),
      can: tr('发现与要求不符时写出修改意见,由 Agent 修改成稿并重新出图,重试次数可设定。'),
      risk: tr('每次检查额外消耗模型用量、延长出图时间;修改直接写入成稿,不经确认;看图模型的判断可能有误。'),
      value: cfg.imageCheck,
      onChanged: (v) => service.update(service.config.copyWith(imageCheck: v)),
      children: [
        Row(
          children: [
            Text(tr('看图的模型'), style: hintStyle),
            const SizedBox(width: 8),
            Flexible(
              child: PopupMenuButton<String>(
                popUpAnimationStyle: Motion.menu(context),
                tooltip: tr('看图的模型'),
                position: PopupMenuPosition.under,
                onSelected: (v) {
                  final c = choices.firstWhere((c) => c.$1 == v);
                  service.update(
                    service.config.copyWith(
                      imageCheckLlmId: () => c.$3,
                      imageCheckModel: () => c.$4,
                    ),
                  );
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
                child: PennaChip(
                  label: now.$2,
                  selected: cfg.imageCheckOther,
                  onTap: null,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('最多重试'), style: hintStyle),
            for (final n in imageCheckTriesChoices)
              PennaChip(
                label: tr('{0} 次', [n]),
                selected: cfg.imageCheckTries == n,
                onTap: () => _setTries(n),
              ),
            // 快捷档以外的自己填。
            PennaChip(
              label: imageCheckTriesChoices.contains(cfg.imageCheckTries)
                  ? tr('自定义')
                  : tr('{0} 次', [cfg.imageCheckTries]),
              selected: !imageCheckTriesChoices.contains(cfg.imageCheckTries),
              onTap: () async {
                final text = await askName(
                  context,
                  tr('最多重试几次(1–{0})', [maxImageCheckTries]),
                  '${cfg.imageCheckTries}',
                );
                final n = int.tryParse(text?.trim() ?? '');
                if (n != null) _setTries(n);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('字的颜色'), style: hintStyle),
            for (final (i, t) in reviewTints.indexed)
              _TintDot(
                tint: t,
                selected: i == cfg.imageCheckTint,
                onTap: () =>
                    service.update(service.config.copyWith(imageCheckTint: i)),
              ),
          ],
        ),
      ],
    );
  }
}

/// 一个能点的色块。
class _TintDot extends StatelessWidget {
  const _TintDot({
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final SeriesTint tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    customBorder: const CircleBorder(),
    onTap: onTap,
    child: Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(color: tint.text, shape: BoxShape.circle),
      child: selected
          ? Icon(Icons.check, size: 14, color: PennaColors.card)
          : null,
    ),
  );
}

/// PennaSoul:Agent 记着的约定和偏好。在这里看、加约定、删掉不要的。
class SoulSection extends StatelessWidget {
  const SoulSection({super.key, required this.soul});

  final SoulStore soul;

  Future<void> _add(BuildContext context) async {
    final text = await askName(
      context,
      tr('添加约定'),
      '',
      label: tr('约定'),
      hint: '',
      maxLines: 4,
    );
    if (text != null && text.trim().isNotEmpty) soul.remember(soulRule, text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: soul,
    builder: (context, _) {
      final rules = soul.entries.where((e) => e.kind == soulRule).toList();
      final likes = soul.entries.where((e) => e.kind != soulRule).toList();
      final cast = soul.cast;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PennaCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(tr('约定'), style: titleStyle)),
                    PennaButton(
                      label: tr('添加约定'),
                      icon: Icons.add,
                      borderColor: PennaColors.border,
                      onPressed: () => _add(context),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (rules.isEmpty) Text(tr('还没有'), style: hintStyle),
                for (final e in rules) _SoulRow(entry: e, soul: soul),
              ],
            ),
          ),
          gap,
          PennaCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('偏好'), style: titleStyle),
                const SizedBox(height: 6),
                if (likes.isEmpty) Text(tr('还没有'), style: hintStyle),
                for (final e in likes) _SoulRow(entry: e, soul: soul),
              ],
            ),
          ),
          gap,
          PennaCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('常用角色'), style: titleStyle),
                const SizedBox(height: 8),
                if (cast.isEmpty)
                  Text(tr('还没有'), style: hintStyle)
                else
                  // 横条图,同跑分榜(2026-11-25 用户要求):条长按次数比最多的那个。
                  for (final c in [
                    ...cast,
                  ]..sort((a, b) => b.count.compareTo(a.count)))
                    _CastBar(
                      name: c.name,
                      count: c.count,
                      most: cast.map((c) => c.count).reduce(max),
                      onRemove: () => soul.forgetCharacter(c.name),
                    ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// 常用角色的一行:名字、按次数画的横条、次数、删除。
class _CastBar extends StatelessWidget {
  const _CastBar({
    required this.name,
    required this.count,
    required this.most,
    required this.onRemove,
  });

  final String name;
  final int count;
  final int most;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 200,
          child: Tooltip(
            message: name,
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 14,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: PennaColors.slate100,
              borderRadius: BorderRadius.circular(4),
            ),
            child: FractionallySizedBox(
              widthFactor: most == 0 ? 0 : count / most,
              child: Container(
                decoration: BoxDecoration(
                  color: PennaColors.primary,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$count',
            textAlign: TextAlign.right,
            style: monoStyle.copyWith(
              fontSize: 12,
              color: PennaColors.slate700,
            ),
          ),
        ),
        IconButton(
          tooltip: tr('删除'),
          iconSize: 14,
          visualDensity: VisualDensity.compact,
          color: PennaColors.slate400,
          icon: const Icon(Icons.close),
          onPressed: onRemove,
        ),
      ],
    ),
  );
}

/// 一条记忆:原话、编辑、删除。
class _SoulRow extends StatelessWidget {
  const _SoulRow({required this.entry, required this.soul});

  final SoulEntry entry;
  final SoulStore soul;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(entry.text, style: const TextStyle(fontSize: 13))),
      IconButton(
        tooltip: tr('编辑'),
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        color: PennaColors.slate400,
        icon: const Icon(Icons.edit_outlined),
        onPressed: () async {
          final text = await askName(
            context,
            tr('编辑'),
            entry.text,
            label: entry.kind == soulRule ? tr('约定') : tr('偏好'),
            hint: '',
            maxLines: 4,
          );
          if (text != null) soul.edit(entry.id, text);
        },
      ),
      IconButton(
        tooltip: tr('删除'),
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        color: PennaColors.slate400,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => soul.forget(entry.id),
      ),
    ],
  );
}

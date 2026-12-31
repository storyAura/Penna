import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/app_config.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/look_switcher.dart';
import '../../core/theme.dart';
import '../../core/version.dart';
import '../../core/widgets.dart';
import '../update/update_flow.dart';
import 'settings_agent_sections.dart';
import 'settings_migrate_card.dart';
import 'settings_nav_order.dart';
import 'settings_polish_card.dart';
import 'settings_sections.dart';

part 'settings_app_look.dart';

/// 软件设置分区最宽多少:够宽时右边另起一栏放对话相关的开关。
const appSectionMaxWidth = 1200.0;

/// 宽于这个就分两栏,窄了右栏接在下面。
const _twoColumnsAt = 1000.0;

/// 「软件设置」:界面语言、深色模式、字体与头像、版本与更新、关于;
/// 右栏是对话相关的开关。
class AppSection extends StatelessWidget {
  const AppSection({super.key, required this.service});

  final ConfigService service;

  @override
  Widget build(BuildContext context) {
    final left = _general();
    final right = _ChatOptions(service: service);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < _twoColumnsAt
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [left, gap, right],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: left),
                const SizedBox(width: 20),
                Expanded(flex: 2, child: right),
              ],
            ),
    );
  }

  Widget _general() {
    final cfg = service.config;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(tr('软件设置'), tr('语言、外观与版本')),
        PennaCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('界面语言'), style: titleStyle),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final l in languages)
                    PennaButton(
                      label: l.name,
                      icon: l.code == cfg.language ? Icons.check : null,
                      background: l.code == cfg.language
                          ? PennaColors.primaryBg
                          : null,
                      foreground: l.code == cfg.language
                          ? PennaColors.primary
                          : null,
                      borderColor: l.code == cfg.language
                          ? PennaColors.primaryBorder
                          : PennaColors.border,
                      onPressed: () => service.update(
                        service.config.copyWith(language: l.code),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        gap,
        PennaCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('界面大小'), style: titleStyle),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in uiScales)
                    PennaChip(
                      label: '${(s * 100).round()}%',
                      selected: s == cfg.uiScale,
                      onTap: () =>
                          service.update(service.config.copyWith(uiScale: s)),
                    ),
                ],
              ),
            ],
          ),
        ),
        gap,
        _DarkThemeCard(service: service),
        gap,
        NavOrderCard(service: service),
        gap,
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Text(tr('字体与头像 · 可填任意已安装的字体名'), style: hintStyle),
        ),
        _Appearance(service: service),
        gap,
        MigrateCard(service: service),
        gap,
        UpdateCard(service: service),
        gap,
        const _About(),
      ],
    );
  }
}

/// 读「7」「7:30」「07:30」,得到当天第几分钟;读不了给 null。
int? parseClock(String text) {
  final m = RegExp(r'^(\d{1,2})(?::(\d{2}))?$').firstMatch(text.trim());
  if (m == null) return null;
  final hour = int.parse(m[1]!);
  final minute = int.parse(m[2] ?? '0');
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

/// 当天第几分钟写成 07:30。
String clockText(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// 深色模式:跟随系统、始终开启、始终关闭、自定义时间段。
class _DarkThemeCard extends StatelessWidget {
  const _DarkThemeCard({required this.service});

  final ConfigService service;

  Map<String, String> get _modes => {
    'system': tr('跟随系统'),
    'on': tr('始终开启'),
    'off': tr('始终关闭'),
    'schedule': tr('自定义时间段'),
  };

  @override
  Widget build(BuildContext context) {
    final cfg = service.config;
    return PennaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('深色模式'), style: titleStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in _modes.entries)
                Builder(
                  builder: (context) => PennaChip(
                    label: mode.value,
                    selected: cfg.darkTheme == mode.key,
                    onTap: () {
                      // 动画从点的这个按钮扩散开。
                      final box = context.findRenderObject() as RenderBox?;
                      if (box != null && box.hasSize) {
                        lookRevealOrigin = box.localToGlobal(
                          box.size.center(Offset.zero),
                        );
                      }
                      service.update(
                        service.config.copyWith(darkTheme: mode.key),
                      );
                    },
                  ),
                ),
            ],
          ),
          if (cfg.darkTheme == 'schedule') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _ClockField(
                  label: tr('开始'),
                  value: cfg.darkFrom,
                  onChanged: (v) =>
                      service.update(service.config.copyWith(darkFrom: v)),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('–'),
                ),
                _ClockField(
                  label: tr('结束'),
                  value: cfg.darkTo,
                  onChanged: (v) =>
                      service.update(service.config.copyWith(darkTo: v)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 填一个时间。按回车或点到别处才生效,填的读不了就放回原来的。
class _ClockField extends StatefulWidget {
  const _ClockField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_ClockField> createState() => _ClockFieldState();
}

class _ClockFieldState extends State<_ClockField> {
  late final _controller = TextEditingController(text: clockText(widget.value));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(_ClockField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _controller.text = clockText(widget.value);
  }

  void _submit() {
    final got = parseClock(_controller.text) ?? widget.value;
    _controller.text = clockText(got);
    if (got != widget.value) widget.onChanged(got);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    return Tooltip(
      message: widget.label,
      child: SizedBox(
        width: 72,
        child: TextField(
          contextMenuBuilder: pennaTextMenu,
          controller: _controller,
          focusNode: _focus,
          textAlign: TextAlign.center,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9:]')),
            LengthLimitingTextInputFormatter(5),
          ],
          onSubmitted: (_) => _submit(),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: PennaColors.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            border: border,
            enabledBorder: border,
          ),
        ),
      ),
    );
  }
}

/// 「内置角色预览图」先藏起来(用户要求):预览图仓库还没建,开了也下不到图。
/// 建好仓库后改成 true 就回来了,设置里的值和译文都还留着。
const _characterPreviewsReady = false;

/// 右栏:对话相关的开关(压缩大图、自动审批,内置角色预览图先藏着)和区域控制的分辨率对齐。
class _ChatOptions extends StatelessWidget {
  const _ChatOptions({required this.service});

  final ConfigService service;

  Widget _toggle(
    String title,
    String hint,
    bool value,
    ValueChanged<bool> on,
  ) => PennaCard(
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: titleStyle),
              Text(hint, style: hintStyle),
            ],
          ),
        ),
        Switch(value: value, onChanged: on),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cfg = service.config;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(tr('对话'), tr('对话中的图片与成稿处理')),
        _toggle(
          tr('压缩大图'),
          tr('超过 1 MB 的图片缩小至 2048 像素以内并转为 WebP'),
          cfg.compressImages,
          (v) => service.update(service.config.copyWith(compressImages: v)),
        ),
        gap,
        _toggle(
          tr('聊天只发本轮图片'),
          tr('新提问不再带上历史图片'),
          cfg.onlyTurnImages,
          (v) => service.update(service.config.copyWith(onlyTurnImages: v)),
        ),
        gap,
        _toggle(
          tr('图片模糊'),
          tr('生成的图片和档案库中的图片默认模糊,点击后显示'),
          cfg.blurImages,
          (v) => service.update(service.config.copyWith(blurImages: v)),
        ),
        gap,
        _toggle(
          tr('对话建议'),
          tr('新对话中提供几条创作建议'),
          cfg.chatIdeas,
          (v) => service.update(service.config.copyWith(chatIdeas: v)),
        ),
        gap,
        PennaCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('系列自动归档'), style: titleStyle),
              Text(tr('长期未使用的系列自动存入档案库'), style: hintStyle),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final days in const [0, 7, 14, 30])
                    PennaChip(
                      label: days == 0 ? tr('不自动归档') : tr('{0} 天', [days]),
                      selected: cfg.autoArchiveDays == days,
                      onTap: () => service.update(
                        service.config.copyWith(autoArchiveDays: days),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        gap,
        _toggle(
          tr('自动审批'),
          tr('Agent 对成稿的修改无需确认,直接生效'),
          cfg.autoApprove,
          (v) => service.update(service.config.copyWith(autoApprove: v)),
        ),
        gap,
        PennaCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('同系列带全文的页数'), style: titleStyle),
              // 跟着选的档位变,看得出眼前这一档到底带哪几页。
              Text(
                cfg.contextPages == 0
                    ? tr('Agent 读取整个系列的全文')
                    : tr('Agent 读取前后各 {0} 页的全文,其余页面仅读取页名', [
                        cfg.contextPages ~/ 2,
                      ]),
                style: hintStyle,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final n in contextPageChoices)
                    PennaChip(
                      label: n == 0 ? tr('不限') : '$n',
                      selected: cfg.contextPages == n,
                      onTap: () => service.update(
                        service.config.copyWith(contextPages: n),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        gap,
        InputPolishCard(service: service),
        if (_characterPreviewsReady) ...[
          gap,
          _toggle(
            tr('内置角色预览图'),
            tr('在角色库中下载并显示内置角色的预览图'),
            cfg.characterPreviews,
            (v) =>
                service.update(service.config.copyWith(characterPreviews: v)),
          ),
        ],
        gap,
        SectionHeading(tr('区域控制'), tr('画布的尺寸规则')),
        _LayoutSnapCard(
          value: cfg.layoutSnap,
          onChanged: (v) =>
              service.update(service.config.copyWith(layoutSnap: v)),
        ),
      ],
    );
  }
}

/// 分辨率对齐:几个常用的倍数点一下就换,也能自己填(1 到 [maxLayoutSnap])。
class _LayoutSnapCard extends StatefulWidget {
  const _LayoutSnapCard({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_LayoutSnapCard> createState() => _LayoutSnapCardState();
}

class _LayoutSnapCardState extends State<_LayoutSnapCard> {
  static const _common = [8, 16, 32, 64];

  late final _controller = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(_LayoutSnapCard old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _controller.text = '${widget.value}';
  }

  /// 填的数读不了时放回原来的,超出范围的截到范围里。
  void _submit() {
    final v = int.tryParse(_controller.text.trim());
    if (v == null) {
      _controller.text = '${widget.value}';
      return;
    }
    final got = v.clamp(minLayoutSnap, maxLayoutSnap);
    _controller.text = '$got';
    if (got != widget.value) widget.onChanged(got);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    return PennaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('分辨率对齐'), style: titleStyle),
          Text(tr('画布的宽和高按此数值的整数倍取值'), style: hintStyle),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final n in _common)
                PennaChip(
                  label: '$n px',
                  selected: widget.value == n,
                  onTap: () => widget.onChanged(n),
                ),
              Tooltip(
                message: tr('1 为不对齐'),
                child: SizedBox(
                  width: 64,
                  child: TextField(
                    contextMenuBuilder: pennaTextMenu,
                    controller: _controller,
                    focusNode: _focus,
                    textAlign: TextAlign.center,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _submit(),
                    style: const TextStyle(fontSize: 12.5),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: PennaColors.card,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: border,
                      enabledBorder: border,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

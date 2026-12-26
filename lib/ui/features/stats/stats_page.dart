import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/harness/context_meter.dart' show formatTokens;
import '../../../data/services/usage_store.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

part 'stats_day.dart';
part 'stats_heat.dart';

/// 统计页(2026-12-26 用户选的样式 C「三条一起看」):出图、Token、使用时间各一条热力图,
/// 点一格三条同时选中那天,下面写着那天的明细;再下面是各接口一共用了多少。
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  /// 选中的那天;没选过是今天。
  DateTime? _picked;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: PennaColors.bg,
    child: Column(
      children: [
        PennaBar(
          color: PennaColors.card,
          children: [
            Icon(Icons.insights_outlined, size: 15, color: PennaColors.primary),
            const SizedBox(width: 6),
            Text(
              tr('统计'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: usageStats,
            builder: (context, _) => _body(),
          ),
        ),
      ],
    ),
  );

  Widget _body() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final total = usageStats.total;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Card(
                children: [
                  for (final m in _Metric.values) ...[
                    if (m.index > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1, color: PennaColors.border),
                      ),
                    _Strip(
                      metric: m,
                      total: m.of(total),
                      today: today,
                      picked: _picked ?? today,
                      onPick: (day) => setState(() => _picked = day),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Divider(height: 1, color: PennaColors.border),
                  const SizedBox(height: 14),
                  _Day(day: _picked ?? today),
                ],
              ),
              const SizedBox(height: 14),
              _Card(
                children: [
                  Text(
                    '${tr('总消耗 token')} · ${tr('按 API')}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Bars(total.tokens),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 15, 18, 17),
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: PennaColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// 三样数各自叫什么、怎么取、怎么写、用哪一组颜色。
enum _Metric {
  images,
  tokens,
  time;

  String get label => switch (this) {
    images => tr('出图'),
    tokens => 'Token',
    time => tr('使用时间'),
  };

  int of(DayUsage d) => switch (this) {
    images => d.images,
    tokens => d.tokenTotal,
    time => d.seconds,
  };

  String show(int v) => switch (this) {
    images => tr('{0} 张', [_grouped(v)]),
    tokens => formatTokens(v),
    time => _hoursText(v),
  };

  /// 从没有到最多的五档颜色:同一个色相由浅到深(深色配色里由暗到亮)。
  List<Color> get ramp => PennaColors.isDark
      ? switch (this) {
          images => const [
            Color(0xFF242A34),
            Color(0xFF1D3B6E),
            Color(0xFF2A5CB4),
            Color(0xFF4C8DFF),
            Color(0xFFA5C8FF),
          ],
          tokens => const [
            Color(0xFF242A34),
            Color(0xFF54301B),
            Color(0xFF99501F),
            Color(0xFFE76624),
            Color(0xFFFFB48A),
          ],
          time => const [
            Color(0xFF242A34),
            Color(0xFF0F443D),
            Color(0xFF0B7468),
            Color(0xFF00A888),
            Color(0xFF7FE3CD),
          ],
        }
      : switch (this) {
          images => const [
            Color(0xFFE9EEF5),
            Color(0xFFCCE0FE),
            Color(0xFF8FB8FB),
            Color(0xFF4A86F3),
            Color(0xFF1D4ED8),
          ],
          tokens => const [
            Color(0xFFE9EEF5),
            Color(0xFFFDE0CF),
            Color(0xFFFBB189),
            Color(0xFFF47230),
            Color(0xFFB0440F),
          ],
          time => const [
            Color(0xFFE9EEF5),
            Color(0xFFC9F2E7),
            Color(0xFF7FDCC4),
            Color(0xFF00B894),
            Color(0xFF00755E),
          ],
        };
}

/// 12345 → `12,345`。
String _grouped(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// 11520 秒 → 「3 小时 12 分」;一百小时以上不写零头。
String _hoursText(int seconds) {
  final minutes = seconds ~/ 60;
  final (h, m) = (minutes ~/ 60, minutes % 60);
  if (h == 0) return tr('{0} 分', [m]);
  return h >= 100 || m == 0
      ? tr('{0} 小时', [_grouped(h)])
      : tr('{0} 小时 {1} 分', [h, m]);
}

String _monthName(int month) => currentLanguage == 'en'
    ? const [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ][month - 1]
    : tr('{0} 月', [month]);

/// 「12 月 26 日 · 周六」。
String _dayTitle(DateTime d) {
  final date = currentLanguage == 'en'
      ? '${_monthName(d.month)} ${d.day}'
      : tr('{0} 月 {1} 日', [d.month, d.day]);
  final week = [
    tr('周一'),
    tr('周二'),
    tr('周三'),
    tr('周四'),
    tr('周五'),
    tr('周六'),
    tr('周日'),
  ][d.weekday - 1];
  return '$date · $week';
}

TextStyle get _grey => TextStyle(fontSize: 12.5, color: PennaColors.slate500);
TextStyle get _axis =>
    TextStyle(fontSize: 11, height: 1, color: PennaColors.slate500);

part of 'stats_page.dart';

// 选中那天的明细,和按接口排的横条。

class _Day extends StatelessWidget {
  const _Day({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final use = usageStats.on(day);
    final sum = use.tokenSum;
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _dayTitle(day),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (final m in _Metric.values)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 84, child: Text(m.label, style: _grey)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.show(m.of(use)),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (m == _Metric.tokens && use.tokenTotal > 0)
                        Text(
                          '${tr('输入 {0}', [formatTokens(sum.input)])} · '
                          '${tr('输出 {0}', [formatTokens(sum.output)])}',
                          style: _grey.copyWith(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    final bars = _titled('Token · ${tr('按 API')}', _Bars(use.tokens));
    final hours = _titled('${tr('出图')} · ${tr('几点出的')}', _Hours(use.hours));
    return AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.expand,
      alignment: Alignment.topCenter,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 860
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  facts,
                  const SizedBox(height: 18),
                  bars,
                  const SizedBox(height: 18),
                  hours,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 230, child: facts),
                  const SizedBox(width: 30),
                  Expanded(child: bars),
                  const SizedBox(width: 30),
                  SizedBox(width: 330, child: hours),
                ],
              ),
      ),
    );
  }

  Widget _titled(String title, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: _grey),
      const SizedBox(height: 8),
      child,
    ],
  );
}

/// 各接口用掉的 token,多的在前,一个一条。
class _Bars extends StatelessWidget {
  const _Bars(this.tokens);

  final Map<String, TokenCount> tokens;

  @override
  Widget build(BuildContext context) {
    int sum(TokenCount c) => c.input + c.output;
    final list = tokens.entries.toList()
      ..sort((a, b) => sum(b.value).compareTo(sum(a.value)));
    if (list.isEmpty) return Text('—', style: _grey);
    final most = math.max(1, sum(list.first.value));
    const value = TextStyle(fontSize: 12.5);
    return Column(
      children: [
        for (final e in list)
          Tooltip(
            message: [
              tr('输入 {0}', [formatTokens(e.value.input)]),
              tr('缓存 {0}', [formatTokens(e.value.cached)]),
              tr('输出 {0}', [formatTokens(e.value.output)]),
            ].join(' · '),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 128,
                    child: Text(
                      e.key.isEmpty ? tr('没记名字的') : e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: value,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: Motion.of(context, Motion.base),
                        curve: Motion.expand,
                        // 再少也看得见一点。
                        widthFactor: math.max(0.004, sum(e.value) / most),
                        child: Container(
                          height: 9,
                          decoration: BoxDecoration(
                            color: _Metric.images.ramp[3],
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 62,
                    child: Text(
                      formatTokens(sum(e.value)),
                      textAlign: TextAlign.right,
                      style: value,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 一天 24 小时各出了几张。
class _Hours extends StatelessWidget {
  const _Hours(this.hours);

  final List<int> hours;

  @override
  Widget build(BuildContext context) {
    final most = math.max(1, hours.fold(0, math.max));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 62,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: PennaColors.border)),
          ),
          child: Row(
            children: [
              for (var h = 0; h < 24; h++) ...[
                if (h > 0) const SizedBox(width: 2),
                Expanded(
                  child: _bar(h, hours.isEmpty ? 0 : hours[h], most, context),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final h in [
              tr('{0} 点', [0]),
              '6',
              '12',
              '18',
              '24',
            ])
              Text(h, style: _axis),
          ],
        ),
      ],
    );
  }

  /// 整列都能悬停看数,不用对准那根柱子。
  Widget _bar(int hour, int n, int most, BuildContext context) => Tooltip(
    message: '${tr('{0} 点', [hour])} · ${_Metric.images.show(n)}',
    child: Align(
      alignment: Alignment.bottomCenter,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.base),
        curve: Motion.expand,
        height: n == 0 ? 0 : math.max(3, 58 * n / most),
        decoration: BoxDecoration(
          color: _Metric.images.ramp[3],
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      ),
    ),
  );
}

part of 'stats_page.dart';

// 一条热力图:一列一周、一格一天,像 GitHub 的那种。

/// 左边写一共多少、今天多少,右边是热力图。
class _Strip extends StatelessWidget {
  const _Strip({
    required this.metric,
    required this.total,
    required this.today,
    required this.picked,
    required this.onPick,
  });

  final _Metric metric;
  final int total;
  final DateTime today;
  final DateTime picked;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 150,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(metric.label, style: _grey),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                metric.show(total),
                style: const TextStyle(
                  fontSize: 23,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              tr('今天 {0}', [metric.show(metric.of(usageStats.on(today)))]),
              style: _grey,
            ),
          ],
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: _Heat(
          metric: metric,
          today: today,
          picked: picked,
          onPick: onPick,
        ),
      ),
    ],
  );
}

const _cellHeight = 11.0, _cellGap = 3.0;

/// 星期那一列占多宽、月份那一行占多高。
const _weekdayWidth = 32.0, _monthHeight = 18.0;

class _Heat extends StatefulWidget {
  const _Heat({
    required this.metric,
    required this.today,
    required this.picked,
    required this.onPick,
  });

  final _Metric metric;
  final DateTime today;
  final DateTime picked;
  final ValueChanged<DateTime> onPick;

  @override
  State<_Heat> createState() => _HeatState();
}

class _HeatState extends State<_Heat> {
  /// 鼠标在第几格;不在格子上是 null。
  int? _over;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth - _weekdayWidth;
      // 一年 53 列;窗口窄时少画几周,格子别挤成线。
      final weeks = (width / (_cellHeight + _cellGap)).floor().clamp(4, 53);
      final cell = (width + _cellGap) / weeks;
      final today = widget.today;
      // 一列从周日开始,最后一列是这一周。
      final first = DateTime(
        today.year,
        today.month,
        today.day - today.weekday % 7 - (weeks - 1) * 7,
      );
      final days = [
        for (var i = 0; i < weeks * 7; i++)
          if (DateTime(first.year, first.month, first.day + i) case final d
              when !d.isAfter(today))
            d,
      ];
      int? at(Offset p) {
        final col = ((p.dx - _weekdayWidth) / cell).floor();
        final row = ((p.dy - _monthHeight) / (_cellHeight + _cellGap)).floor();
        final i = col * 7 + row;
        return p.dx < _weekdayWidth || row < 0 || row > 6 || i >= days.length
            ? null
            : i;
      }

      final values = [for (final d in days) widget.metric.of(usageStats.on(d))];
      final over = _over == null || _over! >= days.length ? null : _over;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          MouseRegion(
            cursor: over == null ? MouseCursor.defer : SystemMouseCursors.click,
            onHover: (e) {
              final i = at(e.localPosition);
              if (i != _over) setState(() => _over = i);
            },
            onExit: (_) => setState(() => _over = null),
            child: GestureDetector(
              onTapUp: (e) {
                if (at(e.localPosition) case final i?) widget.onPick(days[i]);
              },
              child: CustomPaint(
                size: Size(
                  box.maxWidth,
                  _monthHeight + 7 * (_cellHeight + _cellGap) - _cellGap,
                ),
                painter: _HeatPainter(
                  days: days,
                  levels: _levels(values, widget.metric),
                  ramp: widget.metric.ramp,
                  cell: cell,
                  over: over,
                  picked: days.indexOf(widget.picked),
                  axis: DefaultTextStyle.of(context).style.merge(_axis),
                  outline: PennaColors.text,
                ),
              ),
            ),
          ),
          if (over != null)
            // 浮在格子上方。格子在这一行的几分之几处,提示就拿自己的几分之几处对着它,
            // 所以多长都不出边。
            Positioned(
              left: 0,
              right: 0,
              bottom:
                  7 * (_cellHeight + _cellGap) -
                  over % 7 * (_cellHeight + _cellGap) +
                  2,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment(
                    2 *
                            (_weekdayWidth + (over ~/ 7 + 0.5) * cell) /
                            box.maxWidth -
                        1,
                    0,
                  ),
                  child: _Tip(
                    '${_dayTitle(days[over])} · '
                    '${widget.metric.show(values[over])}',
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// 各天是第几档:有数的那些日子按多少排开,前四分之一最浅、最后两成多最深。
/// 照全部日子排,窗口拉窄了颜色不变。
List<int> _levels(List<int> values, _Metric metric) {
  final all = [
    for (final d in usageStats.days)
      if (metric.of(d) case final v when v > 0) v,
  ]..sort();
  int cut(double p) => all[(all.length * p).floor().clamp(0, all.length - 1)];
  return [
    for (final v in values)
      v == 0
          ? 0
          : v < cut(0.25)
          ? 1
          : v < cut(0.5)
          ? 2
          : v < cut(0.78)
          ? 3
          : 4,
  ];
}

/// 和别处的悬停提示一个样子。
class _Tip extends StatelessWidget {
  const _Tip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final look = TooltipTheme.of(context);
    return Container(
      padding: look.padding,
      decoration: look.decoration,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: look.textStyle,
      ),
    );
  }
}

class _HeatPainter extends CustomPainter {
  _HeatPainter({
    required this.days,
    required this.levels,
    required this.ramp,
    required this.cell,
    required this.over,
    required this.picked,
    required this.axis,
    required this.outline,
  });

  final List<DateTime> days;
  final List<int> levels;
  final List<Color> ramp;

  /// 一列多宽(连右边的缝)。
  final double cell;
  final int? over;
  final int picked;
  final TextStyle axis;
  final Color outline;

  RRect _rect(int i) => RRect.fromRectAndRadius(
    Rect.fromLTWH(
      _weekdayWidth + i ~/ 7 * cell,
      _monthHeight + i % 7 * (_cellHeight + _cellGap),
      cell - _cellGap,
      _cellHeight,
    ),
    const Radius.circular(3),
  );

  double _text(Canvas canvas, String text, Offset at) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: axis),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at);
    return painter.width;
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final (row, name) in [(1, tr('一')), (3, tr('三')), (5, tr('五'))]) {
      _text(
        canvas,
        name,
        Offset(0, _monthHeight + row * (_cellHeight + _cellGap)),
      );
    }
    // 换了月份的那一列上面写月份;挨得太近的不写。
    var free = 0.0;
    for (var i = 0; i < days.length; i += 7) {
      final x = _weekdayWidth + i ~/ 7 * cell;
      if (i > 0 && days[i].month == days[i - 7].month || x < free) continue;
      // 最左边那一列是半个月的尾巴时,让给下一个月。
      if (i == 0 && days[i].day > 14) continue;
      free = x + _text(canvas, _monthName(days[i].month), Offset(x, 0)) + 8;
    }
    final fill = Paint();
    for (var i = 0; i < days.length; i++) {
      canvas.drawRRect(_rect(i), fill..color = ramp[levels[i]]);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = outline;
    if (over case final i?) {
      canvas.drawRRect(
        _rect(i),
        line
          ..strokeWidth = 1.5
          ..color = outline.withValues(alpha: 0.5),
      );
    }
    if (picked >= 0) {
      canvas.drawRRect(
        _rect(picked).inflate(1.5),
        line
          ..strokeWidth = 2
          ..color = outline,
      );
    }
  }

  @override
  bool shouldRepaint(_HeatPainter old) => true;
}

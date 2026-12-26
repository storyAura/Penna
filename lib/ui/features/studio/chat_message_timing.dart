part of 'chat_message_view.dart';

const _bodyStyle = TextStyle(fontSize: 14, height: 1.6);

/// 等第一个字出来时的三个小点:慢慢地依次亮起、浮起再暗下去,安静不抢眼。
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, this.since});

  /// 从什么时候开始等的;给了就在小点后面写「已等 n 秒」。
  final DateTime? since;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: const Size(22, 12),
              painter: _DotsPainter(
                _controller,
                PennaColors.slate400,
                PennaColors.primary,
              ),
            ),
          ),
          if (widget.since case final since?) ...[
            const SizedBox(width: 6),
            Elapsed(since: since, waiting: true),
          ],
        ],
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.phase, this.base, this.accent) : super(repaint: phase);

  final Animation<double> phase;
  final Color base, accent;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 3; i++) {
      final t = (phase.value - i * 0.08) % 1;
      final up = t < 0.5
          ? Curves.easeInOut.transform(1 - (t / 0.25 - 1).abs())
          : 0.0;
      paint.color = Color.lerp(base, accent, up)!;
      canvas.drawCircle(
        Offset(2.0 + i * 7, size.height / 2 - 2 * up),
        1.5 + 0.5 * up,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.phase != phase || old.base != base || old.accent != accent;
}

/// 用了多久的写法:不到一分钟写秒,往上写「1 分 05 秒」。
String elapsedLabel(Duration d) {
  final s = d.inSeconds;
  return s < 60
      ? tr('{0} 秒', [s])
      : tr('{0} 分 {1} 秒', [s ~/ 60, '${s % 60}'.padLeft(2, '0')]);
}

/// 从 [since] 到现在过了多久,一秒一跳。[waiting] 时写成「已等 n 秒」。
class Elapsed extends StatelessWidget {
  const Elapsed({super.key, required this.since, this.waiting = false});

  final DateTime since;
  final bool waiting;

  @override
  Widget build(BuildContext context) => _Ticking(
    builder: (_) {
      final d = DateTime.now().difference(since);
      final label = elapsedLabel(d.isNegative ? Duration.zero : d);
      return Text(
        waiting ? tr('已等 {0}', [label]) : label,
        style: TextStyle(fontSize: 11, color: PennaColors.slate400),
      );
    },
  );
}

/// 里面的字一秒重画一次。
class _Ticking extends StatefulWidget {
  const _Ticking({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? _tick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      _tick ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// 这条回复出自哪个模型。
class _ModelTag extends StatelessWidget {
  const _ModelTag({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return PennaCard(
      color: PennaColors.slate100,
      borderColor: PennaColors.slate100,
      radius: 4,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Text(
        name,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: PennaColors.slate500),
      ),
    );
  }
}

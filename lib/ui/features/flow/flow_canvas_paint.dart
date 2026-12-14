part of 'flow_canvas.dart';

// 画布上每样东西摆在哪([_NodeBox])和怎么画([_FlowPainter])。坐标都是工作流里的坐标。

const _titleH = 28.0, _portH = 22.0, _fieldH = 24.0, _fieldGap = 3.0;
const _pad = 10.0, _portR = 5.0;

/// 多行文字至少留多高。
const _textMin = 64.0;

/// 缩到多小就不画节点里的字了(看不清,也画得慢)。
const _tinyScale = 0.35;

/// 接口、连线按类型上色,和 ComfyUI 一样。
Color _typeColor(String type) => switch (type) {
  'MODEL' => const Color(0xFFB39DDB),
  'CLIP' => const Color(0xFFE6B800),
  'VAE' => const Color(0xFFFF6E6E),
  'CONDITIONING' => const Color(0xFFFFA931),
  'LATENT' => const Color(0xFFE879D9),
  'IMAGE' => const Color(0xFF64B5F6),
  'MASK' => const Color(0xFF66BB6A),
  'CONTROL_NET' => const Color(0xFF3EC7A0),
  'CLIP_VISION' || 'CLIP_VISION_OUTPUT' => const Color(0xFF9CCC65),
  'VIDEO' || 'AUDIO' => const Color(0xFF4DB6AC),
  _ => const Color(0xFF9AA4B2),
};

/// 一个节点的摆法:标题在 [FlowNode.y] 上面(同 ComfyUI),下面依次是接口、能填的几项。
class _NodeBox {
  _NodeBox(this.node) {
    width = math.max(node.w, node.note ? 120.0 : 180.0);
    inputs = [
      for (final p in node.inputs)
        // 控件只在接了线时露出接口。
        if (!p.widget || p.link != null) p,
    ];
    final linked = {
      for (final p in node.inputs)
        if (p.widget && p.link != null) p.name,
    };
    fields = [
      for (final f in node.fields)
        if (!linked.contains(f.name)) f,
    ];
    final rows = math.max(inputs.length, node.outputs.length);
    fieldTop = node.y + (rows == 0 ? 6 : 6 + rows * _portH + 4);
    final big = fields.where(_isLong).length;
    final fixed =
        fieldTop -
        node.y +
        (fields.length - big) * (_fieldH + _fieldGap) +
        big * _fieldGap +
        6;
    // 没有文字框的按内容高:ComfyUI 里多出来的是图片预览、专用面板,这里不画。
    height = node.collapsed
        ? 0
        : big == 0
        ? fixed
        : math.max(node.h, fixed + big * _textMin);
    _longH = big == 0 ? 0 : (height - fixed) / big;
  }

  final FlowNode node;
  late final double width, height, fieldTop, _longH;
  late final List<FlowPort> inputs;
  late final List<FlowField> fields;

  Rect get rect => Rect.fromLTWH(node.x, node.y, width, height);
  Rect get full =>
      Rect.fromLTWH(node.x, node.y - _titleH, width, height + _titleH);

  /// 标题那一条,和它左边展开 / 收起的箭头。
  Rect get title => Rect.fromLTWH(node.x, node.y - _titleH, width, _titleH);
  Rect get arrow => Rect.fromLTWH(node.x + 4, node.y - _titleH, 22, _titleH);

  /// 占几行高的文字:带换行、比较长的,和说明卡片。
  bool _isLong(FlowField f) =>
      node.note ||
      f.value is String &&
          ((f.value! as String).length > 48 ||
              (f.value! as String).contains('\n') ||
              f.name == 'text');

  Offset input(String name) {
    if (node.collapsed) return Offset(node.x, node.y - _titleH / 2);
    final at = inputs.indexWhere((p) => p.name == name);
    return Offset(node.x, node.y + 6 + (math.max(at, 0) + 0.5) * _portH);
  }

  Offset output(int slot) => node.collapsed
      ? Offset(node.x + width, node.y - _titleH / 2)
      : Offset(node.x + width, node.y + 6 + (slot + 0.5) * _portH);

  Iterable<(FlowField, Rect)> get fieldRects sync* {
    if (node.collapsed) return;
    var y = fieldTop;
    for (final f in fields) {
      final h = _isLong(f) ? _longH : _fieldH;
      yield (f, Rect.fromLTWH(node.x + _pad, y, width - 2 * _pad, h));
      y += h + _fieldGap;
    }
  }
}

/// 正在拉的一条线:从 [from] 到鼠标。
typedef _Pull = ({Offset from, Offset to, bool forward, String type});

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.doc,
    required this.boxes,
    required this.offset,
    required this.scale,
    required this.selected,
    required this.pull,
    required this.missing,
    required this.texts,
    required this.font,
    required this.version,
  });

  final FlowDoc doc;
  final Map<String, _NodeBox> boxes;
  final Offset offset;
  final double scale;
  final Set<String> selected;
  final _Pull? pull;

  /// 这台 ComfyUI 没装的节点。
  final bool Function(String type) missing;

  /// 排好的字,按内容和样子记着(拖动时每帧都要画)。
  final Map<(String, double, double, int, int), TextPainter> texts;
  final TextStyle font;
  final int version;

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    double width, {
    double size = 12,
    Color? color,
    int lines = 1,
    bool right = false,
    FontWeight weight = FontWeight.w400,
  }) {
    if (text.isEmpty || width < 8) return;
    final tint = color ?? PennaColors.text;
    if (texts.length > 4000) texts.clear();
    final p = texts[(text, width, size, lines, tint.toARGB32())] ??=
        TextPainter(
          text: TextSpan(
            // 一行的只要开头,几千字的提示词不用全排。
            text: lines == 1 && text.length > 200
                ? text.substring(0, 200)
                : text,
            style: font.copyWith(
              fontSize: size,
              color: tint,
              fontWeight: weight,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: lines,
          ellipsis: '…',
        )..layout(maxWidth: width);
    p.paint(canvas, right ? at.translate(width - p.width, 0) : at);
  }

  Path _wire(Offset a, Offset b) {
    final bend = math.max(30.0, math.min(160.0, (b.dx - a.dx).abs() / 2));
    return Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx + bend, a.dy, b.dx - bend, b.dy, b.dx, b.dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = PennaColors.bg);
    _grid(canvas, size);
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..scale(scale);
    final view = Rect.fromLTWH(
      -offset.dx / scale,
      -offset.dy / scale,
      size.width / scale,
      size.height / scale,
    );
    for (final g in doc.groups) {
      _group(canvas, g);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    for (final w in doc.wires) {
      final a = boxes[w.from], b = boxes[w.to];
      if (a == null || b == null) continue;
      final hot = selected.contains(w.from) || selected.contains(w.to);
      canvas.drawPath(
        _wire(a.output(w.slot), b.input(w.input)),
        line
          ..color = _typeColor(w.type).withValues(alpha: hot ? 1 : 0.7)
          ..strokeWidth = hot ? 3 : 2.2,
      );
    }
    for (final box in boxes.values) {
      if (view.overlaps(box.full.inflate(8))) _node(canvas, box);
    }
    if (pull case final p?) {
      canvas.drawPath(
        p.forward ? _wire(p.from, p.to) : _wire(p.to, p.from),
        line
          ..color = _typeColor(p.type)
          ..strokeWidth = 3,
      );
    }
    canvas.restore();
  }

  void _grid(Canvas canvas, Size size) {
    final step = 40 * scale;
    if (step < 12) return;
    final dots = <Offset>[
      for (var x = offset.dx % step; x < size.width; x += step)
        for (var y = offset.dy % step; y < size.height; y += step) Offset(x, y),
    ];
    canvas.drawPoints(
      ui.PointMode.points,
      dots,
      Paint()
        ..color = PennaColors.slate400.withValues(alpha: 0.35)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
  }

  void _group(Canvas canvas, FlowGroup g) {
    final color = _hex(g.color) ?? PennaColors.slate400;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(g.x, g.y, g.w, g.h),
      const Radius.circular(10),
    );
    canvas
      ..drawRRect(rect, Paint()..color = color.withValues(alpha: 0.10))
      ..drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = color.withValues(alpha: 0.45),
      );
    _text(
      canvas,
      g.title,
      Offset(g.x + 12, g.y + 8),
      g.w - 24,
      size: 15,
      color: PennaColors.slate500,
      weight: FontWeight.w600,
    );
  }

  Color? _hex(String? s) {
    if (s == null || !s.startsWith('#')) return null;
    final raw = s.substring(1);
    final six = raw.length == 3 ? raw.split('').map((c) => '$c$c').join() : raw;
    final v = int.tryParse(six, radix: 16);
    return v == null || six.length != 6 ? null : Color(0xFF000000 | v);
  }

  void _node(Canvas canvas, _NodeBox box) {
    final node = box.node;
    final full = RRect.fromRectAndRadius(box.full, const Radius.circular(9));
    final gone = !node.note && missing(node.type);
    final picked = selected.contains(node.id);
    if (node.off) {
      canvas.saveLayer(
        box.full.inflate(6),
        Paint()..color = Colors.white.withValues(alpha: 0.45),
      );
    }
    canvas
      ..drawRRect(
        full.shift(const Offset(0, 2)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.10)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawRRect(
        full,
        Paint()..color = node.note ? PennaColors.lock : PennaColors.card,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(node.x, node.y - _titleH, box.width, _titleH),
          topLeft: const Radius.circular(9),
          topRight: const Radius.circular(9),
          bottomLeft: Radius.circular(node.collapsed ? 9 : 0),
          bottomRight: Radius.circular(node.collapsed ? 9 : 0),
        ),
        Paint()..color = gone ? PennaColors.diffDel : PennaColors.slate100,
      )
      ..drawRRect(
        full,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = picked ? 2.4 : 1
          ..color = picked
              ? PennaColors.primary
              : gone
              ? PennaColors.diffDelText
              : PennaColors.border,
      );
    _text(
      canvas,
      node.mode == 4
          ? '${node.title} · ${tr('已绕过')}'
          : node.mode == 2
          ? '${node.title} · ${tr('已静音')}'
          : node.title,
      Offset(node.x + 26, node.y - _titleH + 6),
      box.width - 26 - _pad - 34,
      size: 12.5,
      weight: FontWeight.w600,
      color: gone ? PennaColors.diffDelText : null,
    );
    if (scale >= _tinyScale) {
      _text(
        canvas,
        '#${node.id}',
        Offset(node.x + box.width - 44, node.y - _titleH + 8),
        36,
        size: 10,
        right: true,
        color: PennaColors.slate400,
      );
    }
    _arrow(canvas, box.arrow.center, open: !node.collapsed);
    _ports(canvas, box);
    for (final (f, rect) in box.fieldRects) {
      _field(canvas, box, f, rect);
    }
    if (node.off) canvas.restore();
  }

  /// 展开的朝下,收起的朝右。
  void _arrow(Canvas canvas, Offset at, {required bool open}) {
    final points = open
        ? const [Offset(-4, -2), Offset(0, 2.5), Offset(4, -2)]
        : const [Offset(-2, -4), Offset(2.5, 0), Offset(-2, 4)];
    canvas.drawPath(
      Path()..addPolygon([for (final p in points) at + p], false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = PennaColors.slate500,
    );
  }

  void _ports(Canvas canvas, _NodeBox box) {
    final node = box.node;
    final half = node.outputs.isEmpty || box.inputs.isEmpty
        ? box.width - 30
        : box.width / 2 - 18;
    final names = scale >= _tinyScale && !node.collapsed;
    void dot(Offset at, String type, bool linked) {
      canvas.drawCircle(at, _portR, Paint()..color = _typeColor(type));
      if (!linked) {
        canvas.drawCircle(at, _portR - 2, Paint()..color = PennaColors.card);
      }
    }

    for (final p in box.inputs) {
      final at = box.input(p.name);
      dot(at, p.type, p.link != null);
      if (!names) continue;
      _text(
        canvas,
        p.name,
        at + const Offset(11, -8),
        half,
        size: 11.5,
        color: PennaColors.slate700,
      );
    }
    for (final (i, p) in node.outputs.indexed) {
      final at = box.output(i);
      dot(at, p.type, p.link != null);
      if (!names) continue;
      _text(
        canvas,
        p.name,
        Offset(at.dx - 11 - half, at.dy - 8),
        half,
        size: 11.5,
        right: true,
        color: PennaColors.slate700,
      );
    }
  }

  void _field(Canvas canvas, _NodeBox box, FlowField f, Rect rect) {
    final long = box._isLong(f);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    if (!box.node.note) {
      canvas.drawRRect(shape, Paint()..color = PennaColors.slate50);
    }
    if (scale < _tinyScale) return;
    final value = f.value;
    if (long) {
      final text = '$value';
      _text(
        canvas,
        text.isEmpty && !box.node.note ? f.name : text,
        rect.topLeft + const Offset(8, 6),
        rect.width - 16,
        size: 11.5,
        lines: math.max(1, (rect.height - 10) ~/ 16),
        color: text.isEmpty ? PennaColors.slate400 : PennaColors.slate700,
      );
      return;
    }
    final top = rect.top + (rect.height - 15) / 2;
    if (value is Map) {
      // Power Lora Loader 的一项:开关、名字、权重。
      final on = value['on'] != false;
      _switch(canvas, Offset(rect.left + 8, rect.center.dy), on);
      _text(
        canvas,
        '${value['lora']}'.split(RegExp(r'[\\/]')).last,
        Offset(rect.left + 36, top),
        rect.width - 90,
        size: 11.5,
        color: on ? PennaColors.slate700 : PennaColors.slate400,
      );
      _text(
        canvas,
        '${value['strength'] ?? 1}',
        Offset(rect.right - 50, top),
        42,
        size: 11.5,
        right: true,
      );
      return;
    }
    final name = rect.width * 0.46;
    _text(
      canvas,
      f.name,
      Offset(rect.left + 8, top),
      name - 10,
      size: 11.5,
      color: PennaColors.slate500,
    );
    if (value is bool) {
      _switch(canvas, Offset(rect.right - 30, rect.center.dy), value);
      return;
    }
    _text(
      canvas,
      '${value ?? ''}',
      Offset(rect.left + name, top),
      rect.width - name - 8,
      size: 11.5,
      right: true,
    );
  }

  void _switch(Canvas canvas, Offset left, bool on) {
    final rect = Rect.fromCenter(
      center: left.translate(11, 0),
      width: 22,
      height: 12,
    );
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()..color = on ? PennaColors.primary : PennaColors.slate400,
      )
      ..drawCircle(
        Offset(on ? rect.right - 6 : rect.left + 6, rect.center.dy),
        4,
        Paint()..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_FlowPainter old) => true;
}

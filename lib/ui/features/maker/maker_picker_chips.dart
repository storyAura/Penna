part of 'maker_picker.dart';

/// 一个带小图的词(姿势、视线);选中的描蓝边。
class _PictureCard extends StatelessWidget {
  const _PictureCard({
    required this.file,
    required this.width,
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
  });

  final String file, label, hint;
  final double width;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hint == label ? '' : hint,
    waitDuration: const Duration(milliseconds: 500),
    child: SizedBox(
      width: width,
      child: Material(
        color: on ? PennaColors.primaryBg : PennaColors.slate50,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: on ? PennaColors.primary : PennaColors.border,
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image.asset(
                      'assets/maker/scene/$file.webp',
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? PennaColors.primary : PennaColors.slate700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 一个词,或戴着的一件;选中的描蓝边。
class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
    this.dot,
    this.low,
    this.onRemove,
  });

  final String label, hint;
  final bool on;
  final Color? dot, low;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hint == label ? '' : hint,
    waitDuration: const Duration(milliseconds: 500),
    child: Material(
      color: on ? PennaColors.primaryBg : PennaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: on ? PennaColors.primary : PennaColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot case final color?) ...[
                MakerDot(color: color, low: low, size: 10),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? PennaColors.primary : PennaColors.slate700,
                  ),
                ),
              ),
              if (onRemove case final onRemove?)
                Tooltip(
                  message: tr('拿掉'),
                  child: InkWell(
                    onTap: onRemove,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Icon(
                        Icons.close,
                        size: 13,
                        color: PennaColors.slate400,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 自己配渐变:先点「上面」「下面」选改哪一头,再在色块和彩虹条上点、拖,也能直接写色号。
/// 拖着时只有这里的色点跟着变,松手才换到小人身上(每换一次都要重新染图)。
class _GradientMaker extends StatefulWidget {
  const _GradientMaker({super.key, required this.hex, required this.onDone});

  /// `#上-#下`。
  final String hex;
  final ValueChanged<String> onDone;

  @override
  State<_GradientMaker> createState() => _GradientMakerState();
}

class _GradientMakerState extends State<_GradientMaker> {
  late List<HSVColor> _ends = _read();
  int _at = 0;

  List<HSVColor> _read() => [
    for (final h in widget.hex.split('-'))
      HSVColor.fromColor(makerHex(h) ?? Colors.white),
  ];

  String _hexOf(HSVColor c) =>
      '#${(c.toColor().toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'
          .toUpperCase();

  String get _hex => _ends.map(_hexOf).join('-');

  @override
  void didUpdateWidget(_GradientMaker old) {
    super.didUpdateWidget(old);
    // 撤销、换成别的颜色时跟着变;自己刚配的不重读,不然调到灰色会丢掉色相。
    if (widget.hex != old.hex && widget.hex != _hex) _ends = _read();
  }

  void _set(HSVColor c) => setState(
    () => _ends = [for (var i = 0; i < 2; i++) i == _at ? c : _ends[i]],
  );

  void _done() {
    if (_hex != widget.hex) widget.onDone(_hex);
  }

  /// 一块能点能拖的颜色;[at] 是小圈在哪,两个数都是 0 到 1。
  Widget _pad(
    double height,
    Offset at,
    Color ink,
    List<Gradient> fills,
    ValueChanged<Offset> onAt,
  ) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, height);
      void move(Offset p) => onAt(
        Offset(
          (p.dx / size.width).clamp(0, 1),
          (p.dy / size.height).clamp(0, 1),
        ),
      );
      return MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: GestureDetector(
          // 圆角外面那一点也算,最鲜艳的颜色就在角上。
          behavior: HitTestBehavior.opaque,
          onPanDown: (d) => move(d.localPosition),
          onPanUpdate: (d) => move(d.localPosition),
          onPanEnd: (_) => _done(),
          onPanCancel: _done,
          child: SizedBox.fromSize(
            size: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final fill in fills)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: fill,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                Positioned(
                  left: at.dx * size.width - 7,
                  top: at.dy * size.height - 7,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: ink,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: const [
                        BoxShadow(color: Color(0x66000000), blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = _ends[_at];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          Row(
            children: [
              for (final (i, name) in [tr('上面'), tr('下面')].indexed) ...[
                _WordChip(
                  label: name,
                  hint: '',
                  dot: _ends[i].toColor(),
                  on: i == _at,
                  onTap: () => setState(() => _at = i),
                ),
                const SizedBox(width: 6),
              ],
              Tooltip(
                message: tr('上下对调'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    setState(() => _ends = [_ends[1], _ends[0]]);
                    _done();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(
                      Icons.swap_vert,
                      size: 16,
                      color: PennaColors.slate500,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _OwnWord(
                  key: ValueKey('$_at ${_hexOf(c)}'),
                  value: _hexOf(c),
                  onDone: (text) {
                    final to = makerHex('#${text.replaceAll('#', '').trim()}');
                    if (to == null) return;
                    _set(HSVColor.fromColor(to));
                    _done();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _pad(96, Offset(c.saturation, 1 - c.value), c.toColor(), [
            LinearGradient(
              colors: [
                Colors.white,
                HSVColor.fromAHSV(1, c.hue, 1, 1).toColor(),
              ],
            ),
            const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0xFF000000)],
            ),
          ], (p) => _set(c.withSaturation(p.dx).withValue(1 - p.dy))),
          const SizedBox(height: 10),
          _pad(
            12,
            Offset(c.hue / 360, 0.5),
            HSVColor.fromAHSV(1, c.hue, 1, 1).toColor(),
            [
              LinearGradient(
                colors: [
                  for (var h = 0; h <= 360; h += 60)
                    HSVColor.fromAHSV(1, h % 360, 1, 1).toColor(),
                ],
              ),
            ],
            (p) => _set(c.withHue(p.dx * 360)),
          ),
        ],
      ),
    );
  }
}

/// 「自己写」的小框:回车或点到别处才算写好。
class _OwnWord extends StatefulWidget {
  const _OwnWord({
    super.key,
    required this.value,
    required this.onDone,
    this.dot,
  });

  final String value;
  final Color? dot;
  final ValueChanged<String> onDone;

  @override
  State<_OwnWord> createState() => _OwnWordState();
}

class _OwnWordState extends State<_OwnWord> {
  late final _text = TextEditingController(text: widget.value);
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (!_focus.hasFocus) _done();
    });

  void _done() {
    final text = _text.text.trim();
    if (text != widget.value) widget.onDone(text);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (widget.dot case final color?) ...[
        MakerDot(color: color),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: TextField(
          controller: _text,
          focusNode: _focus,
          contextMenuBuilder: pennaTextMenu,
          onSubmitted: (_) => _done(),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: tr('自己写'),
            hintStyle: TextStyle(color: PennaColors.slate400),
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            border: InputBorder.none,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(
                color: widget.value.isEmpty
                    ? PennaColors.slate100
                    : PennaColors.primary,
              ),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: PennaColors.primary),
            ),
          ),
        ),
      ),
    ],
  );
}

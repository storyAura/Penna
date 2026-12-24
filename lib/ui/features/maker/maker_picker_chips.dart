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
    this.onRemove,
  });

  final String label, hint;
  final bool on;
  final Color? dot;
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
                MakerDot(color: color, size: 10),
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

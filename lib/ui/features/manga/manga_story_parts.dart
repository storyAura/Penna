part of 'manga_story_view.dart';

// 「故事」分主次用的几个部件(样稿 B「大小格」,2026-12-19 用户挑的):一屏只有一个实心大按钮,
// 别的按钮退成文字;卡片上的小工具鼠标移上去才出现。

/// 退成文字的按钮;[strong] 时是蓝字。
Widget _quiet(
  String label,
  IconData? icon,
  VoidCallback? onPressed, {
  bool strong = false,
}) => PennaButton(
  label: label,
  icon: icon,
  background: Colors.transparent,
  foreground: strong ? PennaColors.primary : PennaColors.slate500,
  onPressed: onPressed,
);

/// 一屏唯一的实心大按钮。
class _GoButton extends StatelessWidget {
  const _GoButton({required this.label, required this.onPressed, this.tip});

  final String label;
  final VoidCallback? onPressed;
  final String? tip;

  @override
  Widget build(BuildContext context) {
    final button = Bouncy(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: PennaColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: PennaColors.slate100,
          minimumSize: Size.zero,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward, size: 16),
          ],
        ),
      ),
    );
    return tip == null ? button : Tooltip(message: tip, child: button);
  }
}

/// 右上角的小工具平时藏着,鼠标移上来、正在改里面的字时才出现;[always] 一直露着。
class _Hover extends StatefulWidget {
  const _Hover({
    super.key,
    required this.tools,
    required this.child,
    this.always = false,
    this.inset = 4,
  });

  final List<Widget> tools;
  final Widget child;
  final bool always;
  final double inset;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _over = false, _focus = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _over = true),
    onExit: (_) => setState(() => _over = false),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (on) => setState(() => _focus = on),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned(
            top: widget.inset,
            right: widget.inset,
            child: AnimatedOpacity(
              opacity: widget.always || _over || _focus ? 1 : 0,
              duration: Motion.of(context, Motion.fast),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: widget.tools,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 小标签,后面跟着挑的词;右边给移上来才出现的按钮留位置。
Widget _headed(String name, Widget? words) => words == null
    ? _label(name)
    : Padding(
        padding: const EdgeInsets.only(right: 48),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: _label(name),
            ),
            const SizedBox(width: 8),
            Flexible(child: words),
          ],
        ),
      );

/// 次要的小格:浅灰底,小标签在上。
class _Tile extends StatelessWidget {
  const _Tile({
    required this.name,
    required this.child,
    this.words,
    this.tools = const [],
  });

  final String name;
  final Widget child;

  /// 跟在小标签后面的词。
  final Widget? words;
  final List<Widget> tools;

  @override
  Widget build(BuildContext context) => _Hover(
    tools: tools,
    inset: 2,
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: PennaColors.slate100,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_headed(name, words), const SizedBox(height: 2), child],
      ),
    ),
  );
}

/// 一行最多 [columns] 个等宽的格,同一行一样高;[plus] 跟在最后一行末尾,窄窄一条。
Widget _grid({
  required int columns,
  required Widget plus,
  required List<Widget> children,
}) {
  // 一行都排不满时格子变宽,加号紧跟在后面。
  final per = math.min(columns, children.length);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      for (var r = 0; r < children.length; r += per)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              for (var k = r; k < r + per; k++)
                Expanded(
                  child: k < children.length
                      ? children[k]
                      : const SizedBox.shrink(),
                ),
              SizedBox(
                width: 44,
                child: r + per >= children.length ? plus : null,
              ),
            ],
          ),
        ),
    ],
  );
}

/// 末尾那个只有加号的格。
class _PlusTile extends StatelessWidget {
  const _PlusTile({required this.tip, required this.onTap});

  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PennaColors.border, width: 1.5),
        ),
        child: Icon(Icons.add, size: 18, color: PennaColors.slate400),
      ),
    ),
  );
}

/// 选中的几个词写成一行蓝字,点开是全部的词(点一下加减,菜单不关)。
class _Words extends StatelessWidget {
  const _Words({
    required this.name,
    required this.options,
    required this.on,
    required this.onChanged,
    this.translate = true,
    this.style,
  });

  final String name;
  final List<String> options, on;
  final ValueChanged<List<String>> onChanged;

  /// 内置的词显示时翻译;人名不翻。
  final bool translate;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    popUpAnimationStyle: Motion.menu(context),
    tooltip: name,
    position: PopupMenuPosition.under,
    constraints: const BoxConstraints(maxWidth: 320),
    itemBuilder: (_) => [_WordsEntry(this)],
    child: Text(
      on.isEmpty ? tr('挑几个词') : on.map((t) => translate ? tr(t) : t).join('、'),
      style: TextStyle(
        fontSize: 12.5,
        height: 1.6,
        fontWeight: on.isEmpty ? null : FontWeight.w600,
        color: on.isEmpty ? PennaColors.slate400 : PennaColors.primary,
      ).merge(style),
    ),
  );
}

class _WordsEntry extends PopupMenuEntry<String> {
  const _WordsEntry(this.words);

  final _Words words;

  @override
  double get height => 44;

  @override
  bool represents(String? value) => false;

  @override
  State<_WordsEntry> createState() => _WordsEntryState();
}

class _WordsEntryState extends State<_WordsEntry> {
  late List<String> _on = widget.words.on;

  void _put(List<String> on) {
    setState(() => _on = on);
    widget.words.onChanged(on);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final t in {...widget.words.options, ..._on})
          PennaChip(
            label: widget.words.translate ? tr(t) : t,
            selected: _on.contains(t),
            onTap: () => _put(
              _on.contains(t)
                  ? [
                      for (final x in _on)
                        if (x != t) x,
                    ]
                  : [..._on, t],
            ),
          ),
        _AddChip(
          label: '',
          onTap: () async {
            final name = await askName(
              context,
              widget.words.name,
              '',
              hint: '',
            );
            final t = name?.trim() ?? '';
            if (mounted && t.isNotEmpty && !_on.contains(t)) _put([..._on, t]);
          },
        ),
      ],
    ),
  );
}

/// 带加号的小字([label] 是空串时只有加号)。
class _AddChip extends StatelessWidget {
  const _AddChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _quiet(label, Icons.add, onTap);
}

/// 第 [i] 段、第 [i] 场的颜色点。
class _Dot extends StatelessWidget {
  const _Dot(this.i);

  final int i;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(color: _tintOf(i), shape: BoxShape.circle),
  );
}

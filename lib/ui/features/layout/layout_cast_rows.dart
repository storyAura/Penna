part of 'layout_page.dart';

/// 「特征 · 服装 1 水手服 上 中 下」:一张角色卡有哪几件。换行时点留在上一行末尾。
String _castParts(String card) => [
  if (castHasLooks(card)) tr('特征'),
  for (final MapEntry(key: n, value: o) in castCard(card).outfits.entries)
    [
      // 「服装」和号码不拆到两行。
      tr('服装 {0}', [n]).replaceAll(' ', '\u00A0'),
      if (o.name.isNotEmpty) o.name,
      for (final p in o.parts)
        if (p.name.isNotEmpty) outfitPartName(p.name),
    ].join(' '),
].join('\u00A0· ');

/// 属性栏的「角色卡」(2026-12-26 用户要求):一个角色一行,写着卡里有哪几件;「换角色」只换卡,
/// 描述里的变量跟着换人。笔切到能直接改的文字;一张卡都没有时直接是文字框。
class _CastCards extends StatefulWidget {
  const _CastCards({
    required this.board,
    required this.store,
    required this.dict,
    required this.onSwap,
    required this.onDrop,
  });

  final LayoutBoard board;
  final CharacterStore? store;
  final CharacterDict? dict;

  /// 本系列每一页的 from 都换成 to 的那张卡。
  final void Function(String from, String to, String card) onSwap;

  /// 去掉几张卡:本系列每一页一起,能撤销。
  final ValueChanged<Set<String>> onDrop;

  @override
  State<_CastCards> createState() => _CastCardsState();
}

class _CastCardsState extends State<_CastCards> {
  /// 正在直接改文字。空的卡刚打进第一个字也算,不然打到一半变成一行行。
  bool _text = false;

  LayoutBoard get board => widget.board;

  Future<void> _fromLibrary() async {
    final cast = await _pickCast(
      context,
      cast: board.layout.cast,
      store: widget.store,
      dict: widget.dict,
    );
    if (cast != null) board.setCast(cast);
  }

  Future<void> _swap(String name) async {
    final cast = board.layout.cast;
    final pick = await _pickCast(
      context,
      cast: cast,
      swap: name,
      store: widget.store,
      dict: widget.dict,
    );
    final to = pick?.entries.single;
    if (to == null || to.key == name && to.value == cast[name]) return;
    widget.onSwap(name, to.key, to.value);
  }

  Widget _row(String name, String card) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: PennaColors.border),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                _castParts(card),
                style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
              ),
            ],
          ),
        ),
        // 「通用」是大家都能穿的衣服,不是一个人。
        if (name != sharedCard)
          PennaButton(
            label: tr('换角色'),
            icon: Icons.swap_horiz,
            borderColor: PennaColors.border,
            onPressed: () => _swap(name),
          ),
        const SizedBox(width: 2),
        _fieldAction(Icons.close, tr('去掉'), () => widget.onDrop({name})),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = board.layout;
    final text = castText(l.cast);
    final rows = l.cast.isNotEmpty && !_text;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _fieldAction(Icons.person_add_alt_outlined, tr('从角色库填'), _fromLibrary),
        if (l.cast.isNotEmpty)
          _fieldAction(
            rows ? Icons.edit_outlined : Icons.check,
            rows ? tr('改文字') : tr('改好了'),
            () => setState(() => _text = !_text),
          ),
        _copyAction(context, text),
        if (rows)
          _fieldAction(
            Icons.delete_outline,
            tr('全部去掉'),
            () => widget.onDrop(l.cast.keys.toSet()),
          ),
      ],
    );
    if (!rows) {
      return PennaField(
        key: ValueKey('cast-${board.revision}'),
        label: tr('角色卡'),
        value: text,
        minLines: 2,
        maxLines: null,
        action: actions,
        hint: tr('一行一个 · 名字: 英文外貌和服装'),
        onChanged: (v) {
          _text = true;
          board.setCast(parseCastText(v));
        },
      );
    }
    final missing = castMissing(l);
    final lost = [
      for (final n in castUnknown(l))
        if (!missing.any((v) => v.contains(n))) castVar(n),
      ...missing,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('角色卡'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: PennaColors.slate500,
                ),
              ),
            ),
            actions,
          ],
        ),
        const SizedBox(height: 4),
        for (final e in l.cast.entries) _row(e.key, e.value),
        if (lost.isNotEmpty)
          Text(
            tr('角色卡里没有:{0}', [lost.join(' ')]),
            style: TextStyle(fontSize: 11.5, color: PennaColors.amber),
          ),
      ],
    );
  }
}

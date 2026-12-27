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

/// 卡里一件的标记(「性别」「服装1·水手服~上」)在界面上怎么写。
String _castLabel(String mark) {
  final outfit = castCard('【$mark】x').outfits.entries.firstOrNull;
  if (outfit == null) {
    return switch (mark) {
      '性别' => tr('性别'),
      '年龄' => tr('年龄'),
      '' || '特征' => tr('特征'),
      _ => mark,
    };
  }
  return [
    tr('服装 {0}', [outfit.key]),
    if (outfit.value.name.isNotEmpty) outfit.value.name,
    for (final p in outfit.value.parts)
      if (p.name.isNotEmpty) outfitPartName(p.name),
  ].join(' · ');
}

/// 这张卡还能加哪几件(标记):没写的性别、年龄、特征,最后一套服装缺的部件,再开一套。
List<String> _castMore(List<OutfitPart> parts) {
  final card = castCard(
    joinOutfit([for (final p in parts) (name: p.name, text: 'x')]),
  );
  final last = card.outfits.entries.lastOrNull;
  final no = last?.key ?? 1;
  final name = last?.value.name ?? '';
  final have = {
    for (final p in last?.value.parts ?? const <OutfitPart>[]) p.name,
  };
  return [
    if (card.gender.isEmpty) '性别',
    if (card.age.isEmpty) '年龄',
    if (card.traits.isEmpty) '特征',
    // 整套没拆的不再加部件,不然穿两遍。
    if (!have.contains(''))
      for (final n in outfitPartNames)
        if (!have.contains(n)) '服装$no${name.isEmpty ? '' : '·$name'}~$n',
    '服装${last == null ? 1 : no + 1}',
  ];
}

/// 属性栏的「角色卡」(2026-12-26 用户要求):一个角色一行,写着卡里有哪几件;「换角色」只换卡,
/// 描述里的变量跟着换人。笔切到一件一个小框地改(同成稿的分段,2026-12-28 用户要求别写成
/// 「【性别】…【特征】…」);一张卡都没有时是文字框。
class _CastCards extends StatefulWidget {
  const _CastCards({
    super.key,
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
  /// 从空的开始往文字框里打字:打到一半不变成一行行。
  bool _typing = false;

  /// 正在改的几张卡,一件一格;null 是没在改。空着的格子只在这里,不写进画板。
  Map<String, List<OutfitPart>>? _draft;

  /// 上一次写进画板的;画板上的和它不一样就是别处改了(Agent、换页),照新的重来。
  Map<String, String> _sent = const {};

  /// 重来、删掉一格时加一:输入框靠它重建。
  int _round = 0;

  LayoutBoard get board => widget.board;

  void _load() {
    _sent = board.layout.cast;
    _draft = _sent.isEmpty
        ? null
        : {for (final e in _sent.entries) e.key: outfitParts(e.value)};
    _round++;
  }

  @override
  void didUpdateWidget(_CastCards old) {
    super.didUpdateWidget(old);
    if (mapEquals(board.layout.cast, _sent)) return;
    _typing = false;
    if (_draft != null) _load();
  }

  /// 改了 [name] 的几格:眼前先记着,写进画板的去掉空格子和多余的空白。
  void _edit(String name, List<OutfitPart> parts, {bool rebuild = false}) {
    setState(() {
      _draft = {..._draft!, name: parts};
      if (rebuild) _round++;
    });
    // 内容里的「【】」会被当成又起了一件。
    String clean(String s) => s.replaceAll(RegExp(r'[【】\s]+'), ' ').trim();
    _sent = {
      for (final e in _draft!.entries)
        if (castCardText(
              castCard(
                joinOutfit([
                  for (final p in e.value)
                    if (clean(p.text) case final t when t.isNotEmpty)
                      (name: p.name, text: t),
                ]),
              ),
            )
            case final card when card.isNotEmpty)
          e.key: card,
    };
    board.setCast(_sent);
  }

  Future<void> _addPart(BuildContext button, String name) async {
    final marks = {for (final m in _castMore(_draft![name]!)) _castLabel(m): m};
    final mark = marks[await popMenuUnder(button, [...marks.keys])];
    final parts = _draft?[name];
    if (mark == null || parts == null || !mounted) return;
    _edit(name, [...parts, (name: mark, text: '')]);
  }

  /// 问一个角色名;空的、已经有的不要。
  Future<String?> _askName(String title, String initial) async {
    final name = castNameOf(await askName(context, title, initial) ?? '');
    if (!mounted || name.isEmpty || name == initial) return null;
    if (_draft?.containsKey(name) ?? true) {
      showToast(context, tr('已经有「{0}」了', [name]), warn: true);
      return null;
    }
    return name;
  }

  Future<void> _addCharacter() async {
    final name = await _askName(tr('添加角色'), '');
    if (name != null) _edit(name, [(name: '特征', text: '')]);
  }

  /// 改名和换角色一样:每一页描述里的变量跟着改。还没写内容的只改这里的。
  Future<void> _rename(String name) async {
    final to = await _askName(tr('改名'), name);
    if (to == null) return;
    if (_sent[name] case final card?) return widget.onSwap(name, to, card);
    setState(() {
      _draft = {
        for (final e in _draft!.entries) e.key == name ? to : e.key: e.value,
      };
    });
  }

  /// 正在改的一张卡:名字(点一下改名)、「部件」,下面一件一个小框。
  List<Widget> _editing(String name, List<OutfitPart> parts) => [
    const SizedBox(height: 6),
    Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: tr('改名'),
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _rename(name),
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
        Builder(
          builder: (button) => PennaButton(
            label: tr('部件'),
            icon: Icons.add,
            foreground: PennaColors.primary,
            background: Colors.transparent,
            onPressed: () => _addPart(button, name),
          ),
        ),
        _fieldAction(Icons.close, tr('去掉'), () {
          if (_sent.containsKey(name)) return widget.onDrop({name});
          setState(() => _draft = {..._draft!}..remove(name));
        }),
      ],
    ),
    for (final (i, p) in parts.indexed)
      SectionBox(
        key: ValueKey('cast-$_round-$name-$i'),
        label: _castLabel(p.name),
        index: i,
        onRemove: () => _edit(name, [
          for (final (j, x) in _draft![name]!.indexed)
            if (j != i) x,
        ], rebuild: true),
        child: TextFormField(
          initialValue: p.text,
          maxLines: null,
          style: monoStyle,
          contextMenuBuilder: pennaTextMenu,
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
          ),
          onChanged: (v) => _edit(name, [
            for (final (j, x) in _draft![name]!.indexed)
              j == i ? (name: x.name, text: v) : x,
          ]),
        ),
      ),
  ];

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
    final draft = _draft;
    final typing = draft == null && (_typing || l.cast.isEmpty);
    final rows = draft == null && !typing;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _fieldAction(Icons.person_add_alt_outlined, tr('从角色库填'), _fromLibrary),
        if (draft != null || l.cast.isNotEmpty)
          _fieldAction(
            rows ? Icons.edit_outlined : Icons.check,
            rows ? tr('改文字') : tr('改好了'),
            () => setState(() {
              _typing = false;
              rows ? _load() : _draft = null;
            }),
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
    if (typing) {
      return PennaField(
        key: ValueKey('cast-${board.revision}'),
        label: tr('角色卡'),
        value: text,
        minLines: 2,
        maxLines: null,
        action: actions,
        hint: tr('一行一个 · 名字: 英文外貌和服装'),
        onChanged: (v) {
          _typing = true;
          _sent = parseCastText(v);
          board.setCast(_sent);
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
        if (draft == null)
          for (final e in l.cast.entries) _row(e.key, e.value)
        else ...[
          for (final e in draft.entries) ..._editing(e.key, e.value),
          Align(
            alignment: Alignment.centerLeft,
            child: PennaButton(
              label: tr('添加角色'),
              icon: Icons.add,
              foreground: PennaColors.primary,
              background: Colors.transparent,
              onPressed: _addCharacter,
            ),
          ),
        ],
        if (lost.isNotEmpty)
          Text(
            tr('角色卡里没有:{0}', [lost.join(' ')]),
            style: TextStyle(fontSize: 11.5, color: PennaColors.amber),
          ),
      ],
    );
  }
}

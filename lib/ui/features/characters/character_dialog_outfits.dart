part of 'characters_page.dart';

/// 服装 1(默认服装)的编号;别的几套用 [_Outfit] 自己的 key。
const _firstOutfit = -1;

/// 几套服装(2026-12-26 用户要求按需分上、中、下):名字点一下改,「部件」加一件,
/// 一件一行;没拆的是一整格。存的还是一段文字(见 [outfitParts])。
extension _Outfits on _CharacterDialogState {
  _Outfit _outfitOf(int key) => key == _firstOutfit
      ? (key: key, name: _f['clothing-name']!, prompt: _f['clothing']!)
      : _outfits.firstWhere((o) => o.key == key);

  void _editOutfit(int key, {String? name, String? prompt}) => _redraw(() {
    if (key == _firstOutfit) {
      _f['clothing-name'] = name ?? _f['clothing-name']!;
      _f['clothing'] = prompt ?? _f['clothing']!;
      return;
    }
    _outfits = [
      for (final o in _outfits)
        o.key == key
            ? (key: key, name: name ?? o.name, prompt: prompt ?? o.prompt)
            : o,
    ];
  });

  Future<void> _addOutfit() async {
    final name = await askName(
      context,
      tr('新增服装'),
      '',
      label: tr('服装名'),
      hint: tr('校服、泳装…'),
    );
    if (name == null || !mounted) return;
    _redraw(() {
      _outfits = [
        ..._outfits,
        (key: _nextKey++, name: name.trim(), prompt: ''),
      ];
    });
  }

  Future<void> _renameOutfit(_Outfit o) async {
    final name = await askName(
      context,
      tr('服装名'),
      o.name,
      label: tr('服装名'),
      hint: tr('校服、泳装…'),
    );
    if (name != null && mounted) _editOutfit(o.key, name: name.trim());
  }

  void _removeOutfit(int key) => _redraw(() {
    _outfits = _outfits.where((o) => o.key != key).toList();
  });

  /// 换掉第 [i] 件;[part] 是 null 就删掉这一件。
  void _setPart(_Outfit o, int i, OutfitPart? part) => _editOutfit(
    o.key,
    prompt: joinOutfit([
      for (final (j, p) in outfitParts(_outfitOf(o.key).prompt).indexed)
        if (j != i) p else ?part,
    ]),
  );

  /// 部件的名字:「【】~」是写进提示词时的记号,不能用。
  Future<String?> _askPart(String title, String initial) async {
    final name = await askName(
      context,
      title,
      initial,
      label: tr('部件名'),
      hint: tr('帽子、鞋子…'),
    );
    final clean = name?.replaceAll(RegExp(r'[【】~～{}]'), '').trim() ?? '';
    return clean.isEmpty || !mounted ? null : clean;
  }

  /// 这套衣服在对比里算哪一项。
  String _reviewKey(int key) => key == _firstOutfit ? 'clothing' : 'outfits';

  /// AI 改了这一项,还等着用户挑。
  bool _waiting(String key) => _review?.any((c) => c.key == key) ?? false;

  /// 让 AI 把 [keys] 这几套没拆的拆成几件(2026-12-30 用户要求:没拆的能拆,AI 第一次写的
  /// 默认就是拆好的)。词都还在就直接换上,少了词的放进对比让用户挑;等的时候又改过的不动。
  Future<void> _split(List<int> keys) async {
    if (keys.isEmpty || _busy != null) return;
    final name = _f['name']!.trim();
    final before = {for (final k in keys) k: _outfitOf(k).prompt};
    final got = <int, String>{};
    String? why;
    Future<void> ask(int key, String old) async {
      try {
        final patch = await widget.assist!(
          {'Name': name, 'Clothing': old},
          splitAsk,
          nl: !_CharacterDialogState._isTags(old),
        );
        final text = patch.fields['clothing'] ?? '';
        if (text.isEmpty || isWholeOutfit(text)) {
          why ??= tr('AI 没有改动');
        } else {
          got[key] = text;
        }
      } on Object catch (e) {
        why ??= _why(e);
      }
    }

    _redraw(() {
      _busy = tr('正在拆开服装');
      _splitting.addAll(keys);
    });
    await Future.wait([for (final e in before.entries) ask(e.key, e.value)]);
    if (!mounted) return;
    final short = <int, String>{};
    for (final MapEntry(:key, value: text) in got.entries) {
      final gone = key != _firstOutfit && !_outfits.any((o) => o.key == key);
      if (gone || _outfitOf(key).prompt != before[key]) continue;
      if (_waiting(_reviewKey(key))) continue;
      if (keepsOutfit(before[key]!, text, name)) {
        _editOutfit(key, prompt: text);
      } else {
        short[key] = text;
      }
    }
    final next = [
      for (final o in _outfits)
        (key: o.key, name: o.name, prompt: short[o.key] ?? o.prompt),
    ];
    final changes = <_Change>[
      if (short[_firstOutfit] case final text?)
        (key: 'clothing', old: _f['clothing']!, options: [text], outfits: null),
      if (short.keys.any((k) => k != _firstOutfit))
        (
          key: 'outfits',
          old: _outfitText(_outfits),
          options: [_outfitText(next)],
          outfits: next,
        ),
    ];
    _redraw(() {
      _busy = null;
      _splitting.clear();
      if (changes.isEmpty) return;
      changes.map((c) => c.key).forEach(_picks.remove);
      _review = [...?_review, ...changes];
    });
    if (changes.isNotEmpty) _toReview();
    if (why != null) showToast(context, tr('没拆成:{0}', [why]), warn: true);
  }

  /// 「部件」的菜单:现成的几种、自己起名。
  Future<void> _addPart(BuildContext button, _Outfit o) async {
    final parts = outfitParts(o.prompt);
    final whole = parts.length == 1 && parts.single.name.isEmpty;
    final ready = [
      for (final n in outfitPartNames)
        if (!parts.any((p) => p.name == n)) n,
    ];
    final own = tr('自己起名');
    final picked = await popMenuUnder(button, [
      ...ready.map(outfitPartName),
      own,
    ]);
    if (picked == null || !mounted) return;
    final name = picked == own
        ? await _askPart(tr('部件名'), '')
        : ready.firstWhere((n) => outfitPartName(n) == picked);
    if (name == null) return;
    // 整段还没拆:现有的字先归到挑的这一件,一个字不丢,再加别的部件挪过去。
    _editOutfit(
      o.key,
      prompt: joinOutfit([
        if (whole)
          (name: name, text: parts.single.text)
        else ...[
          ...parts,
          (name: name, text: ''),
        ],
      ]),
    );
  }

  Future<void> _partMenu(BuildContext chip, _Outfit o, int i) async {
    final part = outfitParts(o.prompt)[i];
    final rename = tr('改名'), remove = tr('删除');
    final picked = await popMenuUnder(chip, [rename, remove]);
    if (picked == remove) _setPart(o, i, null);
    if (picked != rename) return;
    final name = await _askPart(rename, part.name);
    if (name != null) _setPart(o, i, (name: name, text: part.text));
  }

  Widget _partRow(_Outfit o, int i, OutfitPart p) => Padding(
    key: ValueKey('part-$i-${p.name}'),
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Builder(
          builder: (chip) => Tooltip(
            message: tr('改名、删除'),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _partMenu(chip, o, i),
              child: Container(
                margin: const EdgeInsets.only(top: 5),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                constraints: const BoxConstraints(minWidth: 34, maxWidth: 84),
                decoration: BoxDecoration(
                  color: PennaColors.primaryBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  p.name.isEmpty ? tr('未命名') : outfitPartName(p.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: PennaColors.primary),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: PennaField(
            label: '',
            minLines: 1,
            maxLines: null,
            value: p.text,
            onChanged: (v) => _setPart(o, i, (
              name: p.name,
              // 「【】」会被当成又起了一件。
              text: v.replaceAll(RegExp('[【】]'), ''),
            )),
          ),
        ),
      ],
    ),
  );

  /// 第 [no] 套:名字和几个按钮一行,下面是各件(没拆的是一整格)。
  Widget _outfit(_Outfit o, int no) {
    final parts = outfitParts(o.prompt);
    final whole = parts.length == 1 && parts.single.name.isEmpty;
    final title = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: PennaColors.slate500,
    );
    return Column(
      key: ValueKey('outfit-${o.key}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Row(
          children: [
            // 标题占满剩下的地方,按钮靠右。
            Expanded(
              child: Tooltip(
                message: tr('改名'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => _renameOutfit(o),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            [
                              tr('服装 {0}', [no]),
                              if (o.name.isNotEmpty) o.name,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: title,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_outlined,
                          size: 12,
                          color: PennaColors.slate400,
                        ),
                        const SizedBox(width: 6),
                        ?_CharacterDialogState._styleBadge(
                          flatOutfit(o.prompt),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.assist != null && isWholeOutfit(o.prompt))
              PennaButton(
                label: _splitting.contains(o.key) ? tr('正在拆开') : tr('让 AI 拆开'),
                icon: Icons.auto_awesome_outlined,
                foreground: PennaColors.primary,
                background: Colors.transparent,
                onPressed: _busy != null || _waiting(_reviewKey(o.key))
                    ? null
                    : () => _split([o.key]),
              ),
            Builder(
              builder: (button) => PennaButton(
                label: tr('部件'),
                icon: Icons.add,
                foreground: PennaColors.primary,
                background: Colors.transparent,
                onPressed: () => _addPart(button, o),
              ),
            ),
            if (o.key != _firstOutfit) ...[
              if (widget.draw != null)
                _drawButton(o.key, ready: o.prompt.trim().isNotEmpty),
              IconButton(
                tooltip: tr('删除'),
                iconSize: 16,
                color: PennaColors.slate400,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _removeOutfit(o.key),
              ),
            ],
          ],
        ),
        if (whole)
          PennaField(
            key: const ValueKey('whole'),
            label: '',
            minLines: 2,
            maxLines: null,
            value: o.prompt,
            onChanged: (v) => _editOutfit(o.key, prompt: v),
          )
        else
          for (final (i, p) in parts.indexed) _partRow(o, i, p),
      ],
    );
  }

  /// 服装 1 和另几套,底下是「新增服装」。
  List<Widget> get _outfitFields => [
    _outfit(_outfitOf(_firstOutfit), 1),
    for (final (i, o) in _outfits.indexed) _outfit(o, i + 2),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _addOutfit,
        icon: const Icon(Icons.add, size: 16),
        label: Text(tr('新增服装')),
      ),
    ),
  ];
}

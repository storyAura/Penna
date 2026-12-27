part of 'layout_page.dart';

/// 一个角色能填进角色卡的一种写法:用户自定义、默认服装、另存的某一套。
typedef _CastLook = ({String label, String text});

/// 「我的」一个角色的几种写法:每套服装一种(那一套当服装 1),写了「用户自定义」的再加一种;
/// 没点名时用的那种(见 [castDefaultOf])排最前。
List<_CastLook> _looksOf(CharacterEntry c) {
  final usual = castDefaultOf(c);
  final all = [
    for (final (i, o) in [
      (name: c.clothingName, prompt: c.clothing),
      ...c.outfits,
    ].indexed)
      if (o.prompt.trim().isNotEmpty || i == 0 && c.outfits.isEmpty)
        (
          label: o.name.isNotEmpty
              ? o.name
              : i == 0
              ? tr('默认服装')
              : tr('服装 {0}', [i + 1]),
          text: castOfEntry(c, first: i),
        ),
    if (c.custom.trim().isNotEmpty)
      (
        label: tr('用户自定义'),
        text: c.custom.replaceAll(RegExp(r'\s+'), ' ').trim(),
      ),
  ];
  return [
    ...all.where((l) => l.text == usual),
    ...all.where((l) => l.text != usual),
  ];
}

/// 从角色库填角色卡:「我的」在前,搜名字时后面接着列内置角色。
/// 打勾加上、再点去掉;点「确定」返回整份角色卡,取消是 null。
/// 给了 [swap] 是换掉这一个:只能挑一个,返回的只有挑中的那张卡。
Future<Map<String, String>?> _pickCast(
  BuildContext context, {
  required Map<String, String> cast,
  String? swap,
  CharacterStore? store,
  CharacterDict? dict,
}) => showDialog<Map<String, String>>(
  context: context,
  builder: (context) =>
      _CastPicker(cast: cast, swap: swap, store: store, dict: dict),
);

class _CastPicker extends StatefulWidget {
  const _CastPicker({required this.cast, this.swap, this.store, this.dict});

  final Map<String, String> cast;
  final String? swap;
  final CharacterStore? store;
  final CharacterDict? dict;

  @override
  State<_CastPicker> createState() => _CastPickerState();
}

class _CastPickerState extends State<_CastPicker> {
  late Map<String, String> _cast = switch (widget.swap) {
    null => widget.cast,
    final name => {name: widget.cast[name]!},
  };
  String _query = '';

  List<({String name, String from, List<_CastLook> looks})> get _rows {
    final q = _query.trim();
    final mine = q.isEmpty
        ? widget.store?.cards ?? const <CharacterCard>[]
        : widget.store?.find(q) ?? const <CharacterCard>[];
    return [
      for (final c in mine)
        (name: castNameOf(c.name), from: tr('我的'), looks: _looksOf(entryOf(c))),
      if (q.isNotEmpty)
        for (final h in widget.dict?.search(q, limit: 20) ?? <CharacterHit>[])
          (
            // 搜的就是它的某个叫法(甘雨)时用这个叫法,不然用去掉作品的英文名。
            name: castNameOf(
              h.alias.split(', ').contains(q) ? q : h.name.split(' (').first,
            ),
            from: h.series,
            looks: [
              (
                label: h.name,
                text: castCardText((
                  gender: '',
                  age: '',
                  traits: h.looks,
                  outfits: {
                    1: (name: '', parts: [(name: '', text: h.outfit)]),
                  },
                )),
              ),
            ],
          ),
    ].where((r) {
      // 换角色时不列「通用」和已经出场的别人:换过去两个人就混成一个了。
      final taken =
          widget.swap != null &&
          r.name != widget.swap &&
          (r.name == sharedCard || widget.cast.containsKey(r.name));
      return r.name.isNotEmpty && r.looks.first.text.isNotEmpty && !taken;
    }).toList();
  }

  void _put(String name, String? text) => setState(
    () => _cast = widget.swap != null
        ? {name: text ?? _cast[name]!}
        : {
            for (final e in _cast.entries)
              if (e.key != name) e.key: e.value,
            name: ?text,
          },
  );

  Widget _row(({String name, String from, List<_CastLook> looks}) r) {
    final now = _cast[r.name];
    final look = r.looks.where((l) => l.text == now).firstOrNull;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _put(r.name, now == null ? r.looks.first.text : null),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              switch (widget.swap) {
                null when now == null => Icons.check_box_outline_blank,
                null => Icons.check_box,
                _ when now == null => Icons.radio_button_unchecked,
                _ => Icons.radio_button_checked,
              },
              size: 18,
              color: now == null ? PennaColors.slate400 : PennaColors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: r.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      children: [
                        TextSpan(
                          text: '  ${r.from}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w400,
                            color: PennaColors.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    flatOutfit(now ?? r.looks.first.text),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: PennaColors.slate500,
                    ),
                  ),
                  if (now != null && r.looks.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final l in r.looks)
                            PennaChip(
                              label: l.label,
                              selected: identical(l, look) || l == look,
                              onTap: () => _put(r.name, l.text),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AlertDialog(
      title: Text(switch (widget.swap) {
        null => tr('从角色库填'),
        final name => tr('把「{0}」换成', [name]),
      }, style: const TextStyle(fontSize: 16)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 480,
        height: 440,
        child: Column(
          children: [
            PennaField(
              label: tr('搜索'),
              value: '',
              hint: tr('角色名'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        _query.trim().isEmpty ? tr('搜索角色名') : tr('没有找到'),
                        style: TextStyle(
                          fontSize: 12,
                          color: PennaColors.slate400,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _row(rows[i]),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _cast),
          child: Text(tr('确定')),
        ),
      ],
    );
  }
}

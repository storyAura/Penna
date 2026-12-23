part of 'layout_page.dart';

/// 一个角色能填进角色卡的一种写法:用户自定义、默认服装、另存的某一套。
typedef _CastLook = ({String label, String text});

/// 名字当变量用:去掉冒号、换行、花括号和「·」后面那段,不然角色卡读不回来。
String _castName(String name) =>
    castKeyOf(name).replaceAll(RegExp(r'[:：{}\s]+'), ' ').trim();

String _oneLine(Iterable<String> parts) => parts
    .map((s) => s.replaceAll(RegExp(r'\s+'), ' ').trim())
    .where((s) => s.isNotEmpty)
    .join(', ');

/// 从角色库填角色卡:「我的」在前,搜名字时后面接着列内置角色。
/// 打勾加上、再点去掉;点「确定」返回整份角色卡,取消是 null。
Future<Map<String, String>?> _pickCast(
  BuildContext context, {
  required Map<String, String> cast,
  CharacterStore? store,
  CharacterDict? dict,
}) => showDialog<Map<String, String>>(
  context: context,
  builder: (context) => _CastPicker(cast: cast, store: store, dict: dict),
);

class _CastPicker extends StatefulWidget {
  const _CastPicker({required this.cast, this.store, this.dict});

  final Map<String, String> cast;
  final CharacterStore? store;
  final CharacterDict? dict;

  @override
  State<_CastPicker> createState() => _CastPickerState();
}

class _CastPickerState extends State<_CastPicker> {
  late Map<String, String> _cast = widget.cast;
  String _query = '';

  List<({String name, String from, List<_CastLook> looks})> get _rows {
    final q = _query.trim();
    final mine = q.isEmpty
        ? widget.store?.cards ?? const <CharacterCard>[]
        : widget.store?.find(q) ?? const <CharacterCard>[];
    return [
      for (final c in mine)
        (
          name: _castName(c.name),
          from: tr('我的'),
          looks: [
            if (_oneLine([c.custom]) case final t when t.isNotEmpty)
              (label: tr('用户自定义'), text: t),
            (label: tr('默认服装'), text: _oneLine([c.prompt, c.clothing])),
            for (final o in c.outfits)
              (label: o.name, text: _oneLine([c.prompt, o.prompt])),
          ],
        ),
      if (q.isNotEmpty)
        for (final h in widget.dict?.search(q, limit: 20) ?? <CharacterHit>[])
          (
            // 搜的就是它的某个叫法(甘雨)时用这个叫法,不然用去掉作品的英文名。
            name: _castName(
              h.alias.split(', ').contains(q) ? q : h.name.split(' (').first,
            ),
            from: h.series,
            looks: [
              (label: h.name, text: _oneLine([h.looks, h.outfit])),
            ],
          ),
    ].where((r) => r.name.isNotEmpty && r.looks.first.text.isNotEmpty).toList();
  }

  void _put(String name, String? text) => setState(
    () => _cast = {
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
              now == null ? Icons.check_box_outline_blank : Icons.check_box,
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
                    now ?? r.looks.first.text,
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
      title: Text(tr('从角色库填'), style: const TextStyle(fontSize: 16)),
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

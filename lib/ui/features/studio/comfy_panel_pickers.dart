part of 'comfy_panel.dart';

/// 问一行字(权重、配置名);取消返回 null。
Future<String?> _askText(
  BuildContext context,
  String title, {
  String initial = '',
}) {
  // 不自己建控制器:关窗的动画还没播完就得丢掉它,输入框会报错。
  var text = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 260,
        child: TextFormField(
          initialValue: initial,
          autofocus: true,
          contextMenuBuilder: pennaTextMenu,
          onChanged: (v) => text = v,
          onFieldSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, text),
          child: Text(tr('确定')),
        ),
      ],
    ),
  );
}

/// 从一长串文件名里挑一个,上面能搜。
Future<String?> _pickName(
  BuildContext context,
  String title,
  List<String> names,
) {
  if (names.isEmpty) {
    showToast(context, tr('还没读到 ComfyUI 里的名单,先点刷新'), warn: true);
    return Future.value();
  }
  return showDialog<String>(
    context: context,
    builder: (context) => _NamePicker(title: title, names: names),
  );
}

Widget _searchField(ValueChanged<String> onChanged) => TextField(
  autofocus: true,
  contextMenuBuilder: pennaTextMenu,
  style: const TextStyle(fontSize: 12.5),
  decoration: InputDecoration(
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 9),
    prefixIcon: Icon(Icons.search, size: 16, color: PennaColors.slate400),
    prefixIconConstraints: const BoxConstraints(minWidth: 32),
    hintText: tr('搜索'),
    hintStyle: TextStyle(fontSize: 12.5, color: PennaColors.slate400),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.primary),
    ),
  ),
  onChanged: onChanged,
);

class _NamePicker extends StatefulWidget {
  const _NamePicker({required this.title, required this.names});

  final String title;
  final List<String> names;

  @override
  State<_NamePicker> createState() => _NamePickerState();
}

class _NamePickerState extends State<_NamePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = _query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final shown = [
      for (final n in widget.names)
        if (words.every(n.toLowerCase().contains)) n,
    ];
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            _searchField((v) => setState(() => _query = v)),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final n = shown[i];
                  return ListTile(
                    dense: true,
                    title: Text(
                      _short(n),
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: n == _short(n)
                        ? null
                        : Text(n, style: const TextStyle(fontSize: 11)),
                    onTap: () => Navigator.pop(context, n),
                  );
                },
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
      ],
    );
  }
}

/// 角色库里有图的角色排成一格格,点一张返回它的文件;角色有好几张设定图时一张一格。
Future<String?> _pickCharacterArt(
  BuildContext context,
  List<({String name, String path})> arts,
) => showDialog<String>(
  context: context,
  builder: (context) => _ArtPicker(arts: arts),
);

/// 「我的」角色里能拿来当参考图的(图的文件还在)。
List<({String name, String path})> _characterArts(CharacterStore? store) => [
  for (final c in store?.cards ?? const <CharacterCard>[])
    for (final (i, path) in shotsOf(c).indexed)
      if (File(path).existsSync())
        (name: i == 0 ? c.name : '${c.name} ${i + 1}', path: path),
];

class _ArtPicker extends StatefulWidget {
  const _ArtPicker({required this.arts});

  final List<({String name, String path})> arts;

  @override
  State<_ArtPicker> createState() => _ArtPickerState();
}

class _ArtPickerState extends State<_ArtPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final a in widget.arts)
        if (a.name.toLowerCase().contains(q)) a,
    ];
    return AlertDialog(
      title: Text(tr('从角色库选'), style: const TextStyle(fontSize: 16)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          children: [
            _searchField((v) => setState(() => _query = v)),
            const SizedBox(height: 10),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        tr('没有找到'),
                        style: TextStyle(
                          fontSize: 12,
                          color: PennaColors.slate400,
                        ),
                      ),
                    )
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 128,
                            mainAxisExtent: 184,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (context, i) => InkWell(
                        key: ValueKey(shown[i].path),
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => Navigator.pop(context, shown[i].path),
                        child: Column(
                          children: [
                            Expanded(
                              child: SizedBox(
                                width: double.infinity,
                                child: StandingArt(shown[i].path),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 5,
                              ),
                              child: Text(
                                shown[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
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
      ],
    );
  }
}

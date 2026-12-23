part of 'comfy_panel.dart';

/// 选项不超过这么多时一排全摆出来,再多就点开选。
const _maxSegments = 4;

/// 插件教过的节点(角色参考这类)的参数:选项是分段切换,数字是滑块加数字框(2026-12-23
/// 用户要求用部件,先前一行行点开填)。先是管整个节点的,再一张图一张卡片(缩略图、用途、权重)。
List<Widget> _nodeParams(
  BuildContext context,
  ComfyRunner runner,
  ComfyWorkflow wf,
  void Function(String?) report,
) {
  List<Widget> rows(SupportedNode n, String image) => [
    for (final MapEntry(key: c, value: o) in n.picks.entries)
      if (c.image == image)
        _ChoiceRow(
          choice: c,
          selected: o,
          onChanged: (o) =>
              report(runner.edit((wf) => setChoice(wf, n.node, c, o))),
        ),
    for (final MapEntry(key: p, :value) in n.values.entries)
      if (p.image == image)
        // 选项一换,行数跟着变:带上键,正在改的数字框才不会对到别的参数上。
        Row(
          key: ValueKey('${n.node}/${p.input}'),
          children: [
            SizedBox(width: 64, child: _rowLabel(nodeLabel(p.label))),
            Expanded(
              child: LoraStrength(
                value: value.toDouble(),
                range: (p.min.toDouble(), p.max.toDouble()),
                tip: '${nodeLabel(p.label)} (${p.min}–${p.max})',
                onChanged: (v) => report(
                  runner.edit((wf) => setInput(wf, n.node, p.input, v)),
                ),
              ),
            ),
          ],
        ),
  ];

  Widget card(SupportedNode n, String image, List<Widget> own) => Container(
    key: ValueKey('${n.node}/$image'),
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
    decoration: BoxDecoration(
      border: Border.all(color: PennaColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        if (runner.uploadFiles['${n.node}/$image'] case final path?)
          _Thumb(path: path, size: 36)
        else
          SizedBox.square(
            dimension: 36,
            child: Icon(
              Icons.image_outlined,
              size: 20,
              color: PennaColors.slate400,
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _spaced(own),
          ),
        ),
      ],
    ),
  );

  return [
    for (final n in supportedNodes(wf))
      if (n.values.isNotEmpty || n.picks.isNotEmpty)
        // 一个节点是侧栏列表里的一项:带键的行直接放进列表,行数一变列表会算错位置报错。
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(nodeLabel(n.support.label)),
            ..._spaced(rows(n, '')),
            for (final image in n.support.images.keys)
              if (runner.showsFor(n.node, image))
                if (rows(n, image) case final own when own.isNotEmpty)
                  card(n, image, own),
          ],
        ),
  ];
}

Widget _rowLabel(String label) =>
    Text(label, style: TextStyle(fontSize: 12, color: PennaColors.slate500));

List<Widget> _spaced(List<Widget> rows) => [
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) const SizedBox(height: 6),
    row,
  ],
];

/// 一个选项:名字和分段切换排一行,放不下时切换换到下一行。
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.choice,
    required this.selected,
    required this.onChanged,
  });

  final NodeChoice choice;
  final NodeOption selected;
  final ValueChanged<NodeOption> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = nodeLabel(choice.label);
    if (choice.options.length > _maxSegments) {
      return _ParamRow(
        label: label,
        value: nodeLabel(selected.label),
        onPick: (at) async {
          final names = [for (final o in choice.options) nodeLabel(o.label)];
          final picked = await popMenu(context, at, names);
          if (picked != null) onChanged(choice.options[names.indexOf(picked)]);
        },
      );
    }
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        _rowLabel(label),
        SegmentSwitch(
          dense: true,
          items: [for (final o in choice.options) (o, nodeLabel(o.label))],
          selected: selected,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// 选好的图的缩略图,点了看大图;读不了画个图标。
class _Thumb extends StatelessWidget {
  const _Thumb({required this.path, this.size = 24});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr('查看大图'),
    child: InkWell(
      borderRadius: BorderRadius.circular(3),
      onTap: () =>
          showImageViewer(context, comfyImageAttachment(path), shown: true),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          cacheWidth: (size * 2).round(),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => SizedBox.square(
            dimension: size,
            child: Icon(
              Icons.image_outlined,
              size: 16,
              color: PennaColors.slate500,
            ),
          ),
        ),
      ),
    ),
  );
}

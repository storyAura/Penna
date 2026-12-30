part of 'comfy_panel.dart';

/// 文件名里的精度(bf16、fp8、int8、nvfp4、Q4_K_S…),前后要有分隔。
final _precision = RegExp(
  r'[._-](bf16|fp\d+|nvfp\d+|nf4|int\d+|q\d(?:_[0-9kmsl]+)*)(?=[._-]|$)',
  caseSensitive: false,
);

/// 模型文件显示成什么:去掉文件夹、后缀,精度单独拿出来(没有是空串)。
@visibleForTesting
({String name, String precision}) modelLabel(String file) {
  final stem = _short(file).replaceFirst(
    RegExp(r'\.(safetensors|ckpt|pt|pth|bin|gguf|sft)$', caseSensitive: false),
    '',
  );
  final hit = _precision.firstMatch(stem);
  return hit == null
      ? (name: stem, precision: '')
      : (name: stem.replaceRange(hit.start, hit.end, ''), precision: hit[1]!);
}

/// 文件在哪个文件夹里,没有是空串。
String _folderOf(String file) {
  final at = file.lastIndexOf(RegExp(r'[\\/]'));
  return at < 0 ? '' : file.substring(0, at);
}

/// 从侧栏左边弹出的面板(画面大小、模型)的样子:往下弹会盖住点的那一行,所以弹到旁边、顶对齐。
MenuStyle _besideStyle() => MenuStyle(
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  backgroundColor: WidgetStatePropertyAll(PennaColors.card),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: PennaColors.border),
    ),
  ),
  alignment: AlignmentDirectional.topStart,
);

/// 工作流用的模型文件收进一张卡(2026-12-23 用户挑的样稿 B):一样一行,名字在上、
/// 文件名在下占整行;点一行在侧栏左边弹出这台 ComfyUI 的名单。
class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.runner,
    required this.models,
    required this.report,
  });

  final ComfyRunner runner;
  final List<ModelSlot> models;
  final void Function(String?) report;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: PennaColors.card,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: PennaColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, m) in models.indexed) ...[
          if (i > 0) Divider(height: 1, color: PennaColors.border),
          _row(m),
        ],
      ],
    ),
  );

  Widget _row(ModelSlot m) {
    final gone = _missing(m.value, runner.knownOptions(m.type, m.key));
    final (:name, :precision) = modelLabel(m.value);
    return MenuAnchor(
      key: ValueKey('${m.node}/${m.key}'),
      style: _besideStyle(),
      alignmentOffset: const Offset(-_FileList.modelWidth - 12, 0),
      menuChildren: [
        // MenuAnchor 自己不带动画:打开时从右往左轻轻浮出。
        PopIn.popover(
          from: Alignment.centerRight,
          child: _FileList(
            title: _fileLabel(m),
            current: m.value,
            names: () => runner.optionsFor(m.type, m.key),
            onPicked: (v) =>
                report(runner.edit((wf) => setInput(wf, m.node, m.key, v))),
          ),
        ),
      ],
      builder: (context, menu, _) => Tooltip(
        message: [
          m.value,
          m.type,
          if (gone) tr('这台 ComfyUI 里没有这个文件'),
        ].join('\n'),
        child: Material(
          color: menu.isOpen ? PennaColors.primaryBg : Colors.transparent,
          child: InkWell(
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fileLabel(m),
                          style: TextStyle(
                            fontSize: 11,
                            color: PennaColors.slate500,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle.copyWith(
                            fontSize: 12,
                            color: gone ? PennaColors.diffDelText : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _precisionTag(precision, on: menu.isOpen),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: PennaColors.slate400,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 精度的小标签;[on] 是在选中的那一行(浅蓝底)上。
Widget _precisionTag(String precision, {required bool on}) => precision.isEmpty
    ? const SizedBox.shrink()
    : Container(
        margin: const EdgeInsets.only(left: 6, right: 2),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: on ? PennaColors.card : PennaColors.slate100,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          precision,
          style: TextStyle(fontSize: 10, color: PennaColors.slate500),
        ),
      );

/// 「添加」LoRA:在侧栏左边弹出名单(2026-12-23 用户要求照模型那张名单的样子),
/// 点一个加一个、不关,加过的打勾,再点去掉。
class _LoraAdder extends StatelessWidget {
  const _LoraAdder({
    required this.runner,
    required this.slots,
    required this.report,
  });

  static const width = 380.0;

  final ComfyRunner runner;

  /// 工作流里现在的 LoRA。
  final List<LoraSlot> slots;
  final void Function(String?) report;

  @override
  Widget build(BuildContext context) {
    final all = runner.loraOptions;
    // 工作流里写的名字对到这台的文件名(文件夹、斜杠可能不一样)。
    final added = {for (final s in slots) serverName(s.name, all) ?? s.name: s};
    return MenuAnchor(
      style: _besideStyle(),
      menuChildren: [
        PopIn.popover(
          from: Alignment.centerRight,
          child: _FileList(
            title: tr('添加 LoRA'),
            width: width,
            folders: true,
            isOn: added.containsKey,
            names: () async => all,
            times: runner.loraTimes,
            byTime: runner.config.config.comfy.loraByTime,
            onSort: runner.sortLorasByTime,
            onPicked: (file) {
              if (added[file] case final slot?) {
                report(
                  runner.edit(
                    (wf) =>
                        removeLora(wf, slot.node, slot.key, name: slot.name),
                  ),
                );
                return;
              }
              report(runner.edit((wf) => addLora(wf, file, 1)));
              runner.claimLoraPreset();
            },
          ),
        ),
      ],
      builder: (context, menu, _) => PennaButton(
        icon: Icons.add,
        label: tr('添加'),
        foreground: PennaColors.primary,
        onPressed: () {
          if (menu.isOpen) return menu.close();
          // 按钮在侧栏右边:量出侧栏的左边缘,名单贴着它的外侧。
          final button = context.findRenderObject()! as RenderBox;
          final panel =
              Scrollable.of(context).context.findRenderObject()! as RenderBox;
          final left = button.globalToLocal(panel.localToGlobal(Offset.zero));
          menu.open(position: Offset(left.dx - width - 2, 0));
        },
      ),
    );
  }
}

/// 弹出来的名单:标题带个数,能搜,眼前用着的打勾。
/// [current] 是单选(排最前,点了就关);[isOn] 是多选(原地打勾,不关)。
class _FileList extends StatefulWidget {
  const _FileList({
    required this.title,
    required this.names,
    required this.onPicked,
    this.current = '',
    this.isOn,
    this.folders = false,
    this.width = _FileList.modelWidth,
    this.times,
    this.byTime = false,
    this.onSort,
  });

  static const modelWidth = 288.0;

  final String title, current;
  final double width;
  final bool Function(String file)? isOn;

  /// 文件分在几个文件夹里时,上面列出来能只看一个。
  final bool folders;
  final Future<List<String>> Function() names;

  /// 各文件的时间:给了就能按时间(新的在前)、按名字排;读不到时间时只按名字排。
  final Future<Map<String, double>> Function()? times;
  final bool byTime;
  final ValueChanged<bool>? onSort;
  final ValueChanged<String> onPicked;

  @override
  State<_FileList> createState() => _FileListState();
}

class _FileListState extends State<_FileList> {
  late final _names = widget.names();
  Map<String, double> _times = const {};
  String _query = '';

  /// 只看这个文件夹;null 是全部。
  String? _folder;

  @override
  void initState() {
    super.initState();
    widget.times?.call().then((t) {
      if (mounted) setState(() => _times = t);
    });
  }

  /// 名单按选的先后排;没给时间的(模型那张)照 ComfyUI 的先后。
  List<String> _sorted(List<String> all) {
    if (widget.times == null) return all;
    final names = {for (final f in all) f: modelLabel(f).name.toLowerCase()};
    return [...all]..sort((a, b) {
      final late = widget.byTime
          ? (_times[b] ?? 0).compareTo(_times[a] ?? 0)
          : 0;
      return late != 0 ? late : names[a]!.compareTo(names[b]!);
    });
  }

  Widget _sortButton(String label, bool byTime) {
    final on = widget.byTime == byTime;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: on ? null : () => widget.onSort?.call(byTime),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 1, 6, 3),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: on ? FontWeight.w600 : FontWeight.normal,
            color: on ? PennaColors.primary : PennaColors.slate500,
          ),
        ),
      ),
    );
  }

  // 定死宽高:弹出菜单要先量里面的固有尺寸,可滚动的列表量不出来。
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _names,
    builder: (context, snap) {
      final all = snap.data;
      if (all == null || all.isEmpty) {
        return SizedBox(
          width: widget.width,
          height: 72,
          child: Center(
            child: all == null
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    tr('还没读到 ComfyUI 里的名单,先点刷新'),
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
          ),
        );
      }
      final current = serverName(widget.current, all);
      final words = _query.toLowerCase().split(RegExp(r'\s+'))
        ..removeWhere((w) => w.isEmpty);
      final folders = widget.folders
          ? ({for (final n in all) _folderOf(n)}.toList()..sort())
          : const <String>[];
      final split = folders.length > 1;
      final shown = [
        for (final n in [?current, ..._sorted(all).where((n) => n != current)])
          if ((_folder == null || _folderOf(n) == _folder) &&
              words.every(n.toLowerCase().contains))
            n,
      ];
      final extent = all.any((n) => _folderOf(n).isNotEmpty) ? 42.0 : 32.0;
      return SizedBox(
        key: const ValueKey('file-list'),
        width: widget.width,
        height:
            (split ? 128 : 88) +
            math.min(widget.folders ? 420 : 320, all.length * extent),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 26,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.title} · ${all.length}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_times.isNotEmpty) ...[
                      _sortButton(tr('按名字'), false),
                      _sortButton(tr('按时间'), true),
                    ],
                  ],
                ),
              ),
              SizedBox(
                height: 38,
                child: _searchField((v) => setState(() => _query = v)),
              ),
              const SizedBox(height: 6),
              if (split)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    height: 32,
                    child: ScrollStrip(
                      children: [
                        for (final f in [null, ...folders])
                          PennaChip(
                            label: switch (f) {
                              null => tr('全部'),
                              '' => tr('未分文件夹'),
                              _ => f,
                            },
                            selected: _folder == f,
                            onTap: () => setState(() => _folder = f),
                          ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  itemExtent: extent,
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _item(
                    context,
                    shown[i],
                    widget.isOn?.call(shown[i]) ?? shown[i] == current,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _item(BuildContext context, String file, bool on) {
    final (:name, :precision) = modelLabel(file);
    final folder = _folderOf(file);
    return Material(
      color: on ? PennaColors.primaryBg : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          if (widget.isOn != null) return widget.onPicked(file);
          MenuController.maybeOf(context)?.close();
          if (!on) widget.onPicked(file);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Icon(
                Icons.check,
                size: 14,
                color: on ? PennaColors.primary : Colors.transparent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle.copyWith(
                        fontSize: 12,
                        color: on ? PennaColors.primary : null,
                      ),
                    ),
                    if (folder.isNotEmpty)
                      Text(
                        folder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: PennaColors.slate400,
                        ),
                      ),
                  ],
                ),
              ),
              _precisionTag(precision, on: on),
            ],
          ),
        ),
      ),
    );
  }
}

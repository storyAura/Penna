part of 'layout_page.dart';

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.board,
    required this.archive,
    required this.comfy,
    required this.chat,
    required this.title,
    required this.snap,
    required this.onToggle3D,
  });

  final LayoutBoard board;
  final ArchiveStore archive;

  /// 「出图」交给它(和工作台同一条出图队列),存档案库时配它出过的图。
  final ComfyRunner comfy;

  /// 区域控制那场对话:分页、系列、每次出几张(侧栏改的就是它的)都在它上面。
  final StudioViewModel chat;

  /// 眼前这页的名字,存档案库时先填进名称。
  final String Function() title;

  /// 画布宽高取它的倍数(「设置 → 软件设置」的分辨率对齐)。
  final int Function() snap;
  final VoidCallback onToggle3D;

  /// 把整张布局(连同画布尺寸和各块的名字)存进档案库的「区域控制」分区。
  Future<void> _save(BuildContext context) async {
    final prompt = board.json;
    final id = await saveToArchive(
      context,
      archive,
      text: jsonEncode(board.layout.toJson()),
      title: title(),
      kind: archiveLayout,
    );
    if (id == null) return;
    if (context.mounted) showToast(context, tr('已存进档案库'));
    await archivePreview(archive, id, comfy.latestFor(prompt));
  }

  @override
  Widget build(BuildContext context) {
    final l = board.layout;
    void resize(int? w, int? h) {
      final want = (width: w ?? l.width, height: h ?? l.height);
      if (want.width < minLayoutSide ||
          want.width > maxLayoutSide ||
          want.height < minLayoutSide ||
          want.height > maxLayoutSide) {
        showToast(
          context,
          tr('边长要在 {0} 到 {1} 之间', [minLayoutSide, maxLayoutSide]),
          warn: true,
        );
        return;
      }
      // 对齐到设置里的倍数(默认 16,MOSS-Image 的要求),并说一声。
      final step = snap();
      final got = (
        width: snapLayoutSide(want.width, step),
        height: snapLayoutSide(want.height, step),
      );
      board.setSize(got.width, got.height);
      if (got != want) {
        showToast(
          context,
          tr('已对齐到 {0} 的倍数:{1}×{2}', [step, got.width, got.height]),
        );
      }
    }

    return PennaBar(
      color: PennaColors.card,
      leading: [
        Icon(Icons.crop_free, size: 15, color: PennaColors.primary),
        const SizedBox(width: 6),
        Text(
          tr('区域控制工作台'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 16),
        _SideField(
          value: l.width,
          tooltip: tr('宽'),
          onSubmit: (v) => resize(v, null),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('×', style: TextStyle(color: PennaColors.slate500)),
        ),
        _SideField(
          value: l.height,
          tooltip: tr('高'),
          onSubmit: (v) => resize(null, v),
        ),
        IconButton(
          tooltip: tr('横竖对调'),
          iconSize: 16,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.swap_horiz),
          onPressed: board.swap,
        ),
        LayoutSizePicker(board: board, snap: snap),
        const SizedBox(width: 4),
        _PerspectiveButton(board: board),
        const SizedBox(width: 4),
        Tooltip(
          message: board.threeD ? tr('回到平面视图') : tr('3D 视图'),
          child: PennaChip(
            label: '3D',
            selected: board.threeD,
            onTap: onToggle3D,
          ),
        ),
      ],
      children: [
        // 同工作台「最终提示词」上的那一排(2026-12-09 用户要求):选了几页、系列不止一页时多出按钮。
        ListenableBuilder(
          listenable: Listenable.merge([chat, chat.pickedPages]),
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chat.pickedPages.value.length >= 2) ...[
                const SizedBox(width: 6),
                PickedGenerateButton(vm: chat, pages: chat.pickedPages.value),
              ],
              if (chat.seriesLength > 1) ...[
                const SizedBox(width: 6),
                SeriesGenerateButton(vm: chat),
              ],
            ],
          ),
        ),
        // 面板上开着出图插件时,左边多一个用它出的(2026-12-11 用户要求)。
        ListenableBuilder(
          listenable: backendListenable(chat.config),
          builder: (context, _) => switch (activeBackend(chat.config)) {
            final plugin? => Padding(
              padding: const EdgeInsets.only(left: 6),
              child: PluginGenerateButton(
                vm: chat,
                plugin: plugin,
                prompt: l.isEmpty ? '' : board.json,
                size: (width: l.width, height: l.height),
              ),
            ),
            null => const SizedBox.shrink(),
          },
        ),
        const SizedBox(width: 6),
        // 同工作台「最终提示词」上的出图:交出去的布局 JSON 排进出图队列,进度在左边的队列里。
        PennaButton(
          label: tr('出图'),
          icon: Icons.brush_outlined,
          tooltip: tr('用 ComfyUI 出图'),
          background: PennaColors.primary,
          foreground: Colors.white,
          onPressed: l.isEmpty
              ? null
              : () => chat.queuePrompt(
                  board.json,
                  size: (width: l.width, height: l.height),
                  via: '',
                ),
        ),
        const SizedBox(width: 6),
        PennaButton(
          label: tr('一键复制'),
          icon: Icons.content_copy,
          background: PennaColors.primaryBg,
          foreground: PennaColors.primary,
          borderColor: PennaColors.primaryBorder,
          onPressed: l.isEmpty
              ? null
              : () => copyWithToast(context, board.json, tr('已复制')),
        ),
        const SizedBox(width: 6),
        PennaButton(
          label: tr('保存'),
          icon: Icons.save_outlined,
          borderColor: PennaColors.border,
          onPressed: l.isEmpty ? null : () => _save(context),
        ),
        const SizedBox(width: 6),
        // 和工作区顶栏的「清空」同一个样子。
        PennaButton(
          label: tr('清空'),
          icon: Icons.cleaning_services_outlined,
          borderColor: PennaColors.border,
          onPressed: l.isEmpty
              ? null
              : () async {
                  if (await confirmDelete(
                    context,
                    tr('清空区域控制?'),
                    tr('框和描述都会清掉,画布尺寸留着。'),
                  )) {
                    board.clear();
                  }
                },
        ),
      ],
    );
  }
}

/// 透视辅助的开关:点开选一点、两点、三点透视,或关掉。默认关。
class _PerspectiveButton extends StatelessWidget {
  const _PerspectiveButton({required this.board});

  final LayoutBoard board;

  @override
  Widget build(BuildContext context) {
    final on = board.layout.perspective;
    final names = {1: tr('一点透视'), 2: tr('两点透视'), 3: tr('三点透视')};
    return PopupMenuButton<int>(
      popUpAnimationStyle: Motion.menu(context),
      tooltip: tr('透视辅助'),
      position: PopupMenuPosition.under,
      onSelected: (n) => board.setPerspective(n == 0 ? null : n),
      itemBuilder: (_) => [
        for (final MapEntry(key: n, value: name) in names.entries)
          CheckedPopupMenuItem(
            value: n,
            checked: on?.points == n,
            height: 34,
            child: Text(name, style: const TextStyle(fontSize: 12.5)),
          ),
        if (on != null) ...[
          const PopupMenuDivider(height: 8),
          PopupMenuItem(
            value: 0,
            height: 34,
            child: Text(tr('关闭'), style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ],
      child: PennaChip(
        label: on == null ? tr('透视') : names[on.points]!,
        selected: on != null,
        onTap: null,
      ),
    );
  }
}

/// 一条边长的输入框:回车或离开时才生效;外面改了尺寸(对调、点了存的尺寸)跟着变。
class _SideField extends StatefulWidget {
  const _SideField({
    required this.value,
    required this.tooltip,
    required this.onSubmit,
  });

  final int value;
  final String tooltip;
  final ValueChanged<int?> onSubmit;

  @override
  State<_SideField> createState() => _SideFieldState();
}

class _SideFieldState extends State<_SideField> {
  late final _controller = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(_SideField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _controller.text = '${widget.value}';
  }

  void _submit() {
    final v = int.tryParse(_controller.text.trim());
    if (v == widget.value) return;
    widget.onSubmit(v ?? 0);
    // 没换成(超出范围):把原来的数放回去。
    if (mounted) _controller.text = '${widget.value}';
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: PennaColors.border),
    );
    return Tooltip(
      message: widget.tooltip,
      child: SizedBox(
        width: 64,
        child: TextField(
          contextMenuBuilder: pennaTextMenu,
          controller: _controller,
          focusNode: _focus,
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _submit(),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: PennaColors.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 7),
            border: border,
            enabledBorder: border,
          ),
        ),
      ),
    );
  }
}

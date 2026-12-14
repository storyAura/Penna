part of 'comfy_panel.dart';

/// 从眼前这台 ComfyUI 存着的工作流里挑一个;没挑是 null。
Future<String?> _pickSaved(BuildContext context, ComfyRunner runner) async {
  final List<String> files;
  try {
    files = await runner.client.savedWorkflows();
  } on ComfyException catch (e) {
    if (context.mounted) showToast(context, e.message, warn: true);
    return null;
  }
  if (!context.mounted) return null;
  if (files.isEmpty) {
    showToast(context, tr('ComfyUI 里还没有存过工作流'), warn: true);
    return null;
  }
  return showDialog<String>(
    context: context,
    builder: (context) => _NamePicker(title: tr('ComfyUI 里的工作流'), names: files),
  );
}

/// 从 [names] 里挑一个(模型、采样器这类名单,能搜)。
Future<String?> pickComfyName(
  BuildContext context,
  String title,
  List<String> names,
) => showDialog<String>(
  context: context,
  builder: (context) => _NamePicker(title: title, names: names),
);

/// 「从 ComfyUI 添加」:挑一个加进列表、连着那个文件(侧栏的下拉、设置页共用)。
Future<void> addComfyWorkflow(BuildContext context, ComfyRunner runner) async {
  final path = await _pickSaved(context, runner);
  if (path == null) return;
  final problem = await runner.addFromComfy(path);
  if (problem != null && context.mounted) {
    showToast(context, problem, warn: true);
  }
}

/// 「工作流」标题右边的笔:打开「编辑工作流」页。
Widget _editButton(VoidCallback onTap) => IconButton(
  tooltip: tr('编辑工作流'),
  iconSize: 14,
  visualDensity: VisualDensity.compact,
  constraints: const BoxConstraints.tightFor(width: 24, height: 20),
  padding: EdgeInsets.zero,
  color: PennaColors.slate500,
  icon: const Icon(Icons.edit_outlined),
  onPressed: onTap,
);

/// 工作流下拉下面的一行:连着 ComfyUI 里的哪个文件、什么时候更新过;点了能马上同步、换文件、断开。
class _FlowLinkRow extends StatelessWidget {
  const _FlowLinkRow({required this.runner});

  final ComfyRunner runner;

  Future<void> _menu(BuildContext context) async {
    Future<void> link() async {
      final path = await _pickSaved(context, runner);
      if (path == null) return;
      final problem = await runner.linkFlow(path);
      if (context.mounted) {
        showToast(
          context,
          problem ?? tr('已连到「{0}」', [_short(path)]),
          warn: problem != null,
        );
      }
    }

    if (runner.flowLink == null) return link();
    final box = context.findRenderObject()! as RenderBox;
    final take = tr('用文件里的');
    final sync = tr('马上同步'), change = tr('换一个文件'), cut = tr('断开');
    final picked = await popMenu(
      context,
      box.localToGlobal(Offset(0, box.size.height)),
      [if (runner.flowClashes) take, sync, change, cut],
    );
    if (picked == take) {
      final problem = await runner.linkFlow(
        runner.flowLink!.path,
        replace: true,
      );
      if (problem != null && context.mounted) {
        showToast(context, problem, warn: true);
      }
    }
    if (picked == sync) await runner.syncFlow();
    if (picked == cut) runner.unlinkFlow();
    if (picked == change && context.mounted) await link();
  }

  @override
  Widget build(BuildContext context) {
    final link = runner.flowLink;
    final problem = link == null ? null : runner.flowLinkProblem;
    final at = runner.flowPulledAt;
    String two(int n) => '$n'.padLeft(2, '0');
    final text = link == null
        ? tr('连到 ComfyUI 里的文件')
        : problem ??
              [
                _short(link.path),
                if (at != null)
                  tr('{0} 更新', ['${two(at.hour)}:${two(at.minute)}']),
              ].join(' · ');
    final color = problem != null
        ? PennaColors.diffDelText
        : link == null
        ? PennaColors.slate400
        : PennaColors.slate500;
    return Tooltip(
      message: link == null
          ? tr('在 ComfyUI 里保存后自动更新')
          : '${link.path}\n${tr('在 ComfyUI 里保存后自动更新')}',
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => _menu(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
          child: Row(
            children: [
              Icon(
                link == null ? Icons.link_off : Icons.link,
                size: 13,
                color: color,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

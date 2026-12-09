import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_sections.dart';
import 'studio_view_model.dart';

// 「系列出图」「出选中的图」:工作台「最终提示词」卡片上和区域控制顶栏上共用。
// 每页交出去的东西由 [StudioPageBatch.shotOf] 定(区域控制是那页的布局)。

/// 系列出图一次超过这么多张要先问一句。
const _seriesConfirmAt = 60;

/// 「系列出图」:眼前这个系列从第 1 页起一页一张排进队列;超过 [_seriesConfirmAt] 张先确认。
class SeriesGenerateButton extends StatelessWidget {
  const SeriesGenerateButton({super.key, required this.vm});

  final StudioViewModel vm;

  Future<void> _run(BuildContext context) async {
    final which = vm.shotsInSeries(vm.series);
    if (which.isEmpty) {
      return showToast(context, tr('这个系列还是空的'), warn: true);
    }
    final total = which.length * vm.batch;
    if (total > _seriesConfirmAt &&
        !await confirmDelete(
          context,
          tr('系列出图'),
          tr('这个系列一共要出 {0} 张,全部排进出图队列吗?', [total]),
          action: tr('全部出图'),
        )) {
      return;
    }
    // 按页的先后排:队列先进先出,第 1 页最先出。
    final count = vm.generatePages(which);
    if (context.mounted) {
      showToast(context, tr('已排进出图队列 {0} 张', [count]));
    }
  }

  @override
  Widget build(BuildContext context) => PennaButton(
    label: tr('系列出图'),
    icon: Icons.burst_mode_outlined,
    tooltip: tr('这个系列从第 1 页起按顺序出图'),
    borderColor: PennaColors.primaryBorder,
    foreground: PennaColors.primary,
    onPressed: () => _run(context),
  );
}

/// 「出选中的图」:页签上多选的几页按页的先后排进队列,做完清掉选择。
class PickedGenerateButton extends StatelessWidget {
  const PickedGenerateButton({
    super.key,
    required this.vm,
    required this.pages,
  });

  final StudioViewModel vm;
  final Set<int> pages;

  @override
  Widget build(BuildContext context) => PennaButton(
    label: tr('出选中的图({0})', [pages.length]),
    icon: Icons.checklist,
    tooltip: tr('页签上选中的几页按顺序出图'),
    borderColor: PennaColors.primaryBorder,
    foreground: PennaColors.primary,
    onPressed: () {
      final count = vm.generatePages(pages);
      vm.pickedPages.value = const {};
      if (count == 0) {
        return showToast(context, tr('这些页还是空的'), warn: true);
      }
      showToast(context, tr('已排进出图队列 {0} 张', [count]));
    },
  );
}

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'comfy_progress_view.dart';
import 'studio_view_model.dart';

/// 出图插件面板最下面的一条:用眼前这一页的最终提示词出图。
/// 调参数时不用回到下面的「最终提示词」卡片,也不用叫 Agent:改一项、点一下、看一张。
/// 正在出时写进度、还排着几张,右边能停;这一页还没有成稿时按钮按不了,旁边说明原因。
class BackendGenerateBar extends StatelessWidget {
  const BackendGenerateBar({
    super.key,
    required this.vm,
    required this.via,
    this.lane = '',
  });

  final StudioViewModel vm;

  /// 这个面板是哪个出图插件的(插件 id):这里点的出图总是交给它。
  final String via;

  /// 这个插件自己一条队列时是它的 id(进度、排队、停止只看这一条);排在 ComfyUI 那条的是空串。
  final String lane;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([vm, vm.comfy]),
    builder: (context, _) {
      final runner = vm.comfy;
      final prompt = vm.finalPrompt;
      final empty = prompt.trim().isEmpty;
      final small = TextStyle(fontSize: 11, color: PennaColors.slate500);
      final own = runner.laneState(lane);
      final running = lane.isEmpty ? runner.running : own.running;
      final waiting = lane.isEmpty ? runner.waiting : own.waiting;
      final state = [
        if (running)
          lane.isEmpty
              ? comfyRunLabel(runner, short: true)
              : laneRunLabel(runner, lane),
        if (waiting > 0) tr('排队 {0} 张', [waiting]),
      ].join(' · ');
      return Container(
        // 窗口右下角有一行版本号的小字,底下留出它的高度,不让按钮压着它。
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 20),
        decoration: BoxDecoration(
          color: PennaColors.card,
          border: Border(top: BorderSide(color: PennaColors.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (empty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(tr('这一页还没有成稿,先让 Agent 写,或在成稿里自己写'), style: small),
              )
            else if (state.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(state, style: small),
              ),
            Row(
              children: [
                Expanded(
                  child: PennaButton(
                    label: vm.batch > 1 ? tr('出图 ×{0}', [vm.batch]) : tr('出图'),
                    icon: Icons.brush_outlined,
                    tooltip: tr('用这一页的最终提示词出图'),
                    background: PennaColors.primary,
                    foreground: Colors.white,
                    onPressed: empty
                        ? null
                        : () => vm.queuePrompt(prompt, via: via),
                  ),
                ),
                if (running || waiting > 0) ...[
                  const SizedBox(width: 6),
                  PennaButton(
                    label: tr('停止'),
                    icon: Icons.stop_circle_outlined,
                    tooltip: tr('正在出的停下,排着的都撤掉'),
                    borderColor: PennaColors.border,
                    onPressed: () =>
                        runner.cancelAll(lane: lane.isEmpty ? null : lane),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    },
  );
}

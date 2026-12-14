import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'studio_view_model.dart';

/// Agent 提的工作流改动(2026-12-14 用户要求:先给用户看、点同意才改):列出要改哪几处,
/// 下面是「同意修改」「不改」;同意之后能撤销。
class FlowEditCard extends StatelessWidget {
  const FlowEditCard({super.key, required this.vm, required this.message});

  final StudioViewModel vm;
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final edit = message.flowEdit!;
    final flow = vm.config.config.comfy.flows
        .where((f) => f.id == edit.flow)
        .firstOrNull;
    final (label, icon, color) = switch (edit.state) {
      flowEditDone => (
        tr('已修改'),
        Icons.check_circle_outline,
        PennaColors.diffAddText,
      ),
      flowEditNo => (tr('没有改'), Icons.block, PennaColors.slate400),
      flowEditBack => (tr('已撤销'), Icons.undo, PennaColors.slate400),
      _ => (tr('等你同意'), Icons.account_tree_outlined, PennaColors.primary),
    };
    final asking = edit.state == flowEditAsk;
    final undo = vm.canUndoFlowEdit(message);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: asking ? PennaColors.primaryBorder : PennaColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('修改工作流 · {0}', [flow == null ? tr('已删除') : tr(flow.name)]),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(label, style: TextStyle(fontSize: 11.5, color: color)),
            ],
          ),
          const SizedBox(height: 8),
          for (final change in edit.changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '·  ',
                    style: TextStyle(color: PennaColors.slate400, height: 1.5),
                  ),
                  Expanded(
                    child: SelectableText(
                      change,
                      contextMenuBuilder: pennaTextMenu,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: asking || edit.state == flowEditDone
                            ? PennaColors.slate700
                            : PennaColors.slate400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (asking || undo) ...[
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (asking) ...[
                  PennaButton(
                    label: tr('不改'),
                    borderColor: PennaColors.border,
                    onPressed: () => vm.rejectFlowEdit(message),
                  ),
                  PennaButton(
                    label: tr('同意修改'),
                    icon: Icons.check,
                    background: PennaColors.primary,
                    foreground: Colors.white,
                    onPressed: () {
                      final problem = vm.acceptFlowEdit(message);
                      if (problem != null) {
                        showToast(context, problem, warn: true);
                      }
                    },
                  ),
                ] else ...[
                  if (vm.comfy.openEditor case final open?)
                    PennaButton(
                      label: tr('看画布'),
                      icon: Icons.account_tree_outlined,
                      borderColor: PennaColors.border,
                      onPressed: () {
                        vm.comfy.selectFlow(edit.flow);
                        open();
                      },
                    ),
                  PennaButton(
                    label: tr('撤销'),
                    icon: Icons.undo,
                    borderColor: PennaColors.border,
                    onPressed: () => vm.undoFlowEdit(message),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

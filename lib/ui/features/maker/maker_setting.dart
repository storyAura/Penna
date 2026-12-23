import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/comfy_runner.dart';
import '../studio/image_viewer.dart';
import 'maker_board.dart';

/// 「设定」那一面:左边是几种图(出过的、还没出的),右边是名字、背景故事这些字。
class MakerSetting extends StatelessWidget {
  const MakerSetting({
    super.key,
    required this.board,
    required this.onAskShot,
    required this.onRedraw,
  });

  final MakerBoard board;

  /// 请 Agent 写这一种图的提示词并出图。
  final ValueChanged<String> onAskShot;

  /// 用已经写好的提示词再出一张。
  final ValueChanged<String> onRedraw;

  @override
  Widget build(BuildContext context) {
    final d = board.design;
    return LayoutBuilder(
      builder: (context, box) {
        final shots = Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final k in makerShots) _shot(context, k)],
        );
        final texts = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(:key, :value) in makerTexts.entries) ...[
              PennaField(
                key: ValueKey('$key ${d.id} ${board.revision}'),
                label: tr(value),
                value: d.text(key),
                maxLines: key == 'story' ? null : 1,
                minLines: key == 'story' ? 5 : null,
                onChanged: (t) => board.setText(key, t),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: box.maxWidth < 760
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [texts, shots],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: shots),
                    const SizedBox(width: 20),
                    Expanded(flex: 2, child: texts),
                  ],
                ),
        );
      },
    );
  }

  Widget _shot(BuildContext context, String kind) {
    final shot = board.shot(kind);
    final images = shot?.images ?? const <String>[];
    final busy = board.drawing(kind);
    final wide = kind == '设定表';
    return SizedBox(
      width: wide ? 412 : 200,
      child: PennaCard(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(kind),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (busy > 0)
                  Text(
                    tr('正在出 {0} 张', [busy]),
                    style: TextStyle(fontSize: 11, color: PennaColors.primary),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (images.isNotEmpty)
              _image(context, kind, images.last, wide ? 220 : 270)
            else
              Container(
                height: 88,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: PennaColors.slate50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.image_outlined,
                  size: 22,
                  color: PennaColors.slate400,
                ),
              ),
            if (images.length > 1) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final p in images.reversed.skip(1))
                    SizedBox(width: 40, child: _image(context, kind, p, 54)),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Wrap(
              children: [
                PennaButton(
                  label: shot == null ? tr('出图') : tr('重写再出'),
                  background: Colors.transparent,
                  foreground: PennaColors.primary,
                  onPressed: () => onAskShot(kind),
                ),
                if (shot != null) ...[
                  PennaButton(
                    label: images.isEmpty ? tr('直接出') : tr('再出一张'),
                    background: Colors.transparent,
                    foreground: PennaColors.slate500,
                    onPressed: () => onRedraw(kind),
                  ),
                  PennaButton(
                    label: tr('复制提示词'),
                    background: Colors.transparent,
                    foreground: PennaColors.slate500,
                    onPressed: () =>
                        copyWithToast(context, shot.prompt, tr('已复制')),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _image(
    BuildContext context,
    String kind,
    String path,
    double h,
  ) => GestureDetector(
    onSecondaryTapUp: (at) async {
      final picked = await popMenu(context, at.globalPosition, [tr('从这里拿掉')]);
      if (picked != null) board.removeImage(kind, path);
    },
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: BlurVeil(
        onOpen: () =>
            showImageViewer(context, comfyImageAttachment(path), shown: true),
        child: Image.file(
          File(path),
          height: h,
          cacheHeight: (h * 2).round(),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => SizedBox(
            height: h,
            child: Icon(
              Icons.broken_image_outlined,
              color: PennaColors.slate400,
            ),
          ),
        ),
      ),
    ),
  );
}

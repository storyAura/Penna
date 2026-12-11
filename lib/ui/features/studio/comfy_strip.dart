part of 'prompt_pane.dart';

// 最终提示词卡片上的「出图」「系列出图」,和下半区「出图」页签里这次出过的图。

const _thumbHeight = 220.0;

/// 「出图」按钮:把最终提示词交给 ComfyUI。正在出图时也能点,排进队列。
/// 面板上开着出图插件时左边多一个用它出的(2026-12-11 用户要求)。
class _GenerateButton extends StatelessWidget {
  const _GenerateButton({required this.vm});

  final StudioViewModel vm;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: backendListenable(vm.comfy.config),
    builder: (context, _) {
      final plugin = activeBackend(vm.comfy.config);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (plugin != null) ...[
            PluginGenerateButton(vm: vm, plugin: plugin),
            const SizedBox(width: 8),
          ],
          PennaButton(
            label: tr('出图'),
            icon: Icons.brush_outlined,
            tooltip: tr('用 {0} 出图', ['ComfyUI']),
            // 和旁边的「一键复制」分开:实心主题色,深色模式下也看得清。
            background: PennaColors.primary,
            foreground: Colors.white,
            onPressed: () => vm.queuePrompt(vm.finalPrompt, via: ''),
          ),
        ],
      );
    },
  );
}

/// 「出图」页签:进度、错误和这次出过的图(新的在前,点开看大图)。
class _ComfyStrip extends StatelessWidget {
  const _ComfyStrip({required this.runner});

  final ComfyRunner runner;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runner,
    builder: (context, _) {
      final error = runner.error;
      final images = runner.images;
      // 点开大图后左右翻的是这一排里的图(视频不算)。
      final stills = [
        for (final g in images)
          if (!isVideoFile(g.path)) comfyImageAttachment(g.path),
      ];
      if (!runner.running &&
          runner.waiting == 0 &&
          error == null &&
          images.isEmpty) {
        return Center(
          child: Text(
            tr('还没有出过图'),
            style: TextStyle(fontSize: 12, color: PennaColors.slate400),
          ),
        );
      }
      return SmoothScroller(
        builder: (controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(14),
          children: [
            if (runner.running) ComfyProgressRow(runner: runner),
            if (runner.waiting > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr('队列里还有 {0} 张', [runner.waiting]),
                  style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                ),
              ),
            if (error != null)
              SelectableText(
                error,
                contextMenuBuilder: pennaTextMenu,
                style: TextStyle(fontSize: 12, color: PennaColors.diffDelText),
              ),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in images) _thumb(context, g.path, stills),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _thumb(BuildContext context, String path, List<Attachment> album) =>
      isVideoFile(path)
      ? ComfyVideoTile(path: path, height: _thumbHeight)
      : ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: BlurVeil(
            onOpen: () => showImageViewer(
              context,
              comfyImageAttachment(path),
              album: album,
              shown: true,
            ),
            child: Image.memory(
              comfyImageAttachment(path).bytes!,
              height: _thumbHeight,
              cacheHeight: (_thumbHeight * 2).round(),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => SizedBox.square(
                dimension: _thumbHeight,
                child: Icon(
                  Icons.broken_image_outlined,
                  color: PennaColors.slate400,
                ),
              ),
            ),
          ),
        );
}

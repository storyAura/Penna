import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/comfy_runner.dart';
import '../studio/design_card.dart';
import '../studio/image_viewer.dart';
import 'maker_board.dart';

/// 「设定」那一面(2026-12-24 用户选的样稿 A「大图加档案」):左边一次看一张大图,上面五个页签
/// 换着看,底下写这张图从设定里取了什么;右边一页角色档案,点哪段改哪段。
class MakerSetting extends StatefulWidget {
  const MakerSetting({
    super.key,
    required this.board,
    required this.onAskShot,
    required this.onRedraw,
  });

  final MakerBoard board;

  /// 请 Agent 照设定写这一种图的提示词并出图。
  final ValueChanged<String> onAskShot;

  /// 用已经写好的提示词再出一张。
  final ValueChanged<String> onRedraw;

  @override
  State<MakerSetting> createState() => _MakerSettingState();
}

class _MakerSettingState extends State<MakerSetting> {
  /// 点着看的那张旧图,和点它时一共几张:又出了新的就回去看新的。
  ({String path, int of})? _picked;

  /// 提示词展开着没有。
  bool _prompt = false;

  MakerBoard get board => widget.board;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // 地方窄时上下排:大图还是一屏能看全。
      if (box.maxWidth < 680) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: (box.maxHeight - 32).clamp(420, 760),
                child: _stage(context),
              ),
              const SizedBox(height: 16),
              _file(),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _stage(context)),
            const SizedBox(width: 18),
            SizedBox(
              width: (box.maxWidth * 0.34).clamp(270, 400),
              child: SingleChildScrollView(child: _file()),
            ),
          ],
        ),
      );
    },
  );

  // ── 左边:图 ──

  Widget _stage(BuildContext context) {
    final kind = board.shotKind, shot = board.shot(kind);
    final images = shot?.images ?? const <String>[];
    final picked = _picked;
    final at =
        picked != null &&
            picked.of == images.length &&
            images.contains(picked.path)
        ? picked.path
        : images.lastOrNull;
    final idea = shot?.idea ?? '', prompt = shot?.prompt ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              for (final k in makerShots) ...[
                if (k != makerShots.first) const SizedBox(width: 6),
                Expanded(child: _tab(k, k == kind, small: box.maxWidth < 660)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(child: _big(context, kind, images, at)),
        if (idea.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${tr('取自设定')}  ',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.slate500,
                    ),
                  ),
                  TextSpan(text: idea),
                ],
              ),
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
          ),
        if (_prompt && prompt.isNotEmpty) _promptBox(context, prompt),
        const SizedBox(height: 10),
        Row(
          children: [
            PennaButton(
              label: images.isEmpty ? tr('照设定出图') : tr('照设定重画'),
              icon: Icons.brush_outlined,
              background: PennaColors.primary,
              foreground: Colors.white,
              onPressed: () => widget.onAskShot(kind),
            ),
            if (prompt.isNotEmpty) ...[
              const SizedBox(width: 6),
              _quiet(
                images.isEmpty ? tr('直接出') : tr('再出一张'),
                PennaColors.primary,
                () => widget.onRedraw(kind),
              ),
              _quiet(
                '${tr('提示词')} ${_prompt ? '▴' : '▾'}',
                PennaColors.slate500,
                () => setState(() => _prompt = !_prompt),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _quiet(String label, Color color, VoidCallback onTap) => PennaButton(
    label: label,
    background: Colors.transparent,
    foreground: color,
    onPressed: onTap,
  );

  /// 一种图的页签:最新那张的小图和名字;地方窄时小图在上、名字在下。
  Widget _tab(String kind, bool on, {required bool small}) {
    final last = board.shot(kind)?.images.lastOrNull;
    final thumb = SizedBox(
      width: 34,
      height: 44,
      child: board.drawing(kind) > 0
          ? const Center(
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : last == null
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: PennaColors.slate100,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(Icons.add, size: 16, color: PennaColors.slate400),
            )
          // 点小图是换页签,不是看清这张。
          : IgnorePointer(child: _picture(last, 44, BoxFit.cover)),
    );
    final name = Text(
      tr(kind),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: small ? 11.5 : 12.5,
        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
        color: on ? PennaColors.primary : PennaColors.slate700,
      ),
    );
    return Material(
      color: on ? PennaColors.primaryBg : PennaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: on ? PennaColors.primary : PennaColors.border,
          width: on ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => board.openShot(kind),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: small
              ? Column(children: [thumb, const SizedBox(height: 3), name])
              : Row(
                  children: [
                    thumb,
                    const SizedBox(width: 8),
                    Expanded(child: name),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _big(
    BuildContext context,
    String kind,
    List<String> images,
    String? at,
  ) {
    final busy = board.drawing(kind);
    return PennaCard(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (at != null)
                  Positioned.fill(
                    child: _menu(
                      context,
                      kind,
                      at,
                      Center(
                        child: _picture(
                          at,
                          null,
                          BoxFit.contain,
                          onOpen: () => showImageViewer(
                            context,
                            comfyImageAttachment(at),
                            shown: true,
                          ),
                        ),
                      ),
                    ),
                  )
                else if (busy == 0)
                  Icon(
                    Icons.image_outlined,
                    size: 40,
                    color: PennaColors.slate100,
                  ),
                if (busy > 0)
                  Positioned(
                    left: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: PennaColors.primaryBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tr('正在出 {0} 张', [busy]),
                        style: TextStyle(
                          fontSize: 12,
                          color: PennaColors.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (images.length > 1) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 52,
              child: ListView(
                children: [
                  for (final p in images.reversed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _menu(
                        context,
                        kind,
                        p,
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(
                            () => _picked = (path: p, of: images.length),
                          ),
                          child: Container(
                            height: 70,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                width: 2,
                                color: p == at
                                    ? PennaColors.primary
                                    : PennaColors.border,
                              ),
                            ),
                            child: IgnorePointer(
                              child: _picture(p, 66, BoxFit.cover),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 右键能拿掉(文件不动)。
  Widget _menu(BuildContext context, String kind, String path, Widget child) =>
      GestureDetector(
        onSecondaryTapUp: (at) async {
          final picked = await popMenu(context, at.globalPosition, [
            tr('从这里拿掉'),
          ]);
          if (picked != null) board.removeImage(kind, path);
        },
        child: child,
      );

  /// [height] 是缩小着读进来的高,不给就按原图读。
  Widget _picture(
    String path,
    double? height,
    BoxFit fit, {
    VoidCallback? onOpen,
  }) => ClipRRect(
    key: ValueKey(path),
    borderRadius: BorderRadius.circular(6),
    child: BlurVeil(
      onOpen: onOpen,
      child: Image.file(
        File(path),
        fit: fit,
        // 立绘的脸在上面,裁成小图时留上面。
        alignment: height == null ? Alignment.center : Alignment.topCenter,
        width: height == null ? null : double.infinity,
        height: height == null ? null : double.infinity,
        cacheHeight: height == null ? null : (height * 3).round(),
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Center(
          child: Icon(Icons.broken_image_outlined, color: PennaColors.slate400),
        ),
      ),
    ),
  );

  Widget _promptBox(BuildContext context, String prompt) => Container(
    margin: const EdgeInsets.only(top: 10),
    constraints: const BoxConstraints(maxHeight: 132),
    decoration: BoxDecoration(
      color: PennaColors.card,
      border: Border.all(color: PennaColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: SelectableText(
              prompt,
              contextMenuBuilder: pennaTextMenu,
              style: const TextStyle(fontSize: 12.5, height: 1.5),
            ),
          ),
        ),
        IconButton(
          tooltip: tr('复制'),
          iconSize: 15,
          color: PennaColors.slate500,
          icon: const Icon(Icons.copy),
          onPressed: () => copyWithToast(context, prompt, tr('已复制')),
        ),
      ],
    ),
  );

  // ── 右边:档案 ──

  Widget _file() {
    final d = board.design;
    return PennaCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _text(
            'name',
            const TextStyle(
              fontSize: 25,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          _text(
            'title',
            TextStyle(fontSize: 14, height: 1.5, color: PennaColors.slate500),
          ),
          for (final key in ['story', 'personality']) ...[
            _label(tr(makerTexts[key]!)),
            _text(key, const TextStyle(fontSize: 14, height: 1.8)),
          ],
          _label(tr(makerTexts['catchphrase']!)),
          Container(
            margin: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: PennaColors.primary, width: 3),
              ),
            ),
            child: _text(
              'catchphrase',
              const TextStyle(fontSize: 14, height: 1.8),
            ),
          ),
          _label(tr(makerTexts['palette']!)),
          _palette(readPalette(board.words, d.text('palette'))),
          _text(
            'palette',
            TextStyle(fontSize: 13, height: 1.6, color: PennaColors.slate700),
          ),
        ],
      ),
    );
  }

  Widget _label(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 1),
    child: Text(
      name,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: PennaColors.slate500,
      ),
    ),
  );

  /// 档案里的一段字:平时像印在纸上,点一下就能改。
  Widget _text(String key, TextStyle style) => TextFormField(
    key: ValueKey('$key ${board.design.id} ${board.revision}'),
    initialValue: board.design.text(key),
    contextMenuBuilder: pennaTextMenu,
    maxLines: key == 'name' ? 1 : null,
    style: style,
    onChanged: (t) => board.setText(key, t),
    decoration: InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Colors.transparent,
      hoverColor: PennaColors.slate50,
      hintText: switch (key) {
        'name' || 'title' => tr(makerTexts[key]!),
        _ => tr('自己写'),
      },
      hintStyle: TextStyle(color: PennaColors.slate400),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: PennaColors.primary),
      ),
    ),
  );

  /// 配色画成一条:一个颜色都认不出就不画。
  Widget _palette(List<({double share, List<String> hexes})> parts) {
    if (parts.every((p) => p.hexes.isEmpty)) return const SizedBox.shrink();
    return Container(
      height: 22,
      margin: const EdgeInsets.fromLTRB(12, 5, 12, 3),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(7)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: PennaColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final p in parts)
            for (final hex in p.hexes.isEmpty ? const [''] : p.hexes)
              Expanded(
                flex: (p.share * 100 / (p.hexes.isEmpty ? 1 : p.hexes.length))
                    .ceil(),
                child: ColoredBox(color: makerHex(hex) ?? PennaColors.slate100),
              ),
        ],
      ),
    );
  }
}

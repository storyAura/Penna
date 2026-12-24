import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/maker/character_design.dart';
import '../../../l10n/l10n.dart';
import '../../core/native_drop.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/image_viewer.dart';
import 'maker_board.dart';
import 'maker_figure.dart';

/// 提词器:Tag 是把选好的随时拼起来的标签,点一个词跳到那一格;NL 是 Agent 照参考图
/// (小人现在的样子,加上用户自己放的)写的英文描述,能直接改。
class MakerPrompter extends StatefulWidget {
  const MakerPrompter({
    super.key,
    required this.board,
    required this.onDescribe,
  });

  final MakerBoard board;

  /// 请右边的 Agent 照参考图写英文描述。
  final VoidCallback onDescribe;

  @override
  State<MakerPrompter> createState() => _MakerPrompterState();
}

class _MakerPrompterState extends State<MakerPrompter> {
  /// 每个能点的词一个,重画时换新的、旧的收掉。
  List<TapGestureRecognizer> _taps = const [];

  /// 有图拖在参考图那一排上面。
  bool _over = false;

  void _drop() {
    for (final t in _taps) {
      t.dispose();
    }
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board, d = board.design;
    final chunks = tagChunks(d);
    final text = board.nl ? d.nl : chunks.map((c) => c.text).join(', ');
    return PennaCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                tr('提词器'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              SegmentSwitch(
                items: const [(false, 'Tag'), (true, 'NL')],
                selected: board.nl,
                onChanged: board.setNl,
                dense: true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  board.nl && d.nlOld ? tr('搭配改过了') : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: PennaColors.amber),
                ),
              ),
              if (board.nl && d.picks.isNotEmpty)
                PennaButton(
                  label: d.nl.isEmpty ? tr('让 Agent 写') : tr('重写'),
                  background: Colors.transparent,
                  foreground: PennaColors.primary,
                  onPressed: widget.onDescribe,
                ),
              if (text.isNotEmpty)
                PennaButton(
                  label: tr('复制'),
                  background: Colors.transparent,
                  foreground: PennaColors.slate500,
                  onPressed: () => copyWithToast(context, text, tr('已复制')),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (board.nl) _refs(),
          Expanded(
            child: SingleChildScrollView(
              child: board.nl
                  ? TextFormField(
                      key: ValueKey('${d.id} ${board.revision}'),
                      initialValue: d.nl,
                      maxLines: null,
                      minLines: 3,
                      onChanged: board.setDescription,
                      contextMenuBuilder: pennaTextMenu,
                      style: const TextStyle(fontSize: 13, height: 1.6),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: tr('英文描述'),
                      ),
                    )
                  : _tags(chunks),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _add(Iterable<String> paths) async {
    for (final path in paths) {
      if (widget.board.refs.length >= makerRefs) {
        return showToast(context, tr('最多 {0} 张参考图', [makerRefs]), warn: true);
      }
      try {
        final image = await readAttachment(File(path), compress: true);
        if (!image.isImage) throw AttachmentException(tr('这不是图片'));
        widget.board.addRef(image);
      } on AttachmentException catch (e) {
        if (mounted) showToast(context, e.message, warn: true);
      }
      if (!mounted) return;
    }
  }

  Future<void> _pick() async {
    final picked = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('图片'), extensions: imageMimes.keys.toList()),
      ],
    );
    if (mounted) await _add(picked.map((f) => f.path));
  }

  /// 参考图一排:小人排第一,点一下不带它;后面是用户放的,点开看大图、右键拿掉。
  Widget _refs() {
    final board = widget.board, figure = board.sendFigure;
    Widget tile(Widget child, {required bool on}) => Container(
      width: 40,
      height: 44,
      margin: const EdgeInsets.only(right: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: PennaColors.slate50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: on ? PennaColors.primary : PennaColors.border,
        ),
      ),
      child: child,
    );
    return PennaDropTarget(
      onHover: (over) => setState(() => _over = over),
      onDrop: (d) => _add(d.files.map((f) => f.path)),
      child: Container(
        color: _over ? PennaColors.primaryBg : null,
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Text(
              tr('参考图'),
              style: TextStyle(fontSize: 12, color: PennaColors.slate500),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: figure ? tr('小人搭配,点一下不带') : tr('小人搭配,点一下带上'),
              child: InkWell(
                onTap: () => board.fold({'figure': !figure}),
                child: Opacity(
                  opacity: figure ? 1 : 0.35,
                  child: tile(DollThumb(design: board.design), on: figure),
                ),
              ),
            ),
            for (final (i, image) in board.refs.indexed)
              GestureDetector(
                onTap: () => showImageViewer(context, image),
                onSecondaryTapUp: (at) async {
                  final picked = await popMenu(context, at.globalPosition, [
                    tr('从这里拿掉'),
                  ]);
                  if (picked != null) board.removeRef(i);
                },
                child: tile(
                  Image.memory(
                    image.bytes!,
                    fit: BoxFit.cover,
                    cacheHeight: 120,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.broken_image_outlined,
                      size: 16,
                      color: PennaColors.slate400,
                    ),
                  ),
                  on: true,
                ),
              ),
            if (board.refs.length < makerRefs)
              IconButton(
                tooltip: tr('加参考图'),
                iconSize: 17,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: _pick,
              ),
          ],
        ),
      ),
    );
  }

  Widget _tags(List<MakerChunk> chunks) {
    _drop();
    _taps = [
      for (final c in chunks)
        TapGestureRecognizer()..onTap = () => widget.board.openPart(c.part),
    ];
    if (chunks.isEmpty) {
      return Text(
        tr('选好的词会拼在这里'),
        style: TextStyle(fontSize: 13, color: PennaColors.slate400),
      );
    }
    final open = widget.board.part.id;
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, c) in chunks.indexed) ...[
            if (i > 0) const TextSpan(text: ', '),
            TextSpan(
              text: c.text,
              recognizer: _taps[i],
              mouseCursor: SystemMouseCursors.click,
              style: c.part == open
                  ? TextStyle(
                      color: PennaColors.primary,
                      backgroundColor: PennaColors.primaryBg,
                    )
                  : null,
            ),
          ],
        ],
      ),
      style: TextStyle(fontSize: 13, height: 1.7, color: PennaColors.slate700),
    );
  }
}

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'maker_board.dart';

/// 提词器:Tag 是把选好的随时拼起来的标签,点一个词跳到那一格;NL 是 Agent 写的英文描述,能直接改。
class MakerPrompter extends StatefulWidget {
  const MakerPrompter({super.key, required this.board, required this.onAsk});

  final MakerBoard board;

  /// 请右边的 Agent 写英文描述。
  final ValueChanged<String> onAsk;

  @override
  State<MakerPrompter> createState() => _MakerPrompterState();
}

class _MakerPrompterState extends State<MakerPrompter> {
  /// 每个能点的词一个,重画时换新的、旧的收掉。
  List<TapGestureRecognizer> _taps = const [];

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
                  onPressed: () => widget.onAsk(tr('把现在的搭配写成一段英文描述')),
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

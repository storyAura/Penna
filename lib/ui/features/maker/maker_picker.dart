import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/design_card.dart';
import 'maker_board.dart';

/// 左边的部位清单:名字和选了什么,点一行打开那一格。
class MakerPartList extends StatelessWidget {
  const MakerPartList({super.key, required this.board});

  final MakerBoard board;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(8),
    children: [
      for (final p in makerParts)
        _row(p, partSummary(p, board.design.picks), board.part.id == p.id),
    ],
  );

  Widget _row(MakerPart p, String text, bool on) => Material(
    color: on ? PennaColors.primaryBg : Colors.transparent,
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => board.openPart(p.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Text(
              tr(p.name),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: on ? PennaColors.primary : PennaColors.slate700,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: PennaColors.slate400),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 打开的那一格:一项一项往下排,词点了就选上、再点取消;颜色是色点;每项都能自己写。
class MakerPicker extends StatefulWidget {
  const MakerPicker({super.key, required this.board, required this.onAsk});

  final MakerBoard board;

  /// 「让 Agent 挑」:把这句话发给右边的 Agent。
  final ValueChanged<String> onAsk;

  @override
  State<MakerPicker> createState() => _MakerPickerState();
}

class _MakerPickerState extends State<MakerPicker> {
  /// 分了组的词(一套、身份……)眼前看的是哪一组,按项记。
  final _group = <String, String>{};

  @override
  Widget build(BuildContext context) {
    final board = widget.board, part = board.part;
    final any = part.dims.any((d) => board.design.picks.containsKey(d.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr(part.name),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (any)
                _quiet(tr('清空'), () => board.clearPart(part), blue: false),
              _quiet(
                tr('让 Agent 挑'),
                () => widget.onAsk(tr('「{0}」这一格你来挑', [tr(part.name)])),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: PageStorageKey('maker.${part.id}'),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            children: [for (final d in part.dims) _dim(d)],
          ),
        ),
      ],
    );
  }

  Widget _quiet(String label, VoidCallback onTap, {bool blue = true}) =>
      PennaButton(
        label: label,
        background: Colors.transparent,
        foreground: blue ? PennaColors.primary : PennaColors.slate500,
        onPressed: onTap,
      );

  Widget _dim(MakerDim dim) {
    final board = widget.board;
    final picked = board.design.picks[dim.id];
    final all = board.words[dim.words] ?? const <MakerWord>[];
    final groups = {for (final w in all) w.group};
    final chosen = all.where((w) => w.zh == picked?.zh).firstOrNull;
    final group = _group[dim.id] ?? chosen?.group ?? groups.firstOrNull ?? '';
    final shown = [
      for (final w in all)
        if (groups.length < 2 || w.group == group) w,
    ];
    MakerPick of(MakerWord w) => (zh: w.zh, en: w.en, hex: w.hex);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(dim.name),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: PennaColors.slate500,
            ),
          ),
          const SizedBox(height: 6),
          if (groups.length > 1) ...[
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final g in groups)
                  InkWell(
                    onTap: () => setState(() => _group[dim.id] = g),
                    child: Text(
                      tr(g),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: g == group
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: g == group
                            ? PennaColors.primary
                            : PennaColors.slate500,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: dim.swatch ? 8 : 6,
            runSpacing: dim.swatch ? 8 : 6,
            children: [
              for (final w in shown)
                dim.swatch
                    ? _swatch(w, picked?.zh == w.zh, () {
                        board.pick(dim.id, of(w));
                      })
                    : _WordChip(
                        label: makerLabel(w.zh, w.en),
                        hint: w.en == noWord ? '' : w.en,
                        on: picked?.zh == w.zh,
                        onTap: () => board.pick(dim.id, of(w)),
                      ),
            ],
          ),
          const SizedBox(height: 6),
          _OwnWord(
            // 选了词库里的就空着;自己写的、Agent 写的留在框里能接着改。
            key: ValueKey('${dim.id} ${board.design.id} ${board.revision}'),
            value: picked == null || chosen != null
                ? ''
                : makerLabel(picked.zh, picked.en),
            dot: chosen == null ? makerHex(picked?.hex) : null,
            onDone: (text) => board.pick(
              dim.id,
              text.isEmpty
                  ? null
                  : (
                      zh: text,
                      // 直接写英文的就当英文用,别的等 Agent 补。
                      en: RegExp(r'^[\x20-\x7E]+$').hasMatch(text) ? text : '',
                      hex: '',
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _swatch(MakerWord w, bool on, VoidCallback onTap) => Tooltip(
    message: makerLabel(w.zh, w.en),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              width: 2,
              color: on ? PennaColors.primary : Colors.transparent,
            ),
          ),
          child: MakerDot(color: makerHex(w.hex) ?? Colors.white, size: 20),
        ),
      ),
    ),
  );
}

/// 一个词;选中的描蓝边。
class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
  });

  final String label, hint;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hint == label ? '' : hint,
    waitDuration: const Duration(milliseconds: 500),
    child: Material(
      color: on ? PennaColors.primaryBg : PennaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: on ? PennaColors.primary : PennaColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? PennaColors.primary : PennaColors.slate700,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 「自己写」的小框:回车或点到别处才算写好。
class _OwnWord extends StatefulWidget {
  const _OwnWord({
    super.key,
    required this.value,
    required this.onDone,
    this.dot,
  });

  final String value;
  final Color? dot;
  final ValueChanged<String> onDone;

  @override
  State<_OwnWord> createState() => _OwnWordState();
}

class _OwnWordState extends State<_OwnWord> {
  late final _text = TextEditingController(text: widget.value);
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (!_focus.hasFocus) _done();
    });

  void _done() {
    final text = _text.text.trim();
    if (text != widget.value) widget.onDone(text);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (widget.dot case final color?) ...[
        MakerDot(color: color),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: TextField(
          controller: _text,
          focusNode: _focus,
          contextMenuBuilder: pennaTextMenu,
          onSubmitted: (_) => _done(),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: tr('自己写'),
            hintStyle: TextStyle(color: PennaColors.slate400),
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            border: InputBorder.none,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(
                color: widget.value.isEmpty
                    ? PennaColors.slate100
                    : PennaColors.primary,
              ),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: PennaColors.primary),
            ),
          ),
        ),
      ),
    ],
  );
}

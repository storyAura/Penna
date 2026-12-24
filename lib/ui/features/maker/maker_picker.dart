import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/design_card.dart';
import 'maker_board.dart';
import 'maker_doll_paint.dart';

/// 有小图的几项(2026-12-24 用户出的图):词库里排在前面的几个词有,
/// 文件是 `assets/maker/scene/<哪一项>_<第几个>.webp`。
const makerPictures = {
  'scene.pose': 18,
  'scene.gaze': 7,
  'scene.place': 24,
  'scene.light': 12,
  'scene.elite': 4,
};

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

/// 打开的那一格:一项一项往下排,点标题收起、展开;词点了就选上、再点取消;颜色是色点;
/// 每项都能自己写。饰品能戴好几件,选中的那件调大小、角度。项多的格(头发、整体……)平时只展开第一项。
class MakerPicker extends StatefulWidget {
  const MakerPicker({
    super.key,
    required this.board,
    required this.onAsk,
    this.onList,
  });

  final MakerBoard board;

  /// 收起、展开左边的部位清单;地方太窄、本来就放不下时是 null。
  final VoidCallback? onList;

  /// 「让 Agent 挑」:把这句话发给右边的 Agent。
  final ValueChanged<String> onAsk;

  @override
  State<MakerPicker> createState() => _MakerPickerState();
}

class _MakerPickerState extends State<MakerPicker> {
  /// 分了组的词(一套、身份……)眼前看的是哪一组,按项记。
  final _group = <String, String>{};

  bool _isOpen(MakerDim dim) {
    final dims = widget.board.part.dims;
    return widget.board.isOpen(
      dim.id,
      usual: dims.length < 4 || dim == dims.first,
    );
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board, part = board.part;
    final open = part.dims.any(_isOpen);
    final any = board.design.picks.keys.any((k) => partOfDim(k) == part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.onList == null ? 14 : 6, 8, 6, 4),
          child: Row(
            children: [
              if (widget.onList case final onList?)
                _icon(Icons.view_sidebar_outlined, tr('部位清单'), onList),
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
              if (part.dims.length > 1)
                _icon(
                  open ? Icons.unfold_less : Icons.unfold_more,
                  open ? tr('全部收起') : tr('全部展开'),
                  () => board.fold({for (final d in part.dims) d.id: !open}),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: PageStorageKey('maker.${part.id}'),
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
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

  Widget _icon(IconData icon, String tip, VoidCallback onTap) => IconButton(
    tooltip: tip,
    iconSize: 16,
    visualDensity: VisualDensity.compact,
    color: PennaColors.slate500,
    icon: Icon(icon),
    onPressed: onTap,
  );

  /// 一项的标题:名字、选了什么、箭头;整行点得到。
  Widget _head(MakerDim dim, bool open) {
    final picks = widget.board.design.picks;
    final picked = picks[widget.board.keyOf(dim.id)];
    final color = dim.swatch ? makerHex(picked?.hex) : null;
    final worn = [
      for (final key in wornOf(picks, dim.id))
        makerLabel(picks[key]!.zh, picks[key]!.en),
    ];
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => widget.board.fold({dim.id: !open}),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            AnimatedRotation(
              turns: open ? 0.25 : 0,
              duration: Motion.of(context, Motion.base),
              curve: Motion.expand,
              child: Icon(
                Icons.chevron_right,
                size: 16,
                color: PennaColors.slate400,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              tr(dim.name),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: open ? PennaColors.slate700 : PennaColors.slate500,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: picked == null && worn.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (color != null) ...[
                          MakerDot(color: color, size: 10),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            dim.swatch
                                ? makerLabel(picked!.zh, picked.en)
                                : worn.join(tr('、')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: PennaColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dim(MakerDim dim) {
    final open = _isOpen(dim);
    final time = Motion.of(context, Motion.base);
    final body = open ? _words(dim) : const SizedBox(width: double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(dim, open),
        // 减少动画时时长是 0,AnimatedSize 会在排版中途报错:直接换。
        if (time == Duration.zero)
          body
        else
          AnimatedSize(
            duration: time,
            curve: Motion.expand,
            alignment: Alignment.topCenter,
            child: body,
          ),
      ],
    );
  }

  /// 戴着的几件:点一件改那一件,× 拿掉。颜色那一项里也列着,看得见在给谁换颜色。
  Widget _items(MakerDim dim) {
    final board = widget.board, picks = board.design.picks;
    final kind = dim.id.replaceFirst('.color', '.kind');
    if (!makerMany.contains(kind)) return const SizedBox.shrink();
    final worn = wornOf(picks, kind), now = board.itemOf(kind);
    if (worn.length < (dim.swatch ? 2 : 1)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final key in worn)
            _WordChip(
              label: makerLabel(picks[key]!.zh, picks[key]!.en),
              hint: '',
              on: key == now,
              dot: makerHex(picks[colorKey(key)]?.hex),
              onTap: () => board.editItem(key),
              onRemove: dim.swatch ? null : () => board.removeItem(key),
            ),
          if (!dim.swatch && worn.length < makerMost)
            _WordChip(
              label: tr('＋ 再加一个'),
              hint: '',
              on: !worn.contains(now),
              onTap: () => board.addItem(kind),
            ),
        ],
      ),
    );
  }

  /// 选中的那件摆在哪:大小、角度、换到另一边;左右的位置在小人身上拖。
  Widget _place(MakerDim dim) {
    final board = widget.board, item = board.itemOf(dim.id);
    final pick = board.design.picks[item];
    if (!makerMany.contains(dim.id) || pick == null || pick.en == noWord) {
      return const SizedBox.shrink();
    }
    final f = board.design.fitOf(item);
    void put({double? size, double? turn, bool? flip}) => board.moveItem(item, (
      x: flip == null ? f.x : -f.x,
      y: f.y,
      size: size ?? f.size,
      turn: turn ?? (flip == null ? f.turn : -f.turn),
      flip: flip ?? f.flip,
    ));
    Widget row(String label, String now, Widget slider) => Row(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: PennaColors.slate500),
        ),
        Expanded(child: SizedBox(height: 26, child: slider)),
        SizedBox(
          width: 40,
          child: Text(
            now,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
          ),
        ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      decoration: BoxDecoration(
        color: PennaColors.slate50,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          row(
            tr('大小'),
            '${(f.size * 100).round()}%',
            Slider(
              value: f.size,
              min: 0.3,
              max: 3,
              onChanged: (v) => put(size: v),
            ),
          ),
          row(
            tr('角度'),
            '${f.turn.round()}°',
            Slider(
              value: f.turn,
              min: -180,
              max: 180,
              onChanged: (v) => put(turn: v),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('可在小人身上拖动'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: PennaColors.slate400),
                ),
              ),
              if (!DollImages.shared.paired(dim.id, pick))
                _quiet(tr('换一边'), () => put(flip: !f.flip)),
              if (board.design.fits.containsKey(item))
                _quiet(tr('还原'), () => board.moveItem(item, null), blue: false),
            ],
          ),
        ],
      ),
    );
  }

  Widget _words(MakerDim dim) {
    final board = widget.board;
    final picked = board.design.picks[board.keyOf(dim.id)];
    final all = board.words[dim.words] ?? const <MakerWord>[];
    final groups = {for (final w in all) w.group};
    final chosen = all.where((w) => w.zh == picked?.zh).firstOrNull;
    final group = _group[dim.id] ?? chosen?.group ?? groups.firstOrNull ?? '';
    final shown = [
      for (final w in all)
        if (groups.length < 2 || w.group == group) w,
    ];
    MakerPick of(MakerWord w) => (zh: w.zh, en: w.en, hex: w.hex);
    final drawn = makerPictures[dim.id] ?? 0;
    final cards = drawn > 0 && shown.every((w) => all.indexOf(w) < drawn);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _items(dim),
          _place(dim),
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
          if (cards)
            LayoutBuilder(
              builder: (context, box) {
                final n = math.max(2, (box.maxWidth + 8) ~/ 92);
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final w in shown)
                      _PictureCard(
                        file:
                            '${dim.id}_${'${all.indexOf(w) + 1}'.padLeft(2, '0')}',
                        width: ((box.maxWidth - 8 * (n - 1)) / n)
                            .floorToDouble(),
                        label: makerLabel(w.zh, w.en),
                        hint: w.en,
                        on: picked?.zh == w.zh,
                        onTap: () => board.pick(dim.id, of(w)),
                      ),
                  ],
                );
              },
            )
          else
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
            key: ValueKey(
              '${board.keyOf(dim.id)} ${board.design.id} ${board.revision}',
            ),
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

/// 一个带小图的词(姿势、视线、地点、光线……);选中的描蓝边。
class _PictureCard extends StatelessWidget {
  const _PictureCard({
    required this.file,
    required this.width,
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
  });

  final String file, label, hint;
  final double width;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hint == label ? '' : hint,
    waitDuration: const Duration(milliseconds: 500),
    child: SizedBox(
      width: width,
      child: Material(
        color: on ? PennaColors.primaryBg : PennaColors.slate50,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: on ? PennaColors.primary : PennaColors.border,
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image.asset(
                      'assets/maker/scene/$file.webp',
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? PennaColors.primary : PennaColors.slate700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 一个词,或戴着的一件;选中的描蓝边。
class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
    this.dot,
    this.onRemove,
  });

  final String label, hint;
  final bool on;
  final Color? dot;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot case final color?) ...[
                MakerDot(color: color, size: 10),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? PennaColors.primary : PennaColors.slate700,
                  ),
                ),
              ),
              if (onRemove case final onRemove?)
                Tooltip(
                  message: tr('拿掉'),
                  child: InkWell(
                    onTap: onRemove,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Icon(
                        Icons.close,
                        size: 13,
                        color: PennaColors.slate400,
                      ),
                    ),
                  ),
                ),
            ],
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

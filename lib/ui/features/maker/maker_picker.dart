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

part 'maker_picker_chips.dart';

/// 有小图的几项(2026-12-24 用户出的图):词库里排在前面的几个词有,
/// 文件是 `assets/maker/scene/<哪一项>_<第几个>.webp`。
const makerPictures = {'scene.pose': 18, 'scene.gaze': 7};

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

  /// 眼睛的两项正在改哪一只:画面左边(false)、右边(true),两只一起是 null。
  final _side = <String, bool?>{};

  /// 「自己配」渐变展开没有;没点过时照选的是不是自己配的。
  bool? _mixing;

  /// 列出来的几项;右边那只眼睛的跟左边的写在同一项里。
  List<MakerDim> get _dims => [
    for (final d in widget.board.part.dims)
      if (!makerEyes.containsValue(d.id)) d,
  ];

  /// 两只已经不一样时没有「一起」,先看左边。
  bool? _sideOf(String dim) =>
      _side[dim] ??
      (widget.board.design.picks.containsKey(makerEyes[dim]) ? false : null);

  bool _isOpen(MakerDim dim) {
    final dims = _dims;
    return widget.board.isOpen(
      dim.id,
      usual: dims.length < 4 || dim == dims.first,
    );
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board, part = board.part;
    final dims = _dims, open = dims.any(_isOpen);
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
              if (dims.length > 1)
                _icon(
                  open ? Icons.unfold_less : Icons.unfold_more,
                  open ? tr('全部收起') : tr('全部展开'),
                  () => board.fold({for (final d in dims) d.id: !open}),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: PageStorageKey('maker.${part.id}'),
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [for (final d in dims) _dim(d)],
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
    String said(Iterable<MakerPick> list) =>
        [for (final p in list) makerLabel(p.zh, p.en)].join(tr('、'));
    // 颜色跟着正在挑的那一件:它还没选颜色就什么都不写。
    final List<MakerPick> shown;
    var text = '';
    if (makerEyes[dim.id] case final other?) {
      final left = eyeOf(picks, dim.id, right: false);
      final right = picks.containsKey(other)
          ? eyeOf(picks, dim.id, right: true)
          : const <MakerPick>[];
      shown = [...left, ...right];
      // 只有右边选了的,左边写个「—」占住位置。
      text = right.isEmpty
          ? said(left)
          : '${left.isEmpty ? '—' : said(left)} / ${said(right)}';
    } else {
      shown = dim.swatch
          ? [?picks[widget.board.keyOf(dim.id)]]
          : [for (final key in wornOf(picks, dim.id)) picks[key]!];
      text = said(shown);
    }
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
              child: text.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (dim.swatch)
                          for (final p in shown)
                            if (makerHex(p.hex) case final color?)
                              Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: MakerDot(
                                  color: color,
                                  low: makerHexLow(p.hex),
                                  size: 10,
                                ),
                              ),
                        Flexible(
                          child: Text(
                            text,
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

  /// 改哪只眼睛;选回「两只一样」时右边的跟左边的走。
  Widget _eyes(MakerDim dim) {
    if (!makerEyes.containsKey(dim.id)) return const SizedBox.shrink();
    final board = widget.board;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SegmentSwitch<bool?>(
        dense: true,
        items: [(null, tr('两只一样')), (false, tr('左边')), (true, tr('右边'))],
        selected: _sideOf(dim.id),
        onChanged: (side) {
          setState(() => _side[dim.id] = side);
          final picks = board.design.picks;
          if (side == null && picks.containsKey(makerEyes[dim.id])) {
            board.pickEye(dim.id, null, eyeOf(picks, dim.id, right: false));
          }
        },
      ),
    );
  }

  Widget _words(MakerDim dim) {
    final board = widget.board, eye = makerEyes.containsKey(dim.id);
    final side = eye ? _sideOf(dim.id) : null;
    // 眼前选着的:一般是一个;瞳孔能叠好几种。
    final on = eye
        ? eyeOf(board.design.picks, dim.id, right: side ?? false)
        : [?board.design.picks[board.keyOf(dim.id)]];
    final all = board.words[dim.words] ?? const <MakerWord>[];
    final groups = {for (final w in all) w.group};
    // 自己配的渐变名字可能和词库里的一样,颜色也要对得上。
    bool has(MakerWord w) =>
        on.any((p) => p.zh == w.zh && (w.hex.length < 8 || p.hex == w.hex));
    final chosen = all.where(has).firstOrNull;
    // 自己写的、Agent 写的。
    var own = chosen == null || makerMix.contains(dim.id)
        ? on.where((p) => all.every((w) => w.zh != p.zh)).firstOrNull
        : null;
    // 自己配的渐变在「渐变」那组里接着调,不放进「自己写」。
    const mix = '渐变';
    final now = on.firstOrNull?.hex ?? '';
    final mixed = chosen == null && groups.contains(mix) && now.length == 15;
    if (mixed) own = null;
    final group =
        _group[dim.id] ??
        (mixed ? mix : chosen?.group) ??
        groups.firstOrNull ??
        '';
    final mixing = group == mix && (_mixing ?? mixed);
    final shown = [
      for (final w in all)
        if (groups.length < 2 || w.group == group) w,
    ];
    void put(MakerPick? value) {
      if (!eye) return board.pick(dim.id, value);
      final rest = [
        for (final p in on)
          if (p != value && p.en != noWord) p,
      ];
      board.pickEye(dim.id, side, [
        if (makerMix.contains(dim.id) && value?.en != noWord) ...rest,
        if (value != null && !on.contains(value)) value,
      ]);
    }

    void tap(MakerWord w) => put((zh: w.zh, en: w.en, hex: w.hex));
    final drawn = makerPictures[dim.id] ?? 0;
    final cards = drawn > 0 && shown.every((w) => all.indexOf(w) < drawn);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _items(dim),
          _place(dim),
          _eyes(dim),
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
                        on: has(w),
                        onTap: () => tap(w),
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
                      ? _swatch(w, has(w), () => tap(w))
                      : _WordChip(
                          label: makerLabel(w.zh, w.en),
                          hint: w.en == noWord ? '' : w.en,
                          on: has(w),
                          onTap: () => tap(w),
                        ),
                if (group == mix)
                  _WordChip(
                    label: tr('自己配'),
                    hint: '',
                    dot: mixed ? makerHex(now) : null,
                    low: mixed ? makerHexLow(now) : null,
                    on: mixed,
                    onTap: () => setState(() => _mixing = !mixing),
                  ),
              ],
            ),
          if (mixing)
            _GradientMaker(
              key: ValueKey('${board.design.id} $side'),
              // 从眼前的颜色改起;纯色的当上面那头。
              hex: now.length == 15
                  ? now
                  : '${now.length == 7 ? now : '#EAB308'}-#F9A8D4',
              onDone: (hex) => board.pickEye(dim.id, side, [
                makerGradient(board.words, hex),
              ]),
            ),
          const SizedBox(height: 6),
          _OwnWord(
            // 选了词库里的就空着;自己写的、Agent 写的留在框里能接着改。
            key: ValueKey(
              '${board.keyOf(dim.id)} $side ${board.design.id} ${board.revision}',
            ),
            value: own == null ? '' : makerLabel(own.zh, own.en),
            dot: makerHex(own?.hex),
            onDone: (text) {
              final mine = text.isEmpty
                  ? null
                  : (
                      zh: text,
                      // 直接写英文的就当英文用,别的等 Agent 补。
                      en: RegExp(r'^[\x20-\x7E]+$').hasMatch(text) ? text : '',
                      hex: '',
                    );
              if (!eye) return board.pick(dim.id, mine);
              board.pickEye(dim.id, side, [
                if (makerMix.contains(dim.id))
                  for (final p in on)
                    if (p != own && p.en != noWord) p,
                ?mine,
              ]);
            },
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
          child: MakerDot(
            color: makerHex(w.hex) ?? Colors.white,
            low: makerHexLow(w.hex),
            size: 20,
          ),
        ),
      ),
    ),
  );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/maker/character_design.dart';
import '../../../data/services/character_store.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/pane_splitter.dart';
import '../../core/theme.dart';
import '../../core/tour_spot.dart';
import '../../core/widgets.dart';
import '../settings/settings_sections.dart';
import '../studio/chat_pane.dart';
import '../studio/right_bar.dart';
import '../studio/studio_view_model.dart';
import 'maker_board.dart';
import 'maker_doll_paint.dart';
import 'maker_figure.dart';
import 'maker_picker.dart';
import 'maker_prompter.dart';
import 'maker_setting.dart';

const _minChatWidth = 420.0, _listWidth = 176.0, _pickerWidth = 312.0;

/// 角色创作工作台(2026-12-23 用户要求,样稿 A 和 B 合起来):左边部位清单和一格格的词,
/// 中间是方块人和提词器,右边和设计 Agent 对话。搭好了请 Agent 写提示词出图、
/// 写设定和背景,再连图存进角色库。
class MakerWorkbench extends StatefulWidget {
  const MakerWorkbench({
    super.key,
    required this.chat,
    required this.config,
    required this.onOpenSettings,
  });

  /// 设计 Agent 那场对话(`chat.maker` 是搭着的角色)。
  final StudioViewModel chat;
  final ConfigService config;
  final VoidCallback onOpenSettings;

  @override
  State<MakerWorkbench> createState() => _MakerWorkbenchState();
}

class _MakerWorkbenchState extends State<MakerWorkbench> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// 对话栏宽多少(拖分割线改,不存盘)。
  double _chatWidth = _minChatWidth;

  MakerBoard get board => widget.chat.maker!;

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _appendInput(String text) {
    final had = _input.text.trimRight();
    final next = had.isEmpty ? text : '$had $text';
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _inputFocus.requestFocus();
  }

  void _report(String? problem) {
    if (problem != null && mounted) showToast(context, problem, warn: true);
  }

  void _ask(String text) => _report(widget.chat.send(text));

  /// 写英文时交给 Agent 照着看的图:小人现在的样子,和用户放的参考图。
  Future<List<Attachment>> _pictures() async => [
    if (board.sendFigure)
      Attachment.image(
        name: makerPicture,
        mime: 'image/png',
        bytes: await dollPicture(board.design),
      ),
    ...board.refs,
  ];

  Future<void> _describe() async {
    final images = await _pictures();
    if (!mounted) return;
    _report(
      widget.chat.send(
        images.isEmpty ? tr('把现在的搭配写成一段英文描述') : tr('照参考图,把现在的搭配写成一段英文描述'),
        attachments: images,
      ),
    );
  }

  /// 还什么都没选时不出图:没有东西可写。
  Future<void> _askShots(List<String> kinds) async {
    if (board.design.picks.isEmpty) return _report(tr('先选几样'));
    if (kinds.length == 1) board.openShot(kinds.single);
    final images = board.nl ? await _pictures() : const <Attachment>[];
    if (mounted) _report(widget.chat.askShots(kinds, images));
  }

  Future<void> _draw(String kind, String prompt) async {
    board
      ..openShot(kind)
      ..show(true);
    final done = await widget.chat.drawShot(kind, prompt);
    if (done.error case final why?) _report(tr('出图失败:{0}', [why]));
  }

  void _setting() {
    if (board.design.picks.isEmpty) return _report(tr('先选几样'));
    final problem = widget.chat.askSetting();
    if (problem == null) board.show(true);
    _report(problem);
  }

  /// 连图存进角色库的「我的」。存过的更新那一张卡,用户在角色库里加的图留着。
  Future<void> _save() async {
    final d = board.design, store = widget.chat.characters;
    if (store == null) return;
    if (d.name.isEmpty) {
      board.show(true);
      return _report(tr('先起个名字'));
    }
    final look = makerTags(d, wear: false);
    if (look.isEmpty) return _report(tr('先选几样长相'));
    final saved = board.saved;
    final mine = store.cards.where((c) => c.id == saved?.card).firstOrNull;
    // 没存过而角色库里有同名的(不分大小写,[CharacterStore.put] 会并进去):先问。
    final same = mine != null
        ? null
        : store.cards
              .where((c) => c.name.trim().toLowerCase() == d.name.toLowerCase())
              .firstOrNull;
    if (same != null &&
        !await confirmDelete(
          context,
          tr('角色库里已经有「{0}」', [d.name]),
          tr('用现在搭的这个换掉它?'),
          action: tr('换掉'),
        )) {
      return;
    }
    if (!mounted) return;
    final card = mine ?? same;
    final fresh = <CharacterShot>[];
    for (final s in board.shots) {
      for (final path in s.images) {
        if (mine != null && saved!.images.contains(path)) continue;
        try {
          fresh.add((
            path: path,
            fresh: (
              bytes: await File(path).readAsBytes(),
              ext: path.split('.').last,
            ),
          ));
        } on FileSystemException {
          // 图被用户删了:别的照存。
        }
      }
    }
    // 小人的样子也存一张,排在最后:出过图的用出的图当封面,没有才轮到它。
    final doll = (bytes: await dollPicture(d, card: true), ext: 'png');
    final done = store.put(
      id: card?.id,
      name: d.name,
      prompt: look,
      clothing: makerTags(d, wear: true),
      intro: [
        d.text('title').trim(),
        d.text('story').trim(),
      ].where((t) => t.isNotEmpty).join('\n'),
      custom: d.nl,
      persona: (
        gender: card?.persona.gender ?? '',
        age: card?.persona.age ?? '',
        original: true,
        personality: d.text('personality'),
        catchphrase: d.text('catchphrase'),
        palette: d.text('palette'),
      ),
      shots: [
        if (card != null)
          for (final p in shotsOf(card))
            if (p != saved?.doll) (path: p, fresh: null),
        ...fresh,
        (path: '', fresh: doll),
      ],
    );
    if (done == null) return _report(tr('没存上'));
    board.markSaved(done.id, shotsOf(done).lastOrNull ?? '');
    if (mounted) showToast(context, tr('已存进角色库'));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true): board.undo,
      const SingleActivator(LogicalKeyboardKey.keyY, control: true): board.redo,
    },
    child: Column(
      children: [
        ListenableBuilder(
          listenable: board,
          builder: (context, _) => _topBar(context),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListenableBuilder(
                        listenable: board,
                        builder: (context, _) => board.showing
                            ? MakerSetting(
                                board: board,
                                onAskShot: (kind) => _askShots([kind]),
                                onRedraw: (kind) =>
                                    _draw(kind, board.shot(kind)!.prompt),
                              )
                            : _bench(),
                      ),
                    ),
                    PaneSplitter(
                      onDrag: (dx) => setState(
                        () => _chatWidth = chatPaneWidth(
                          context,
                          _chatWidth - dx,
                          _minChatWidth,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: chatPaneWidth(context, _chatWidth, _minChatWidth),
                      child: ListenableBuilder(
                        listenable: Listenable.merge([
                          widget.chat,
                          widget.config,
                        ]),
                        builder: (context, _) => TourSpot(
                          'maker.chat',
                          child: ChatPane(
                            vm: widget.chat,
                            config: widget.config,
                            input: _input,
                            inputFocus: _inputFocus,
                            hint: tr('说一句想要的样子'),
                            onQuickAction: _appendInput,
                            onOpenSettings: widget.onOpenSettings,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: RightBar.closedWidth),
                  ],
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: RightBar(
                  vm: widget.chat,
                  runner: widget.chat.comfy,
                  config: widget.config,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// 清单 + 选词 + 方块人和提词器;清单能收起,地方窄时自动收(人身上和两边的名牌每一格都点得到)。
  Widget _bench() => LayoutBuilder(
    builder: (context, box) {
      final side = BorderSide(color: PennaColors.border);
      final fits = box.maxWidth > _listWidth + _pickerWidth + 380;
      final list = board.isOpen('list', usual: true);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fits && list)
            Container(
              width: _listWidth,
              decoration: BoxDecoration(
                color: PennaColors.sidebar,
                border: Border(right: side),
              ),
              child: MakerPartList(board: board),
            ),
          Container(
            width: _pickerWidth.clamp(0, box.maxWidth * 0.5),
            decoration: BoxDecoration(
              color: PennaColors.bg,
              border: Border(right: side),
            ),
            child: TourSpot(
              'maker.picker',
              child: MakerPicker(
                board: board,
                onAsk: _ask,
                onList: fits ? () => board.fold({'list': !list}) : null,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Expanded(
                    flex: 7,
                    child: TourSpot(
                      'maker.figure',
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: MakerFigure(board: board),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    flex: 3,
                    child: TourSpot(
                      'maker.prompter',
                      child: MakerPrompter(board: board, onDescribe: _describe),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _topBar(BuildContext context) => PennaBar(
    color: PennaColors.card,
    leading: [
      Icon(Icons.checkroom_outlined, size: 15, color: PennaColors.primary),
      const SizedBox(width: 6),
      Text(
        tr('角色创作工作台'),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      const SizedBox(width: 14),
      SegmentSwitch(
        items: [(false, tr('搭配')), (true, tr('设定'))],
        selected: board.showing,
        onChanged: board.show,
      ),
      const SizedBox(width: 10),
      for (var i = 0; i < board.designs.length; i++) _tab(context, i),
      IconButton(
        tooltip: tr('新角色'),
        iconSize: 16,
        icon: const Icon(Icons.add),
        onPressed: board.design.isBlank || board.full ? null : board.add,
      ),
    ],
    children: [
      IconButton(
        tooltip: tr('撤销'),
        iconSize: 17,
        icon: const Icon(Icons.undo),
        onPressed: board.canUndo ? board.undo : null,
      ),
      IconButton(
        tooltip: tr('重做'),
        iconSize: 17,
        icon: const Icon(Icons.redo),
        onPressed: board.canRedo ? board.redo : null,
      ),
      _quiet(tr('配全套'), () => _ask(tr('按现在选的,把还空着的格都配好'))),
      _quiet(tr('写设定和背景'), _setting),
      _quiet(tr('存进角色库'), _save),
      const SizedBox(width: 6),
      _drawMenu(context),
    ],
  );

  Widget _quiet(String label, VoidCallback onTap) => PennaButton(
    label: label,
    background: Colors.transparent,
    foreground: PennaColors.slate500,
    onPressed: onTap,
  );

  Widget _tab(BuildContext context, int i) {
    final on = i == board.index;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onSecondaryTapUp: (at) async {
          final picked = await popMenu(context, at.globalPosition, [tr('删除')]);
          if (picked != null && i < board.designs.length) board.remove(i);
        },
        child: PennaButton(
          label: board.nameOf(i),
          background: on ? PennaColors.primaryBg : Colors.transparent,
          foreground: on ? PennaColors.primary : PennaColors.slate500,
          onPressed: () => board.select(i),
        ),
      ),
    );
  }

  /// 「出图」:挑一种,请 Agent 写提示词再出;最下面一项不经过 Agent,照提词器里的直接出。
  Widget _drawMenu(BuildContext context) => PopupMenuButton<String>(
    popUpAnimationStyle: Motion.menu(context),
    tooltip: tr('写好提示词再出图'),
    position: PopupMenuPosition.under,
    onSelected: (kind) {
      if (kind.isNotEmpty) {
        _askShots([kind]);
        return;
      }
      final d = board.design;
      final text = board.nl && d.nl.isNotEmpty ? d.nl : makerTags(d);
      if (text.isEmpty) return _report(tr('先选几样'));
      _draw(makerShots.first, board.fixed(text));
    },
    itemBuilder: (_) => [
      for (final k in makerShots)
        PopupMenuItem(value: k, height: 36, child: Text(tr(k))),
      const PopupMenuDivider(height: 8),
      PopupMenuItem(value: '', height: 36, child: Text(tr('照提词器直接出'))),
    ],
    child: IgnorePointer(
      child: PennaButton(
        label: '${tr('出图')} ▾',
        icon: Icons.brush_outlined,
        background: PennaColors.primary,
        foreground: Colors.white,
        onPressed: () {},
      ),
    ),
  );
}

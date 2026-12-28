import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/layout.dart';
import '../../../core/harness/manga/manga.dart';
import '../../../core/harness/manga/manga_gacha.dart';
import '../../../core/harness/manga/manga_script.dart';
import '../../../core/harness/manga/manga_story_guide.dart';
import '../../../core/harness/manga/manga_styles.dart';
import '../../../data/services/archive_store.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/pane_splitter.dart';
import '../../core/scroll_strip.dart';
import '../../core/theme.dart';
import '../../core/tour_spot.dart';
import '../../core/widgets.dart';
import '../archive/archive_page.dart';
import '../settings/settings_polish_card.dart' show LlmPicker;
import '../settings/settings_sections.dart';
import '../studio/chat_pane.dart';
import '../studio/piercing_button.dart';
import '../studio/right_bar.dart';
import '../studio/studio_view_model.dart';
import 'manga_board.dart';
import 'manga_canvas.dart';
import 'manga_inspector.dart';
import 'manga_story_library.dart';
import 'manga_story_view.dart';

part 'manga_gacha_bar.dart';
part 'manga_series_strip.dart';
part 'manga_top_bar.dart';

const _inspectorWidth = 320.0;

/// 对话栏最窄多宽(拖分割线能拉宽)。
const _minChatWidth = 420.0;

/// 请区域控制的 Agent 排一页的话和那一页的人偶参考图。
typedef MangaAsk = ({String request, Attachment? image});

/// 交给区域控制:整个系列每页换成的布局、先看第几页、系列名、
/// 请那边 Agent 排的几页(一页一条,按先后排进那边的对话)。放不上或发不出返回原因。
typedef MangaToLayout = String? Function(
  List<Layout> pages,
  int open,
  String name,
  List<MangaAsk> asks,
);

/// 交给工作台:请工作台 Agent 把整页写成一张多格漫画的话、人偶参考图。发不出返回原因。
typedef MangaToStudio = String? Function(String brief, Attachment? image);

/// 漫画分镜工作台:左边设定和本格,中间一个个系列、一页页的分格(抽卡在下面),
/// 右边和分镜 Agent 对话。定好的一页交给区域控制工作台(带格子的布局)或主工作台
/// (逐格写提示词)出图,交过去就请那边的 Agent 接着写。
class MangaWorkbench extends StatefulWidget {
  const MangaWorkbench({
    super.key,
    required this.board,
    required this.chat,
    required this.config,
    required this.archive,
    required this.onToLayout,
    required this.onToStudio,
    required this.onOpenSettings,
  });

  final MangaBoard board;

  /// 分镜 Agent 那场对话(`chat.manga` 就是 [board])。
  final StudioViewModel chat;
  final ConfigService config;

  /// 「保存」存进它的「漫画」分区。
  final ArchiveStore archive;
  final MangaToLayout onToLayout;
  final MangaToStudio onToStudio;
  final VoidCallback onOpenSettings;

  @override
  State<MangaWorkbench> createState() => _MangaWorkbenchState();
}

class _MangaWorkbenchState extends State<MangaWorkbench> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// 上次点「让 Agent 改」写在输入框开头的话。
  String _opening = '';

  /// 对话栏宽多少(拖分割线改,不存盘)。
  double _chatWidth = _minChatWidth;

  MangaBoard get board => widget.board;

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

  /// 故事里点「让 Agent 改」:输入框开头写上改哪里,光标停在后面;
  /// 换了一处就换掉开头,已经打的字留着。
  void _talk(String opening) {
    final had = _input.text;
    final typed = had.startsWith(_opening)
        ? had.substring(_opening.length)
        : had;
    _opening = opening;
    final next = '$opening$typed';
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _inputFocus.requestFocus();
  }

  /// 故事里输入框空着时的提示:现在说的话改的是哪里。
  String? get _talkHint {
    if (!widget.config.config.mangaStory || !board.storyMode) return null;
    final step = board.storyView;
    if (step == 0) return null;
    return tr('想怎么改{0}?直接说', [
      board.storySpot ?? tr('「{0}」', [mangaStepName(step)]),
    ]);
  }

  String get _pageName => mangaPageName(board.project, board.pageIndex);

  /// 第 [at] 页(默认眼前这页)的人偶参考图(给 Agent 看站位和镜头);画不出来是 null。
  Future<Attachment?> _reference([int? at]) async {
    final p = board.project, i = at ?? board.pageIndex;
    final bytes = await mangaPng(
      p.pages[i],
      characters: p.characters,
      dpi: 150,
    );
    return bytes == null
        ? null
        : Attachment.image(
            name: '${mangaPageName(p, i)}.png',
            mime: 'image/png',
            bytes: bytes,
          );
  }

  void _report(String? problem) {
    if (problem != null && mounted) showToast(context, problem, warn: true);
  }

  /// 交给区域控制。[generate] 不为空时是出图(2026-12-09 用户要求,同区域控制的系列出图、
  /// 右键出图):这几页一页一条请那边的 Agent 排好就出图;否则只请它排眼前这页。
  Future<void> _toLayout({List<int>? generate}) async {
    final p = board.project, at = board.pageIndex;
    final step = widget.config.config.layoutSnap;
    final layouts = [
      for (var i = 0; i < p.pages.length; i++) mangaToLayout(p, i, step: step),
    ];
    final which = generate ?? [at];
    final asks = <MangaAsk>[];
    for (final i in which) {
      final image = await _reference(i);
      asks.add((
        request: mangaLayoutRequest(
          p,
          i,
          image: image != null,
          generate: generate != null,
        ),
        image: image,
      ));
    }
    if (!mounted) return;
    _report(
      widget.onToLayout(
        layouts,
        which.first,
        p.title.isEmpty ? _pageName : p.title,
        asks,
      ),
    );
  }

  Future<void> _toStudio() async {
    final p = board.project, at = board.pageIndex;
    final image = await _reference();
    if (!mounted) return;
    _report(widget.onToStudio(mangaBrief(p, at, image: image != null), image));
  }

  Future<void> _export() async {
    final at = await getSaveLocation(
      suggestedName: '$_pageName.png',
      acceptedTypeGroups: [
        XTypeGroup(label: 'PNG', extensions: ['png']),
      ],
    );
    if (at == null) return;
    final bytes = await mangaPng(
      board.page,
      characters: board.project.characters,
      figures: board.showFigures,
    );
    if (!mounted) return;
    if (bytes == null) return showToast(context, tr('导出失败'), warn: true);
    try {
      await File(at.path).writeAsBytes(bytes, flush: true);
      if (mounted) showToast(context, tr('已导出'));
    } on FileSystemException catch (e) {
      if (mounted) {
        showToast(context, tr('导出失败:{0}', [e.message]), warn: true);
      }
    }
  }

  /// 把眼前这个系列(整部作品)存进档案库的「漫画」分区,第一页的人偶图做预览图。
  Future<void> _save() async {
    final p = board.project;
    final archive = widget.archive;
    final id = await saveToArchive(
      context,
      archive,
      text: jsonEncode(p.toJson()),
      title: p.title,
      kind: archiveManga,
    );
    if (id == null) return;
    if (mounted) showToast(context, tr('已存进档案库'));
    final png = await mangaPng(
      p.pages.first,
      characters: p.characters,
      dpi: 100,
    );
    if (png == null) return;
    final webp = await toPreviewWebP(png);
    if (webp != null) archive.setImage(id, webp);
  }

  /// 把眼前的大故事(连设定、角色、流程,不带分镜)存进故事库:档案库的「故事」分区。
  Future<void> _saveStory() async {
    final p = board.storyOnly;
    final id = await saveToArchive(
      context,
      widget.archive,
      text: jsonEncode(p.toJson()),
      title: p.title,
      kind: archiveStory,
    );
    if (id != null && mounted) showToast(context, tr('已存进故事库'));
  }

  /// 写故事用的模型和穿甲弹:开始页在「润色」旁边,之后在顶栏,每一步都能换。
  Widget _storyTools() {
    final service = widget.config, cfg = service.config;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: LlmPicker(
            label: tr('模型'),
            quiet: true,
            config: cfg,
            llmId: cfg.storyLlmId,
            model: cfg.storyModel,
            onPick: (id, model) => service.update(
              service.config.copyWith(
                storyLlmId: () => id,
                storyModel: () => model,
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        PiercingChip(config: service),
      ],
    );
  }

  /// 「故事」模式:系列条照旧在上面,下面整块是四步写故事。
  Widget _story() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SeriesStrip(
        board: board,
        quiet: true,
        onGenerate: (pages) => _toLayout(generate: pages),
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: widget.chat,
          builder: (context, _) => MangaStoryView(
            board: board,
            archive: widget.archive,
            characters: widget.chat.characters,
            busy: widget.chat.isStreaming,
            onAsk: (text) => widget.chat.send(text),
            onTalk: _talk,
            onPolish: (text, prompt) =>
                widget.chat.polishInput(text, prompt: prompt),
            onSave: _saveStory,
            tools: _storyTools(),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(color: PennaColors.border);
    final chatWidth = chatPaneWidth(context, _chatWidth, _minChatWidth);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
            board.undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true):
            board.redo,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): board.redo,
      },
      child: Column(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([board, widget.config]),
            builder: (context, _) => _TopBar(
              board: board,
              story: widget.config.config.mangaStory,
              onSave: _save,
              onExport: _export,
              onToLayout: _toLayout,
              onToStudio: _toStudio,
              onGenerate: (pages) => _toLayout(generate: pages),
              onSaveStory: _saveStory,
              tools: _storyTools(),
              onLibrary: () => showStoryLibrary(context, board, widget.archive),
            ),
          ),
          Expanded(
            child: paneStack(
              minWidth:
                  _inspectorWidth +
                  300 +
                  PaneSplitter.width +
                  chatWidth +
                  RightBar.closedWidth,
              children: [
                Positioned.fill(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ListenableBuilder(
                          listenable: Listenable.merge([board, widget.config]),
                          builder: (context, _) =>
                              widget.config.config.mangaStory && board.storyMode
                              ? _story()
                              : Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Container(
                                      width: _inspectorWidth,
                                      decoration: BoxDecoration(
                                        color: PennaColors.bg,
                                        border: Border(right: side),
                                      ),
                                      child: TourSpot(
                                        'manga.inspector',
                                        child: MangaInspector(board: board),
                                      ),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            child: TourSpot(
                                              'manga.canvas',
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  _SeriesStrip(
                                                    board: board,
                                                    onGenerate: (pages) =>
                                                        _toLayout(
                                                          generate: pages,
                                                        ),
                                                  ),
                                                  Expanded(
                                                    child: MangaCanvas(
                                                      board: board,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          TourSpot(
                                            'manga.gacha',
                                            child: _GachaBar(board: board),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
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
                        width: chatWidth,
                        child: ListenableBuilder(
                          listenable: Listenable.merge([
                            widget.chat,
                            widget.config,
                            // 「故事」里能用另一个模型,顶栏跟着换。
                            board,
                          ]),
                          builder: (context, _) => TourSpot(
                            'manga.chat',
                            child: ChatPane(
                              vm: widget.chat,
                              config: widget.config,
                              input: _input,
                              inputFocus: _inputFocus,
                              hint: _talkHint,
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
                // 右边的侧栏:ComfyUI 和别的工作台共用;历史对话是分镜这场的。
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
  }
}

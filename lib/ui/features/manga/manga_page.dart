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
import '../settings/settings_sections.dart';
import '../studio/chat_pane.dart';
import '../studio/right_bar.dart';
import '../studio/studio_view_model.dart';
import 'manga_board.dart';
import 'manga_canvas.dart';
import 'manga_inspector.dart';
import 'manga_story_view.dart';

part 'manga_gacha_bar.dart';
part 'manga_series_strip.dart';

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

  /// 「故事」模式:系列条照旧在上面,下面整块是三步写故事。
  Widget _story() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SeriesStrip(
        board: board,
        onGenerate: (pages) => _toLayout(generate: pages),
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: widget.chat,
          builder: (context, _) => MangaStoryView(
            board: board,
            busy: widget.chat.isStreaming,
            onAsk: (text) => widget.chat.send(text),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(color: PennaColors.border);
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
            ),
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
                        width: chatPaneWidth(
                          context,
                          _chatWidth,
                          _minChatWidth,
                        ),
                        child: ListenableBuilder(
                          listenable: Listenable.merge([
                            widget.chat,
                            widget.config,
                          ]),
                          builder: (context, _) => TourSpot(
                            'manga.chat',
                            child: ChatPane(
                              vm: widget.chat,
                              config: widget.config,
                              input: _input,
                              inputFocus: _inputFocus,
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

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.board,
    required this.story,
    required this.onSave,
    required this.onExport,
    required this.onToLayout,
    required this.onToStudio,
    required this.onGenerate,
  });

  final MangaBoard board;

  /// 「创意生成」开着:标题旁有「故事 / 分镜」切换。
  final bool story;
  final VoidCallback onSave, onExport, onToLayout, onToStudio;

  /// 这几页交给区域控制排好就出图。
  final void Function(List<int> pages) onGenerate;

  @override
  Widget build(BuildContext context) {
    final page = board.page;
    final paper = mangaPapers.entries
        .where(
          (e) =>
              mmToUm(e.value.$1) == page.width &&
              mmToUm(e.value.$2) == page.height,
        )
        .firstOrNull
        ?.key;
    return PennaBar(
      color: PennaColors.card,
      leading: [
        Icon(Icons.auto_stories_outlined, size: 15, color: PennaColors.primary),
        const SizedBox(width: 6),
        Text(
          tr('漫画分镜工作台'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        if (story) ...[
          const SizedBox(width: 14),
          PennaChip(
            label: tr('故事'),
            selected: board.storyMode,
            onTap: () => board.setStoryMode(true),
          ),
          const SizedBox(width: 4),
          PennaChip(
            label: tr('分镜'),
            selected: !board.storyMode,
            onTap: () => board.setStoryMode(false),
          ),
        ],
        const SizedBox(width: 14),
        PopupMenuButton<String>(
          popUpAnimationStyle: Motion.menu(context),
          tooltip: tr('纸张'),
          position: PopupMenuPosition.under,
          onSelected: (k) {
            if (k.isEmpty) return board.setDefaultPaper();
            final (w, h) = mangaPapers[k]!;
            board.setPaper(mmToUm(w), mmToUm(h));
          },
          itemBuilder: (_) => [
            for (final MapEntry(key: k, value: (w, h)) in mangaPapers.entries)
              CheckedPopupMenuItem(
                value: k,
                checked: k == paper,
                height: 34,
                child: Text(
                  '$k  $w×$h mm'
                  '${board.defaultPaper == (width: mmToUm(w), height: mmToUm(h)) ? ' · ${tr('默认')}' : ''}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: '',
              height: 34,
              enabled:
                  board.defaultPaper !=
                  (width: page.width, height: page.height),
              child: Text(tr('设为新页默认'), style: const TextStyle(fontSize: 12.5)),
            ),
          ],
          child: PennaChip(
            label: paper ?? '${page.width ~/ 1000}×${page.height ~/ 1000} mm',
            selected: false,
            onTap: null,
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: tr('阅读方向'),
          child: PennaChip(
            label: page.rtl ? tr('日式 · 从右往左') : tr('从左往右'),
            selected: false,
            onTap: () => board.setRtl(!page.rtl),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: tr('格里画人偶草图;关掉只写字'),
          child: PennaChip(
            label: tr('人偶'),
            selected: board.showFigures,
            onTap: () => board.setView(figures: !board.showFigures),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: tr('按阅读顺序连起各格'),
          child: PennaChip(
            label: tr('动线'),
            selected: board.showFlow,
            onTap: () => board.setView(flow: !board.showFlow),
          ),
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
        IconButton(
          tooltip: tr('导出 PNG'),
          iconSize: 17,
          icon: const Icon(Icons.image_outlined),
          onPressed: onExport,
        ),
        const SizedBox(width: 4),
        PennaButton(
          label: tr('保存'),
          icon: Icons.save_outlined,
          tooltip: tr('整部作品存进档案库'),
          borderColor: PennaColors.border,
          onPressed: onSave,
        ),
        const SizedBox(width: 6),
        PennaButton(
          label: tr('交给区域控制'),
          icon: Icons.crop_free,
          tooltip: tr('整页一张图:摆好格框交给区域控制的 Agent 写完'),
          borderColor: PennaColors.border,
          onPressed: onToLayout,
        ),
        const SizedBox(width: 6),
        PennaButton(
          label: tr('交给工作台'),
          icon: Icons.space_dashboard_outlined,
          tooltip: tr('整页一张多格漫画:让工作台的 Agent 写提示词'),
          borderColor: PennaColors.border,
          onPressed: onToStudio,
        ),
        // 同工作台、区域控制的那一排:每页先交给区域控制的 Agent 排成布局,排好就出图。
        if (board.project.pages.length > 1) ...[
          const SizedBox(width: 6),
          PennaButton(
            label: tr('系列出图'),
            icon: Icons.burst_mode_outlined,
            tooltip: tr('每页交给区域控制排好后出图'),
            borderColor: PennaColors.primaryBorder,
            foreground: PennaColors.primary,
            onPressed: () => onGenerate([
              for (var i = 0; i < board.project.pages.length; i++) i,
            ]),
          ),
        ],
        const SizedBox(width: 6),
        PennaButton(
          label: tr('出图'),
          icon: Icons.brush_outlined,
          tooltip: tr('交给区域控制排好后出图'),
          background: PennaColors.primary,
          foreground: Colors.white,
          onPressed: () => onGenerate([board.pageIndex]),
        ),
      ],
    );
  }
}

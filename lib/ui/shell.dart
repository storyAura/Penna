import 'package:flutter/material.dart';

import '../core/harness/attachment.dart';
import '../core/harness/layout.dart';
import '../data/services/archive_store.dart';
import '../data/services/character_store.dart';
import '../data/services/config_service.dart';
import '../data/services/notebook_store.dart';
import '../data/services/soul_store.dart';
import '../data/services/skill_store.dart';
import 'core/theme.dart';
import 'core/version.dart';
import 'core/llm_log_view.dart';
import 'core/widgets.dart';
import 'features/archive/archive_page.dart';
import 'features/characters/characters_page.dart';
import 'features/layout/layout_board.dart';
import 'features/layout/layout_page.dart';
import 'features/local/local_model.dart';
import 'features/local/local_page.dart';
import 'features/maker/maker_board.dart';
import 'features/maker/maker_page.dart';
import 'features/manga/manga_board.dart';
import 'features/manga/manga_page.dart';
import 'features/notebook/notebook_page.dart';
import 'features/plugins/plugin_api.dart' show activePlugins;
import 'features/plugins/plugin_pair.dart';
import 'features/poses/pose_library.dart';
import 'features/poses/poses_page.dart';
import 'features/flow/flow_editor_page.dart';
import 'features/settings/settings_page.dart';
import 'features/stats/stats_page.dart';
import 'features/studio/side_chat.dart';
import 'features/studio/studio_page.dart';
import 'features/studio/studio_view_model.dart';
import 'features/update/update_flow.dart';
import '../l10n/l10n.dart';
import 'core/motion.dart';
import 'core/nav_pages.dart';
import 'core/tour_spot.dart';
import 'features/tour/tour_overlay.dart';

export 'core/version.dart';

const _studio = 0,
    _archivePage = 1,
    _settings = 2,
    _charactersPage = 3,
    _localPage = 4,
    _layoutPage = 5,
    _notebookPage = 6,
    _posesPage = 7,
    _mangaPage = 8,
    _flowPage = 9,
    _makerPage = 10,
    _statsPage = 11;

/// 图标栏上的页 id → 在 [Stack] 里排第几。
const _pageOf = {
  'studio': _studio,
  'archive': _archivePage,
  'characters': _charactersPage,
  'local': _localPage,
  'layout': _layoutPage,
  'notebook': _notebookPage,
  'poses': _posesPage,
  'manga': _mangaPage,
  'flow': _flowPage,
  'maker': _makerPage,
  'stats': _statsPage,
};

/// 应用外壳:最左图标栏(`navPages`),右边在各页之间切换。
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.vm,
    required this.config,
    required this.skills,
    this.layoutChat,
    this.mangaChat,
    this.makerChat,
    this.archive,
    this.notebooks,
    this.local,
    this.poses,
    this.checkUpdates = false,
    this.showTutorial = false,
  });

  /// 一打开就走一遍新手教程(新装第一次启动)。
  final bool showTutorial;

  /// 姿势图库;不给就用一个只在内存里、装不上的(测试用)。
  final PoseLibrary? poses;

  /// 记事本;不给就用一个只在内存里的(测试用)。
  final NotebookStore? notebooks;

  /// 布局页右边那场对话;不给就用一个只在内存里的(测试用)。
  final StudioViewModel? layoutChat;

  /// 漫画分镜那场对话(`manga` 是分镜作品);不给就用一个只在内存里的(测试用)。
  final StudioViewModel? mangaChat;

  /// 角色创作那场对话(`maker` 是搭着的角色);不给就用一个只在内存里的(测试用)。
  final StudioViewModel? makerChat;

  final StudioViewModel vm;
  final ConfigService config;
  final SkillStore skills;

  /// 档案库;不给就用一个只在内存里的(测试用)。
  final ArchiveStore? archive;

  /// 本地反推;不给就用一个只在内存里、不能下载的(测试用)。
  final LocalModel? local;

  /// 打开时悄悄检查一次更新,有新版本才弹窗(正式版才开,测试里不联网)。
  final bool checkUpdates;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  @override
  void initState() {
    super.initState();
    // 测试里没在 main() 接上:Agent 用的就是这一页上的本地反推。
    widget.vm.local ??= _local;
    widget.vm.comfy.openEditor = () => _go(_flowPage);
    openNavPage = (id) => _go(_pageOf[id]!);
    widget.vm.poses ??= _poses;
    widget.vm.archive ??= _archive;
    widget.vm.notebooks ??= _notebooks;
    widget.vm.soul ??= SoulStore();
    _layoutChat.soul ??= widget.vm.soul;
    _mangaChat.soul ??= widget.vm.soul;
    _makerChat.soul ??= widget.vm.soul;
    _layoutChat.local ??= _local;
    _layoutChat.poses ??= _poses;
    _mangaChat.local ??= _local;
    _mangaChat.poses ??= _poses;
    _makerChat.local ??= _local;
    _makerChat.poses ??= _poses;
    widget.vm.layoutAgent ??= _layoutChat;
    widget.vm.side ??= SideChat(widget.vm);
    _layoutChat.side ??= SideChat(_layoutChat);
    _mangaChat.side ??= SideChat(_mangaChat);
    _makerChat.side ??= SideChat(_makerChat);
    // SillyTavern 扩展这类来配对时在这里问用户。
    activePlugins?.askPair = (origin, name) =>
        askPairDialog(context, origin, name);
    if (widget.checkUpdates) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => checkForUpdate(
          context,
          quiet: true,
          channel: widget.vm.config.config.updateChannel,
        ),
      );
    }
  }

  /// 眼前是哪一页。切页只告诉各页的外框([_pane]),页面本身不跟着重画。
  final _page = ValueNotifier(_studio);

  /// 教程开着;关掉时回到开始前那一页。
  late bool _touring = widget.showTutorial;
  int _tourFrom = _studio;

  void _startTour() => setState(() {
    _tourFrom = _page.value;
    _touring = true;
  });

  void _endTour() {
    setState(() {
      _touring = false;
    });
    _go(_tourFrom);
    final cfg = widget.config.config;
    if (!cfg.tutorialSeen) {
      widget.config.update(cfg.copyWith(tutorialSeen: true));
    }
  }

  late final _archive = widget.archive ?? ArchiveStore();
  late final _notebooks = widget.notebooks ?? NotebookStore();
  late final _poses = widget.poses ?? PoseLibrary();
  // 角色库跟着工作台走:Agent 存进去的和这一页上看到的是同一份。
  late final _characters = widget.vm.characters ?? CharacterStore();
  // 布局画板同样跟着工作台走:Agent 写的布局放到这一页上。
  late final _layout =
      widget.vm.layout ??
      LayoutBoard(
        quality: () => widget.config.config.layoutQuality,
        ratio: () => widget.config.config.layoutRatio,
      );
  late final _layoutChat =
      widget.layoutChat ??
      StudioViewModel(
        config: widget.config,
        streamChat: widget.vm.streamChat,
        skills: widget.skills,
        characters: _characters,
        characterDict: widget.vm.characterDict,
        layout: _layout,
        layoutOnly: true,
        comfy: widget.vm.comfy,
      );

  late final _mangaChat =
      widget.mangaChat ??
      StudioViewModel(
        config: widget.config,
        streamChat: widget.vm.streamChat,
        skills: widget.skills,
        characters: _characters,
        characterDict: widget.vm.characterDict,
        manga: MangaBoard(),
        comfy: widget.vm.comfy,
      );

  late final _makerChat =
      widget.makerChat ??
      StudioViewModel(
        config: widget.config,
        streamChat: widget.vm.streamChat,
        skills: widget.skills,
        characters: _characters,
        characterDict: widget.vm.characterDict,
        maker: MakerBoard(),
        comfy: widget.vm.comfy,
      );

  /// 别的页面要交给 Agent 的话:工作台收到后填进聊天输入框。
  final _toChat = ValueNotifier<ChatHandoff?>(null);

  late final _local =
      widget.local ?? LocalModel(streamChat: widget.vm.streamChat);

  void _go(int page) => _page.value = page;

  /// 漫画分镜交过来的一个系列:在区域控制另起一个系列、一页一张放上去,换到 [open] 那页,
  /// 再请那边的 Agent 照分镜写完那一页(附人偶参考图)。
  String? _mangaToLayout(
    List<Layout> pages,
    int open,
    String name,
    List<MangaAsk> asks,
  ) {
    final problem = _layoutChat.receiveLayouts(pages, name: name, open: open);
    if (problem != null) return problem;
    _go(_layoutPage);
    // 几页时一页一条:第一条马上发,其余排在那边的对话里,一条说完接着发下一条。
    for (final a in asks) {
      final failed = _layoutChat.send(a.request, attachments: [?a.image]);
      if (failed != null) return failed;
    }
    return null;
  }

  /// 漫画分镜交给工作台:请工作台的 Agent 逐格写提示词。发不出时把话和图
  /// 留在输入框里,用户接好模型再发。
  String? _mangaToStudio(String brief, Attachment? image) {
    _go(_studio);
    final problem = widget.vm.send(brief, attachments: [?image]);
    if (problem != null) _toChat.value = (text: brief, image: image);
    return problem;
  }

  @override
  void dispose() {
    _page.dispose();
    _toChat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          _body(),
          if (_touring)
            TourOverlay(
              onPage: (id) => _go(id == 'settings' ? _settings : _pageOf[id]!),
              onClose: _endTour,
            ),
        ],
      ),
    );
  }

  /// 一页:切页时只换外框的样子(淡入淡出、能不能点),[child] 照旧用原来那个,不重建。
  /// 以前切一次页会把十二页全部重建一遍(做法来自 PR #21)。
  Widget _pane(int id, Widget child) => ValueListenableBuilder(
    valueListenable: _page,
    builder: (_, page, child) => _Page(active: page == id, child: child!),
    child: child,
  );

  /// 设置没存上时顶上那条的「重试」:把眼前的设置再存一次。
  Future<void> _retrySave() async {
    final config = widget.config..update(widget.config.config);
    await config.flushed();
    if (!mounted) return;
    final failed = config.saveFailed;
    showToast(context, failed ? config.lastError! : tr('已保存'), warn: failed);
  }

  Widget _body() {
    return ListenableBuilder(
      listenable: widget.config,
      builder: (context, _) => Column(
        children: [
          if (widget.config.lastError != null)
            _ErrorBanner(
              message: widget.config.lastError!,
              onRetry: widget.config.saveFailed ? _retrySave : null,
            ),
          Expanded(
            child: Row(
              children: [
                TourSpot(
                  'nav',
                  child: ValueListenableBuilder(
                    valueListenable: _page,
                    builder: (_, page, _) => _NavRail(
                      page: page,
                      order: widget.config.config.navOrder,
                      onSelect: _go,
                    ),
                  ),
                ),
                Expanded(
                  // 几页都一直留着,切去设置时工作台的输入和滚动位置不丢。
                  child: Stack(
                    children: [
                      _pane(
                        _studio,
                        StudioPage(
                          touring: _touring,
                          vm: widget.vm,
                          config: widget.config,
                          archive: _archive,
                          onOpenSettings: () => _go(_settings),
                          onOpenLayout: () => _go(_layoutPage),
                          inbox: _toChat,
                        ),
                      ),
                      // 切走时要停掉内嵌网页,页面自己也得知道眼前是不是它。
                      ValueListenableBuilder(
                        valueListenable: _page,
                        builder: (_, page, _) => _Page(
                          active: page == _flowPage,
                          child: FlowEditorPage(
                            active: page == _flowPage,
                            runner: widget.vm.comfy,
                            prompt: () => widget.vm.comfyPrompt,
                          ),
                        ),
                      ),
                      _pane(_statsPage, const StatsPage()),
                      _pane(
                        _archivePage,
                        ArchivePage(
                          archive: _archive,
                          vm: widget.vm,
                          board: _layout,
                          onOpenStudio: () => _go(_studio),
                          onOpenLayout: () => _go(_layoutPage),
                          onOpenManga: (project, {required story}) {
                            final manga = _mangaChat.manga!;
                            if (story && !widget.config.config.mangaStory) {
                              return tr('先在「设置 → 实验性功能」里打开「创意生成」');
                            }
                            final problem = story
                                ? manga.openStory(project)
                                : manga.addSeries(project);
                            if (problem == null) _go(_mangaPage);
                            return problem;
                          },
                        ),
                      ),
                      _pane(
                        _charactersPage,
                        CharactersPage(
                          store: _characters,
                          dict: widget.vm.characterDict,
                          config: widget.vm.config,
                          describe: widget.vm.describeCharacterArt,
                          assist: widget.vm.assistCharacter,
                          draw: (prompt) => widget.vm.comfy
                              .generate(prompt)
                              .then(
                                (r) => (
                                  paths: [for (final i in r.images) i.path],
                                  error: r.error,
                                ),
                              ),
                        ),
                      ),
                      _pane(
                        _localPage,
                        LocalPage(
                          model: _local,
                          config: widget.config,
                          vm: widget.vm,
                          onOpenStudio: () => _go(_studio),
                          onSendToAgent: (text) {
                            _go(_studio);
                            _toChat.value = (text: text, image: null);
                          },
                        ),
                      ),
                      _pane(
                        _posesPage,
                        PosesPage(
                          library: _poses,
                          onSend: (image, text) {
                            _go(_studio);
                            _toChat.value = (text: text, image: image);
                          },
                        ),
                      ),
                      _pane(
                        _layoutPage,
                        LayoutPage(
                          board: _layout,
                          vm: widget.vm,
                          chat: _layoutChat,
                          archive: _archive,
                          config: widget.config,
                          onOpenStudio: () => _go(_studio),
                          onOpenSettings: () => _go(_settings),
                        ),
                      ),
                      _pane(
                        _mangaPage,
                        MangaWorkbench(
                          board: _mangaChat.manga!,
                          chat: _mangaChat,
                          config: widget.config,
                          onOpenSettings: () => _go(_settings),
                          archive: _archive,
                          onToLayout: _mangaToLayout,
                          onToStudio: _mangaToStudio,
                        ),
                      ),
                      _pane(
                        _makerPage,
                        MakerWorkbench(
                          chat: _makerChat,
                          config: widget.config,
                          onOpenSettings: () => _go(_settings),
                        ),
                      ),
                      _pane(_notebookPage, NotebookPage(store: _notebooks)),
                      _pane(
                        _settings,
                        SettingsPage(
                          service: widget.config,
                          skills: widget.skills,
                          local: _local,
                          comfy: widget.vm.comfy,
                          soul: widget.vm.soul!,
                          onTutorial: _startTour,
                        ),
                      ),
                      Positioned(
                        right: 8,
                        bottom: 3,
                        child: IgnorePointer(
                          child: Text(
                            'v$appVersion',
                            style: TextStyle(
                              fontSize: 10,
                              color: PennaColors.slate400,
                            ),
                          ),
                        ),
                      ),
                    ],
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

/// 一页内容:切入时淡入并轻轻弹上来,切出后不可见也不响应点击。
class _Page extends StatelessWidget {
  const _Page({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: Motion.of(context, Motion.base),
            child: AnimatedSlide(
              offset: active ? Offset.zero : const Offset(0, 0.02),
              duration: Motion.of(context, Motion.sheet),
              curve: Curves.easeOutBack,
              child: TickerMode(enabled: active, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: PennaColors.diffDel,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              contextMenuBuilder: pennaTextMenu,
              message,
              style: TextStyle(fontSize: 12, color: PennaColors.diffDelText),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 12),
            PennaButton(label: tr('重试'), onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}

class _NavRail extends StatelessWidget {
  const _NavRail({
    required this.page,
    required this.order,
    required this.onSelect,
  });

  final int page;

  /// 用户在「设置 → 软件设置」里排的顺序。
  final List<String> order;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final pages = orderedNav(order);
    return Container(
      width: 48,
      // 顶部留白让第一个按钮和右边 PennaBar 那一行垂直居中对齐。
      padding: const EdgeInsets.only(top: 1, bottom: 12),
      decoration: BoxDecoration(
        color: PennaColors.sidebar,
        border: Border(right: BorderSide(color: PennaColors.border)),
      ),
      child: Column(
        children: [
          for (final (i, p) in pages.indexed) ...[
            if (i > 0)
              // 换了一组功能时画一道短线,同组的只留间距。
              pages[i - 1].group == p.group
                  ? const SizedBox(height: 6)
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: SizedBox(
                        width: 20,
                        child: Divider(height: 1, color: PennaColors.border),
                      ),
                    ),
            TourSpot(
              'nav.${p.id}',
              child: _RailButton(
                icon: p.icon,
                tooltip: navName(p.id),
                selected: page == _pageOf[p.id],
                onTap: () => onSelect(_pageOf[p.id]!),
              ),
            ),
          ],
          const Spacer(),
          // 模型日志:自动换接口、出错、截断、停止都记在这里。
          TourSpot(
            'nav.log',
            child: LlmLogButton(
              button: (onTap) => _RailButton(
                icon: Icons.receipt_long_outlined,
                tooltip: tr('模型日志'),
                selected: false,
                onTap: onTap,
              ),
            ),
          ),
          const SizedBox(height: 6),
          _RailButton(
            icon: Icons.settings_outlined,
            tooltip: tr('设置'),
            selected: page == _settings,
            onTap: () => onSelect(_settings),
          ),
        ],
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Bouncy(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.base),
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? PennaColors.card : PennaColors.sidebar,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? PennaColors.border : PennaColors.sidebar,
                ),
              ),
              child: Icon(
                icon,
                size: 19,
                color: selected ? PennaColors.primary : PennaColors.slate500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

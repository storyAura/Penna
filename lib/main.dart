import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/harness/comfyui.dart' show nodeSupports;
import 'core/harness/characters/character_dict.dart';
import 'core/harness/maker/character_design.dart';
import 'core/harness/llm_log.dart';
import 'core/harness/local/model_scan.dart';
import 'core/harness/mcp/mcp_hub.dart';
import 'core/harness/plugins/plugin_agent_set.dart';
import 'core/harness/plugins/plugin_host.dart';
import 'core/harness/providers/llm_router.dart';
import 'core/harness/tags/tag_dictionary.dart';
import 'core/harness/tags/tag_search.dart';
import 'core/harness/update/updater.dart';
import 'data/models/app_config.dart';
import 'data/services/app_paths.dart';
import 'data/services/archive_store.dart';
import 'data/services/notebook_store.dart';
import 'data/services/soul_store.dart';
import 'data/services/character_store.dart';
import 'data/services/comfy_images.dart' show savedImageTimes;
import 'data/services/config_service.dart';
import 'data/services/example_characters.dart';
import 'data/services/error_log.dart';
import 'data/services/skill_store.dart';
import 'data/services/usage_store.dart';
import 'ui/core/look_switcher.dart';
import 'ui/core/theme.dart';
import 'core/harness/maker/maker_parts.dart';
import 'ui/features/maker/maker_board.dart';
import 'ui/features/manga/manga_board.dart';
import 'ui/features/local/local_model.dart';
import 'ui/features/plugins/plugin_api.dart';
import 'ui/features/poses/pose_library.dart';
import 'ui/features/layout/layout_board.dart';
import 'ui/features/studio/studio_view_model.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 藏掉系统标题栏,换成 PennaApp 里自己画的那条(能放 logo 和字标图片)。
  await windowManager.ensureInitialized();
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
  // 所有用户数据都放在「文档\Penna」下,方便找到和备份。
  // 设了环境变量 PENNA_HOME 就改用它指的文件夹(便携使用,或不碰真实数据地试用)。
  final sep = Platform.pathSeparator;
  final override = Platform.environment['PENNA_HOME']?.trim() ?? '';
  final home = override.isNotEmpty
      ? Directory(override)
      : Directory(
          '${(await getApplicationDocumentsDirectory()).path}${sep}Penna',
        );
  pennaHome = home;
  final config = ConfigService(
    dir: home,
    legacyFile: override.isEmpty ? ConfigService.defaultLegacyFile() : null,
    locale: ConfigService.systemLocale(),
  );
  _logErrors(
    ErrorLog(
      File('${home.path}${sep}error.log'),
      secrets: () => config.config.secrets.values,
    ),
  );
  final skills = SkillStore(Directory('${home.path}${sep}skills'));
  await config.load();
  // 模型日志:上次留下的读回来,之后的接着写进去。
  await llmLog.attach(File('${home.path}${sep}llm_log.jsonl'));
  // 统计页:出图、token、使用时间每天各一笔。
  usageStats.attach(File('${home.path}${sep}usage.json'));
  applyLook(config.config);
  await skills.load();
  unawaited(clearOldUpdates());
  // 内置的 Danbooru 词库(压缩过的文本):在线搜索连不上时用它查,也用它核对标签。
  final tagDictionary = TagDictionary.parse(
    utf8.decode(
      gzip.decode(
        (await rootBundle.load('assets/danbooru_tags.tsv.gz')).buffer
            .asUint8List(),
      ),
    ),
  );
  // 角色库:用户自己存的角色,和内置的 Danbooru 角色(同样是压缩过的文本)。
  final characters = CharacterStore(home);
  await characters.load();
  // 第一次启动时加进自带的案例:几套通用服装、角色「故事」。
  await addExampleCharacters(characters);
  final characterDict = CharacterDict.parse(
    utf8.decode(
      gzip.decode(
        (await rootBundle.load('assets/danbooru_characters.tsv.gz')).buffer
            .asUint8List(),
      ),
    ),
  );
  // 布局画板(画布尺寸、框和描述)存在 layout.json。
  final layout = LayoutBoard(
    dir: home,
    quality: () => config.config.layoutQuality,
    ratio: () => config.config.layoutRatio,
  );
  await layout.load();
  // 工作台(成稿、对话、历史提示词)存在 workspace.json,下次打开接着用。
  final vm = StudioViewModel(
    config: config,
    streamChat: streamChat,
    ideas: true,
    skills: skills,
    tagDictionary: tagDictionary,
    tagSearch: tagSearcher(() => config.config, tagDictionary),
    characters: characters,
    characterDict: characterDict,
    layout: layout,
    saveFile: File('${home.path}${sep}workspace.json'),
  );
  await vm.load();
  // 第一次启动时把随 Penna 带的标准工作流加进列表。
  await vm.comfy.addStandardFlows();
  // 布局页右边那场对话:和工作台的对话分开,存在 layout_chat.json。
  final layoutChat = StudioViewModel(
    config: config,
    streamChat: streamChat,
    ideas: true,
    skills: skills,
    tagDictionary: tagDictionary,
    tagSearch: tagSearcher(() => config.config, tagDictionary),
    characters: characters,
    characterDict: characterDict,
    layout: layout,
    layoutOnly: true,
    comfy: vm.comfy,
    saveFile: File('${home.path}${sep}layout_chat.json'),
  );
  await layoutChat.load();
  // 漫画分镜工作台:作品存在 manga.json,它那场对话存在 manga_chat.json。
  final manga = MangaBoard(dir: home);
  await manga.load();
  final mangaChat = StudioViewModel(
    config: config,
    streamChat: streamChat,
    ideas: true,
    skills: skills,
    tagDictionary: tagDictionary,
    tagSearch: tagSearcher(() => config.config, tagDictionary),
    characters: characters,
    characterDict: characterDict,
    manga: manga,
    comfy: vm.comfy,
    saveFile: File('${home.path}${sep}manga_chat.json'),
  );
  await mangaChat.load();
  // 角色创作工作台:搭着的角色存在 maker.json,它那场对话存在 maker_chat.json。
  final maker = MakerBoard(
    dir: home,
    words: parseMakerWords(
      await rootBundle.loadString('assets/maker/words.tsv'),
    ),
  );
  await maker.load(
    example: CharacterDesign.fromJson(
      jsonDecode(await rootBundle.loadString('assets/maker/example.json'))
          as Map<String, dynamic>,
    ),
  );
  final makerChat = StudioViewModel(
    config: config,
    streamChat: streamChat,
    ideas: true,
    skills: skills,
    tagDictionary: tagDictionary,
    tagSearch: tagSearcher(() => config.config, tagDictionary),
    characters: characters,
    characterDict: characterDict,
    maker: maker,
    comfy: vm.comfy,
    saveFile: File('${home.path}${sep}maker_chat.json'),
  );
  await makerChat.load();
  // 第一次有统计:以前的从图片文件夹和对话记录里补上。
  if (usageStats.isNew) {
    usageStats.addPast(savedImageTimes(vm.comfy.imageDir), [
      for (final chat in [vm, layoutChat, mangaChat, makerChat])
        ...chat.pastUsage,
    ]);
  }
  final archive = ArchiveStore(File('${home.path}${sep}archive.json'));
  await archive.load();
  final notebooks = NotebookStore(File('${home.path}${sep}notebooks.json'));
  await notebooks.load();
  final soul = SoulStore(File('${home.path}${sep}soul.json'));
  await soul.load();
  final local = LocalModel(
    dir: home,
    streamChat: streamChat,
    hfToken: () => config.config.secrets[hfTokenSecret] ?? '',
    autoFolders: cacheFolders(Platform.environment),
  );
  await local.load();
  // 姿势图库:用户下载或导入后才有。
  final poses = PoseLibrary(home);
  await poses.load();
  // Agent 在对话里要用本地模型反推时,交给本地反推页这一份。
  vm.local = local;
  vm.poses = poses;
  vm.archive = archive;
  vm.notebooks = notebooks;
  // 用户添加的 MCP 服务的工具:几场对话共用,启动时在后台先列一遍。
  final mcp = McpHub(() => config.config);
  unawaited(mcp.refresh());
  vm.mcp = mcp;
  layoutChat.mcp = mcp;
  mangaChat.mcp = mcp;
  makerChat.mcp = mcp;
  // 插件(docs/plugin-spec.md):出图前后的钩子、Agent 的工具、Penna 接口。
  PluginHost.pennaVersion = appVersion;
  final plugins = PluginHost(
    root: Directory('${home.path}${sep}plugins'),
    dataRoot: Directory('${home.path}${sep}plugins-data'),
    config: config,
    skills: skills,
  )..onApi = pennaApiFor(vm);
  nodeSupports = () => plugins.nodeSupports;
  vm.comfy.beforeQueue = plugins.beforeQueue;
  vm.comfy.afterImage = plugins.afterImage;
  vm.comfy.viaPlugin = (prompt, size, settings, {lane = '', onCancel}) =>
      plugins.generateVia(
        prompt,
        width: size?.width,
        height: size?.height,
        draft: vm.labeledDraftFor(prompt),
        folder: vm.seriesNameFor(prompt),
        settings: settings,
        lane: lane,
        onCancel: onCancel,
      );
  vm.comfy.laneOf = plugins.laneOf;
  vm.comfy.laneName = plugins.laneName;
  vm.comfy.laneEta = plugins.laneEta;
  vm.comfy.backendSnapshot = plugins.backendSnapshot;
  vm.comfy.backendSettingsNote = () => plugins.backendSettingsForAgent;
  vm.comfy.backendSet = plugins.applyBackendSet;
  vm.comfy.backendNote = () => plugins.backendNote;
  vm.comfy.backendUsing = () => plugins.backendUsing;
  mcp.plugins = plugins;
  activePlugins = plugins;
  unawaited(plugins.load());
  vm.soul = soul;
  layoutChat.soul = soul;
  mangaChat.soul = soul;
  makerChat.soul = soul;
  // 区域控制那场对话同样能本地反推、附姿势参考(两个工作台本是同一类)。
  layoutChat.local = local;
  layoutChat.poses = poses;
  mangaChat.local = local;
  mangaChat.poses = poses;
  makerChat.local = local;
  makerChat.poses = poses;
  // 主工作区要排布局时,交给区域控制工作台的 Agent。
  vm.layoutAgent = layoutChat;
  // 关窗前先停掉本地反推起的 llama-server:Windows 不会跟着把它关掉。
  await windowManager.setPreventClose(true);
  runApp(
    PennaApp(
      config: config,
      skills: skills,
      vm: vm,
      layoutChat: layoutChat,
      mangaChat: mangaChat,
      makerChat: makerChat,
      archive: archive,
      notebooks: notebooks,
      local: local,
      poses: poses,
      showTutorial: !config.config.tutorialSeen,
    ),
  );
}

/// 出的错都记进 [log]:各处存盘失败写的 debugPrint、界面里的异常、没人接的异步异常。
/// 界面异常也走 debugPrint(dumpErrorToConsole),所以只在 debugPrint 这一处写文件。
void _logErrors(ErrorLog log) {
  final original = debugPrint;
  debugPrint = (message, {wrapWidth}) {
    original(message, wrapWidth: wrapWidth);
    if (message != null) log.write(message);
  };
  // forceReport:默认第二个起只打一行摘要,日志里要完整的。
  FlutterError.onError = (details) =>
      FlutterError.dumpErrorToConsole(details, forceReport: true);
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('$error\n$stack');
    return true;
  };
}

/// 「界面大小」:按缩小了 [scale] 倍的窗口排版,再整个放大铺满,
/// 文字、图标、间距一起变大。倍数是 1 时也套着,换倍数时下面的状态不丢。
class _Scaled extends StatelessWidget {
  const _Scaled({required this.scale, required this.child});

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size / scale;
    return MediaQuery(
      data: mq.copyWith(
        size: size,
        devicePixelRatio: mq.devicePixelRatio * scale,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: size, child: child),
      ),
    );
  }
}

/// 标题栏左边的字标。
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final mark = Image.asset(
      'assets/wordmark.png',
      height: 17,
      filterQuality: FilterQuality.medium,
    );
    if (!isDevBuild) return mark;
    // 测试版:右下角(最后那个 a 的下面是空的)标一个红色的 dev,和字标右边对齐。
    return Stack(
      clipBehavior: Clip.none,
      children: [
        mark,
        const Positioned(
          right: 0,
          bottom: -2,
          child: Text(
            'dev',
            style: TextStyle(
              fontSize: 8.5,
              height: 1,
              fontWeight: FontWeight.w700,
              // 红色,深浅两套配色上都看得清。
              color: Color(0xFFE5484D),
            ),
          ),
        ),
      ],
    );
  }
}

void _quit() => exit(0);

class PennaApp extends StatefulWidget {
  const PennaApp({
    super.key,
    required this.config,
    required this.skills,
    required this.vm,
    required this.layoutChat,
    this.mangaChat,
    this.makerChat,
    required this.archive,
    required this.notebooks,
    required this.local,
    required this.poses,
    this.showTutorial = false,
    this.quit = _quit,
  });

  final bool showTutorial;

  /// 关窗时存完之后退出进程;测试里换掉,免得把测试进程一起关了。
  final void Function() quit;

  final StudioViewModel layoutChat;

  /// 漫画分镜那场对话(带着分镜作品);测试里不给就由 [AppShell] 建一个只在内存里的。
  final StudioViewModel? mangaChat;
  final StudioViewModel? makerChat;

  final ArchiveStore archive;
  final NotebookStore notebooks;
  final LocalModel local;
  final PoseLibrary poses;
  final StudioViewModel vm;
  final ConfigService config;
  final SkillStore skills;

  @override
  State<PennaApp> createState() => _PennaAppState();
}

class _PennaAppState extends State<PennaApp> with WindowListener {
  StudioViewModel get _vm => widget.vm;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    // 「使用时间」照鼠标、键盘有没有动来算。
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void _onPointer(PointerEvent _) => usageStats.touch();
  bool _onKey(KeyEvent _) {
    usageStats.touch();
    return false;
  }

  /// 切回 Penna 时看一眼连着的工作流文件:在 ComfyUI 里刚存过的马上更新。
  @override
  void onWindowFocus() {
    if (_vm.comfy.status?.connected ?? false) unawaited(_vm.comfy.syncFlow());
  }

  @override
  Future<void> onWindowClose() async {
    if (_closing) return;
    _closing = true;
    try {
      widget.vm.stop();
      widget.layoutChat.stop();
      widget.mangaChat?.stop();
      widget.makerChat?.stop();
      widget.vm.flush();
      widget.layoutChat.flush();
      widget.mangaChat?.flush();
      widget.mangaChat?.manga?.flush();
      widget.makerChat?.flush();
      widget.makerChat?.maker?.flush();
      widget.vm.layout?.flush();
      usageStats.flush();
      await widget.config.flushed();
      await widget.vm.comfy.flushed();
      await llmLog.flushed();
      await widget.local.stopServer();
      await activePlugins?.stopAll();
    } finally {
      // 该存的都存完了,直接退出。以前走 windowManager.destroy() 让引擎正常收尾,
      // 这些步骤 20 毫秒就做完,进程却时常还要再等 5 秒才退(2026-11-23 用户反馈关软件卡半天,实测)。
      widget.quit();
    }
  }

  // 主题只在字体或深浅色变了的时候重建,不跟着每次设置改动重算。
  (String, String, bool)? _look;
  late ThemeData _theme;

  ThemeData _themeFor(String latin, String cjk) {
    final look = (latin, cjk, PennaColors.isDark);
    if (_look != look) {
      _look = look;
      _theme = pennaTheme(latin: latin, cjk: cjk);
    }
    return _theme;
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.config,
      builder: (context, _) {
        final cfg = widget.config.config;
        return MaterialApp(
          title: 'Penna 羽毛笔',
          debugShowCheckedModeBanner: false,
          theme: _themeFor(cfg.fontLatin, cfg.fontCjk),
          // 深浅色切换有自己的扩散动画(LookSwitcher),主题不再渐变一遍。
          themeAnimationDuration: Duration.zero,
          // 触控板和拖动滚到头时有回弹;滚轮的平滑见 smooth_scroll.dart。
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            physics: const BouncingScrollPhysics(),
          ),
          // 标题栏放在 Navigator 外面:弹窗的遮罩盖不到它,窗口随时能拖。
          // ponytail: 整个界面不出无障碍语义树。Flutter 3.47 的 Windows 无障碍桥有空指针崩溃
          // (flutter/flutter#175041,accessibility_bridge.cc:229):有读屏、输入法这类 UIA
          // 程序在读窗口时,切页就会闪退。代价是读屏软件读不到 Penna;引擎修好后去掉这层。
          builder: (context, child) => ExcludeSemantics(
            child: _Scaled(
              scale: cfg.uiScale,
              child: LookSwitcher(
                config: widget.config,
                child: Column(
                  children: [
                    SizedBox(
                      height: kWindowCaptionHeight,
                      child: WindowCaption(
                        brightness: PennaColors.isDark
                            ? Brightness.dark
                            : Brightness.light,
                        backgroundColor: PennaColors.sidebar,
                        title: const _Brand(),
                      ),
                    ),
                    Expanded(child: child!),
                  ],
                ),
              ),
            ),
          ),
          home: AppShell(
            vm: _vm,
            layoutChat: widget.layoutChat,
            mangaChat: widget.mangaChat,
            makerChat: widget.makerChat,
            config: widget.config,
            skills: widget.skills,
            archive: widget.archive,
            notebooks: widget.notebooks,
            local: widget.local,
            poses: widget.poses,
            checkUpdates: kReleaseMode,
            showTutorial: widget.showTutorial,
          ),
        );
      },
    );
  }
}

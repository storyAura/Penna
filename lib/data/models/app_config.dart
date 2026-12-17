import 'package:flutter/foundation.dart';

import 'comfy_settings.dart';
import 'mcp_server.dart';
import '../../l10n/l10n.dart';

export 'comfy_settings.dart';
export 'mcp_server.dart';

part 'anime_preset.dart';
part 'minimax_h3_preset.dart';
part 'moss_preset.dart';
part 'app_config_json.dart';
part 'app_config_options.dart';

@immutable
class AppConfig {
  const AppConfig({
    this.llms = const [],
    this.activeLlmId,
    this.polishLlmId,
    this.sideLlmId,
    this.activeModel,
    this.sideModel,
    this.sidePresetId = '',
    this.sidePiercing = false,
    this.sidePiercingMode = piercingModePrompt,
    this.sidePiercingName = '',
    this.webSearch = true,
    this.webSearchLlmIds = const [],
    this.mtOrder = defaultMtOrder,
    this.mtEnabled = defaultMtEnabled,
    this.mtAttempts = defaultMtAttempts,
    this.mtTimeoutSeconds = defaultMtTimeoutSeconds,
    this.fields = const {},
    this.paraphrase = true,
    this.presets = factoryPresets,
    this.activePresetId = defaultPresetId,
    this.fontLatin = '',
    this.fontCjk = '',
    this.agentAvatar = '',
    this.userAvatar = '',
    this.language = 'zh-Hans',
    this.darkTheme = 'system',
    this.darkFrom = 19 * 60,
    this.darkTo = 7 * 60,
    this.uiScale = 1,
    this.navOrder = const [],
    this.disabledSkills = const {},
    this.tagSearchOnline = true,
    this.piercing = false,
    this.piercingPrompt = '',
    this.piercingDocument = false,
    this.piercingTool = false,
    this.piercingSaved = const [],
    this.piercingName = '',
    this.piercingToolSaved = const [],
    this.piercingToolName = '',
    this.piercingRules = const [],
    this.layoutQuality = defaultLayoutQuality,
    this.layoutSnap = defaultLayoutSnap,
    this.compressImages = true,
    this.chatIdeas = true,
    this.soulOn = false,
    this.imageCheck = false,
    this.inputPolish = const InputPolish(),
    this.officialArt = false,
    this.flowEditor = false,
    this.flowWeb = false,
    this.artSources = const ['moegirl', 'gelbooru', 'danbooru'],
    this.artVersions = 1,
    this.characterNl = false,
    this.imageCheckLlmId,
    this.imageCheckModel,
    this.imageCheckTries = 1,
    this.imageCheckTint = 0,
    this.failover = failoverAll,
    this.llmRetries = 0,
    this.autoArchiveDays = 0,
    this.seriesColors = const {},
    this.seriesSort = seriesSortRecent,
    this.blurImages = false,
    this.tutorialSeen = false,
    this.mascot = false,
    this.autoApprove = false,
    this.contextPages = defaultContextPages,
    this.seriesGenerate = false,
    this.thinking = 'medium',
    this.characterPreviews = false,
    this.updateChannel = 'main',
    this.quickActions = defaultQuickActions,
    this.mcpServers = const [],
    this.pluginsOn = false,
    this.disabledPlugins = const {},
    this.pluginValues = const {},
    this.pluginApi = false,
    this.pluginApiPort = 47860,
    this.imageBackend = '',
    this.pluginSources = const {},
    this.comfy = const ComfySettings(),
    this.secrets = const {},
  });

  factory AppConfig.fromJson(Object? json) => _configFromJson(json);

  final List<LlmProfile> llms;

  /// [llms] 的先后就是使用顺序:排前面的先用,失败了换下一个。
  /// 这两个是"指定":Agent 对话 / 润色优先用哪个模型;null 表示直接按顺序。
  final String? activeLlmId;
  final String? polishLlmId;

  /// 副聊天单独用的 Preset(2026-11-29 用户要求);空的、删了的跟主聊天。
  final String sidePresetId;

  /// 副聊天用的 Preset,见 [sidePresetId]。
  AgentPreset get sidePreset =>
      presets.where((p) => p.id == sidePresetId).firstOrNull ?? activePreset;

  /// 副聊天优先用的模型(同上);[sidePiercing] 是副聊天单独的穿甲弹开关。
  final String? sideLlmId;
  final bool sidePiercing;

  /// 副聊天的穿甲弹模式,和主聊天的分开设(2026-11-26 用户要求),见 [piercingModes]。
  final String sidePiercingMode;

  /// 副聊天用 [piercingSaved] 里的哪一段,和主聊天各挑各的(提示词、工具调用两种模式
  /// 用的段本来就分开设;2026-11-26 用户纠正)。空串:工具调用是「不用预设」,
  /// 提示词模式是用第一段。
  final String sidePiercingName;

  /// 副聊天要带的穿甲弹文字:关着、文档模式是空串;挑的那段删了时同上面的空串规则。
  String get sidePiercingText {
    if (!sidePiercing || sidePiercingMode == piercingModeDocument) return '';
    final text = piercingSegment(sidePiercingMode, sidePiercingName);
    if (text.isNotEmpty || sidePiercingMode == piercingModeTool) return text;
    return piercingSaved.firstOrNull?.text.trim() ?? '';
  }

  /// 指定的接口里先用哪个模型(对话顶栏的下拉里选的);null 或对不上时照接口里填的先后。
  final String? activeModel;
  final String? sideModel;

  /// Agent 对话依次尝试的模型。
  List<LlmProfile> get agentChain => _llmChain(activeLlmId, activeModel);

  /// 润色依次尝试的模型。
  List<LlmProfile> get polishChain => _llmChain(polishLlmId);
  List<LlmProfile> get sideChain => _llmChain(sideLlmId, sideModel);

  /// Agent 能联网搜索。搜索不一定用写回复的模型:[webSearchLlmIds] 是勾选的接口,
  /// 按勾选的先后轮换,只用它们;空的是自动(优先用 Agent 对话那个,能搜的才算,
  /// 见 `web_search.dart`)。2026-11-13 用户要求:能单独设置哪些接口参与轮换。
  final bool webSearch;
  final List<String> webSearchLlmIds;

  /// 联网搜索依次尝试的接口(还没筛能不能搜)。
  List<LlmProfile> get searchChain => webSearchLlmIds.isEmpty
      ? _llmChain(activeLlmId)
      : [
          for (final id in webSearchLlmIds)
            ...llms.where((l) => l.enabled && l.id == id),
        ];

  List<LlmProfile> _llmChain(String? pinnedId, [String? model]) {
    final usable = llms.where((l) => l.enabled);
    return [
      for (final l in usable.where((l) => l.id == pinnedId))
        l.models.contains(model) ? l.withFirstModel(model!) : l,
      ...usable.where((l) => l.id != pinnedId),
    ];
  }

  /// 启用的机翻引擎 id。
  final Set<String> mtEnabled;

  /// 全部引擎的优先顺序(含未启用的)。
  final List<String> mtOrder;

  /// 每个引擎最多尝试几次、单次等多久,都不行就换下一个。
  final int mtAttempts;
  final int mtTimeoutSeconds;

  /// 按优先顺序排好的已启用引擎。
  List<String> get mtChain => [
    for (final id in mtOrder)
      if (mtEnabled.contains(id)) id,
  ];

  /// 非机密的引擎字段(如 APP ID),键见 [MtEngine.keyOf]。
  final Map<String, String> fields;

  /// 是否启用 LLM 意译。
  final bool paraphrase;
  final List<AgentPreset> presets;
  final String activePresetId;

  /// 用户指定的英文 / 中文字体名;空串表示用内置字体。
  final String fontLatin;
  final String fontCjk;

  /// 对话里 Agent / 用户头像的图片路径;空串表示用默认头像。
  final String agentAvatar;
  final String userAvatar;

  /// 界面语言:zh-Hans、zh-Hant、en、ja(见 `l10n/l10n.dart`)。
  final String language;

  /// 深色模式:system 跟随系统、on 始终开启、off 始终关闭、schedule 自定义时间段。
  final String darkTheme;

  /// 自定义时间段的开始和结束,都是当天第几分钟;结束早于开始表示跨半夜。
  final int darkFrom;
  final int darkTo;

  /// 按这份设置,此刻该不该用深色。
  bool darkAt({required bool systemDark, required DateTime now}) {
    final minute = now.hour * 60 + now.minute;
    return switch (darkTheme) {
      'on' => true,
      'system' => systemDark,
      'schedule' =>
        darkFrom <= darkTo
            ? minute >= darkFrom && minute < darkTo
            : minute >= darkFrom || minute < darkTo,
      _ => false,
    };
  }

  /// 界面整体放大几倍(高分屏上嫌小时调),1 是原样。
  final double uiScale;

  /// 左边图标栏各页的顺序(页的 id,见 `ui/core/nav_pages.dart`);空的是默认顺序。
  final List<String> navOrder;

  /// 成稿每段下面的对照译文(〔译〕)和机翻用什么语言,跟着界面语言走:
  /// 'zh'(简体)、'zh-Hant'、'ja';英文界面不要对照,为 null。
  String? get glossLanguage => switch (language) {
    'en' => null,
    'zh-Hant' => 'zh-Hant',
    'ja' => 'ja',
    _ => 'zh',
  };

  /// 被用户关掉的 Skill。不在这里面的都是开着的,对所有 Preset 生效;
  /// 所以新导入、新写出来的 Skill 默认就能用。
  final Set<String> disabledSkills;

  /// 查 Danbooru 标签时先问在线的 DanbooruSearch;关掉就只查内置词库。
  final bool tagSearchOnline;

  /// 穿甲弹:开着时 [piercingPrompt] 放在每次请求的系统提示最前面,所有 Preset 都带。
  final bool piercing;
  final String piercingPrompt;

  /// 穿甲弹的文档模式:当成规则文件发、用户的话包成上传的文件、正文写进文档
  /// (`piercing_document.dart`)。只用在对话上,润色、反推照旧接在系统提示前面。
  final bool piercingDocument;

  /// 穿甲弹的工具调用模式:提示词照样接在前面,回复要求写在 reply 工具的参数里
  /// (2026-11-25 用户要求从 Preset 挪到穿甲弹)。和文档模式互斥。
  final bool piercingTool;

  /// 存下的几段穿甲弹提示词,侧栏的闪电能在它们之间切换;[piercingName] 是眼前用的那段
  /// ([piercingPrompt] 是它的文字)。
  final List<PiercingPrompt> piercingSaved;
  final String piercingName;

  /// 工具调用模式自己的几段(导入的 SillyTavern 预设),和提示词模式的分开;
  /// [piercingToolName] 是眼前用的那段,空着是「不用预设」。
  final List<PiercingPrompt> piercingToolSaved;
  final String piercingToolName;

  /// 按模型单独设的穿甲弹,盖过上面的模式和段。
  final List<PiercingRule> piercingRules;

  /// 主聊天眼前的模式([piercingModes] 里的一个)。
  String get piercingMode => piercingDocument
      ? piercingModeDocument
      : piercingTool
      ? piercingModeTool
      : piercingModePrompt;

  /// [mode] 那张表里名叫 [name] 的那段文字;对不上、文档模式是空串。
  String piercingSegment(String mode, String name) {
    final list = switch (mode) {
      piercingModePrompt => piercingSaved,
      piercingModeTool => piercingToolSaved,
      _ => const <PiercingPrompt>[],
    };
    return list.where((p) => p.name == name).firstOrNull?.text.trim() ?? '';
  }

  /// [model] 单独设过的穿甲弹;没设过是 null。
  PiercingRule? piercingRuleFor(String model) =>
      piercingRules.where((r) => r.model == model).firstOrNull;

  /// 回复要写在工具调用里(穿甲弹开着且是工具调用模式)。
  bool get replyTool => piercing && piercingTool && !piercingDocument;

  /// 区域控制交出去的 JSON 里 summary.caption 最前面的质量词;空串是不加。
  final String layoutQuality;

  /// 区域控制的画布宽高对齐到它的倍数(见 [defaultLayoutSnap])。
  final int layoutSnap;

  /// 要注入的穿甲弹文字;关着、没填或用文档模式时为空串。
  /// 提示词模式用 [piercingPrompt],工具调用模式用它自己挑的那段。
  String get piercingText => !piercing
      ? ''
      : switch (piercingMode) {
          piercingModePrompt => piercingPrompt.trim(),
          piercingModeTool => piercingSegment(
            piercingModeTool,
            piercingToolName,
          ),
          _ => '',
        };

  /// 对话里附上的大图先缩小、转成 WebP 再发。
  final bool compressImages;

  /// 新对话里没说话时,用 Agent 的模型想几条创作点子摆在空白处。
  final bool chatIdeas;

  /// 实验性功能 PennaSoul 开着(2026-11-23 用户要求,默认关:记忆会污染提示词)。
  /// 关着时系统提示不带它、不数角色、不收记忆标签,记着的数据留着。
  final bool soulOn;

  /// 实验性功能「图片自检测」(2026-11-29 用户要求,默认关):对话里让 ComfyUI 出的图,
  /// 由模型看一遍符不符合需求和提示词,不符合就让 Agent 改好再出一张。
  final bool imageCheck;

  /// 实验性功能「提示词润色」,见 [InputPolish]。
  final InputPolish inputPolish;

  /// 润色输入框依次尝试的模型,[chain] 是这场对话用的。
  List<LlmProfile> inputPolishChain(List<LlmProfile> chain) =>
      llms.any((l) => l.enabled && l.id == inputPolish.llmId)
      ? _llmChain(inputPolish.llmId, inputPolish.model)
      : chain;

  /// 实验性功能「找官方立绘」(2026-12-10 用户要求,默认关):角色库的卡片上多一个按钮,
  /// 从 [artSources] 里开着的来源(`official_art.dart` 的 id,按萌百 → Gelbooru → Danbooru 查)找图。
  final bool officialArt;

  /// 实验性功能「编辑工作流」(2026-12-14 用户要求,默认关):图标栏多一页画布,Agent 也能改工作流。
  /// [flowWeb] 是用 ComfyUI 网页改,不是模拟画布。
  final bool flowEditor, flowWeb;
  final List<String> artSources;

  /// 「转成描述」一次写几版(1 到 3,2026-12-10 用户要求;默认 1,不用挑),每版换一个侧重。
  final int artVersions;

  /// 角色窗口里 AI 写特征和服装用自然语言(true)还是标签(2026-12-17 用户要求)。
  final bool characterNl;

  /// 看图用哪个接口的哪个模型;null 是和这场对话同一个模型。
  final String? imageCheckLlmId;
  final String? imageCheckModel;

  /// 不合格时最多自动改稿重出几次(2026-11-29 用户要求能设,默认 1,快捷档 1、2、5)。
  final int imageCheckTries;

  /// 自检的字用第几种颜色(`reviewTints`),0 是默认的金色。
  final int imageCheckTint;

  /// 看图依次尝试的模型,[chain] 是这场对话用的。
  List<LlmProfile> imageCheckChain(List<LlmProfile> chain) =>
      imageCheckOther ? _llmChain(imageCheckLlmId, imageCheckModel) : chain;

  /// 看图指定了别的模型(它在对话里用自己的名字说话);指定的接口删了、关了不算。
  bool get imageCheckOther =>
      llms.any((l) => l.enabled && l.id == imageCheckLlmId);

  /// 选中的模型没出字就失败时换不换别的模型,见 [failoverModes]。
  final String failover;

  /// 没出字就失败时同一个模型再试几次(0 到 [maxLlmRetries]),都不行才按 [failover] 换。
  final int llmRetries;

  /// 系列这么多天没用就自动归档进档案库(固定的不归档);0 是不自动归档。
  final int autoArchiveDays;

  /// 用户给系列挑的颜色:系列的名字 → 第几种(见 `series_tint.dart`)。按名字记,
  /// 所以归档进档案库、再放回工作台颜色都跟着。没挑过的按名字算一个固定的。
  final Map<String, int> seriesColors;

  /// 全部系列的清单按什么排,见 [seriesSorts]。
  final String seriesSort;

  /// 出的图、档案库的图先糊着,点一下才看清(只是显示上的处理;2026-11-17 用户要求,默认关)。
  final bool blurImages;

  /// 看过(或跳过)新手教程;新装时为 false,启动时自动弹一次。
  final bool tutorialSeen;

  /// 吉祥物召唤出来了:坐在工作台的对话框上。
  final bool mascot;

  /// 成稿的待确认改动一出来就自动采纳,不用用户点。
  final bool autoApprove;

  /// 同系列的其他页带全文给 Agent 的有几页(眼前这页前后各一半),0 是不限;
  /// 再远的只列页码和名字(2026-11-11 用户要求能在设置里改)。
  final int contextPages;

  /// Agent 一条回复写了好几页又要出图时,按页的顺序全部排进出图队列;
  /// 关着时不自动出图,回复下面留「出图」按钮(2026-11-11 用户要求,默认关)。
  final bool seriesGenerate;

  /// 思考强度,[thinkingLevels] 之一。
  final String thinking;

  /// 内置角色库要不要下载预览图。
  // ponytail: 只是个开关,预览图的仓库还没建;建好后角色库按它去下载、缓存。
  final bool characterPreviews;

  /// 检查更新看哪个通道:'main' 是正式版,'dev' 是测试版。
  final String updateChannel;

  /// 聊天框上方的快捷操作,先后就是显示顺序。
  final List<QuickAction> quickActions;
  final List<McpServer> mcpServers;

  /// 「设置 → 实验性功能 → 插件」开没开(默认关);关着时插件程序、按钮、对外接口都不运行。
  final bool pluginsOn;

  /// 关掉的插件(id);新装的默认开着。
  final Set<String> disabledPlugins;

  /// 各插件的设置值和按钮表单上次填的(插件 id → 键 → 值;表单的键是 `@按钮.字段`)。
  final Map<String, Map<String, Object?>> pluginValues;

  /// 「设置 → 实验性功能 → 插件 → 对外接口」开没开(默认关),听哪个端口。令牌在 [secrets] 的 `plugin.api.token`。
  final bool pluginApi;
  final int pluginApiPort;

  /// 用哪个插件出图(插件 id,规范「出图后端」);空的是 ComfyUI。
  final String imageBackend;

  /// 从 GitHub 装的插件记着地址(插件 id → 地址),检查更新用。
  final Map<String, String> pluginSources;
  final ComfySettings comfy;
  final Map<String, String> secrets;

  Map<String, dynamic> toJson() => _toJson();

  /// 开关一个 Skill。
  AppConfig setSkill(String id, {required bool on}) => copyWith(
    disabledSkills: on
        ? ({...disabledSkills}..remove(id))
        : {...disabledSkills, id},
  );

  AgentPreset get activePreset => presets.firstWhere(
    (p) => p.id == activePresetId,
    orElse: () => presets.first,
  );

  String llmKey(String llmId) => secrets[llmSecretKey(llmId)] ?? '';

  /// 这个接口登录过 Grok 账号。
  bool grokSignedIn(String llmId) =>
      (secrets[llmRefreshKey(llmId)] ?? '').isNotEmpty;

  /// 当前 token 什么时候过期;读不出来算已过期。
  DateTime grokExpires(String llmId) => DateTime.fromMillisecondsSinceEpoch(
    int.tryParse(secrets[llmExpiresKey(llmId)] ?? '') ?? 0,
  );

  /// 记下登录或换新得到的 token([tokens] 的键是 access、refresh、expires)。
  AppConfig withGrokTokens(String llmId, Map<String, String> tokens) =>
      copyWith(
        secrets: {
          ...secrets,
          llmSecretKey(llmId): tokens['access']!,
          llmRefreshKey(llmId): tokens['refresh']!,
          llmExpiresKey(llmId): tokens['expires']!,
        },
      );

  /// 退出 Grok 账号,token 都删掉。
  AppConfig signOutGrok(String llmId) => copyWith(
    secrets: {...secrets}
      ..remove(llmSecretKey(llmId))
      ..remove(llmRefreshKey(llmId))
      ..remove(llmExpiresKey(llmId)),
  );

  AppConfig copyWith({
    List<LlmProfile>? llms,
    String? Function()? activeLlmId,
    String? Function()? polishLlmId,
    String? Function()? sideLlmId,
    String? Function()? activeModel,
    String? Function()? sideModel,
    String? sidePresetId,
    bool? sidePiercing,
    String? sidePiercingMode,
    String? sidePiercingName,
    bool? webSearch,
    List<String>? webSearchLlmIds,
    Set<String>? mtEnabled,
    List<String>? mtOrder,
    int? mtAttempts,
    int? mtTimeoutSeconds,
    Map<String, String>? fields,
    bool? paraphrase,
    List<AgentPreset>? presets,
    String? activePresetId,
    String? fontLatin,
    String? fontCjk,
    String? agentAvatar,
    String? userAvatar,
    String? language,
    String? darkTheme,
    int? darkFrom,
    int? darkTo,
    double? uiScale,
    List<String>? navOrder,
    Set<String>? disabledSkills,
    bool? tagSearchOnline,
    bool? piercing,
    String? piercingPrompt,
    bool? piercingDocument,
    bool? piercingTool,
    List<PiercingPrompt>? piercingSaved,
    String? piercingName,
    List<PiercingPrompt>? piercingToolSaved,
    String? piercingToolName,
    List<PiercingRule>? piercingRules,
    String? layoutQuality,
    int? layoutSnap,
    bool? compressImages,
    bool? chatIdeas,
    bool? soulOn,
    bool? imageCheck,
    InputPolish? inputPolish,
    bool? officialArt,
    bool? flowEditor,
    bool? flowWeb,
    List<String>? artSources,
    int? artVersions,
    bool? characterNl,
    String? Function()? imageCheckLlmId,
    String? Function()? imageCheckModel,
    int? imageCheckTries,
    int? imageCheckTint,
    String? failover,
    int? llmRetries,
    int? autoArchiveDays,
    Map<String, int>? seriesColors,
    String? seriesSort,
    bool? blurImages,
    bool? tutorialSeen,
    bool? mascot,
    bool? autoApprove,
    int? contextPages,
    bool? seriesGenerate,
    String? thinking,
    bool? characterPreviews,
    String? updateChannel,
    List<QuickAction>? quickActions,
    List<McpServer>? mcpServers,
    bool? pluginsOn,
    Set<String>? disabledPlugins,
    Map<String, Map<String, Object?>>? pluginValues,
    bool? pluginApi,
    int? pluginApiPort,
    String? imageBackend,
    Map<String, String>? pluginSources,
    ComfySettings? comfy,
    Map<String, String>? secrets,
  }) => AppConfig(
    llms: llms ?? this.llms,
    activeLlmId: activeLlmId == null ? this.activeLlmId : activeLlmId(),
    polishLlmId: polishLlmId == null ? this.polishLlmId : polishLlmId(),
    sideLlmId: sideLlmId == null ? this.sideLlmId : sideLlmId(),
    activeModel: activeModel == null ? this.activeModel : activeModel(),
    sideModel: sideModel == null ? this.sideModel : sideModel(),
    sidePresetId: sidePresetId ?? this.sidePresetId,
    sidePiercing: sidePiercing ?? this.sidePiercing,
    sidePiercingMode: sidePiercingMode ?? this.sidePiercingMode,
    sidePiercingName: sidePiercingName ?? this.sidePiercingName,
    webSearch: webSearch ?? this.webSearch,
    webSearchLlmIds: webSearchLlmIds == null
        ? this.webSearchLlmIds
        : List.unmodifiable(webSearchLlmIds),
    mtEnabled: mtEnabled ?? this.mtEnabled,
    mtOrder: mtOrder ?? this.mtOrder,
    mtAttempts: mtAttempts ?? this.mtAttempts,
    mtTimeoutSeconds: mtTimeoutSeconds ?? this.mtTimeoutSeconds,
    fields: fields ?? this.fields,
    paraphrase: paraphrase ?? this.paraphrase,
    presets: presets ?? this.presets,
    activePresetId: activePresetId ?? this.activePresetId,
    fontLatin: fontLatin ?? this.fontLatin,
    fontCjk: fontCjk ?? this.fontCjk,
    agentAvatar: agentAvatar ?? this.agentAvatar,
    userAvatar: userAvatar ?? this.userAvatar,
    language: language ?? this.language,
    darkTheme: darkTheme ?? this.darkTheme,
    darkFrom: darkFrom ?? this.darkFrom,
    darkTo: darkTo ?? this.darkTo,
    uiScale: uiScale ?? this.uiScale,
    navOrder: navOrder == null ? this.navOrder : List.unmodifiable(navOrder),
    disabledSkills: disabledSkills ?? this.disabledSkills,
    tagSearchOnline: tagSearchOnline ?? this.tagSearchOnline,
    piercing: piercing ?? this.piercing,
    piercingPrompt: piercingPrompt ?? this.piercingPrompt,
    piercingDocument: piercingDocument ?? this.piercingDocument,
    piercingTool: piercingTool ?? this.piercingTool,
    piercingSaved: piercingSaved == null
        ? this.piercingSaved
        : List.unmodifiable(piercingSaved),
    piercingName: piercingName ?? this.piercingName,
    piercingToolSaved: piercingToolSaved == null
        ? this.piercingToolSaved
        : List.unmodifiable(piercingToolSaved),
    piercingToolName: piercingToolName ?? this.piercingToolName,
    piercingRules: piercingRules == null
        ? this.piercingRules
        : List.unmodifiable(piercingRules),
    layoutQuality: layoutQuality ?? this.layoutQuality,
    layoutSnap: layoutSnap ?? this.layoutSnap,
    compressImages: compressImages ?? this.compressImages,
    chatIdeas: chatIdeas ?? this.chatIdeas,
    soulOn: soulOn ?? this.soulOn,
    imageCheck: imageCheck ?? this.imageCheck,
    inputPolish: inputPolish ?? this.inputPolish,
    officialArt: officialArt ?? this.officialArt,
    flowEditor: flowEditor ?? this.flowEditor,
    flowWeb: flowWeb ?? this.flowWeb,
    artSources: artSources ?? this.artSources,
    artVersions: artVersions ?? this.artVersions,
    characterNl: characterNl ?? this.characterNl,
    imageCheckLlmId: imageCheckLlmId == null
        ? this.imageCheckLlmId
        : imageCheckLlmId(),
    imageCheckModel: imageCheckModel == null
        ? this.imageCheckModel
        : imageCheckModel(),
    imageCheckTries: imageCheckTries ?? this.imageCheckTries,
    imageCheckTint: imageCheckTint ?? this.imageCheckTint,
    failover: failover ?? this.failover,
    llmRetries: llmRetries ?? this.llmRetries,
    autoArchiveDays: autoArchiveDays ?? this.autoArchiveDays,
    seriesColors: seriesColors ?? this.seriesColors,
    seriesSort: seriesSort ?? this.seriesSort,
    blurImages: blurImages ?? this.blurImages,
    tutorialSeen: tutorialSeen ?? this.tutorialSeen,
    mascot: mascot ?? this.mascot,
    autoApprove: autoApprove ?? this.autoApprove,
    contextPages: contextPages ?? this.contextPages,
    seriesGenerate: seriesGenerate ?? this.seriesGenerate,
    thinking: thinking ?? this.thinking,
    characterPreviews: characterPreviews ?? this.characterPreviews,
    updateChannel: updateChannel ?? this.updateChannel,
    quickActions: quickActions ?? this.quickActions,
    mcpServers: mcpServers ?? this.mcpServers,
    pluginsOn: pluginsOn ?? this.pluginsOn,
    disabledPlugins: disabledPlugins ?? this.disabledPlugins,
    pluginValues: pluginValues ?? this.pluginValues,
    pluginApi: pluginApi ?? this.pluginApi,
    pluginApiPort: pluginApiPort ?? this.pluginApiPort,
    imageBackend: imageBackend ?? this.imageBackend,
    pluginSources: pluginSources ?? this.pluginSources,
    comfy: comfy ?? this.comfy,
    secrets: secrets ?? this.secrets,
  );

  AppConfig setSecret(String key, String value) =>
      copyWith(secrets: {...secrets, key: value});

  AppConfig setField(String key, String value) =>
      copyWith(fields: {...fields, key: value});

  /// 新增(排到最后)或替换一个模型。
  AppConfig putLlm(LlmProfile llm) {
    final exists = llms.any((l) => l.id == llm.id);
    return copyWith(
      llms: exists
          ? [for (final l in llms) l.id == llm.id ? llm : l]
          : [...llms, llm],
    );
  }

  /// 把第 [from] 个模型挪到第 [to] 位。
  AppConfig moveLlm(int from, int to) {
    final next = [...llms];
    next.insert(to, next.removeAt(from));
    return copyWith(llms: next);
  }

  /// 删除模型及其 Key;指定了它的用途改回按顺序。
  AppConfig removeLlm(String id) => copyWith(
    llms: [
      for (final l in llms)
        if (l.id != id) l,
    ],
    activeLlmId: () => activeLlmId == id ? null : activeLlmId,
    polishLlmId: () => polishLlmId == id ? null : polishLlmId,
    webSearchLlmIds: [
      for (final w in webSearchLlmIds)
        if (w != id) w,
    ],
    secrets: {...secrets}
      ..remove(llmSecretKey(id))
      ..remove(llmRefreshKey(id))
      ..remove(llmExpiresKey(id)),
  );

  AppConfig putPreset(AgentPreset preset) => copyWith(
    presets: [for (final p in presets) p.id == preset.id ? preset : p],
  );
}

bool isFactoryPreset(String id) => factoryPresets.any((p) => p.id == id);

/// 内置 Preset 的第几版。第 2 版(2026-11-05):去掉和 Skill 重了的四个
/// (协同写词、反推润色、意译合稿、自由改稿,活由「写提示词」「照图写」管),加上「MOSS 视觉」。
/// 第 3 版(2026-11-16):加上「MiniMax H3 视频」。
/// 第 4 版(2026-11-26):「动漫风格」一字没改过的换成新写法([animePreset])。
/// 第 5 版(同一天):「动漫风格」换成分段的第 3 版,第 2 版没改过的也换。
/// 第 6 版(2026-11-29):「动漫风格」第 4 版(朝向写全);用户照着旧版原文另建的 Preset 也换。
const _presetsVersion = 6;

/// 退役的内置 Preset 当时的系统提示:旧设置里一字没改的才删,改过的是用户的东西,留着。
const _retiredPresetPrompts = <String, String>{
  'collab':
      '你是 Penna 的提示词协作者。先弄清用户想要的画面,再给出完整的英文自然语言正面提示词;'
      '用户要求修改时只做最小必要改动,并说明改了哪里。$_positiveOnlyV1',
  'reverse':
      '你负责把图片反推得到的 Tag 或自然语言描述,整理成干净、可直接出图的英文正面提示词:'
      '去重、合并同义、按主体→外观→场景→光影→镜头排序。$_positiveOnlyV1',
  'translate':
      '你负责提示词的意译:保留原文的结构和信息量,用地道的英文表达画面,而不是逐字翻译;'
      '同时给出中文对照,方便用户核对。$_positiveOnlyV1',
  'free': '你是提示词改稿助手。按用户的要求大胆改写、扩写或给出多个变体,每个变体单独成段并用一句话说明差异。$_positiveOnlyV1',
};

/// 旧设置从第 [from] 版升到当前这一版。只跑一次:写回去时带着 `presetsVersion`。
/// 只加那一版之后才有的,之前删掉的不再加回来。
List<AgentPreset> _upgradePresets(List<AgentPreset> saved, num from) => [
  if (from < 2 && !saved.any((p) => p.id == mossPresetId)) mossPreset,
  if (from < 3 && !saved.any((p) => p.id == minimaxH3PresetId)) minimaxH3Preset,
  for (final p in saved)
    if (_retiredPresetPrompts[p.id] != p.systemPrompt)
      // 改过的是用户的东西,留着;温度这些照用户调过的。
      from < 6 && _oldAnimePrompts.contains(p.systemPrompt)
          ? p.copyWith(systemPrompt: animePreset.systemPrompt)
          : p,
];

extension McpEditing on AppConfig {
  /// 新增或替换一个 MCP 服务。
  AppConfig putMcp(McpServer server) => copyWith(
    mcpServers: mcpServers.any((s) => s.id == server.id)
        ? [for (final s in mcpServers) s.id == server.id ? server : s]
        : [...mcpServers, server],
  );

  /// 删除 MCP 服务及其令牌、环境变量。
  AppConfig removeMcp(String id) => copyWith(
    mcpServers: [
      for (final s in mcpServers)
        if (s.id != id) s,
    ],
    secrets: {...secrets}
      ..remove(mcpTokenKey(id))
      ..remove(mcpEnvKey(id)),
  );
}

extension PresetEditing on AppConfig {
  /// 新增一个 Preset 并设为当前。
  AppConfig addPreset(AgentPreset preset) =>
      copyWith(presets: [...presets, preset], activePresetId: preset.id);

  /// 删除 Preset;至少保留一个,删的是当前的就改用第一个。
  AppConfig removePreset(String id) {
    final rest = [
      for (final p in presets)
        if (p.id != id) p,
    ];
    if (rest.isEmpty) return this;
    return copyWith(
      presets: rest,
      activePresetId: activePresetId == id ? rest.first.id : activePresetId,
    );
  }
}

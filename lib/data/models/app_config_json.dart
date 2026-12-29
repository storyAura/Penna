part of 'app_config.dart';

/// [AppConfig.fromJson] 的正文:认旧设置的写法、缺的给默认值。
AppConfig _configFromJson(Object? json) {
  final m = json as Map<String, dynamic>;
  final presets = [
    for (final p in m['presets'] as List? ?? const [])
      AgentPreset.fromJson(p as Map<String, dynamic>),
  ];
  return AppConfig(
    llms: [
      for (final l in m['llms'] as List? ?? const [])
        LlmProfile.fromJson(l as Map<String, dynamic>),
    ],
    activeLlmId: m['activeLlmId'] as String?,
    polishLlmId: m['polishLlmId'] as String?,
    sideLlmId: m['sideLlmId'] as String?,
    activeModel: m['activeModel'] as String?,
    sideModel: m['sideModel'] as String?,
    storyLlmId: m['storyLlmId'] as String?,
    storyModel: m['storyModel'] as String?,
    sidePresetId: m['sidePresetId'] as String? ?? '',
    sidePiercing: m['sidePiercing'] as bool? ?? false,
    // 旧设置没有:照主聊天当时的模式。
    sidePiercingMode: piercingModes.contains(m['sidePiercingMode'])
        ? m['sidePiercingMode'] as String
        : m['piercingDocument'] == true
        ? piercingModeDocument
        : m['piercingTool'] == true
        ? piercingModeTool
        : piercingModePrompt,
    sidePiercingName: m['sidePiercingName'] as String? ?? '',
    webSearch: m['webSearch'] as bool? ?? true,
    // 旧版的 webSearchLlmId 是「指定的排第一、其余后备」,不搬:回到自动。
    webSearchLlmIds: List.unmodifiable(
      (m['webSearchLlmIds'] as List? ?? const []).whereType<String>(),
    ),
    mtOrder: normalizeMtOrder((m['mtOrder'] as List? ?? const []).cast()),
    // 旧版配置没有 mtOrder:那时的开关还没接功能,直接换成新默认(免费引擎)。
    mtEnabled: m['mtOrder'] == null
        ? defaultMtEnabled
        : {...(m['mtEnabled'] as List? ?? const []).cast<String>()},
    mtAttempts: ((m['mtAttempts'] as num?) ?? defaultMtAttempts)
        .clamp(minMtAttempts, maxMtAttempts)
        .toInt(),
    mtTimeoutSeconds:
        ((m['mtTimeoutSeconds'] as num?) ?? defaultMtTimeoutSeconds)
            .clamp(minMtTimeoutSeconds, maxMtTimeoutSeconds)
            .toInt(),
    fields: {...(m['fields'] as Map? ?? const {}).cast<String, String>()},
    paraphrase: m['paraphrase'] as bool? ?? true,
    presets: presets.isEmpty
        ? factoryPresets
        : ((m['presetsVersion'] as num?) ?? 1) < _presetsVersion
        ? _upgradePresets(presets, (m['presetsVersion'] as num?) ?? 1)
        : presets,
    // 测过「MOSS 视觉」测试项的(只有测试版有过这个开关)直接用上它。
    activePresetId: m['trialPreset'] == true
        ? mossPresetId
        : m['activePresetId'] as String? ?? defaultPresetId,
    fontLatin: m['fontLatin'] as String? ?? '',
    fontCjk: m['fontCjk'] as String? ?? '',
    agentAvatar: m['agentAvatar'] as String? ?? '',
    userAvatar: m['userAvatar'] as String? ?? '',
    language: m['language'] as String? ?? 'zh-Hans',
    // 旧版只有 darkMode 开关:照原样搬过来。新键另起名字,因为正式版和测试版
    // 共用一份设置,旧版读到字符串的 darkMode 会读不了整个文件。
    darkTheme: darkThemes.contains(m['darkTheme'])
        ? m['darkTheme'] as String
        : switch (m['darkMode']) {
            true => 'on',
            false => 'off',
            _ => 'system',
          },
    darkFrom: ((m['darkFrom'] as num?) ?? 19 * 60).clamp(0, 1439).toInt(),
    darkTo: ((m['darkTo'] as num?) ?? 7 * 60).clamp(0, 1439).toInt(),
    uiScale: ((m['uiScale'] as num?) ?? 1)
        .clamp(minUiScale, maxUiScale)
        .toDouble(),
    tagSearchOnline: m['tagSearchOnline'] as bool? ?? true,
    navOrder: List.unmodifiable([
      for (final id in m['navOrder'] as List? ?? const []) '$id',
    ]),
    piercing: m['piercing'] as bool? ?? false,
    piercingPrompt: m['piercingPrompt'] as String? ?? '',
    piercingDocument: m['piercingDocument'] as bool? ?? false,
    piercingTool: m['piercingTool'] as bool? ?? false,
    piercingSaved: _piercingSaved(m),
    piercingName:
        m['piercingName'] as String? ??
        _piercingSaved(m).firstOrNull?.name ??
        '',
    // 工具调用的段和提示词的分开存(2026-11-26 用户要求);旧设置两边共用一张,
    // 照抄一份过来,用户删掉不要的。旧的工具调用模式挑的那段还是它。
    piercingToolSaved:
        _piercingList(m['piercingToolSaved']) ?? _piercingSaved(m),
    piercingToolName:
        m['piercingToolName'] as String? ??
        (m['piercingTool'] == true ? m['piercingName'] as String? : null) ??
        '',
    piercingRules: List.unmodifiable([
      for (final r in m['piercingRules'] as List? ?? const [])
        if (r is Map &&
            r['model'] is String &&
            piercingModes.contains(r['mode']))
          (
            model: r['model'] as String,
            mode: r['mode'] as String,
            name: r['name'] as String? ?? '',
          ),
    ]),
    layoutQuality: m['layoutQuality'] as String? ?? defaultLayoutQuality,
    layoutSnap: ((m['layoutSnap'] as num?) ?? defaultLayoutSnap)
        .clamp(minLayoutSnap, maxLayoutSnap)
        .toInt(),
    layoutRatio: m['layoutRatio'] as bool? ?? false,
    compressImages: m['compressImages'] as bool? ?? true,
    onlyTurnImages: m['onlyTurnImages'] == true,
    chatIdeas: m['chatIdeas'] as bool? ?? true,
    soulOn: m['soulOn'] as bool? ?? false,
    imageCheck: m['imageCheck'] as bool? ?? false,
    inputPolish: InputPolish.fromJson(m['inputPolish']),
    officialArt: m['officialArt'] as bool? ?? false,
    mangaStory: m['mangaStory'] as bool? ?? false,
    flowWeb: m['flowWeb'] as bool? ?? false,
    artSources: m['artSources'] is List
        ? List.unmodifiable((m['artSources'] as List).whereType<String>())
        : const ['moegirl', 'gelbooru', 'danbooru'],
    artVersions: ((m['artVersions'] as num?)?.toInt() ?? 1).clamp(1, 3),
    characterNl: m['characterNl'] == true,
    imageCheckLlmId: m['imageCheckLlmId'] as String?,
    imageCheckModel: m['imageCheckModel'] as String?,
    imageCheckTries: switch (m['imageCheckTries']) {
      final int n => n.clamp(1, maxImageCheckTries),
      _ => 1,
    },
    imageCheckTint: switch (m['imageCheckTint']) {
      final int n => n,
      _ => 0,
    },
    failover: failoverModes.contains(m['failover'])
        ? m['failover'] as String
        : failoverAll,
    llmRetries: ((m['llmRetries'] as int?) ?? 0).clamp(0, maxLlmRetries),
    llmTimeoutMinutes: ((m['llmTimeoutMinutes'] as int?) ?? 0).clamp(
      0,
      llmTimeoutChoices.last,
    ),
    autoArchiveDays: ((m['autoArchiveDays'] as int?) ?? 0).clamp(0, 365),
    seriesColors: Map.unmodifiable({
      if (m['seriesColors'] case final Map colors)
        for (final MapEntry(:key, :value) in colors.entries)
          if (key is String && value is int) key: value,
    }),
    seriesSort: seriesSorts.contains(m['seriesSort'])
        ? m['seriesSort'] as String
        : seriesSortRecent,
    blurImages: m['blurImages'] as bool? ?? false,
    // 旧设置里没有这一项:用过的人不再自动弹教程。
    tutorialSeen: m['tutorialSeen'] as bool? ?? true,
    mascot: m['mascot'] as bool? ?? false,
    autoApprove: m['autoApprove'] as bool? ?? false,
    contextPages: contextPageChoices.contains(m['contextPages'])
        ? m['contextPages'] as int
        : defaultContextPages,
    seriesGenerate: m['seriesGenerate'] as bool? ?? false,
    codexSpeed: codexSpeeds.contains(m['codexSpeed'])
        ? m['codexSpeed'] as String
        : '',
    thinking: thinkingLevels.contains(m['thinking'])
        ? m['thinking'] as String
        : 'medium',
    characterPreviews: m['characterPreviews'] as bool? ?? false,
    updateChannel: m['updateChannel'] == 'dev' ? 'dev' : 'main',
    // 旧配置里没有这一项才给默认的;用户删空了就是空的。
    quickActions: m['quickActions'] == null
        ? defaultQuickActions
        : List.unmodifiable([
            for (final a in (m['quickActions'] as List).cast<Map>())
              (
                label: a['label'] as String? ?? '',
                prompt: a['prompt'] as String? ?? '',
              ),
          ]),
    disabledSkills: {
      ...(m['disabledSkills'] as List? ?? const []).cast<String>(),
    }.difference(coreSkillIds),
    mcpServers: [
      for (final s in m['mcpServers'] as List? ?? const [])
        McpServer.fromJson(s as Map<String, dynamic>),
    ],
    disabledPlugins: {
      ...(m['disabledPlugins'] as List? ?? const []).cast<String>(),
    },
    pluginValues: {
      for (final e in (m['pluginValues'] as Map? ?? const {}).entries)
        if (e.value is Map)
          '${e.key}': Map<String, Object?>.unmodifiable(
            (e.value as Map).cast<String, Object?>(),
          ),
    },
    pluginApi: m['pluginApi'] == true,
    pluginApiPort: (m['pluginApiPort'] as num?)?.toInt() ?? 47860,
    imageBackend: m['imageBackend'] is String
        ? m['imageBackend'] as String
        : '',
    pluginSources: {
      if (m['pluginSources'] case final Map sources)
        for (final MapEntry(:key, :value) in sources.entries)
          if (value is String) '$key': value,
    },
    comfy: ComfySettings.fromJson(m['comfy']),
  );
}

/// [AppConfig.toJson] 的正文。`toJson` 本身得留在类里:`jsonEncode` 只认类自己的方法。
extension on AppConfig {
  Map<String, dynamic> _toJson() => {
    'llms': [for (final l in llms) l.toJson()],
    'activeLlmId': activeLlmId,
    'polishLlmId': polishLlmId,
    'sideLlmId': sideLlmId,
    'activeModel': activeModel,
    'sideModel': sideModel,
    'storyLlmId': storyLlmId,
    'storyModel': storyModel,
    if (sidePresetId.isNotEmpty) 'sidePresetId': sidePresetId,
    'sidePiercing': sidePiercing,
    'sidePiercingMode': sidePiercingMode,
    'sidePiercingName': sidePiercingName,
    'webSearch': webSearch,
    'webSearchLlmIds': webSearchLlmIds,
    'mtOrder': mtOrder,
    'mtEnabled': mtEnabled.toList(),
    'mtAttempts': mtAttempts,
    'mtTimeoutSeconds': mtTimeoutSeconds,
    'fields': fields,
    'paraphrase': paraphrase,
    'presets': [for (final p in presets) p.toJson()],
    'activePresetId': activePresetId,
    'presetsVersion': _presetsVersion,
    'fontLatin': fontLatin,
    'fontCjk': fontCjk,
    'agentAvatar': agentAvatar,
    'userAvatar': userAvatar,
    'language': language,
    'darkTheme': darkTheme,
    'darkMode': darkTheme == 'on', // 给还只认这个键的旧版看。
    'darkFrom': darkFrom,
    'darkTo': darkTo,
    'uiScale': uiScale,
    if (navOrder.isNotEmpty) 'navOrder': navOrder,
    'disabledSkills': disabledSkills.toList(),
    'tagSearchOnline': tagSearchOnline,
    'piercing': piercing,
    'piercingPrompt': piercingPrompt,
    'piercingDocument': piercingDocument,
    'piercingTool': piercingTool,
    'piercingSaved': _piercingJson(piercingSaved),
    'piercingName': piercingName,
    'piercingToolSaved': _piercingJson(piercingToolSaved),
    'piercingToolName': piercingToolName,
    'piercingRules': [
      for (final r in piercingRules)
        {'model': r.model, 'mode': r.mode, 'name': r.name},
    ],
    'layoutQuality': layoutQuality,
    'layoutSnap': layoutSnap,
    'layoutRatio': layoutRatio,
    'compressImages': compressImages,
    if (onlyTurnImages) 'onlyTurnImages': true,
    'chatIdeas': chatIdeas,
    'soulOn': soulOn,
    'imageCheck': imageCheck,
    'inputPolish': inputPolish.toJson(),
    'officialArt': officialArt,
    'mangaStory': mangaStory,
    'flowWeb': flowWeb,
    'artSources': artSources,
    'artVersions': artVersions,
    'characterNl': characterNl,
    'imageCheckLlmId': ?imageCheckLlmId,
    'imageCheckModel': ?imageCheckModel,
    'imageCheckTries': imageCheckTries,
    'imageCheckTint': imageCheckTint,
    'failover': failover,
    'llmRetries': llmRetries,
    'llmTimeoutMinutes': llmTimeoutMinutes,
    'autoArchiveDays': autoArchiveDays,
    'seriesColors': seriesColors,
    'seriesSort': seriesSort,
    'blurImages': blurImages,
    'tutorialSeen': tutorialSeen,
    'mascot': mascot,
    'autoApprove': autoApprove,
    'contextPages': contextPages,
    'seriesGenerate': seriesGenerate,
    'thinking': thinking,
    if (codexSpeed.isNotEmpty) 'codexSpeed': codexSpeed,
    'characterPreviews': characterPreviews,
    'updateChannel': updateChannel,
    'quickActions': [
      for (final a in quickActions) {'label': a.label, 'prompt': a.prompt},
    ],
    'mcpServers': [for (final s in mcpServers) s.toJson()],
    'disabledPlugins': disabledPlugins.toList(),
    'pluginValues': pluginValues,
    'pluginApi': pluginApi,
    'pluginApiPort': pluginApiPort,
    'imageBackend': imageBackend,
    'pluginSources': pluginSources,
    'comfy': comfy.toJson(),
  };
}

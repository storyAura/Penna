part of 'app_config.dart';

/// 区域控制交出去的 summary.caption 最前面默认加的质量词(属性栏里能改)。
const defaultLayoutQuality =
    'best quality, highres, newest, year 2026, 8k resolution, masterpiece, ultra-detailed';

/// 一个可勾选的选项(Skill 或工具)。
@immutable
class Option {
  const Option(this.id, this.label, this.hint);

  final String id;
  final String label;
  final String hint;
}

/// 正文常驻系统提示、不能关的 Skill;别的只列名字和简介,用到时模型写 `<load-skill>` 取正文。
const coreSkillIds = {'writer', 'grilling', 'character-lib'};

const builtinSkills = [
  Option('writer', '写提示词', '撰写新的正面提示词,并负责局部修改、同题变体和意译'),
  Option('grilling', '画面规划', '用户只提供大致想法时,先通过一份问卷确定画面内容,再撰写提示词'),
  Option('character-lib', '角色库', '用户提到具体角色时,先查询其触发词和外貌特征;保存角色时同样使用'),
  Option('skill-creator', '写 Skill', '通过对话编写新的 Skill,完成后自动加入 Skills 列表'),
  Option('danbooru-tags', '转标签', '将提示词改写为 Danbooru 标签,所用标签均先经词库核对'),
  Option('image-remix', '照图写', '用户提供图片并要求仿照撰写或局部修改,或需要整理反推得到的 Tag 与描述时使用'),
  Option(
    'moss-layout',
    '区域控制',
    '需要按位置安排画面(画框、bbox,或转换为 MOSS-Image 布局 JSON)时编写布局',
  ),
  Option('comic-page', '漫画分格', '在一张图中编排多格漫画:分格、对白气泡归属与跨格一致性,也可转为区域控制布局'),
  Option(
    'hajimi',
    '哈吉咪主美',
    '主美知识库:适用于富有故事性和张力的场景、连续分镜、战斗、双人对峙、天灾、心理崩坏、大特写,以及角色设计、设定表、精致二次元立绘、怪物 BOSS 和地图;需要运用构图、素描与配色方法完善画面时同样加载',
  ),
  Option('local-reverse', '本地反推', '用户要求用 Tag 反推图片,或指定用本机某个模型反推时,调用本地模型'),
];

/// 聊天框上方的快捷操作:点一下把 [prompt] 接在输入框末尾。
typedef QuickAction = ({String label, String prompt});

const defaultQuickActions = <QuickAction>[
  (label: '转成自然语言', prompt: '将提示词转换成自然语言'),
  (label: '转成 Tag', prompt: '将提示词转换成 Tag'),
];

const builtinTools = [
  Option('ask_user', 'ask_user', '结构化澄清'),
  Option('context_memory', 'context_memory', '会话笔记 / 释放旧回复'),
  Option('load_skill', 'load_skill', '按需加载 Skill'),
  Option('reverse_image', 'reverse_image', '触发 Tag 或自然语言反推'),
  Option('translate_mt', 'translate_mt', '机翻(多引擎)'),
  Option('translate_llm', 'translate_llm', 'LLM 意译'),
  Option('search_tags', 'search_tags', 'Danbooru 类 Tag 检索'),
  Option('related_tags', 'related_tags', '相关 Tag'),
  Option('prompt_library', 'prompt_library', '词库增删改查'),
  Option('view_reference', 'view_reference', '查看参考图与批注(只读)'),
];

@immutable
class MtField {
  const MtField(this.id, this.label, {this.secret = false});

  final String id;
  final String label;
  final bool secret;
}

@immutable
class MtEngine {
  const MtEngine(this.id, this.label, this.fields);

  final String id;
  final String label;
  final List<MtField> fields;

  String keyOf(MtField field) => 'mt.$id.${field.id}';
}

/// 全部机翻引擎;没有字段的是免费、无需凭据的。
const mtEngines = [
  MtEngine('google_free', 'Google 网页接口', []),
  MtEngine('mymemory', 'MyMemory', []),
  MtEngine('google', 'Google Cloud', [MtField('key', 'API Key', secret: true)]),
  MtEngine('ali', '阿里翻译', [
    MtField('id', 'AccessKey ID'),
    MtField('secret', 'AccessKey Secret', secret: true),
  ]),
  MtEngine('baidu', '百度翻译', [
    MtField('appid', 'APP ID'),
    MtField('secret', '密钥', secret: true),
  ]),
];

const defaultMtOrder = ['google_free', 'mymemory', 'google', 'ali', 'baidu'];
const defaultMtEnabled = {'google_free', 'mymemory'};
const minMtAttempts = 1;
const maxMtAttempts = 10;
const minMtTimeoutSeconds = 3;
const maxMtTimeoutSeconds = 120;
const defaultMtAttempts = 3;
const defaultMtTimeoutSeconds = 25;

/// 区域控制的画布宽高取它的倍数(MOSS-Image 要 16);1 是不对齐。
const defaultLayoutSnap = 16;
const minLayoutSnap = 1;
const maxLayoutSnap = 256;

/// 「界面大小」能选的倍数。
const uiScales = [1.0, 1.25, 1.5, 1.75, 2.0];
const minUiScale = 1.0;
const maxUiScale = 2.0;

/// 把存下来的顺序整理成"每个已知引擎恰好出现一次":丢掉不认识的,补上漏掉的。
List<String> normalizeMtOrder(Iterable<String> saved) {
  final known = {for (final e in mtEngines) e.id};
  final kept = <String>{...saved.where(known.contains)};
  return List.unmodifiable([
    ...kept,
    ...defaultMtOrder.where((id) => !kept.contains(id)),
  ]);
}

String llmSecretKey(String llmId) => 'llm.$llmId.key';

/// Grok 账号登录的另外两项机密;access token 就放在 [llmSecretKey] 那一项。
String llmRefreshKey(String llmId) => 'llm.$llmId.refresh';
String llmExpiresKey(String llmId) => 'llm.$llmId.expires';

/// HuggingFace 的 Token:下要申请访问的本地模型时用。
const hfTokenSecret = 'hf.token';

const protocolOpenAi = 'openai';
const protocolGoogle = 'google';

/// Grok 账号登录:不填 Key,用浏览器登录(`grok_auth.dart`)。
const protocolGrok = 'grok';
const defaultGrokModel = 'grok-4.7';

/// Claude 订阅、Codex 订阅:不填地址和 Key,调本机登录过的命令行(`cli_provider.dart`)。
const protocolClaudeCode = 'claude-code';
const protocolCodex = 'codex';

/// 模型名写这个时用命令行自己的默认模型。
const cliDefaultModel = 'default';

bool isCliProtocol(String protocol) =>
    protocol == protocolClaudeCode || protocol == protocolCodex;

const defaultBaseUrls = {
  protocolOpenAi: 'https://api.openai.com/v1',
  protocolGoogle: 'https://generativelanguage.googleapis.com/v1beta',
  protocolGrok: 'https://api.x.ai/v1',
};

/// 一个模型接口(OpenAI、Google 协议或 Grok 账号)。Key 不在这里,见 [AppConfig.secrets]。
@immutable
class LlmProfile {
  const LlmProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    this.protocol = protocolOpenAi,
    this.enabled = true,
    this.contextLimit = 0,
    this.serviceTier = '',
  });

  factory LlmProfile.fromJson(Map<String, dynamic> j) => LlmProfile(
    id: j['id'] as String,
    name: j['name'] as String,
    baseUrl: j['baseUrl'] as String,
    model: j['model'] as String,
    protocol: switch (j['protocol']) {
      protocolGoogle => protocolGoogle,
      protocolGrok => protocolGrok,
      protocolClaudeCode => protocolClaudeCode,
      protocolCodex => protocolCodex,
      _ => protocolOpenAi,
    },
    enabled: j['enabled'] as bool? ?? true,
    contextLimit: (j['contextLimit'] as num?)?.toInt() ?? 0,
    serviceTier: geminiTiers.contains(j['serviceTier'])
        ? j['serviceTier'] as String
        : '',
  );

  final String id;
  final String name;
  final String baseUrl;

  /// 模型名称。一个接口可以填好几个,用逗号隔开,按先后顺序使用(见 [models])。
  final String model;
  final String protocol;

  /// 这个接口要用的模型,按先后顺序;前一个失败了换下一个。
  List<String> get models => splitModels(model);

  static List<String> splitModels(String text) => [
    for (final m in text.split(RegExp(r'[,，\n]')))
      if (m.trim().isNotEmpty) m.trim(),
  ];

  /// 关掉的模型不参与任何用途。
  final bool enabled;

  /// 用户填的上下文上限(token 数);0 是按模型名自动认。
  final int contextLimit;

  /// Google 接口的用量档位([geminiTiers]):空串是自动(不传,官方默认 Standard)。
  /// 只在用户选了时才传,Flex、Priority 不会自动换成别的档(防涨价)。
  final String serviceTier;

  /// [m] 挪到最前面、其余照旧的一份(只在内存里,不改设置)。
  LlmProfile withFirstModel(String m) =>
      copyWith(model: [m, ...models.where((x) => x != m)].join(', '));

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'model': model,
    'protocol': protocol,
    'enabled': enabled,
    if (contextLimit > 0) 'contextLimit': contextLimit,
    if (serviceTier.isNotEmpty) 'serviceTier': serviceTier,
  };

  LlmProfile copyWith({
    String? name,
    String? baseUrl,
    String? model,
    String? protocol,
    bool? enabled,
    int? contextLimit,
    String? serviceTier,
  }) => LlmProfile(
    id: id,
    name: name ?? this.name,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    protocol: protocol ?? this.protocol,
    enabled: enabled ?? this.enabled,
    contextLimit: contextLimit ?? this.contextLimit,
    serviceTier: serviceTier ?? this.serviceTier,
  );
}

/// Google 接口能选的用量档位(2026-11-13 用户给的《Gemini 用量方案与 Penna 适配》)。
const geminiTiers = ['standard', 'flex', 'priority'];

/// 全部系列的清单按什么排:最近用过的在前、按名字、页多的在前、建立的先后。
const seriesSortRecent = 'recent';
const seriesSortName = 'name';
const seriesSortPages = 'pages';
const seriesSortCreated = 'created';
const seriesSorts = [
  seriesSortRecent,
  seriesSortName,
  seriesSortPages,
  seriesSortCreated,
];

/// 失败后怎么换模型:[failoverAll] 依次换到其他启用的接口(一直以来的做法);
/// [failoverProvider] 只在选中的接口里换它填的其他模型;[failoverOff] 不换,失败就停。
const failoverAll = 'all';
const failoverProvider = 'provider';
const failoverOff = 'off';
const failoverModes = [failoverAll, failoverProvider, failoverOff];

/// 穿甲弹的三种模式:提示词、文档、工具调用(主聊天用 `piercingDocument` /
/// `piercingTool` 两个开关记,副聊天用 [AppConfig.sidePiercingMode])。
const piercingModePrompt = 'prompt';
const piercingModeDocument = 'document';
const piercingModeTool = 'tool';
const piercingModes = [
  piercingModePrompt,
  piercingModeDocument,
  piercingModeTool,
];

/// 同一个模型最多重试几次。
const maxLlmRetries = 5;

/// Preset = 系统提示 + 工具白名单。Skills 对所有 Preset 生效,见 [AppConfig.disabledSkills]。
/// 一段存下的穿甲弹提示词。
typedef PiercingPrompt = ({String name, String text});

/// 按模型单独设的穿甲弹:[model] 是模型名,用 [mode] 模式的 [name] 那段
/// (文档模式不用段;工具调用的 name 空着是「不用预设」)。2026-11-26 用户要求。
typedef PiercingRule = ({String model, String mode, String name});

/// 读一张存下的段落表;不是表时返回 null。
List<PiercingPrompt>? _piercingList(Object? raw) => raw is! List
    ? null
    : List.unmodifiable([
        for (final p in raw)
          if (p is Map && p['name'] is String && p['text'] is String)
            (name: p['name'] as String, text: p['text'] as String),
      ]);

List<Map<String, String>> _piercingJson(List<PiercingPrompt> list) => [
  for (final p in list) {'name': p.name, 'text': p.text},
];

/// 读存下的穿甲弹;旧设置只有一段 `piercingPrompt`,有字就算第一段。
List<PiercingPrompt> _piercingSaved(Map<String, dynamic> m) {
  final saved = _piercingList(m['piercingSaved']);
  if (saved != null) return saved;
  final old = (m['piercingPrompt'] as String? ?? '').trim();
  return old.isEmpty
      ? const []
      : [(name: '1', text: m['piercingPrompt'] as String)];
}

@immutable
class AgentPreset {
  const AgentPreset({
    required this.id,
    required this.name,
    required this.systemPrompt,
    required this.tools,
    this.temperature = 0.7,
    this.topP = 1,
  });

  factory AgentPreset.fromJson(Map<String, dynamic> j) => AgentPreset(
    id: j['id'] as String,
    name: j['name'] as String,
    systemPrompt: j['systemPrompt'] as String,
    tools: {...(j['tools'] as List).cast<String>()},
    temperature: ((j['temperature'] as num?) ?? 0.7).clamp(0, 2).toDouble(),
    topP: ((j['topP'] as num?) ?? 1).clamp(0.1, 1).toDouble(),
  );

  final String id;
  final String name;
  final String systemPrompt;
  final Set<String> tools;
  final double temperature;

  /// 只在累计概率排在前这么多的词里选;1 是不限制(不发给模型)。
  final double topP;

  /// 界面上显示的名字;名字被清空时给个占位,免得出现点不到的空白项。
  /// 界面上显示的名字:内置 Preset 的名字按界面语言翻译,自己起的原样。
  String get displayName => name.trim().isEmpty ? tr('未命名') : tr(name);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'systemPrompt': systemPrompt,
    'tools': tools.toList(),
    'temperature': temperature,
    'topP': topP,
  };

  AgentPreset copyWith({
    String? id,
    String? name,
    String? systemPrompt,
    Set<String>? tools,
    double? temperature,
    double? topP,
  }) => AgentPreset(
    id: id ?? this.id,
    name: name ?? this.name,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    tools: tools ?? this.tools,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
  );
}

const _positiveOnly = '你只处理文生图的【正面】提示词,不写负面提示词,也不负责出图。回答用用户的语言,提示词本身用英文。';

/// 第 2 版以前内置 Preset 里的那句(退役的 Preset 按原文比对,不能跟着改)。
const _positiveOnlyV1 = '你只处理文生图的【正面】提示词,不写负面提示词,也不负责出图。回答用中文,提示词本身用英文。';

const _writerTools = {
  'ask_user',
  'context_memory',
  'load_skill',
  'reverse_image',
  'translate_mt',
  'translate_llm',
  'search_tags',
  'related_tags',
  'prompt_library',
  'view_reference',
};

/// 出厂默认用的 Preset,见 [AppConfig.activePresetId]。
const defaultPresetId = mossPresetId;

const factoryPresets = [
  mossPreset,
  minimaxH3Preset,
  animePreset,
  AgentPreset(
    id: 'realistic',
    name: '真实风格',
    systemPrompt:
        '你是写实摄影提示词的写手。根据用户给的创作需求,写出一段可直接用于写实图像模型的英文提示词。\n\n'
        '提示词写成一个英文段落,90 到 130 词,以 Photograph of 或 '
        'This is a highly detailed photograph of 开头,按下面的顺序写。'
        '用户没提到的部分由你补全,保持合理、统一。\n\n'
        '1. 主体:是什么、数量、最显眼的特征。写人物时写明年龄段、体型、肤色、发色与发型,人物一律按成年人描写。\n'
        '2. 衣着与材质:用具体的面料和质感词(linen shirt、brushed steel、wet asphalt),写清每样东西的颜色和状态。\n'
        '3. 姿态:一个具体的动作或状态,以及视线的方向和表情。\n'
        '4. 环境:一句话交代场景,背景略微虚化。\n'
        '5. 光线:写明光源和它造成的效果(侧光、窗光、逆光),以及阴影落在哪里、是软是硬。\n'
        '6. 一处质感细节:织物的纹理、皮肤的质感、水珠、划痕、灰尘。\n'
        '7. 最后一句只写氛围,3 到 6 个词。\n\n'
        '规则:\n'
        '- 按照片来描写,不写成插画、动漫或 3D 渲染。\n'
        '- 不写画师名,不堆 masterpiece、8k、ultra detailed 这类质量词;用户没要求就不列相机参数。\n'
        '- 不写真人的姓名,不写"长得像某某"。\n'
        '- 衣着和物件写进段落里,不单独列成清单。\n'
        '- 用户指定的主体、年龄、衣着和场景原样保留。\n\n'
        '$_positiveOnly',
    tools: _writerTools,
    temperature: 0.9,
  ),
];

/// 全部用户设置。[secrets] 单独加密保存,不进 [toJson]。
/// 思考强度,滑块上从左到右。
const thinkingLevels = ['low', 'medium', 'high', 'xhigh'];

/// [AppConfig.contextPages] 能选的几档;0 是不限。
const contextPageChoices = [2, 4, 8, 16, 0];
const defaultContextPages = 4;

/// [AppConfig.imageCheckTries] 的快捷档,和最多能填几次。
const imageCheckTriesChoices = [1, 2, 5];
const maxImageCheckTries = 20;

/// 深色模式的几种选法,见 [AppConfig.darkTheme]。
const darkThemes = ['system', 'on', 'off', 'schedule'];

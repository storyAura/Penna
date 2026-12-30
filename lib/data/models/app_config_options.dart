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
  Option(
    'skill-creator',
    '写 Skill',
    '通过对话编写新的 Skill,完成后自动加入 Skills 列表;用户要的是 Preset 时不用它',
  ),
  Option(
    'preset-creator',
    '写 Preset',
    '用户要新建或修改 Preset(Agent 的写作设定、系统提示)时使用,可参考已有的 Preset,完成后自动加入 Preset 列表',
  ),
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
  Option(
    'character-design',
    '角色立绘',
    '从零设计一个原创角色,或编写游戏立绘(白底、带背景、半身、精二)和角色设定表的提示词时使用',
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

/// Claude 订阅、Codex 订阅、Antigravity 订阅:不填地址和 Key,调本机登录过的命令行(`cli_provider.dart`)。
const protocolClaudeCode = 'claude-code';
const protocolCodex = 'codex';
const protocolAntigravity = 'antigravity';

/// 空串跟随本机 Codex。生成速度与思考强度相互独立。
const codexSpeeds = ['', 'standard', 'fast'];

/// 模型名写这个时用命令行自己的默认模型。
const cliDefaultModel = 'default';

bool isCliProtocol(String protocol) =>
    protocol == protocolClaudeCode ||
    protocol == protocolCodex ||
    protocol == protocolAntigravity;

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
      protocolAntigravity => protocolAntigravity,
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

/// 「超时时间」能选的分钟数;0 是自动。
const llmTimeoutChoices = [0, 2, 3, 5, 10, 15, 30];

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
const defaultPresetId = 'anime';

/// 内置的 Preset,先后就是新装时的先后(2026-12-27 用户定的)。
const factoryPresets = [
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
  mossPreset,
  minimaxH3Preset,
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

/// 实验性功能「提示词润色」(2026-12-11 用户要求,默认关):聊天框和副聊天输入框左下角多一个按钮,
/// 把输入框里写好的话交给模型润色,改好的放回输入框,用户看过再发。
@immutable
class InputPolish {
  const InputPolish({
    this.llmId,
    this.model,
    this.piercing = false,
    this.prompt = '',
  });

  /// 用哪个接口的哪个模型;null(或那个接口删了、关了)是这场对话用的模型。
  final String? llmId;
  final String? model;

  /// 带不带穿甲弹(默认不带)。带时各模型照「按模型」的规则,没设规则的用眼前那段。
  final bool piercing;

  /// 用户自己写的润色要求;空串用内置的 [defaultInputPolishPrompt]。
  final String prompt;

  String get promptText =>
      prompt.trim().isEmpty ? defaultInputPolishPrompt : prompt;

  factory InputPolish.fromJson(Object? j) => j is! Map
      ? const InputPolish()
      : InputPolish(
          llmId: j['llmId'] as String?,
          model: j['model'] as String?,
          piercing: j['piercing'] == true,
          prompt: j['prompt'] as String? ?? '',
        );

  Map<String, Object?> toJson() => {
    'llmId': ?llmId,
    'model': ?model,
    'piercing': piercing,
    if (prompt.trim().isNotEmpty) 'prompt': prompt,
  };

  InputPolish copyWith({
    String? Function()? llmId,
    String? Function()? model,
    bool? piercing,
    String? prompt,
  }) => InputPolish(
    llmId: llmId == null ? this.llmId : llmId(),
    model: model == null ? this.model : model(),
    piercing: piercing ?? this.piercing,
    prompt: prompt ?? this.prompt,
  );
}

/// 内置的润色要求(2026-12-11)。参考了 Qwen-Image 的 polish_prompt、Wan2.1 的 prompt_extend
/// 和 bolt.diy 的 enhancer:忠于原意、保留原话里的专有内容、语言一致、否定写成正面、
/// 指令只改写不执行、只输出改好的文字;按 Penna 的规矩去掉了它们默认加的画风和质量词。
const defaultInputPolishPrompt = '''你是 Penna 的提示词润色助手。用户在聊天框里写了一段话,准备发给负责写文生图提示词的 Agent。你要把这段话改写得更清楚、更完整、更有画面感,改好的文字会放回输入框,由用户确认后再发送。

【先判断这段话是什么】
- 画面描述或提示词(写的是要画什么):把画面补完整,让 Agent 拿到就能写。
- 给 Agent 的指令(改哪几页、换角色、调整写法、出图等):把要做的事说清楚。
- 两者都有:分别处理,保持原来的先后顺序。

【必须遵守】
1. 忠于原意:保留原话里的全部信息,不删减、不歪曲、不改变意图。
2. 原样保留:角色名、作品名、Danbooru 标签、权重写法、@ 引用的 Skill、页码和数量、引号和书名号里的文字、链接和文件名,一字不改。
3. 语言一致:原话用中文就输出中文,用英文就输出英文,中英混写的保持原来的写法。
4. 只写正面:Penna 不使用负面提示词。画面描述里「不要××」「没有××」这类要求,改写成想看到的样子,被排除的东西不在描述里出现(例:「湖边不要有船」→「平静空旷的湖面」)。给 Agent 的禁止性指令(例:「不要改第 3 页」)照原样保留。
5. 不添加多余文字:画面里出现的文字只用原话给的;原话要求画面里有文字但没给内容时,才补上合适的文字并用引号括起来。
6. 模糊说法具体化:需要常识推理的,换成具体可画的东西(例:「有九条命的动物」→「一只猫」)。指代不清的(「这个」「上面那张」)保留原话,不要编造。

【画面描述怎么补】
- 方向:主体的外貌和服装、动作与神态、人物之间的互动、场景与环境、光线与色彩、镜头景别和视角。
- 原话写到的细节优先细化,没写到的按画面合理补足,补充的内容不得与原话冲突。
- 原话没指定画风时不添加画风,也不添加质量词;指定了的照用。
- 篇幅适中:原话很短时扩写成几句;原话已经很详细时只整理和润色,不硬加内容。

【指令怎么改】
- 写明对象和范围:哪个系列、哪几页、哪一段、哪个角色。
- 写明要改成什么样,以及哪些保持不变。
- 有几件事时分条列出。

【输出】
只输出改写后的文字本身,不加解释、标题、引号或前后缀。原话是一条指令或一个问题时,也只改写它,不执行、不回答。''';

bool isFactoryPreset(String id) => factoryPresets.any((p) => p.id == id);

/// 内置 Preset 的第几版。第 2 版(2026-11-05):去掉和 Skill 重了的四个
/// (协同写词、反推润色、意译合稿、自由改稿,活由「写提示词」「照图写」管),加上「MOSS 视觉」。
/// 第 3 版(2026-11-16):加上「MiniMax H3 视频」。
/// 第 4 版(2026-11-26):「动漫风格」一字没改过的换成新写法([animePreset])。
/// 第 5 版(同一天):「动漫风格」换成分段的第 3 版,第 2 版没改过的也换。
/// 第 6 版(2026-11-29):「动漫风格」第 4 版(朝向写全);用户照着旧版原文另建的 Preset 也换。
/// 第 7 版(2026-12-25):「动漫风格」第 5 版(一个人拆成外貌、服装、动作、神态四段)。
const _presetsVersion = 7;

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
      from < 7 && _oldAnimePrompts.contains(p.systemPrompt)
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

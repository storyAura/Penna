part of 'studio_view_model.dart';

/// 作品不可变,因此同名系列、同页号的替换以及手动编辑都能区分。
typedef MangaTarget = (MangaProject, int, int);

// 作品不可变。同一部作品可能有多场对话中断,只在存取这些回复时算一次。
final _mangaDigests = Expando<String>();

// 中断的回复可以切到历史里,也能翻回旧版本。跟着回复记目标,不让聊天记录
// 长期持有已经被替换的整部作品。
final _pausedManga = Expando<(WeakReference<MangaProject>, int, int)>();

void _rememberTarget(ChatMessage reply, MangaTarget? target) {
  if (target case (final project, final series, final page)) {
    _pausedManga[reply] = (WeakReference(project), series, page);
  }
}

MangaTarget? _targetOf(ChatMessage reply) {
  final saved = _pausedManga[reply];
  final project = saved?.$1.target;
  return project == null ? null : (project, saved!.$2, saved.$3);
}

/// 漫画分镜工作台那场对话([StudioViewModel.manga] 不为空):系统提示讲分镜,
/// 回复里的 `<storyboard>` 放进分镜作品,不碰成稿。
extension StudioManga on StudioViewModel {
  bool get mangaOnly => manga != null;

  MangaTarget? get mangaTarget => manga == null
      ? null
      : (manga!.project, manga!.seriesIndex, manga!.pageIndex);

  // 作品和聊天分开落盘,重启时要能识别画板单独保存过的情况。
  String get _mangaStamp {
    final (project, series, page) = mangaTarget!;
    final digest = _mangaDigests[project] ??= sha256
        .convert(utf8.encode(jsonEncode(project.toJson())))
        .toString();
    return '$series/$page/$digest';
  }

  /// 正在「故事」里,而且写故事单独选了模型:这场对话这时用它。
  bool get onStoryLlm {
    final cfg = config.config;
    return mangaOnly && cfg.mangaStory && manga!.storyMode && cfg.storyLlmOn;
  }

  /// 这场对话眼前依次尝试的模型。
  List<LlmProfile> get chatChain =>
      onStoryLlm ? config.config.storyChain : config.config.agentChain;

  /// 「故事」模式的写法:实验性功能「创意生成」开着时才教。
  String get _storyGuide =>
      mangaOnly && config.config.mangaStory ? mangaStoryGuide : '';

  String _mangaSystemPrompt(AppConfig cfg, AgentPreset preset) => [
    _mangaAgentPrompt,
    _storyGuide,
    '【用户当前的 Preset】只参考其中的画风和用词:\n${preset.systemPrompt}',
    builtinSkillList.firstWhere((s) => s.id == 'character-lib').body,
    _characterPrompt,
    findArtGuide,
    soulGuide,
    webSearchGuide,
    _posePrompt,
    localGuide,
    manga!.agentView,
  ].where((s) => s.isNotEmpty).join('\n\n');

  String get _mangaAgentPrompt =>
      '你是 Penna「漫画分镜工作台」的分镜 Agent。用户在这里设计漫画分镜:左边是设定'
      '(作品名、世界观与画风、角色和外貌),中间是一页页的分格,每格有景别、角度、出场角色、动作和台词。'
      '你的活:按设定和用户说的剧情,把剧情拆成一页页、一格格的分镜;用户只给了设定、没说剧情时,先用 <options> 问清要讲什么。\n'
      '- 每格只讲一件事(交代环境、一个动作、一个反应、一个特写、一句台词);一格里有两个动作就拆成两格。\n'
      '- 每页 3 到 7 格;主格一两个(emphasis 写 70 以上,程序会把它排成大格),反应、小动作写 30 左右。\n'
      '- 镜头像拍电影:一场戏开头先远景或全景交代在哪,情绪升高时景别一格比一格近,中间插反应或特写打节奏;'
      '同一场戏里人物在画面里的左右不对调;每页最后一格留个钩子,让人想翻页。\n'
      '- 台词原文写全,一个气泡一两句短话;旁白的 speaker 写「旁白」。\n'
      '- 出场角色只用设定里的名字。用户在对话里给了设定(角色外貌、世界观)而左边还没有时,'
      '写进 storyboard 的 title、setting、characters(只写新增或改动的角色),程序会补进左边的设定。\n'
      '- 【角色】里外貌是空的、或新出场的角色:作品里的角色先用 <search-character> 查角色库,'
      '拿到结果后在 storyboard 的 characters 里给每个这样的角色写 look:'
      '照查到的「外貌」和「服装」写成一串英文特征词(发型发色、瞳色、体型、标志物、服装),不写名字和作品名;'
      '查不到的照用户的描述写。外貌不要留空,交给区域控制和工作台时就靠它。\n'
      '写分镜时在回复最后写:\n'
      '<$storyboardTag>{"pages": [{"page": 1, "note": "这一页讲什么", "panels": ['
      '{"framing": "全景", "angle": "平视", "cast": ["阿禾"], "action": "推开店门走进来", '
      '"lines": [{"speaker": "阿禾", "text": "有人吗?"}], "emphasis": 40}]}]}</$storyboardTag>\n'
      '- page 是第几页(从 1 数),写到还没有的页会自动加页;一页的 panels 按阅读顺序写全。只写要改的页。\n'
      '- 格数和那页现在不一样时程序按 emphasis 重新分格;一样时只换内容。标着 locked 的格不会被改,照抄原样。\n'
      '- framing 用:${mangaFramings.join('、')};angle 用:${mangaAngles.join('、')}。\n'
      '- 格里画着出场角色的人偶参考。要指定谁摆什么姿势,在那一格写 "poses": {"阿禾": "叉腰"};'
      '姿势只能用这些:${mangaPoses.map((p) => p.name).join('、')}。不写就按 action 里的字自动认。\n'
      '- 正文只用一两句说做了什么,不要把分镜在正文里再抄一遍。分镜本身不出图:'
      '用户要出图时,告诉他点顶栏的「出图」,或在「交出去」里选「交给区域控制」(整页一张图,带格子的框)、「交给工作台」(整页写成一张多格漫画的提示词)。';

  /// 副聊天的系统提示里带的:分镜的写法和眼前的作品。
  String get mangaGuide => mangaOnly
      ? [
          _mangaAgentPrompt,
          _storyGuide,
          manga!.agentView,
        ].where((s) => s.isNotEmpty).join('\n\n')
      : '';

  /// 一条回复里完整的 `<storyboard>` 放进分镜;返回要记在回复上的话(主聊天、副聊天共用)。
  /// [chat] 是那场对话,从里面找这条回复答的是用户的哪句话。
  String? placeStoryboard(
    String reply,
    List<ChatMessage> chat,
    MangaTarget? target,
  ) => manga?.applyReply(
    splitNewSkill(reply).prose,
    current: target == mangaTarget,
    said:
        chat.where((m) => m.fromUser && !m.tool).lastOrNull?.text.trim() ?? '',
  );

  /// 回复正常结束时:完整的 `<storyboard>` 放进分镜,记一句在回复上。
  void _deliverManga() {
    if (manga == null || _messages.isEmpty) return;
    final note = placeStoryboard(_messages.last.text, _messages, _mangaTarget);
    if (note != null && note.isNotEmpty) _note(note);
  }
}

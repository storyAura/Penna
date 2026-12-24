part of 'studio_view_model.dart';

/// 小人搭配那张参考图的文件名:Agent 靠它认出这张只看搭配,不学画法。
const makerPicture = 'doll.png';

/// 角色创作工作台那场对话([StudioViewModel.maker] 不为空):系统提示讲设计角色,
/// 回复里的 `<character-design>` 放进搭着的角色,写好的提示词按需要出图,不碰成稿。
extension StudioMaker on StudioViewModel {
  bool get makerOnly => maker != null;

  /// 这场对话属于某个专门的工作台(漫画分镜、角色创作),不写成稿。
  bool get benchOnly => mangaOnly || makerOnly;

  /// 这轮说的是哪个角色:用户发话时眼前的那个,查资料再接着写时不换。
  void _aimDesign() {
    if (_toolRounds == 0) _designId = maker?.design.id;
  }

  String _makerSystemPrompt(AppConfig cfg, AgentPreset preset) => [
    _makerAgentPrompt,
    characterDesignSkillBody,
    '【用户当前的 Preset】只参考其中的画风和用词:\n${preset.systemPrompt}',
    builtinSkillList.firstWhere((s) => s.id == 'character-lib').body,
    _characterPrompt,
    findArtGuide,
    soulGuide,
    webSearchGuide,
    localGuide,
    if (side?.messages.isNotEmpty ?? false) sideNoteForMain,
    maker!.agentView(_designId),
  ].where((s) => s.isNotEmpty).join('\n\n');

  String get _makerAgentPrompt {
    final slots = [
      for (final p in makerParts)
        '- ${p.name}:${[for (final d in p.dims) '${d.id} ${d.name}'].join(';')}',
    ].join('\n');
    return '你是 Penna「角色创作工作台」的角色设计 Agent。用户在这里从头搭一个角色:左边是一格格的部位'
        '(头发、眼睛、外套……),每格能挑词、挑颜色;下面的提词器把选好的拼成标签;你帮他配、帮他改,'
        '再写成提示词出图,最后写好设定存进角色库。\n'
        '要改搭配、写描述、写设定、写出图提示词时,在回复最后写一个 <$characterDesignTag>,里面是 JSON,'
        '只写这次要改的项,没写的原样留着:\n'
        '<$characterDesignTag>{"slots": {"hat.kind": {"zh": "毡帽", "en": "structured wool fedora"}, '
        '"hat.color": {"zh": "炭灰", "en": "charcoal", "hex": "#4B5563"}, "hold.kind": null}, '
        '"nl": "One English paragraph describing the character.", '
        '"name": "沈雨眠", "title": "港城私家侦探 · 24 岁", "story": "背景故事", "personality": "性格", '
        '"catchphrase": "口癖", "palette": "卡其 60%、炭灰 30%、翠绿 10%", '
        '"shots": [{"kind": "白底立绘", "idea": "安静站着;手指轻碰胸前的旧信物", "prompt": "……"}], "draw": false}</$characterDesignTag>\n'
        '- slots 的键只能用下面这些:\n$slots\n'
        '- 这些能同时戴好几件:${[for (final d in makerMany) d].join('、')}。第二件起键后面加 #2、#3……'
        '(最多 #$makerMost,接着已有的往下排),颜色跟同一个号,如 "hat.kind#2" 的颜色是 "hat.color#2"。\n'
        '- eyes.pupil 能叠几种(第二种写 eyes.pupil#2)。两只眼睛不一样时(异色瞳、左右瞳孔不同),'
        'eyes.color、eyes.pupil 是画面左边那只,eyes.color2、eyes.pupil2 是画面右边那只;一样就只写前两个,'
        'eyes.color2、eyes.pupil2 写 null。瞳色能写成上下渐变,hex 写两个颜色:"#DB2777-#FACC15"。\n'
        '- 用户说某件「往左一点」「放大」「歪着戴」时写 "fits",键和上面那几件一样:'
        '{"fits": {"hat.kind#2": {"x": 6, "y": -2, "size": 0.8, "turn": 15, "flip": false}}}。'
        'x 往画面右、y 往下是正的,单位是格(小人的脸宽 26 格);size 是几倍;turn 顺时针几度;flip 换到身子另一边;'
        '成对的(耳环、手套)左右一起往外挪。没写的数不变,整个写 null 放回原处。只挪位置就只写 fits。\n'
        '- 每项写 zh(几个字的中文名)和 en(英文标签或短语);颜色项写颜色名和 hex,款式的 en 里就不要再写颜色。'
        '写 null 是清空这一项。用户自己打的字还没有英文的,你补上 en。\n'
        '- 用户已经选好的尽量不动;他要你换、或和他说的话冲突时才换,并说一句换了什么、为什么。\n'
        '- 用户说「把空着的格配好」「配全套」时:照选好的「一套」「身份」「气质」把剩下的格配齐,'
        '头发、眼睛、内搭、下装、鞋都要有;连衣裙、制服、连体衣这种一件顶全身的写在 dress 里,不要写进 inner,'
        '写了它就不用再写 inner 和 bottom(程序会空出来),里面要露出衬衫时才另写 inner;帽子、背后、手里拿的合适才配。不要每格都塞满花样,记忆点三处就够。\n'
        '- 用户说「某一格你来挑」时只改那一格。\n'
        '- nl 是一段英文:先长相,再从头到脚的衣服,只写人本身,不写背景、动作、构图。用户要描述时才写;'
        '已有描述、这次又改了搭配的,顺手重写。出图提示词写成英文句子时,没有描述或描述旧了就在同一条里先写 nl;'
        '每条 prompt 里长相和衣服那几句都照 nl 抄,几张图才是同一个人。\n'
        '- shots 是出图提示词,kind 只能是:${makerShots.join('、')}。照上面「五种图」的做法写,'
        '再照「照设定画」把【设定】里的背景故事、性格、口癖、配色画进去(同一条里新写了设定就照新的;设定空着就照身份、气质和搭配写)。'
        'idea 用用户的语言写这张图从设定里取了什么:两三样,分号隔开,四十个字以内,写了的 prompt 里必须真的有。'
        '写成标签还是英文句子看【出图提示词写成】。画面那一格选了姿势、视线就用上。'
        '用户点按钮要出图时程序收到提示词就出;他在对话里直接要你出图时写 "draw": true,没说要出就不写 draw。'
        '改了搭配以后,已有的提示词不用自动重写,用户再要出图时照新的搭配写。\n'
        '- 用户说「写设定和背景故事」时写齐 name(已有就不改)、title、story(两三句,有一个没解开的结)、'
        'personality、catchphrase、palette,用用户的语言。\n'
        '- 用户附了图、要照图搭时,把看到的填进各格。\n'
        '- 写 nl 或英文句子的提示词时附了图的,先看图再写:$makerPicture 是搭好的方块小人,照它写每件东西的款式和颜色,'
        '不写方块、积木、Q 版的画法和张开双臂的姿势;刘海底边的缺口、衣服边上的灰是积木的厚度,也不写;其余的是用户给的参考图,'
        '版型、面料、纹样照图写细。图和选好的词对不上时以选好的词为准。\n'
        '- 【写死的几句】是程序照小人量的:头发到哪、每件小东西戴在画面哪一边、多高、多大。nl 和每条 prompt 都要一字不改地带上这几句:'
        '英文句子写在讲头发和头饰的地方,标签接在最后;设定表接在「正面和每个小像都一样」这种话后面。'
        '别处不再说头发多长、不再说它们戴在哪,也不写 her right side、her left side:两种说法打架,头发会变长,帽子会换边。'
        '已有的提示词是照旧样子写的,发长和位置别抄它的。\n'
        '- 正文用一两句说做了什么,不要把每一格或提示词在正文里再抄一遍。不写 <draft>。你看不到出好的图,不要描述它。';
  }

  /// 副聊天的系统提示里带的:写法和角色 [id]。
  String makerGuide(String? id) => [
    _makerAgentPrompt,
    characterDesignSkillBody,
    maker!.agentView(id),
  ].join('\n\n');

  /// 一条回复里的 `<character-design>` 放进角色 [id],该出的图排进队列([at] 是那条回复);
  /// 返回要记在回复上的话(主聊天、副聊天共用)。
  String? placeDesign(
    String reply,
    DateTime at,
    void Function(ChatMessage Function(ChatMessage)) update,
    String? id,
  ) {
    final done = maker?.applyReply(splitNewSkill(reply).prose, id);
    if (done == null) return null;
    for (final s in done.draw) {
      unawaited(
        drawShot(s.kind, s.prompt, owner: at, id: id).then((done) {
          if (_disposed) return;
          if (done.error case final why?) {
            _noteOn(update, tr('出图失败:{0}', [why]));
          }
          final paths = [for (final g in done.images) g.path];
          if (paths.isEmpty) return;
          update((m) => m.copyWith(images: [...m.images, ...paths]));
        }),
      );
    }
    return done.note;
  }

  void _deliverMaker() {
    if (maker == null || _messages.isEmpty) return;
    final at = _messages.last.time;
    final note = placeDesign(_messages.last.text, at, _updateAt(at), _designId);
    if (note != null && note.isNotEmpty) _note(note);
  }

  /// 照 [prompt] 出一张「[kind]」,出好了贴到角色 [id](不给就是眼前的)上。
  Future<ComfyResult> drawShot(
    String kind,
    String prompt, {
    Object? owner,
    String? id,
  }) async {
    final board = maker!, to = id ?? board.design.id;
    // 画面方向照工作流时 [comfySize] 是空的:照样要把设定表换成横的。插件出图的尺寸归它自己管。
    final base = comfy.backendSnapshot?.call() != null
        ? null
        : comfySize ??
              switch (comfy.workflow) {
                final wf? => latentSize(wf),
                null => null,
              };
    board.setDrawing(to, kind, 1);
    final done = await comfy.generate(
      prompt,
      owner: owner,
      size: base == null ? null : makerSize(kind, base),
    );
    board.setDrawing(to, kind, -1);
    board.addImages(to, kind, [for (final g in done.images) g.path]);
    return done;
  }

  /// 请 Agent 写这几种图的提示词,写来就出。发不出返回原因。
  String? askShots(List<String> kinds, [List<Attachment> images = const []]) =>
      _askMaker(
        tr('照设定和现在的搭配出图:{0}', [kinds.map(tr).join(tr('、'))]),
        kinds,
        images,
      );

  /// 「设定和背景」:写人设,再出一套图(白底、带背景、设定表里还没有的)。
  String? askSetting() {
    final kinds = [
      for (final k in makerSetShots)
        if (maker!.shot(k)?.images.isEmpty ?? true) k,
    ];
    return _askMaker(
      kinds.isEmpty
          ? tr('写设定和背景故事')
          : tr('写设定和背景故事,再出图:{0}', [kinds.map(tr).join(tr('、'))]),
      kinds,
    );
  }

  String? _askMaker(
    String text,
    List<String> kinds, [
    List<Attachment> images = const [],
  ]) {
    final id = maker!.design.id, problem = send(text, attachments: images);
    if (problem == null) maker!.asked.addAll([for (final k in kinds) '$id/$k']);
    return problem;
  }
}

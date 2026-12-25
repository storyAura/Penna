part of 'studio_view_model.dart';

/// 接口不收这份请求时回的状态码。只认字的模型收到图就是这样,各家回的不一样
/// (多数 400,OpenRouter 404,Ollama 500)。
const _refusedStatus = {400, 404, 413, 415, 422, 500, 501};

/// 角色库「找官方立绘」选好图后的「转成 NL」(2026-12-10 用户要求,实验性功能):
/// 用眼前对话的模型(`agentChain`)照 CHA 角色卡的写法看图,写成一段英文。
/// 「添加角色」窗口里的 AI 帮写(2026-12-11 用户要求)也走这里。
extension StudioCharacterArt on StudioViewModel {
  /// 看 [bytes](类型 [mime])写角色 [name](作品 [series])的外貌和衣着;[variant] 是第几种侧重
  /// (写几版让用户挑时各不一样)。没写成抛 [LlmException]。
  Future<String> describeCharacterArt(
    Uint8List bytes,
    String mime,
    String name,
    String series, [
    int variant = 0,
  ]) => _askOnce(
    characterCardPrompt(name, series, variant: variant),
    'Describe $name in the attached image.',
    images: [Attachment.image(name: 'art', mime: mime, bytes: bytes)],
  );

  /// 照用户的一句话 [ask] 改角色卡 [current](标准 JSON)。[shots] 是窗口自动带上的
  /// 角色图,[files] 是用户随这句话附上的图和文件,[history] 是这个窗口里前几轮,
  /// [nl] 是特征和服装写成句子。交回要改的几项;没写成抛 [LlmException]。
  Future<CharacterPatch> assistCharacter(
    Map<String, Object> current,
    String ask, {
    List<Attachment> shots = const [],
    List<Attachment> files = const [],
    bool nl = false,
    List<AssistTurn> history = const [],
  }) async {
    var refused = false;
    Future<String> put({bool blind = false}) => _askOnce(
      characterAssistPrompt,
      characterAssistMessage(
        current,
        ask,
        shots: shots,
        files: files,
        nl: nl,
        history: history,
        blind: blind,
      ),
      images: blind ? const [] : characterAssistImages(shots, files, history),
      onRefused: () => refused = true,
    );
    String reply;
    var blind = false;
    try {
      reply = await put();
    } on LlmException {
      // 只认字的模型会把带图的请求整条退回。图全是窗口自动带上的,就去掉再问一次;
      // 用户自己附了图的不悄悄丢。
      final given = characterAssistImages(const [], files, history).isNotEmpty;
      if (!refused || shots.isEmpty || given) rethrow;
      blind = true;
      reply = await put(blind: true);
    }
    try {
      return parseCharacterPatch(reply, blind: blind);
    } on FormatException {
      throw LlmException(tr('模型没按格式交回角色卡'));
    }
  }

  /// 用眼前对话的模型问一次,拿回去掉思考的整段话。
  /// 接口不收这份请求(不是没登录、限流、断线)时调 [onRefused]。
  Future<String> _askOnce(
    String system,
    String user, {
    List<Attachment> images = const [],
    void Function()? onRefused,
  }) async {
    final sent = <LlmImage>[];
    for (final a in images) {
      final small = await compressImage(a);
      sent.add((mime: small.mime!, bytes: small.bytes!));
    }
    final cfg = config.config;
    final chain = _usable(cfg.agentChain);
    if (chain.isEmpty) {
      throw LlmException(tr('请先在设置里添加模型并填写模型名称'));
    }
    final text = StringBuffer();
    final stream = streamWithFailover(
      sameVendor: cfg.failover == failoverProvider,
      retries: cfg.llmRetries,
      _requests(
        cfg,
        chain,
        cfg.activePreset,
        [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': user},
        ],
        images: {if (sent.isNotEmpty) 1: sent},
      ),
      (request) => this.streamChat(request).handleError((Object e) {
        if (e is LlmException &&
            e is! LlmBlockedException &&
            _refusedStatus.contains(e.status)) {
          onRefused?.call();
        }
        throw e;
      }),
    );
    await for (final delta in stream) {
      text.write(delta);
    }
    return splitThinking('$text').rest.trim();
  }
}

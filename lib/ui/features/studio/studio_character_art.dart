part of 'studio_view_model.dart';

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
    bytes: bytes,
    mime: mime,
  );

  /// 照用户的一句话 [ask] 改角色卡 [current](标准 JSON),[image] 是附上的角色图,
  /// [history] 是这个窗口里前几轮,[nl] 是特征和服装写成句子。
  /// 交回要改的几项;没写成抛 [LlmException]。
  Future<CharacterPatch> assistCharacter(
    Map<String, Object> current,
    String ask, {
    Uint8List? image,
    String mime = 'image/png',
    bool nl = false,
    List<AssistTurn> history = const [],
  }) async {
    final reply = await _askOnce(
      characterAssistPrompt,
      characterAssistMessage(current, ask, nl: nl, history: history),
      bytes: image,
      mime: mime,
    );
    try {
      return parseCharacterPatch(reply);
    } on FormatException {
      throw LlmException(tr('模型没按格式交回角色卡'));
    }
  }

  /// 用眼前对话的模型问一次,拿回去掉思考的整段话。
  Future<String> _askOnce(
    String system,
    String user, {
    Uint8List? bytes,
    String mime = 'image/png',
  }) async {
    final images = <int, List<LlmImage>>{};
    if (bytes != null) {
      final small = await compressImage(
        Attachment.image(name: 'art', mime: mime, bytes: bytes),
      );
      images[1] = [(mime: small.mime!, bytes: small.bytes!)];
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
      _requests(cfg, chain, cfg.activePreset, [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ], images: images),
      this.streamChat,
    );
    await for (final delta in stream) {
      text.write(delta);
    }
    return splitThinking('$text').rest.trim();
  }
}

part of 'studio_view_model.dart';

/// 角色库「找官方立绘」选好图后的「转成 NL」(2026-12-10 用户要求,实验性功能):
/// 用眼前对话的模型(`agentChain`)照 CHA 角色卡的写法看图,写成一段英文。
extension StudioCharacterArt on StudioViewModel {
  /// 看 [bytes](类型 [mime])写角色 [name](作品 [series])的外貌和衣着;[variant] 是第几种侧重
  /// (写几版让用户挑时各不一样)。没写成抛 [LlmException]。
  Future<String> describeCharacterArt(
    Uint8List bytes,
    String mime,
    String name,
    String series, [
    int variant = 0,
  ]) async {
    final small = await compressImage(
      Attachment.image(name: 'art', mime: mime, bytes: bytes),
    );
    final image = (mime: small.mime!, bytes: small.bytes!);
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
          {
            'role': 'system',
            'content': characterCardPrompt(name, series, variant: variant),
          },
          {'role': 'user', 'content': 'Describe $name in the attached image.'},
        ],
        images: {
          1: [image],
        },
      ),
      this.streamChat,
    );
    await for (final delta in stream) {
      text.write(delta);
    }
    return splitThinking('$text').rest.trim();
  }
}

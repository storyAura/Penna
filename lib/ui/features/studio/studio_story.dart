part of 'studio_view_model.dart';

/// 联动 SillyTavern 时这一页放在哪个系列里。
const storySeries = 'SillyTavern';

/// 给故事配图的结果:[problem] 不是 null 就是没做成(给人看的原因)。
typedef StoryImage = ({String? problem, String prompt, List<String> images});

/// 给外面来的一段故事配图(插件接口 `story_illustrate`,SillyTavern 联动用)。
/// 2026-12-06 用户要求走主聊天、记进成稿:在「SillyTavern」系列里新开一页,
/// 把故事当成一条消息发给工作台的 Agent,它照平时的规矩(Preset、穿甲弹、Skill、角色库)
/// 写进这一页;出图用眼前的工作流,图贴在那条回复下面。
extension StudioStory on StudioViewModel {
  Future<StoryImage> illustrateStory(
    String story, {
    String context = '',
  }) async {
    StoryImage fail(String why) => (problem: why, prompt: '', images: const []);
    if (isStreaming) return fail(tr('Penna 的对话正在回复,稍后再试'));
    final s = _seriesNamed(storySeries);
    final opened = s == null ? addPage(newSeries: true) : addPage(toSeries: s);
    if (opened != null) return fail(opened);
    if (s == null) renameSeries(series, storySeries);
    final page = _page;
    final at = DateTime.now();
    final sent = send(_storyAsk(story, context), now: at);
    if (sent != null) return fail(sent);

    // ponytail: 轮询等回复和出图做完(查资料那几轮、触发器叫醒的也算在 isStreaming 里);
    // 要省这点开销时改成监听 notifyListeners。
    do {
      while (isStreaming) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } while (isStreaming);
    if (_disposed) return fail(tr('Penna 已关闭'));
    final asked = _messages.indexWhere(
      (m) => m.fromUser && !m.tool && m.time == at,
    );
    final reply = asked < 0
        ? null
        : _messages.skip(asked + 1).where((m) => !m.fromUser).lastOrNull;
    if (reply == null) return fail(tr('Agent 没有回复'));
    // Agent 写到了别的页时(page="…"),眼前就是它写的那一页。
    final written =
        page < _pages.length && proposedPromptOf(page).trim().isNotEmpty
        ? page
        : _page;
    final prompt = proposedPromptOf(written).trim();
    if (prompt.isEmpty) {
      final said = splitThinking(reply.text).rest.trim();
      return fail(
        tr('Agent 没写成稿:{0}', [
          said.length > 200 ? '${said.substring(0, 200)}…' : said,
        ]),
      );
    }

    // Agent 自己写了出图标签就等那几张;没写(或设成手动确认)就照这页的提示词出。
    bool mine(ComfyJob j) => j.owner == reply.time;
    bool busy(ComfyJob j) =>
        j.state == ComfyJobState.waiting || j.state == ComfyJobState.running;
    if (comfy.jobs.any(mine)) {
      while (comfy.jobs.any((j) => mine(j) && busy(j))) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final jobs = comfy.jobs.where(mine).toList();
      final images = [for (final j in jobs.reversed) ...j.images];
      if (images.isEmpty) {
        return fail(
          jobs.map((j) => j.error).nonNulls.firstOrNull ?? tr('出图被取消了'),
        );
      }
      return (problem: null, prompt: prompt, images: images);
    }
    final done = await Future.wait([
      for (var i = 0; i < batch; i++)
        comfy.generate(prompt, owner: reply.time, size: comfySize),
    ]);
    final images = [
      for (final d in done)
        for (final g in d.images) g.path,
    ];
    if (images.isEmpty) {
      return fail(
        done.map((d) => d.error).nonNulls.firstOrNull ?? tr('出图被取消了'),
      );
    }
    if (!_disposed) {
      _updateAt(reply.time)(
        (m) => m.copyWith(images: [...m.images, ...images]),
      );
    }
    return (problem: null, prompt: prompt, images: images);
  }

  int? _seriesNamed(String name) {
    for (final p in _pages) {
      if (seriesName(p.series) == name) return p.series;
    }
    return null;
  }
}

/// 发进主聊天的那条消息(发给模型的话,不翻译)。故事里的 HTML 标签(状态栏、折叠块)去掉,留文字。
String _storyAsk(String story, String context) => [
  '【SillyTavern 发来的一段剧情】给它配一张插画:读懂剧情,挑最有画面感的那一刻,'
      '直接写成稿放进眼前这一页并出图。不用问我,不接着写剧情,不另起系列。'
      '背景和剧情里写了角色的外貌、服装就照着写。',
  if (context.trim().isNotEmpty) '【背景】\n${_plain(context)}',
  '【剧情】\n${_plain(story)}',
].join('\n\n');

String _plain(String text) => text
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
    .trim();

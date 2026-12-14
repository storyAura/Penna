part of 'studio_view_model.dart';

/// Agent 换工作流时写的标签。
const comfyWorkflowTag = 'comfy-workflow';

/// Agent 改画面大小、采样器参数时写的标签。
const comfySetTag = 'comfy-set';

/// 每次出图最多几张。
const maxBatch = 16;

/// 存档里、用户和 Agent 给的张数,收到 1 到 [maxBatch];不是数字算 1。
int clampBatch(Object? n) => n is num ? n.toInt().clamp(1, maxBatch) : 1;

/// Agent 出图:回复里写了 `<generate-image>`,程序交给 ComfyUI,出的图贴回那条回复;
/// 写了 `<comfy-workflow>` 就先换工作流(用户要换模型时,换成用那个模型的工作流)。
extension StudioComfy on StudioViewModel {
  /// 眼前这个系列每次出图出几张(2026-11-29 用户要求)。
  int get batch => batchOf(series);

  /// 系列 [s] 每次出几张:单独定过的用它的,没有就是全部系列共用的那个数。
  int batchOf(int s) => _seriesBatch[s] ?? _batch;

  /// 定每次出几张;[seriesOnly] 只管眼前这个系列。
  void setBatch(int n, {bool seriesOnly = false}) {
    final count = clampBatch(n);
    if (seriesOnly) {
      _seriesBatch[series] = count;
    } else {
      _batch = count;
      _seriesBatch.remove(series);
    }
    _changed();
  }

  /// 开新对话:张数都调回 1。
  void _resetBatch() {
    _batch = 1;
    _seriesBatch.clear();
  }

  /// 按钮上点的出图:照 [s] 这个系列(不给是眼前的)的张数排进队列,返回排了几张。
  /// [via] 见 [ComfyQueue.generate]:按钮点名谁出。
  int queuePrompt(String prompt, {ComfySize? size, int? s, String? via}) {
    final count = batchOf(s ?? series);
    for (var i = 0; i < count; i++) {
      unawaited(comfy.generate(prompt, size: size, via: via));
    }
    return count;
  }

  /// 告诉模型怎么出图、怎么换工作流(工作台和区域控制的对话都有)。
  String get _comfyPrompt => [
    '【出图】Penna 接着 ComfyUI,可以出图。用户要出图、要看效果时,在回复最后写 '
        '<$generateImageTag></$generateImageTag>,程序把提示词交给 ComfyUI,'
        '图会贴在这条回复下面(要几十秒,不用等,也不用说「请稍候」)。'
        '${layoutOnly ? '标签里不写字:程序用画板上眼前这张布局交出去的 JSON 出图'
                  '(这条回复写的 <layout> 已经放上去了)。' : '标签里不写字:程序用这页成稿的整条提示词出图'
                  '(这条回复写了 <draft> 时,用并进去之后的整条)。'}'
        '一条回复最多写一个。'
        '不要说你不能出图,也不要描述画出来的样子:你看不到图。',
    _comfyFlowNote,
    if (comfy.backendNote?.call() case final note? when note.isNotEmpty)
      '【出图插件】现在用插件出图,不经过 ComfyUI,写成稿时照下面的要求:\n$note',
  ].where((s) => s.isNotEmpty).join('\n');

  /// 出图用的提示词:区域控制那边是画板交出去的 MOSS JSON,工作台是眼前这页
  /// 待确认改动都采纳之后的整条。
  String get comfyPrompt =>
      layoutOnly ? (layout?.json ?? '') : proposedPromptOf(_page);

  /// 出图的宽高:区域控制那边是画板尺寸,工作台照工作流里写的(null)。
  /// 设置里定了只出横图或只出竖图时,工作流里的大小方向不对就对调宽高。
  ComfySize? get comfySize => switch (layoutOnly ? layout?.layout : null) {
    final l? => (width: l.width, height: l.height),
    // 选了插件出图(NovelAI 这类):尺寸在它自己的面板里定,不拿 ComfyUI 工作流的去盖。
    null when comfy.backendSnapshot?.call() != null => null,
    null => switch (comfy.workflow) {
      final wf? => switch (latentSize(wf)) {
        final size? => orientedSize(
          config.config.comfy.orientation,
          size.width,
          size.height,
        ),
        null => null,
      },
      null => null,
    },
  };

  /// 画面方向归谁定,写给 Agent 看;照工作流的大小时不用说。
  String get _orientationNote => layoutOnly
      ? ''
      : switch (config.config.comfy.orientation) {
          orientationAuto =>
            '【画面方向】由你定,不用问用户:每张图按内容选横、竖或方'
                '(单人全身、站姿、高的东西用竖图;风景、多人并排、宽的场面用横图),'
                '和眼前的 size 方向不合时,在出图的同一条回复里用 '
                '<$comfySetTag>size=宽x高</$comfySetTag> 换成像素量差不多的另一个方向。'
                '用户自己说了要横图或竖图就照他说的。',
          orientationLandscape => '【画面方向】用户定了只出横图:不要把 size 改成竖的或方的。',
          orientationPortrait => '【画面方向】用户定了只出竖图:不要把 size 改成横的或方的。',
          _ => '',
        };

  /// 有哪些工作流、各用什么模型;没连上就只说一句。
  String get _comfyFlowNote {
    final plugin = comfy.backendSettingsNote?.call() ?? '';
    if (plugin.isNotEmpty) {
      return '$plugin'
          '【每次出几张】现在是 $batch 张。用户说以后每次都出几张,写 <$comfySetTag>batch=张数</$comfySetTag>;'
          '只说这个系列每次出几张,写 series_batch=张数;只有这一次要几张,写 count=张数,和出图写在同一条回复里。'
          '最多 $maxBatch 张,开新对话时程序会调回 1 张。';
    }
    final status = comfy.status;
    if (status == null) return '';
    if (!status.connected) {
      return '【ComfyUI】现在没连上。用户要出图、换模型时照样写标签,程序会把原因告诉他。';
    }
    return '【ComfyUI 的工作流】(名字:用的模型)\n${comfy.flowsForAgent}\n'
        '用户要换模型、换工作流时,写 <$comfyWorkflowTag>工作流名字</$comfyWorkflowTag>,'
        '换成用那个模型的工作流,换工作流和出图可以写在同一条回复里。'
        '没有哪个工作流用他说的模型,或者对得上好几个时,不写这个标签,'
        '用 <options> 列出现有的工作流问他用哪个。\n'
        '【出图参数】眼前的工作流:${comfy.settingsForAgent}。'
        '用户要换图像比例、尺寸、步数这些时,写 <$comfySetTag>键=值 …</$comfySetTag>,'
        '${layoutOnly ? '这里的图像大小跟着画板的画布尺寸走,不写 size;' : 'size 写宽x高(832x1216)或比例(3:4、16:9),'}'
        '还能写 steps、cfg、sampler、scheduler、denoise,视频工作流还能写 duration(秒数,参数里写的是 length 时是帧数);'
        '和换工作流、出图可以写在同一条回复里(先换工作流再改参数)。'
        '【每次出几张】现在是 $batch 张。用户说以后每次都出几张,写 <$comfySetTag>batch=张数</$comfySetTag>;'
        '只说这个系列每次出几张,写 series_batch=张数;只有这一次要几张,写 count=张数,和出图写在同一条回复里。'
        '最多 $maxBatch 张,开新对话时程序会调回 1 张。'
        '用户没提的参数不要改。'
        '$_characterRefNote'
        '${_orientationNote.isEmpty ? '' : '\n$_orientationNote'}';
  }

  /// 眼前的工作流带 SnapRef 角色参考时,告诉模型提示词该怎么写。
  String get _characterRefNote {
    final refs = comfy.characterRefs;
    if (refs == null) return '';
    return '\n【角色参考】眼前的工作流能照参考图画角色(SnapRef,最多 ${refs.slots} 张,都要是同一个角色),'
        '现在放着 ${refs.filled} 张;用户附在对话里的图,出图时会自动放进去。'
        '有参考图时,长相和衣服由图来定:提示词只写场景、姿势、表情、镜头和光线,不写角色的名字、发型、发色、瞳色和原来的衣服。'
        '用户要换衣服时才写新衣服,同时写 <$comfySetTag>fidelity=0.6</$comfySetTag>'
        '(保真度 0 到 1,1 是照图不变,0.5 到 0.75 能换衣服;cfg 是 1 时不起作用),换回原来的衣服再调回 1。'
        '角色不够像或太死板时调 ref_strength(参考强度 0 到 2,1 是标准)。'
        '两个不同的角色会混成一个人,用户要画两个人时告诉他分开出。'
        '一张参考图都没有时照常写角色的外貌。';
  }

  /// 写给副聊天的系统提示也带上(副聊天同样能出图、换工作流)。
  String get comfyGuide => _comfyPrompt;

  /// 改主聊天里 [at] 那条回复(按时刻找,出图期间对话里可能又多了几条);
  /// 已经不在眼前的对话里(换了对话)就不改,图还在出图列表和文件夹里。
  void Function(ChatMessage Function(ChatMessage)) _updateAt(DateTime at) =>
      (change) {
        final i = _messages.indexWhere((m) => !m.fromUser && m.time == at);
        if (i < 0) return;
        _messages = List.unmodifiable([
          ..._messages.take(i),
          change(_messages[i]),
          ..._messages.skip(i + 1),
        ]);
        _changed();
      };

  /// 主聊天的回复正常结束时:照它写的 ComfyUI 标签做事,结果记在这条回复上。
  /// [written] 是这条回复的成稿写到的页。
  void _deliverComfy([Set<int> written = const {}]) {
    if (_messages.isEmpty) return;
    final reply = _messages.last;
    deliverComfy(
      reply.text,
      reply.time,
      _updateAt(reply.time),
      written: written,
      refs: refImagesBefore(_messages, reply.time),
      onMade: (shots) => unawaited(_checkImages(reply.time, shots)),
      force: _answeringReview,
    );
  }

  /// 主聊天里点了「出图」(回复下面、成稿卡片上):[prompt] 见 [generateFor]。
  void generateReply(ChatMessage reply, {String? prompt}) => generateFor(
    reply.text,
    reply.time,
    _updateAt(reply.time),
    prompt: prompt,
    refs: refImagesBefore(_messages, reply.time),
    onMade: (shots) => unawaited(_checkImages(reply.time, shots)),
  );

  /// 回复里的 ComfyUI 标签(主聊天、副聊天共用):写了 `<comfy-workflow>` 先换工作流,
  /// 换不成就不出图;写了 `<generate-image>` 就出图(设置成手动确认时等用户点回复下面的「出图」)。
  /// [update] 改那条回复。[written] 是这条回复的成稿写到的页:不止一页时
  /// 不自动出图,设置里开了「系列连续出图」才按页的先后全部排进队列(2026-11-11 用户要求)。
  /// [onMade] 在图都出完之后调(图片自检测用);[force] 是照自检意见改的:
  /// 写了成稿就一定再出一张,不管是不是手动确认、模型写没写出图标签。
  void deliverComfy(
    String reply,
    DateTime at,
    void Function(ChatMessage Function(ChatMessage)) update, {
    Set<int> written = const {},
    List<Attachment> refs = const [],
    void Function(List<CheckShot> shots)? onMade,
    bool force = false,
  }) {
    final prose = splitNewSkill(reply).prose;
    final flows = splitToolTag(prose, comfyWorkflowTag).queries;
    if (flows.isNotEmpty) {
      final done = comfy.switchWorkflow(flows.last);
      _noteOn(
        update,
        done.flow != null
            ? tr('已换工作流:{0}', [done.flow])
            : tr('没换成工作流:{0}', [done.problem]),
      );
      if (done.flow == null) return;
    }
    final sets = splitToolTag(prose, comfySetTag).queries;
    final (:count, :rest, note: batched) = _takeBatch(sets.join(' '));
    if (batched != null) _noteOn(update, batched);
    if (rest.isNotEmpty) {
      // 选了插件出图(NovelAI 这类)时改的是插件面板里的参数,不是 ComfyUI 的工作流。
      final done = comfy.backendSet?.call(rest) ?? comfy.applySet(rest);
      _noteOn(
        update,
        done.problem == null
            ? tr('已改出图参数:{0}', [done.changed.join(tr('、'))])
            : tr('没改成出图参数:{0}', [done.problem]),
      );
    }
    final must =
        force &&
        (written.isNotEmpty || layoutOnly && splitLayout(prose).complete);
    if (!splitGenerate(prose).asked && !must) return;
    if (written.length > 1) {
      if (!config.config.seriesGenerate && !must) {
        return _noteOn(update, tr('写了 {0} 页,没有自动出图', [written.length]));
      }
      // _pages 的下标就是页的先后。
      _generateAll(
        at,
        update,
        [
          for (final i in written.toList()..sort())
            if (i < _pages.length)
              if (proposedPromptOf(i) case final text
                  when text.trim().isNotEmpty)
                (label: tr('第 {0} 页', [pageNumber(i)]), prompt: text),
        ],
        count: count,
        refs: refs,
        onMade: onMade,
      );
      return;
    }
    if (!config.config.comfy.autoGenerate && !must) return;
    // 这条回复写了成稿:出那页并进去之后的整条,标签里写的不算
    // (模型常照着 <draft> 只抄改了的几段)。
    final page = written.singleOrNull;
    generateFor(
      reply,
      at,
      update,
      prompt: page != null && page < _pages.length
          ? proposedPromptOf(page)
          : null,
      refs: refs,
      count: count,
      onMade: onMade,
    );
  }

  /// 从 `<comfy-set>` 里拿走张数那几项(工作流里没有它们):[count] 是只管这一次的张数,
  /// [rest] 是剩下交给工作流的,[note] 记在回复上。
  ({int? count, String rest, String? note}) _takeBatch(String spec) {
    int? count;
    final notes = <String>[];
    final rest = spec.replaceAllMapped(_batchSet, (m) {
      final n = clampBatch(int.parse(m[2]!));
      switch (m[1]!) {
        case 'count':
          count = n;
        case 'series_batch':
          setBatch(n, seriesOnly: true);
          notes.add(tr('「{0}」每次出 {1} 张', [seriesName(series), n]));
        default:
          setBatch(n);
          notes.add(tr('每次出 {0} 张', [n]));
      }
      return '';
    });
    return (
      count: count,
      rest: rest.replaceAll(RegExp(r'[\s,，;；]+'), ' ').trim(),
      note: notes.isEmpty ? null : notes.join(' · '),
    );
  }

  /// 出图,不等它(要几十秒),出完贴回 [at] 那条回复,出错记在它上面。
  /// [prompt] 不给就用回复里出图标签写的,标签里没写就用眼前这页的最终提示词
  /// (这条回复的成稿已经放上去了)。[refs] 是对话里附的图,先填进工作流的参考图格子。
  void generateFor(
    String reply,
    DateTime at,
    void Function(ChatMessage Function(ChatMessage)) update, {
    String? prompt,
    List<Attachment> refs = const [],
    int? count,
    void Function(List<CheckShot> shots)? onMade,
  }) {
    final asked = splitGenerate(splitNewSkill(reply).prose);
    // 区域控制那边始终用画板上的布局(标签里写的不算,模型拼不对 JSON)。
    final text =
        prompt ??
        (asked.prompt.isNotEmpty && !layoutOnly
            ? stripSectionLabels(asked.prompt)
            : comfyPrompt);
    _generateAll(
      at,
      update,
      [(label: '', prompt: text)],
      count: count,
      refs: refs,
      onMade: onMade,
    );
  }

  /// 几条提示词各出 [count] 张(不给就照这个系列的张数),不等它们:一张出完贴一张,
  /// 全出完了调 [onMade]。
  void _generateAll(
    DateTime at,
    void Function(ChatMessage Function(ChatMessage)) update,
    List<({String label, String prompt})> prompts, {
    int? count,
    List<Attachment> refs = const [],
    void Function(List<CheckShot> shots)? onMade,
  }) {
    final filled = comfy.fillUploads(refs);
    if (filled > 0) _noteOn(update, tr('已填入参考图 {0} 张', [filled]));
    final size = comfySize;
    final times = count ?? batch;
    Future<List<String>> one(String prompt) async {
      final done = await comfy.generate(prompt, owner: at, size: size);
      final paths = [for (final g in done.images) g.path];
      if (_disposed) return const [];
      if (done.error != null) {
        _noteOn(update, tr('出图失败:{0}', [done.error]));
      } else if (paths.isNotEmpty) {
        update((m) => m.copyWith(images: [...m.images, ...paths]));
      }
      return paths;
    }

    unawaited(() async {
      final made = await Future.wait([
        for (final p in prompts)
          Future.wait([
            // 空的排一次就够(只会报没有提示词)。
            for (var i = 0; i < (p.prompt.trim().isEmpty ? 1 : times); i++)
              one(p.prompt),
          ]),
      ]);
      if (_disposed) return;
      final shots = <CheckShot>[
        for (final (i, p) in prompts.indexed)
          if ([...made[i].expand((x) => x)] case final images
              when images.isNotEmpty)
            (label: p.label, prompt: p.prompt, images: images),
      ];
      if (shots.isNotEmpty) onMade?.call(shots);
    }());
  }

  /// [messages] 里 [at] 那条回复之前、最近一条附了图的用户消息里的图。
  static List<Attachment> refImagesBefore(
    List<ChatMessage> messages,
    DateTime at,
  ) {
    final end = messages.indexWhere((m) => !m.fromUser && m.time == at);
    for (final m
        in messages.take(end < 0 ? messages.length : end).toList().reversed) {
      if (!m.fromUser || m.tool) continue;
      final images = [
        for (final a in m.attachments)
          if (a.isImage) a,
      ];
      if (images.isNotEmpty) return images;
    }
    return const [];
  }

  void _noteOn(
    void Function(ChatMessage Function(ChatMessage)) update,
    String text,
  ) => update(
    (m) => m.copyWith(toolSummary: [?m.toolSummary, text].join(' · ')),
  );
}

/// `<comfy-set>` 里和张数有关的几项。
final _batchSet = RegExp(r'\b(batch|series_batch|count)\s*[=:]\s*(\d{1,4})');

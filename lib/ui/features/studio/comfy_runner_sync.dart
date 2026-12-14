part of 'comfy_runner.dart';

// 工作流和 ComfyUI 里的文件连着(2026-12-14 用户要求:不用每改一点就重新导入导出)。
//
// 只从文件往 Penna 读,不往用户的文件里写:侧栏改的参数留在 Penna 这边,文件变了就把那几处
// 带到新版上([mergeIntoCanvas]);同一处两边都改了听文件的。什么时候看一眼:每 20 秒、
// 窗口切回 Penna、出图之前、换工作流。没变过时 ComfyUI 只回 304。

/// 没排版的工作流找底稿时,最多读几个名字相近的文件。
const _maxRelatives = 5;

extension ComfySync on ComfyRunner {
  /// 眼前工作流连着哪个文件;没连、断开了、或连的是别的 ComfyUI 时是 null。
  FlowLink? get flowLink {
    final link = _settings.flowLinks[flowId];
    return link == null ||
            link.path.isEmpty ||
            link.server != _settings.server.id
        ? null
        : link;
  }

  /// 这次运行里,眼前工作流上一次照文件更新的时刻。
  DateTime? get flowPulledAt => _pulledAt[flowId];

  /// 眼前工作流的文件为什么读不了;没问题是 null。
  String? get flowLinkProblem => _linkProblems[flowId];

  /// 看一眼眼前工作流连着的文件,变了就更新;第一次见到的先连上、找回排版。
  /// 正在看时等那一次。不抛错。
  Future<void> syncFlow() =>
      _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    final client = _client;
    final server = _settings.server;
    final flow = _settings.flow;
    if (flow == null) return;
    if (flowLink == null && _synced.add('${server.url}|${flow.id}')) {
      try {
        await _attach(client, server, flow);
      } on Object catch (e) {
        _synced.remove('${server.url}|${flow.id}');
        debugPrint(
          tr('工作流没存到 ComfyUI:{0}', [
            e is ComfyException ? e.message : e.runtimeType,
          ]),
        );
        return;
      }
    }
    await _pull(client, server.id, flow.id);
  }

  /// 第一次在 [server] 上见到 [flow]:那里有同名的就连上,没有就存一份到 workflows/Penna/ 再连
  /// (2026-11-25 用户要求换 ComfyUI 时看看有没有,没有就传一个上去);丢了排版的顺便找回来。
  Future<void> _attach(
    ComfyClient client,
    ComfyServer server,
    ComfyFlow flow,
  ) async {
    final files = await client.savedWorkflows();
    final name = '${flow.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.json';
    var path = files.where((f) => f.split('/').last == name).firstOrNull;
    final text = await _restored(client, flow, [
      ?path,
      ..._relatives(files, name),
    ]);
    if (text != flow.text) _putText(flow, text);
    final canvas = _canvasOf(text);
    var got = path == null ? null : await client.readWorkflow(path);
    // 还没有;或者是以前 Penna 存过去的没排版的那份,换成有排版的。
    if (path == null ||
        path.startsWith('Penna/') &&
            canvas != null &&
            got != null &&
            _canvasOf(got.text) == null) {
      path ??= 'Penna/$name';
      await client.saveWorkflow(path, text, overwrite: got != null);
      if (_settings.flowLinks.containsKey(flow.id)) return;
      try {
        got = await client.readWorkflow(path);
      } on ComfyException {
        return;
      }
    }
    if (got == null || _settings.flowLinks.containsKey(flow.id)) return;
    final file = _canvasOf(got.text);
    final mine = _parse(text), base = _parse(got.text);
    if (mine == null || base == null) return;
    // 只是碰巧同名的不连。
    if (file != null && !sameOrigin(file, mine)) return;
    _putLink(flow.id, (
      server: server.id,
      path: path,
      tag: got.tag,
      base: jsonEncode(base),
    ));
  }

  /// 名字相近的文件(一个包含另一个),名字最接近的在前。
  List<String> _relatives(List<String> files, String name) {
    String bare(String f) =>
        f.split('/').last.replaceAll(RegExp(r'\.json$'), '').toLowerCase();
    final own = bare(name);
    int gap(String f) => (bare(f).length - own.length).abs();
    final near = [
      for (final f in files)
        if (bare(f) case final b
            when b != own &&
                b.length > 3 &&
                (b.contains(own) || own.contains(b)))
          f,
    ]..sort((a, b) => gap(a).compareTo(gap(b)));
    return near.take(_maxRelatives).toList();
  }

  /// [flow] 的全文;以前改过参数、丢了画布排版的,照 [paths] 里的文件和自带的标准工作流找回来。
  /// 找回来的转出来和原来一样,找不到就原样返回。
  Future<String> _restored(
    ComfyClient client,
    ComfyFlow flow,
    List<String> paths,
  ) async {
    final api = _parse(flow.text);
    if (api == null || _canvasOf(flow.text) != null) return flow.text;
    Future<String?> from(Future<String?> Function() read) async {
      try {
        final canvas = _canvasOf(await read() ?? '');
        final found = canvas == null ? null : restoreCanvas(canvas, api);
        return found == null ? null : jsonEncode(found);
      } on ComfyException {
        return null;
      }
    }

    for (final path in paths) {
      final found = await from(
        () async => (await client.readWorkflow(path))?.text,
      );
      if (found != null) return found;
    }
    for (final (_, asset) in standardWorkflows) {
      final found = await from(() => rootBundle.loadString(asset));
      if (found != null) return found;
    }
    return flow.text;
  }

  /// 文件变过就更新工作流 [id],Penna 这边改过的参数带过去。
  Future<void> _pull(ComfyClient client, String server, String id) async {
    final link = _settings.flowLinks[id];
    if (link == null || link.path.isEmpty || link.server != server) return;
    try {
      final clash = _linkClashes[id];
      final got = await client.readWorkflow(link.path, tag: clash ?? link.tag);
      if (got == null) {
        if (clash == null && _linkProblems.remove(id) != null) _changed();
        return;
      }
      final base = parseApiWorkflow(got.text);
      // 读的时候用户可能又改了参数、断开了:照现在的来。
      final flow = _settings.flows.where((f) => f.id == id).firstOrNull;
      if (flow == null || _settings.flowLinks[id] != link) return;
      final theirs = _canvasOf(got.text), mine = _parse(flow.text);
      final before = _parse(link.base);
      // 内容没变、只是存过一次(或只挪了位置)。
      final same = before != null && sameWorkflow(before, base);
      final merged = theirs == null || mine == null || before == null
          ? null
          : mergeIntoCanvas(theirs, before, mine);
      if (merged == null && !same && mine != null) {
        // 合不到一起:留着 Penna 里的,要换成文件里的由用户自己点。
        _linkClashes[id] = got.tag;
        _linkProblems[id] = tr('文件改过,和 Penna 里的合不到一起');
        return _changed();
      }
      _linkClashes.remove(id);
      final text = merged != null
          ? jsonEncode(merged)
          : mine == null
          ? got.text
          : flow.text;
      _put(
        _settings
            .putFlow((id: id, name: flow.name, text: text))
            .copyWith(
              flowLinks: {
                ..._settings.flowLinks,
                id: (
                  server: server,
                  path: link.path,
                  tag: got.tag,
                  base: jsonEncode(base),
                ),
              },
            ),
      );
      if (text != flow.text) _pulledAt[id] = DateTime.now();
      _linkProblems.remove(id);
      _changed();
    } on ComfyException catch (e) {
      if (_linkProblems[id] == e.message) return;
      _linkProblems[id] = e.message;
      _changed();
    } on Object catch (e) {
      debugPrint('工作流没同步:${e.runtimeType}');
    }
  }

  /// 把 ComfyUI 里的 [path] 加成一个新工作流、连着它、换过去。加不了返回原因。
  Future<String?> addFromComfy(String path) async {
    try {
      final server = _settings.server.id;
      final got = (await _client.readWorkflow(path))!;
      final base = parseApiWorkflow(got.text);
      final id = '${DateTime.now().microsecondsSinceEpoch}';
      final name = path.split('/').last.replaceAll(RegExp(r'\.json$'), '');
      _put(
        _settings
            .putFlow((id: id, name: name, text: got.text))
            .copyWith(flowId: id),
      );
      _putLink(id, (
        server: server,
        path: path,
        tag: got.tag,
        base: jsonEncode(base),
      ));
      _changed();
      return null;
    } on ComfyException catch (e) {
      return e.message;
    }
  }

  /// 眼前的工作流改连 [path]:和它是同一个工作流时留着 Penna 这边的参数,不是就换成文件里的。
  /// 连不了返回原因。
  /// [replace] 为真时不管是不是同一个,都换成文件里的。
  Future<String?> linkFlow(String path, {bool replace = false}) async {
    final id = flowId;
    try {
      final server = _settings.server.id;
      final got = (await _client.readWorkflow(path))!;
      final base = parseApiWorkflow(got.text);
      final flow = _settings.flows.where((f) => f.id == id).firstOrNull;
      if (flow == null) return tr('还没导入,出图用内置文生图');
      final file = _canvasOf(got.text), mine = _parse(flow.text);
      final same =
          !replace && file != null && mine != null && sameOrigin(file, mine);
      if (!same) {
        _putText(flow, got.text);
      } else if (_canvasOf(flow.text) == null) {
        final found = restoreCanvas(file, mine);
        if (found != null) _putText(flow, jsonEncode(found));
      }
      _putLink(id, (
        server: server,
        path: path,
        tag: got.tag,
        base: jsonEncode(base),
      ));
      _linkProblems.remove(id);
      _linkClashes.remove(id);
      _changed();
      return null;
    } on ComfyException catch (e) {
      return e.message;
    }
  }

  /// 「编辑工作流」页的画布上改过了:存进工作流 [id]。现在这样还跑不了(线没接完、没有存图的节点)
  /// 就不存,返回原因,留着上一份能用的。
  String? putCanvas(String id, String text) {
    final flow = _settings.flows.where((f) => f.id == id).firstOrNull;
    if (flow == null) return tr('这个工作流已经删掉了');
    try {
      parseApiWorkflow(text);
    } on ComfyException catch (e) {
      return e.message;
    }
    if (flow.text != text) {
      _put(_settings.putFlow((id: id, name: flow.name, text: text)));
      _changed();
    }
    return null;
  }

  /// 工作流 [id] 的全文换成 [text](撤销 Agent 的改动用)。
  void putText(String id, String text) {
    final flow = _settings.flows.where((f) => f.id == id).firstOrNull;
    if (flow != null) _putText(flow, text);
  }

  /// 画布上开着的、不是 Penna 里的工作流:加进列表并换过去。[path] 是它在 ComfyUI 里存的文件
  /// (没存过是 null),已经有一个连着这个文件的就更新那一个。加不了返回原因。
  Future<String?> adoptCanvas(String name, String text, {String? path}) async {
    final server = _settings.server.id;
    try {
      parseApiWorkflow(text);
    } on ComfyException catch (e) {
      return e.message;
    }
    final have = path == null
        ? null
        : _settings.flowLinks.entries
              .where((e) => e.value.server == server && e.value.path == path)
              .map((e) => e.key)
              .where((id) => _settings.flows.any((f) => f.id == id))
              .firstOrNull;
    if (have != null) {
      _put(_settings.copyWith(flowId: have));
      return putCanvas(have, text);
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    _put(
      _settings.putFlow((id: id, name: name, text: text)).copyWith(flowId: id),
    );
    _changed();
    if (path == null) return null;
    try {
      final got = (await _client.readWorkflow(path))!;
      _putLink(id, (
        server: server,
        path: path,
        tag: got.tag,
        base: jsonEncode(parseApiWorkflow(got.text)),
      ));
      _changed();
    } on ComfyException {
      // 工作流已经加上了;没连上的下次同步再连。
    }
    return null;
  }

  /// 眼前工作流的文件改过、但和 Penna 里的合不到一起。
  bool get flowClashes => flowLink != null && _linkClashes.containsKey(flowId);

  /// 画布上的草稿 [text] 现在这样跑得了吗;跑不了返回原因。
  String? checkCanvas(String text) {
    try {
      parseApiWorkflow(text);
      return null;
    } on ComfyException catch (e) {
      return e.message;
    }
  }

  /// 用户点了「保存修改」:画布上的草稿 [text] 存进工作流 [id]。[start] 是开始改时的全文,
  /// 这期间侧栏、同步改过的几处一起带上(同一处都改了听画布的)。
  String? saveCanvas(String id, {required String start, required String text}) {
    final flow = _settings.flows.where((f) => f.id == id).firstOrNull;
    final draft = _canvasOf(text);
    final before = _parse(start), now = flow == null ? null : _parse(flow.text);
    if (flow == null ||
        flow.text == start ||
        draft == null ||
        before == null ||
        now == null ||
        checkCanvas(text) != null) {
      return putCanvas(id, text);
    }
    final merged = mergeIntoCanvas(draft, before, now);
    return putCanvas(id, merged == null ? text : jsonEncode(merged));
  }

  /// 断开眼前工作流和文件:工作流留着,之后不再自动连。
  void unlinkFlow() {
    _putLink(flowId, (
      server: _settings.server.id,
      path: '',
      tag: '',
      base: '',
    ));
    _linkProblems.remove(flowId);
    _changed();
  }

  void _putLink(String id, FlowLink link) =>
      _put(_settings.copyWith(flowLinks: {..._settings.flowLinks, id: link}));

  /// 换 [flow] 的全文;这期间它已经被改过、删掉就不换。
  void _putText(ComfyFlow flow, String text) {
    final now = _settings.flows.where((f) => f.id == flow.id).firstOrNull;
    if (now?.text != flow.text) return;
    _put(_settings.putFlow((id: flow.id, name: flow.name, text: text)));
    _changed();
  }
}

/// [text] 是画布格式的工作流就解出来,不是返回 null。
Map<String, Object?>? _canvasOf(String text) {
  try {
    final json = jsonDecode(text);
    return isCanvasWorkflow(json) ? json as Map<String, Object?> : null;
  } on FormatException {
    return null;
  }
}

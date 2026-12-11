part of 'comfy_runner.dart';

/// 出图队列里的一单处在哪一步。
enum ComfyJobState { waiting, running, done, failed, canceled }

/// 一次出图结果:出的图和出错的原因(停止了两个都是空的)。
typedef ComfyResult = ({List<GeneratedImage> images, String? error});

/// 出图队列里的一单(2026-11-08 用户要求:正在出图时再点不报错,排进队列)。
@immutable
class ComfyJob {
  const ComfyJob({
    required this.id,
    required this.prompt,
    required this.queued,
    this.size,
    this.owner,
    this.started,
    this.finished,
    this.images = const [],
    this.error,
    this.note = '',
    this.settings,
    this.lane = '',
    this.state = ComfyJobState.waiting,
  });

  /// 排在哪条队列:空串是 ComfyUI 那条,别的是自己一条队列的出图插件 id([ComfyRunner.laneOf])。
  final String lane;

  final int id;
  final String prompt;

  /// 按什么宽高出(区域控制的画板尺寸);null 是照工作流里写的。
  final ComfySize? size;

  /// 谁要的(对话里那条回复的时刻;工作台的按钮是 null)。不存盘。
  final Object? owner;
  final DateTime queued;
  final DateTime? started;
  final DateTime? finished;

  /// 出的图的路径。
  final List<String> images;
  final String? error;

  /// 排队那一刻出图插件的设置(见 [ComfyRunner.backendSnapshot]);不存盘。
  final Object? settings;

  /// 排队那一刻,出图插件带着哪些图(「参考图 2 · 底图」);没带是空的。
  /// 这些图在侧栏里设一次就一直用,记在这里,图不对劲时看得出是带着它们出的。
  final String note;
  final ComfyJobState state;

  /// 出这一张用了多久(从开始出到出完,不算排队);没出完是 null。
  Duration? get took => started == null || finished == null
      ? null
      : finished!.difference(started!);

  ComfyJob copyWith({
    DateTime? started,
    DateTime? finished,
    List<String>? images,
    String? error,
    String? note,
    ComfyJobState? state,
  }) => ComfyJob(
    id: id,
    prompt: prompt,
    size: size,
    owner: owner,
    queued: queued,
    started: started ?? this.started,
    finished: finished ?? this.finished,
    images: images == null ? this.images : List.unmodifiable(images),
    error: error ?? this.error,
    note: note ?? this.note,
    settings: settings,
    lane: lane,
    state: state ?? this.state,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'prompt': prompt,
    if (size case final s?) 'size': [s.width, s.height],
    'queued': queued.toIso8601String(),
    if (started != null) 'started': started!.toIso8601String(),
    if (finished != null) 'finished': finished!.toIso8601String(),
    if (images.isNotEmpty) 'images': images,
    if (error != null) 'error': error,
    if (note.isNotEmpty) 'note': note,
    if (lane.isNotEmpty) 'lane': lane,
    'state': state.name,
  };

  static ComfyJob fromJson(Map<String, dynamic> j) {
    DateTime? at(String key) =>
        j[key] == null ? null : DateTime.tryParse('${j[key]}');
    return ComfyJob(
      id: (j['id'] as num).toInt(),
      prompt: '${j['prompt'] ?? ''}',
      size: switch (j['size']) {
        [final num w, final num h] => (width: w.toInt(), height: h.toInt()),
        _ => null,
      },
      queued: at('queued') ?? DateTime(2000),
      started: at('started'),
      finished: at('finished'),
      images: List.unmodifiable([
        for (final p in j['images'] as List? ?? const []) '$p',
      ]),
      error: j['error'] as String?,
      note: j['note'] is String ? j['note'] as String : '',
      lane: j['lane'] is String ? j['lane'] as String : '',
      state: ComfyJobState.values.firstWhere(
        (s) => s.name == j['state'],
        orElse: () => ComfyJobState.done,
      ),
    );
  }
}

/// 队列记录最多留几单(图的文件都还在文件夹里)。
const _maxJobs = 100;

extension ComfyQueue on ComfyRunner {
  /// 排进队列,轮到时出图;等它出完再返回。前面没有在出的就马上出。
  /// [size] 给了就按这个宽高出(区域控制的画板尺寸)。
  /// [via] 点名谁出:空串是 ComfyUI,插件 id 是那个出图插件;null(Agent 出图)跟面板开关走。
  Future<ComfyResult> generate(
    String prompt, {
    Object? owner,
    ComfySize? size,
    String? via,
  }) {
    if (prompt.trim().isEmpty) {
      return Future.value((
        images: const <GeneratedImage>[],
        error: tr('没有可出图的提示词'),
      ));
    }
    final settings = backendSnapshot?.call(via);
    final job = ComfyJob(
      id: ++_jobSeq,
      prompt: prompt,
      size: size,
      owner: owner,
      queued: DateTime.now(),
      note: backendUsing?.call() ?? '',
      settings: settings,
      lane: laneOf?.call(settings) ?? '',
    );
    final done = Completer<ComfyResult>();
    _waiters[job.id] = done;
    _jobs = List.unmodifiable([job, ..._jobs]);
    _changed();
    unawaited(_pump());
    return done.future;
  }

  /// 还在排队、没轮到的有几单。
  int get waiting =>
      _jobs.where((j) => j.state == ComfyJobState.waiting).length;

  /// 排在 [owner] 那单前面还有几单在等(含正在出的,只数同一条队列的);它不在排队时是 null。
  int? aheadOf(Object owner) {
    final mine = _jobs
        .where((j) => j.owner == owner && j.state == ComfyJobState.waiting)
        .lastOrNull;
    if (mine == null) return null;
    final waiting = _jobs.reversed
        .where((j) => j.state == ComfyJobState.waiting && j.lane == mine.lane)
        .toList();
    return waiting.indexOf(mine) + (_laneBusy(mine.lane) ? 1 : 0);
  }

  /// [lane] 那条队列正在出图。
  bool _laneBusy(String lane) =>
      lane.isEmpty ? _running : _laneJobs.containsKey(lane);

  /// 自己一条队列里正在出的、[owner] 要的那一单;没有是 null(ComfyUI 那条看 [owner])。
  ComfyJob? laneJobFor(Object owner) => _jobs
      .where(
        (j) =>
            j.owner == owner &&
            j.lane.isNotEmpty &&
            j.state == ComfyJobState.running,
      )
      .firstOrNull;

  /// [lane] 那条队列排着几单、正在出几单。
  ({int waiting, bool running}) laneState(String lane) => (
    waiting: _jobs
        .where((j) => j.lane == lane && j.state == ComfyJobState.waiting)
        .length,
    running: _laneBusy(lane),
  );

  /// 正在出的一共几单(两条队列合起来)。
  int get runningCount => (_running ? 1 : 0) + _laneJobs.length;

  /// 撤掉一单:还在排队的直接撤,正在出的停下。
  void cancel(int id) {
    final job = _jobs.where((j) => j.id == id).firstOrNull;
    if (job == null) return;
    if (job.state == ComfyJobState.running) {
      return job.lane.isEmpty ? stop() : _stopLane(job.lane);
    }
    if (job.state != ComfyJobState.waiting) return;
    _setJob(id, (j) => j.copyWith(state: ComfyJobState.canceled));
    _waiters.remove(id)?.complete((
      images: const <GeneratedImage>[],
      error: null,
    ));
    _changed();
    _saveJobs();
  }

  /// 一键全部取消:排着的都撤掉,正在出的停下(2026-11-23 用户要求)。
  /// 给了 [lane] 就只管那一条队列(出图插件面板上的「停止」)。
  void cancelAll({String? lane}) {
    final waiting = [
      for (final j in _jobs)
        if (j.state == ComfyJobState.waiting &&
            (lane == null || j.lane == lane))
          j.id,
    ];
    for (final id in waiting) {
      _setJob(id, (j) => j.copyWith(state: ComfyJobState.canceled));
      _waiters.remove(id)?.complete((
        images: const <GeneratedImage>[],
        error: null,
      ));
    }
    if (lane == null || lane.isEmpty) stop();
    for (final l in [..._laneJobs.keys]) {
      if (lane == null || l == lane) _stopLane(l);
    }
    _changed();
    if (waiting.isNotEmpty) _saveJobs();
  }

  /// 从记录里去掉出完的(排队的、正在出的留着)。
  /// 给了 [lane] 就只清那一条队列的。
  void clearFinished({String? lane}) {
    _jobs = List.unmodifiable(
      _jobs.where(
        (j) =>
            (lane != null && j.lane != lane) ||
            j.state == ComfyJobState.waiting ||
            j.state == ComfyJobState.running,
      ),
    );
    _changed();
    _saveJobs();
  }

  /// 每条队列各自:没在出图时,取它最早排进来的一单出;出完接着下一单。
  Future<void> _pump() async {
    final lanes = {
      for (final j in _jobs)
        if (j.state == ComfyJobState.waiting) j.lane,
    };
    for (final lane in lanes) {
      unawaited(_pumpLane(lane));
    }
  }

  Future<void> _pumpLane(String lane) async {
    if (_laneBusy(lane)) return;
    final next = _jobs.reversed
        .where((j) => j.state == ComfyJobState.waiting && j.lane == lane)
        .firstOrNull;
    if (next == null) return;
    _setJob(
      next.id,
      (j) => j.copyWith(state: ComfyJobState.running, started: DateTime.now()),
    );
    // 自己一条队列的先占住([_executeLane] 第一步),别的单子不会同时进来。
    final result = lane.isEmpty
        ? await _execute(
            next.prompt,
            owner: next.owner,
            size: next.size,
            settings: next.settings,
          )
        : await _executeLane(next);
    _setJob(
      next.id,
      (j) => j.copyWith(
        finished: DateTime.now(),
        images: [for (final g in result.images) g.path],
        error: result.error,
        state: result.error != null
            ? ComfyJobState.failed
            : result.images.isEmpty
            ? ComfyJobState.canceled
            : ComfyJobState.done,
      ),
    );
    _trimJobs();
    _changed();
    _saveJobs();
    _waiters.remove(next.id)?.complete(result);
    await _pumpLane(lane);
  }

  /// 出完的最多留 [_maxJobs] 单;排着的、正在出的都留着。
  void _trimJobs() {
    var kept = 0;
    _jobs = List.unmodifiable([
      for (final j in _jobs)
        if (j.state == ComfyJobState.waiting ||
            j.state == ComfyJobState.running ||
            kept++ < _maxJobs)
          j,
    ]);
  }

  void _setJob(int id, ComfyJob Function(ComfyJob) change) {
    _jobs = List.unmodifiable([
      for (final j in _jobs) j.id == id ? change(j) : j,
    ]);
  }

  File get _jobsFile =>
      File('${config.dir.path}${Platform.pathSeparator}comfy_queue.json');

  /// 读回上次的记录。读不了的改名留底,从空的开始。
  Future<void> _loadJobs() async {
    final file = _jobsFile;
    if (!file.existsSync()) return;
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      final old = [
        for (final j in list.cast<Map<String, dynamic>>()) ComfyJob.fromJson(j),
      ];
      // 上次没出完就关了的,算撤掉。
      final loaded = [
        for (final j in old)
          j.state == ComfyJobState.waiting || j.state == ComfyJobState.running
              ? j.copyWith(state: ComfyJobState.canceled)
              : j,
      ];
      _jobs = List.unmodifiable([..._jobs, ...loaded]);
      // 「出图」页签的图也从这里找回来,接在这次已经出的后面。
      _images = List.unmodifiable(
        [..._images, ..._restoredImages(loaded)].take(_maxImages),
      );
      _jobSeq = [_jobSeq, for (final j in _jobs) j.id].reduce(max);
      _changed();
    } on Object catch (e) {
      debugPrint(tr('出图队列读不了:{0}', [e.runtimeType]));
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await file.rename('${file.path}.bad-$stamp');
    }
  }

  /// 上次出过的图(新的在前)。换过存图位置的按文件名到现在的位置找,
  /// 两处都没有(删掉了)的不要。
  Iterable<GeneratedImage> _restoredImages(List<ComfyJob> jobs) sync* {
    for (final j in jobs) {
      if (j.state != ComfyJobState.done) continue;
      for (final p in j.images.reversed) {
        final moved =
            '$imageDir${Platform.pathSeparator}${File(p).uri.pathSegments.last}';
        final path = File(p).existsSync() ? p : moved;
        if (!File(path).existsSync()) continue;
        yield (path: path, prompt: j.prompt, time: j.finished ?? j.queued);
      }
    }
  }

  /// 只存出完的,最多 [_maxJobs] 单;排着写,不会两次写串了。
  void _saveJobs() {
    final finished = [
      for (final j in _jobs)
        if (j.state != ComfyJobState.waiting &&
            j.state != ComfyJobState.running)
          j.toJson(),
    ].take(_maxJobs).toList();
    final text = jsonEncode(finished);
    _saving = (_saving ?? Future.value()).then((_) async {
      try {
        await _jobsFile.writeAsString(text);
      } on FileSystemException catch (e) {
        debugPrint(tr('出图队列没存上:{0}', [e.message]));
      }
    });
  }
}

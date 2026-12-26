import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../../core/harness/attachment.dart';
import '../../../core/harness/comfy_canvas.dart';
import '../../../core/harness/comfy_workflow.dart';
import '../../../core/harness/comfyui.dart';
import '../../../data/models/app_config.dart';
import '../../../data/services/archive_store.dart';
import '../../../data/services/comfy_images.dart';
import '../../../data/services/config_service.dart';
import '../../../data/services/usage_store.dart';
import '../../../l10n/l10n.dart';

part 'comfy_queue.dart';
part 'comfy_runner_flows.dart';
part 'comfy_runner_sync.dart';

/// 建过的附件,按路径记着:每次重建都新建一个的话,图会重新读一遍、闪一下
/// (附件读出的内容按对象记,图片按内容判断是不是同一张)。这次运行出的图记的是原图。
// ponytail: 只增不减,一张图一个小对象,内容读一次留在内存里;出图上千张时再加上限。
final _attachments = <String, Attachment>{};

String _mimeOf(String name) =>
    imageMimes[name.substring(name.lastIndexOf('.') + 1).toLowerCase()] ??
    'image/png';

/// 出的图当成图片附件显示(点开看大图、复制),文件读不了时显示空的。
Attachment comfyImageAttachment(String path) =>
    _attachments[path] ??= Attachment.saved(
      name: File(path).uri.pathSegments.last,
      file: path,
      mime: _mimeOf(path),
    );

/// 用 ComfyUI 出过的图给档案库里 [id] 那一条做预览图(转成 WebP)。
Future<void> archivePreview(
  ArchiveStore archive,
  String? id,
  String? image,
) async {
  if (id == null || image == null) return;
  try {
    final webp = await toPreviewWebP(await File(image).readAsBytes());
    if (webp != null) archive.setImage(id, webp);
  } on FileSystemException catch (e) {
    debugPrint(tr('预览图没存上:{0}', [e.message]));
  }
}

/// 出过的一张图:存在哪,用的哪条提示词。
typedef GeneratedImage = ({String path, String prompt, DateTime time});

/// 列表里最多留几张(文件都还在文件夹里)。
const _maxImages = 40;

/// 连接情况:连上了吗、一问一答多少毫秒、ComfyUI 的版本;连不上时 [error] 是原因。
typedef ComfyStatus = ({bool connected, int ms, String version, String? error});

/// 内置文生图的名字(存进设置的是原文,显示时翻译)。
const builtinWorkflowName = '内置 · 文生图';

/// 两次测连接至少隔多久(两个页面的侧栏都会来问)。
const _checkGap = Duration(seconds: 5);

/// 用 ComfyUI 出图:把最终提示词交给它,出的图存进「设置 → ComfyUI」里的图片位置。
/// 记着出过的图(启动时从出图队列的记录里找回),存档案库时拿最新的一张做预览图。
class ComfyRunner extends ChangeNotifier {
  ComfyRunner(this.config) {
    unawaited(_loadJobs());
  }

  final ConfigService config;

  bool _running = false;
  String? _error;
  List<GeneratedImage> _images = const [];
  ComfyProgress? _progress;
  Object? _owner;
  ComfyStatus? _status;
  bool _checking = false;
  DateTime? _checkedAt;

  /// 这台 ComfyUI 的节点和下拉名单(模型、LoRA、采样器);[_optionsOf] 是读它时连的哪台。
  ComfyNodeInfo _info = const {};

  /// 节点资料(模拟画布、Agent 改工作流用);[_specsOf] 是哪台的。
  NodeSpecs _specs = const {};
  String? _specsOf;
  String? _optionsOf;

  /// 已经看过(或存过)眼前工作流的「地址|工作流 id」,同一台同一个只看一次。
  final _synced = <String>{};

  /// 打开「编辑工作流」页([AppShell] 接上);没接是 null。
  void Function()? openEditor;

  /// 正在看连着的文件([ComfySync.syncFlow]);没在看是 null。
  Future<void>? _syncing;

  /// 各工作流上一次照文件更新的时刻、文件读不了的原因(只管这次运行)。
  final _pulledAt = <String, DateTime>{};
  final _linkProblems = <String, String>{};

  /// 文件改过、但和 Penna 里的合不到一起的工作流 → 那一版文件的版本号(不反复重读)。
  final _linkClashes = <String, String>{};

  /// 各工作流在这台上缺什么(工作流 id → 当时的全文、缺的),换了名单就清掉。
  final _problems = <String, (String, List<String>)>{};

  /// 正在往回传图:传到哪了;没在传是 null。
  ComfyTransfer? _transfer;

  /// 插件的钩子(规范第 4 节):出图前改工作流、每张图传回后改图。没装插件时是 null。
  Future<Map<String, Object?>> Function(
    Map<String, Object?> workflow,
    String prompt,
  )?
  beforeQueue;
  Future<ComfyImage> Function(ComfyImage image, String prompt, {bool video})?
  afterImage;

  /// 选了插件出图(规范「出图后端」,NovelAI 这类)时交给插件出,返回传回的图;
  /// 用 ComfyUI 时返回 null。没装插件时是 null。
  /// [settings] 是排队那一刻记下的插件设置([backendSnapshot]);null 就用眼前的。
  /// [lane] 是自己一条队列的插件 id(见 [laneOf]),[onCancel] 收到撤回正在出的这一张的办法。
  Future<List<ComfyImage>>? Function(
    String prompt,
    ComfySize? size,
    Object? settings, {
    String lane,
    void Function(void Function() cancel)? onCancel,
  })?
  viaPlugin;

  /// 排队那一刻的插件设置该进哪条队列:空串是 ComfyUI 那条,别的是自己一条队列的插件 id
  /// (清单 `"queue": "own"`,2026-12-11 用户要求 Nibbles 这类慢的单独排)。没装插件时是 null。
  String Function(Object? settings)? laneOf;

  /// 一条队列在界面上叫什么(插件的名字)。
  String Function(String lane)? laneName;

  /// 自己一条队列正在出的那一单大约还要多久(插件估的);不知道是 null。
  Duration? Function(String lane)? laneEta;

  /// 自己一条队列的插件:正在出的是哪一单(队列 → 那一单的 id),和撤回它的办法。
  final _laneJobs = <String, int>{};
  final _laneCancel = <String, void Function()>{};

  /// 选了插件出图时,写给 Agent 的那段「眼前的参数、怎么改」;用 ComfyUI 时是空串或 null。
  String Function()? backendSettingsNote;

  /// Agent 写的 `<comfy-set>` 交给选用中的出图插件改;用 ComfyUI 时返回 null(照旧改工作流)。
  ({List<String> changed, String? problem})? Function(String spec)? backendSet;

  /// 出图插件眼前的设置,排队那一刻记在那一单上:连点几次、中间改了参数做比较时,
  /// 每一张用的是点下去那一刻的参数,不是轮到它时的。用 ComfyUI 时是 null。
  /// 参数见 [ComfyQueue.generate] 的 via。
  Object? Function([String? via])? backendSnapshot;

  /// 选用中的出图插件要 Agent 怎么写(清单 backend.prompt),接进系统提示;没有是 null 或空。
  String Function()? backendNote;

  /// 选用中的出图插件这一张带着哪些图(「参考图 2 · 底图」),记在那一单上;没有是 null 或空。
  String Function()? backendUsing;

  /// 每次开始、停止加一,作废之前那次的结果。
  int _run = 0;

  /// 出图队列(新的在前):排着的、正在出的、出完的([ComfyQueue])。
  List<ComfyJob> _jobs = const [];
  int _jobSeq = 0;

  /// 排着的单子出完时把结果交回去。
  final _waiters = <int, Completer<ComfyResult>>{};

  /// 排着写出图队列的那一串;还没写过是 null。
  Future<void>? _saving;

  /// 出图队列排着要写的都写完(关窗时等它,免得写到一半就退出)。
  /// 没写过时当场给一个做完的:不拿建这个对象时的那个(测试的假时钟里建的,真时钟里等不来)。
  Future<void> flushed() => _saving ?? Future.value();

  /// 出图队列,新的在前。
  List<ComfyJob> get jobs => _jobs;

  bool get running => _running;

  /// 正在出的这张进行到哪了(0 到 1);还在排队、或听不到进度时是 null。
  ComfyProgress? get progress => _progress;

  /// 跑完之后正在往回传图(云端的可能慢);没在传是 null。
  ComfyTransfer? get transfer => _transfer;

  /// 正在出的这张是谁要的(对话里那条回复的时刻;工作台的按钮是 null)。
  Object? get owner => _owner;

  /// 上一次出错的原因;成功或重新开始时清掉。
  String? get error => _error;

  /// 出过的图,新的在前。
  List<GeneratedImage> get images => _images;

  /// 最近一次测连接的结果;还没测过是 null。
  ComfyStatus? get status => _status;

  bool get checking => _checking;

  /// 扩展([ComfyFlows])里通知界面用它:`notifyListeners` 是受保护的。
  void _changed() => notifyListeners();

  /// 连眼前那台 ComfyUI(读历史、下图用)。
  ComfyClient get client => _client;

  ComfyClient get _client => clientOf(config.config.comfy.server);

  /// 连 [server] 那台(档案库的「图片」能看不是眼前用的那台)。
  ComfyClient clientOf(ComfyServer server) => ComfyClient(
    server.url,
    key: config.config.secrets[comfyKeyName(server.id)] ?? '',
  );

  /// 测连接(侧栏定时来问);[full] 时连带重读节点和模型、LoRA 的名单。
  /// 换了一台也重读。刚测过不久的不再测。测的中途换了一台,测完再测新的那台。
  Future<void> check({bool full = false}) async {
    final last = _checkedAt;
    final url = config.config.comfy.server.url;
    if (_checking ||
        !full &&
            last != null &&
            DateTime.now().difference(last) < _checkGap &&
            _optionsOf == url) {
      return;
    }
    _checking = true;
    notifyListeners();
    final client = _client;
    try {
      final p = await client.ping();
      _status = (connected: true, ms: p.ms, version: p.version, error: null);
      unawaited(syncFlow());
      if (full || _optionsOf != url) {
        final server = config.config.comfy.server.id;
        final (info, specs) = await client.objectInfo(
          cache: nodeCachePath(server),
        );
        // 读的时候换了一台:这份名单不是眼前那台的,不要。
        if (config.config.comfy.server.url == url) {
          _info = info;
          _specs = specs;
          _specsOf = server;
          _optionsOf = url;
          _problems.clear();
        }
      }
    } on ComfyException catch (e) {
      _status = (connected: false, ms: 0, version: '', error: e.message);
    } on Object catch (e) {
      _status = (
        connected: false,
        ms: 0,
        version: '',
        error: tr('连接失败({0})', [e.runtimeType]),
      );
    } finally {
      _checking = false;
      _checkedAt = DateTime.now();
      notifyListeners();
    }
    if (config.config.comfy.server.url != url) unawaited(check(full: true));
  }

  /// 现在存图的文件夹。
  String get imageDir {
    final dir = config.config.comfy.imageDir;
    return dir.isEmpty ? defaultImageDir(config.dir) : dir;
  }

  /// 存档案库时配的图:用这条提示词出的最新一张(空白差别不算),先找这次出的,
  /// 再找出图队列的记录(最多 100 单,比这次留着的 40 张远);没有时 [any] 为真就给最新的一张。
  /// 2026-11-25 用户反馈保存系列配图有的没配上、有的配错:以前只比这次的 40 张、一字不差才算,
  /// 单条保存还会拿别的提示词出的图凑数。
  String? latestFor(String prompt, {bool any = true}) {
    final want = _plain(prompt);
    final hit =
        _stills.where((i) => _plain(i.prompt) == want).firstOrNull?.path ??
        [
          for (final j in jobs)
            if (_plain(j.prompt) == want)
              for (final path in j.images)
                if (!isVideoFile(path) && File(path).existsSync()) path,
        ].firstOrNull;
    return hit ?? (any ? _stills.firstOrNull?.path : null);
  }

  static String _plain(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// 出过的图里不是视频的(视频做不了预览图)。
  Iterable<GeneratedImage> get _stills =>
      _images.where((i) => !isVideoFile(i.path));

  /// 用 [prompt] 出一张,返回出的图和出错的原因(停止了两个都是空的)。
  /// 只由队列([ComfyQueue.generate])调,同一时间只有一张。
  /// [owner] 记着是谁要的,出图时界面据此显示进度。
  Future<ComfyResult> _execute(
    String prompt, {
    Object? owner,
    ComfySize? size,
    Object? settings,
  }) async {
    const none = <GeneratedImage>[];
    final run = ++_run;
    _running = true;
    _error = null;
    _progress = null;
    _transfer = null;
    _owner = owner;
    notifyListeners();
    final client = _client;
    var comfy = config.config.comfy;
    var saved = <GeneratedImage>[];
    String? error;
    try {
      final plugin = await viaPlugin?.call(prompt, size, settings);
      // 刚在 ComfyUI 里存过的改动,这一张就用上。
      if (plugin == null && flowLink != null) {
        await syncFlow();
        comfy = config.config.comfy;
      }
      final out =
          plugin ??
          await client.run(
            // 空的是内置文生图。
            comfy.flow?.text ?? '',
            prompt,
            size: size,
            uploads:
                comfy.inputs[comfy.flow?.id ?? builtinWorkflowId] ?? const {},
            info: _optionsOf == comfy.server.url ? _info : const {},
            // 工作流里写着 {{lora}} 的框换成这里存的语法;没存过就是空串。
            loraSyntax: config.config.comfy.loraTextOf(
              config.config.comfy.flowId,
            ),
            beforeQueue: beforeQueue == null
                ? null
                : (w) => beforeQueue!(w, prompt),
            canceled: () => run != _run,
            onDownload: (t) {
              if (run != _run) return;
              _transfer = t;
              notifyListeners();
            },
            onProgress: (p) {
              if (run != _run) return;
              _progress = p;
              notifyListeners();
            },
          );
      if (run != _run) return (images: none, error: null);
      // 云端出的原图另存进「Penna_Image\<yy_mm_dd>」;本机的 ComfyUI 自己的 output 里就有。
      final downloads = comfy.cloudDownload && !isLocalComfy(comfy.server.url)
          ? await cloudImageDir(comfy.cloudDir)
          : null;
      saved = await _keep(out, prompt, () => run != _run, downloads: downloads);
      if (run != _run) return (images: none, error: null);
      _images = List.unmodifiable(
        [...saved.reversed, ..._images].take(_maxImages),
      );
    } on ComfyException catch (e) {
      if (!e.canceled) error = e.message;
    } on FileSystemException catch (e) {
      error = tr('图片没存上:{0}', [e.message]);
    } on Object catch (e) {
      // 没料到的错误只报类型,原文可能带着地址里的 Key。
      error = tr('出图失败({0})', [e.runtimeType]);
    }
    if (run != _run) return (images: none, error: null);
    _running = false;
    _transfer = null;
    _owner = null;
    _error = error;
    notifyListeners();
    return (images: saved, error: error);
  }

  /// 把传回来的图过一遍插件的钩子、存进图片位置,返回存好的;[canceled] 为真时中途不存了。
  /// [downloads] 给了就另存一份原图(云端 ComfyUI 的「存到本地」)。
  Future<List<GeneratedImage>> _keep(
    List<ComfyImage> out,
    String prompt,
    bool Function() canceled, {
    String? downloads,
  }) async {
    final now = DateTime.now();
    final saved = <GeneratedImage>[];
    for (final got in out) {
      final image = afterImage == null
          ? got
          : await afterImage!(got, prompt, video: isVideoFile(got.name));
      if (canceled()) return const [];
      final small = await _forDisk(image);
      final path = saveComfyImage(imageDir, small.name, small.bytes, now).path;
      // 这次运行里显示、复制的是传回来的原图;磁盘上的是压过的。视频不当图片附件。
      if (!isVideoFile(image.name)) {
        _attachments[path] = Attachment.image(
          name: image.name,
          mime: _mimeOf(image.name),
          bytes: image.bytes,
        );
      }
      saved.add((path: path, prompt: prompt, time: now));
      if (downloads != null) {
        try {
          saveCloudCopy(downloads, image.name, image.bytes, now);
        } on FileSystemException catch (e) {
          // 图已经存进 Penna 的文件夹了,这份没存上不算出图失败。
          debugPrint('云端的图没存进「下载」:${e.message}');
        }
      }
    }
    usageStats.addImages(saved.length, now);
    return saved;
  }

  /// 自己一条队列的插件出一单([ComfyJob.lane] 不是空串):不占 ComfyUI 那条的进度和停止,
  /// 两条各出各的。撤回走 [_laneCancel],插件收到 MCP 的取消通知。
  Future<ComfyResult> _executeLane(ComfyJob job) async {
    const none = <GeneratedImage>[];
    final lane = job.lane;
    _laneJobs[lane] = job.id;
    bool canceled() => _laneJobs[lane] != job.id;
    String? error;
    var saved = <GeneratedImage>[];
    try {
      final out = await viaPlugin?.call(
        job.prompt,
        job.size,
        job.settings,
        lane: lane,
        onCancel: (cancel) => _laneCancel[lane] = cancel,
      );
      if (out == null) throw ComfyException(tr('出图插件没有在运行'));
      if (!canceled()) saved = await _keep(out, job.prompt, canceled);
    } on ComfyException catch (e) {
      if (!e.canceled) error = e.message;
    } on FileSystemException catch (e) {
      error = tr('图片没存上:{0}', [e.message]);
    } on Object catch (e) {
      error = tr('出图失败({0})', [e.runtimeType]);
    }
    if (canceled()) return (images: none, error: null);
    _laneJobs.remove(lane);
    _laneCancel.remove(lane);
    if (saved.isNotEmpty) {
      _images = List.unmodifiable(
        [...saved.reversed, ..._images].take(_maxImages),
      );
    }
    return (images: saved, error: error);
  }

  /// 停下自己一条队列里正在出的那一单。
  void _stopLane(String lane) {
    _laneJobs.remove(lane);
    _laneCancel.remove(lane)?.call();
  }

  /// 存盘用的那份:转成 WebP(尺寸不变);转不了或没变小就存原图。
  Future<ComfyImage> _forDisk(ComfyImage image) async {
    if (isVideoFile(image.name)) return image;
    try {
      final webp = await toStoredWebP(image.bytes);
      if (webp != null && webp.length < image.bytes.length) {
        return (name: 'image.webp', bytes: webp);
      }
    } on Object catch (e) {
      debugPrint('出的图没压成 WebP,存原图:${e.runtimeType}');
    }
    return image;
  }

  /// 停止:ComfyUI 那边的单子在下一次问进度时撤掉。
  void stop() {
    if (!_running) return;
    _run++;
    _running = false;
    _transfer = null;
    _owner = null;
    notifyListeners();
  }

  /// 换存图的位置并把已有的图搬过去;返回搬了几张。
  Future<int> moveTo(String dir) async {
    final from = imageDir;
    final moved = await moveComfyImages(from, dir);
    // 搬过去的图跟着换路径(重名没搬的那张原处还在,不换)。
    _images = List.unmodifiable([
      for (final i in _images)
        if (File(i.path).existsSync())
          i
        else
          (
            path:
                '$dir${Platform.pathSeparator}${File(i.path).uri.pathSegments.last}',
            prompt: i.prompt,
            time: i.time,
          ),
    ]);
    config.update(
      config.config.copyWith(
        comfy: config.config.comfy.copyWith(imageDir: dir),
      ),
    );
    notifyListeners();
    return moved;
  }
}

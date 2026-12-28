import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../l10n/l10n.dart';
import 'attachment.dart';
import 'comfy_canvas.dart';
import 'comfyui_progress.dart';

export 'comfyui_progress.dart' show ComfyProgress;

part 'comfy_history.dart';
part 'comfy_node_info.dart';
part 'comfy_node_spec.dart';
part 'comfy_node_support.dart';
part 'comfy_upload.dart';
part 'comfy_prepare.dart';

// 把 ComfyUI 当出图的后端:直接用它自带的 HTTP 接口,不用装插件,也不走 MCP。
// POST /prompt 排队 → 轮询 GET /history/{id} → GET /view 下载图片。
// 云端的 ComfyUI(租的显卡机器)一样是这套接口,地址换掉就行;Key 给它前面的反向代理用。
// ponytail: 官方的 Comfy Cloud(cloud.comfy.org)接口不一样,没接;要接时另写一个 client。

/// 工作流里写着这个记号的地方会换成提示词。
const comfyPromptMark = '{{prompt}}';

/// 工作流里写着这个的框,出图时换成这个工作流的 LoRA 语法(`<lora:名字:权重>`)。
/// 和 [comfyPromptMark] 一样:只认写着记号的框,别的节点一概不动。
const comfyLoraMark = '{{lora}}';

/// 冷启动要先把几个 GB 的模型读进显存,出视频更慢,等久一点。
const comfyMaxWait = Duration(minutes: 30);

/// Agent 要出图时在回复里写的标签。
const generateImageTag = 'generate-image';

/// 拆出回复里的 `<generate-image>…</generate-image>`(也认 `<generate-image/>`):
/// [asked] 是写了这个标签,[prompt] 是里面写的提示词(空的是用眼前这页的最终提示词)。
/// 流式时半截的标签先不显示。
({String prose, bool asked, String prompt}) splitGenerate(String reply) {
  final full = RegExp(
    '<$generateImageTag\\s*/>|<$generateImageTag\\s*>([\\s\\S]*?)</$generateImageTag>',
  );
  final found = full.allMatches(reply).toList();
  var prose = reply.replaceAll(full, '');
  const open = '<$generateImageTag';
  final half = prose.indexOf(open);
  if (half >= 0) prose = prose.substring(0, half);
  for (var n = open.length - 1; n > 1; n--) {
    if (prose.endsWith(open.substring(0, n))) {
      prose = prose.substring(0, prose.length - n);
      break;
    }
  }
  return (
    prose: prose.trim(),
    asked: found.isNotEmpty,
    prompt: found.isEmpty ? '' : (found.last[1] ?? '').trim(),
  );
}

/// 给用户看的错误;不含 Key。
class ComfyException implements Exception {
  const ComfyException(this.message, {this.canceled = false});

  final String message;

  /// 用户点了停止。
  final bool canceled;

  @override
  String toString() => message;
}

/// 出完往回传图:第几个文件(从 1 数)、一共几个、这个下了多少字节、一共多少(不知道是 -1)。
typedef ComfyTransfer = ({int file, int files, int got, int total});

/// 出的一张图:ComfyUI 里的文件名和内容。
typedef ComfyImage = ({String name, Uint8List bytes});

typedef _Node = Map<String, Object?>;

/// 读用户导入的工作流,得到「导出 (API)」的格式:一张"节点编号 → 节点"的表,
/// 每个节点有 class_type。普通保存的(带 nodes 列表)先转过来(见 [canvasToApi])。
Map<String, Object?> parseApiWorkflow(String text) {
  Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw ComfyException(tr('不是有效的工作流 JSON'));
  }
  if (json is! Map<String, Object?>) {
    throw ComfyException(tr('不是有效的工作流 JSON'));
  }
  if (isCanvasWorkflow(json)) return canvasToApi(json);
  final ok =
      json.isNotEmpty &&
      json.values.every((n) => n is Map && n['class_type'] is String);
  if (!ok) throw ComfyException(tr('不是 ComfyUI 的 API 格式工作流'));
  return connectedToOutputs(json);
}

/// 输出节点:存图、预览图,也有存视频、存音频、动图的(SaveVideo、SaveWEBM、SaveAudio、
/// SaveAnimatedPNG、VHS 的 Video Combine)。2026-11-23 用户反馈:改过的 H3 工作流把存视频
/// 节点挪出了 `Penna.Output` 组,导入时报「没有保存图像的节点」。
final comfyOutputType = RegExp(r'^(Save|Preview)|VideoCombine');

/// 只留从输出(存图、预览图、`Penna.Output` 组)往回接得上的节点,同画布格式的转法
/// (2026-11-16 用户反馈:「导出 (API)」里放在工作区没接线的节点也列进侧栏能改,
/// 改了它的模型也不起作用)。一个输出都认不出时原样返回。
Map<String, Object?> connectedToOutputs(Map<String, Object?> wf) {
  final todo = [
    for (final MapEntry(:key, :value) in wf.entries)
      if (value is Map &&
          (comfyOutputType.hasMatch('${value['class_type']}') ||
              '${(value['_meta'] as Map?)?['title'] ?? ''}'.startsWith(
                'Penna.Output',
              )))
        key,
  ];
  if (todo.isEmpty) return wf;
  final keep = <String>{};
  while (todo.isNotEmpty) {
    final id = todo.removeLast();
    if (wf[id] == null || !keep.add(id)) continue;
    for (final v in _inputs(wf[id]).values) {
      // 接线写成 [来源节点编号, 第几个输出]。
      if (v is List && v.length == 2 && v.first is String) {
        todo.add(v.first as String);
      }
    }
  }
  if (keep.length == wf.length) return wf;
  return {
    for (final MapEntry(:key, :value) in wf.entries)
      if (keep.contains(key)) key: value,
  };
}

final _dateMark = RegExp(r'%date:([^%]+)%');
final _widgetMark = RegExp(r'%([^%.:]+)\.([^%.:]+)%');
final _dateToken = RegExp('yyyy|yy|MM|M|dd|d|hh|h|mm|m|ss|s');

/// 存图节点文件名里的 `%date:yy_MM_dd%`、`%节点标题.控件%`:ComfyUI 的网页在提交前
/// 自己换掉,直接调接口时要我们换(2026-11-16 用户反馈:标准工作流的存图节点报
/// 「目录名称无效 …\output\%date:yy_MM_dd%」)。写法照官方前端的 formatDate。
String expandComfyText(String text, Map<String, Object?> wf, DateTime now) {
  String two(int n) => '$n'.padLeft(2, '0');
  final dated = text.replaceAllMapped(
    _dateMark,
    (m) => m[1]!.replaceAllMapped(_dateToken, (t) {
      return switch (t[0]) {
        'yyyy' => '${now.year}',
        'yy' => two(now.year % 100),
        'MM' => two(now.month),
        'M' => '${now.month}',
        'dd' => two(now.day),
        'd' => '${now.day}',
        'hh' => two(now.hour),
        'h' => '${now.hour}',
        'mm' => two(now.minute),
        'm' => '${now.minute}',
        'ss' => two(now.second),
        _ => '${now.second}',
      };
    }),
  );
  return dated.replaceAllMapped(_widgetMark, (m) {
    for (final node in wf.values) {
      if (node is! Map) continue;
      final title = '${(node['_meta'] as Map?)?['title'] ?? ''}';
      if (title != m[1] && node['class_type'] != m[1]) continue;
      final v = _inputs(node)[m[2]];
      if (v is String || v is num || v is bool) return '$v';
    }
    return m[0]!;
  });
}

/// 连一台 ComfyUI。[url] 是本机的 `http://127.0.0.1:8188` 或云端的地址。
class ComfyClient {
  ComfyClient(String url, {this.key = ''})
    : _root = url.trim().replaceAll(RegExp(r'/+$'), '');

  final String _root;
  final String key;

  /// 两次问「做好了吗」之间等多久(测试里改短)。
  Duration poll = const Duration(seconds: 1);

  Future<HttpClientResponse> _open(
    HttpClient http,
    String method,
    String path, [
    Object? body,
    String tag = '',
  ]) async {
    final uri = Uri.tryParse('$_root$path');
    if (uri == null || !uri.isScheme('http') && !uri.isScheme('https')) {
      throw ComfyException(tr('地址要以 http:// 或 https:// 开头'));
    }
    try {
      final req = await http.openUrl(method, uri);
      if (key.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }
      // 只要变过的:没变服务器回 304。
      if (tag.isNotEmpty) req.headers.set(HttpHeaders.ifNoneMatchHeader, tag);
      if (body case (final ContentType type, final List<int> bytes)) {
        // 传文件(multipart):自己拼好的整段。
        req.headers.contentType = type;
        req.contentLength = bytes.length;
        req.add(bytes);
      } else if (body != null) {
        // 写明长度,不分块发:有的反向代理、简单的服务端读不了分块的请求体。
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      return await req.close();
    } on SocketException {
      throw ComfyException(tr('连不上 ComfyUI({0}),请确认它已启动、地址正确', [_root]));
    } on HttpException {
      throw ComfyException(tr('连不上 ComfyUI({0}),请确认它已启动、地址正确', [_root]));
    }
  }

  /// [onBytes] 报收到了多少字节、一共多少(服务器没说时是 -1)。
  Future<Uint8List> _send(
    String method,
    String path, [
    Object? body,
    void Function(int got, int total)? onBytes,
  ]) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final res = await _open(http, method, path, body);
      final bytes = await res.fold(BytesBuilder(copy: false), (b, d) {
        b.add(d);
        onBytes?.call(b.length, res.contentLength);
        return b;
      });
      final data = bytes.takeBytes();
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw ComfyException(
          tr('ComfyUI 拒绝了请求({0}),请检查 Key', [res.statusCode]),
        );
      }
      if (res.statusCode >= 300) {
        throw ComfyException(
          tr('ComfyUI 返回 {0}:{1}', [
            res.statusCode,
            describeComfyError(utf8.decode(data, allowMalformed: true)),
          ]),
        );
      }
      return data;
    } finally {
      http.close(force: true);
    }
  }

  Future<Object?> _json(String method, String path, [Object? body]) async {
    final text = utf8.decode(
      await _send(method, path, body),
      allowMalformed: true,
    );
    try {
      return jsonDecode(text);
    } on FormatException {
      throw ComfyException(tr('ComfyUI 返回的不是 JSON,地址可能填错了'));
    }
  }

  /// ComfyUI 用户文件夹里 workflows 下存着的工作流(相对路径,斜杠统一成 `/`)。
  Future<List<String>> savedWorkflows() async {
    final list = await _json(
      'GET',
      '/userdata?dir=workflows&recurse=true&split=false',
    );
    return [
      for (final f in list is List ? list : const [])
        if (f is String) f.replaceAll(r'\', '/'),
    ];
  }

  /// 读 ComfyUI 的 workflows/[path] 和它的版本(ETag)。给了 [tag] 而文件没变过返回 null
  /// (ComfyUI 回 304,不传正文);文件不在了抛 [ComfyException]。
  Future<({String text, String tag})?> readWorkflow(
    String path, {
    String tag = '',
  }) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final res = await _open(
        http,
        'GET',
        '/userdata/${Uri.encodeComponent('workflows/$path')}',
        null,
        tag,
      );
      if (res.statusCode == HttpStatus.notModified) return null;
      if (res.statusCode == HttpStatus.notFound) {
        throw ComfyException(tr('ComfyUI 里找不到「{0}」了', [path]));
      }
      if (res.statusCode != HttpStatus.ok) {
        throw ComfyException(tr('ComfyUI 返回 {0}:{1}', [res.statusCode, path]));
      }
      final text = await utf8.decodeStream(res);
      return (text: text, tag: res.headers.value(HttpHeaders.etagHeader) ?? '');
    } on FormatException {
      throw ComfyException(tr('读不了「{0}」', [path]));
    } finally {
      http.close(force: true);
    }
  }

  /// 把 [text] 存成 ComfyUI 的 workflows/[path];那里已经有同名文件就不盖([overwrite] 才盖)。
  Future<void> saveWorkflow(
    String path,
    String text, {
    bool overwrite = false,
  }) => _send(
    'POST',
    '/userdata/${Uri.encodeComponent('workflows/$path')}?overwrite=$overwrite',
    (ContentType.json, utf8.encode(text)),
  );

  /// 测试连接:能连上就返回 ComfyUI 的版本(老版本不报版本时是空串)。
  Future<String> version() async {
    final stats = await _json('GET', '/system_stats');
    final system = stats is Map ? stats['system'] : null;
    return system is Map ? '${system['comfyui_version'] ?? ''}' : '';
  }

  /// 最近 [max] 单出过的图(ComfyUI 重启后它的历史就清空了)。
  Future<List<ComfyShot>> history({int max = 300}) async =>
      parseHistory(await _json('GET', '/history?max_items=$max'));

  /// 本机 ComfyUI 的输出文件夹(照启动参数找,见 [localOutputDir])。
  Future<String?> outputDir() async =>
      localOutputDir(await _json('GET', '/system_stats'));

  /// 输出文件夹最外层的图(新改的在前);老版本的 ComfyUI 没有这个接口,会抛 [ComfyException]。
  Future<List<Map<String, Object?>>> outputFiles() async =>
      parseOutputFiles(await _json('GET', '/internal/files/output'));

  /// 输出文件夹里的全部图(连子文件夹,新的在前):要 ComfyUI 带 `--enable-assets` 启动,
  /// 没开时是 null(只能用 [outputFiles] 列最外层)。最多 [_maxDiskShots] 张。
  Future<List<ComfyShot>?> outputAssets() async {
    final all = <ComfyShot>[];
    final cursors = <String>{};
    String? after;
    try {
      do {
        final page = await _json(
          'GET',
          '/api/assets?tags_all=output&limit=500'
              '${after == null ? '' : '&after=${Uri.encodeQueryComponent(after)}'}',
        );
        all.addAll(parseOutputAssets(page).take(_maxDiskShots - all.length));
        final cursor = page is Map ? page['next_cursor'] : null;
        if (cursor is! String || cursor.isEmpty || !cursors.add(cursor)) break;
        after = cursor;
      } while (all.length < _maxDiskShots);
    } on ComfyException {
      return all.isEmpty ? null : all;
    }
    return all;
  }

  /// 从 ComfyUI 的历史里去掉这几单(输出文件夹里的图片文件不删,ComfyUI 没有删文件的接口)。
  Future<void> forget(List<String> ids) =>
      _send('POST', '/history', {'delete': ids});

  /// 一张图的地址;[preview] 时让 ComfyUI 压成 WebP 再给(缩略图用,小得多)。
  String viewUrl(Map<String, Object?> file, {bool preview = false}) {
    final query = Uri(
      queryParameters: {
        'filename': '${file['filename']}',
        'subfolder': '${file['subfolder'] ?? ''}',
        'type': '${file['type'] ?? 'output'}',
        if (preview) 'preview': 'webp;75',
      },
    ).query;
    return '$_root/view?$query';
  }

  /// 请求图片时要带的头(有 Key 时)。
  Map<String, String> get headers => {
    if (key.isNotEmpty) HttpHeaders.authorizationHeader: 'Bearer $key',
  };

  /// 下载一张图的原图;[onBytes] 报下了多少(见 [_send])。
  Future<Uint8List> download(
    Map<String, Object?> file, {
    void Function(int got, int total)? onBytes,
  }) => _send('GET', viewUrl(file).substring(_root.length), null, onBytes);

  /// 测连接:版本和这一问来回花了多少毫秒。
  Future<({String version, int ms})> ping() async {
    final clock = Stopwatch()..start();
    final v = await version();
    return (version: v, ms: clock.elapsedMilliseconds);
  }

  /// ComfyUI 里放着的大模型,内置的文生图用第一个。
  Future<List<String>> checkpoints() =>
      options('CheckpointLoaderSimple', 'ckpt_name');

  /// [type] 这种节点的 [key] 能选哪些(模型、LoRA 的文件名)。没有这种节点时是空的。
  Future<List<String>> options(String type, String key) async {
    final info = await _json(
      'GET',
      '/object_info/${Uri.encodeComponent(type)}',
    );
    return parseNodeInfo(info)[type]?[key] ?? const [];
  }

  /// 这台 ComfyUI 的全部节点和下拉名单(云端装的节点多时有十几 MB,在 isolate 里读)。
  /// 给了 [cache] 就把原文压缩后存在那里(见 [readNodeCache])。
  Future<(ComfyNodeInfo, NodeSpecs)> objectInfo({String? cache}) async {
    final bytes = await _send('GET', '/object_info');
    try {
      return await Isolate.run(() {
        final json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        final read = (parseNodeInfo(json), parseNodeSpecs(json));
        if (cache != null && read.$2.isNotEmpty) {
          try {
            File(cache)
              ..createSync(recursive: true)
              ..writeAsBytesSync(gzip.encode(bytes));
          } on FileSystemException {
            // 存不了只是下次没开 ComfyUI 时加不了节点。
          }
        }
        return read;
      });
    } on FormatException {
      throw ComfyException(tr('ComfyUI 返回的不是 JSON,地址可能填错了'));
    }
  }

  /// Lora Manager 插件(装了才有)的 LoRA 列表;没装这个插件时抛 [ComfyException]。
  /// [sortBy] 支持 name / date / usage / recent;[folder] 是它的文件夹路径(空是根)。
  Future<Object?> loraLibrary({
    int page = 1,
    int pageSize = 24,
    String search = '',
    String sortBy = 'name',
    String folder = '',
    bool favoritesOnly = false,
  }) => _json(
    'GET',
    '/api/lm/loras/list?${Uri(queryParameters: {'page': '$page', 'page_size': '$pageSize', 'sort_by': sortBy, if (search.trim().isNotEmpty) 'search': search.trim(), if (folder.isNotEmpty) 'folder': folder, if (favoritesOnly) 'favorites_only': 'true'}).query}',
  );

  /// 在 Lora Manager 里收藏或取消收藏 [path](列表里的 `file_path`);同它网页上的星标。
  Future<void> setLoraFavorite(String path, bool favorite) => _json(
    'POST',
    '/api/lm/loras/save-metadata',
    {'file_path': path, 'favorite': favorite},
  );

  /// Lora Manager 的文件夹列表(第一项一般是空串,表示根)。
  Future<Object?> loraFolders() => _json('GET', '/api/lm/loras/folders');

  /// 把 Lora Manager 给的相对地址(预览图)拼成完整地址。
  String absolute(String path) {
    if (path.isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return path.startsWith('/') ? '$_root$path' : '$_root/$path';
  }

  /// 用 [workflow](导入的工作流全文;空的用内置文生图)出图,返回出的每一张。
  /// [size] 给了就按它的宽高出(见 [prepareWorkflow])。
  /// [canceled] 返回 true 时把单子从队列里撤掉(正在跑的就打断),抛 canceled 的 [ComfyException]。
  /// [onProgress] 报整单的进度(0 到 1),听不到 WebSocket 时不报。
  /// [uploads] 是要先传上去的文件(格子的 id → 本机路径,见 [uploadSlots])。
  /// [info] 是这台的节点名单:模型名的文件夹分隔换成它的写法(见 [adaptToServer])。
  /// [onDownload] 报跑完之后往回传到哪了。
  /// 出的也可能是视频(见 [isVideoFile])。
  Future<List<ComfyImage>> run(
    String workflow,
    String prompt, {
    ComfySize? size,
    bool Function()? canceled,
    void Function(ComfyProgress)? onProgress,
    Map<String, String> uploads = const {},
    ComfyNodeInfo info = const {},
    void Function(ComfyTransfer)? onDownload,
    String loraSyntax = '',
    Future<Map<String, Object?>> Function(Map<String, Object?> workflow)?
    beforeQueue,
  }) async {
    void checkCanceled() {
      if (canceled?.call() ?? false) {
        throw ComfyException(tr('已停止出图'), canceled: true);
      }
    }

    checkCanceled();
    Map<String, Object?> base;
    if (workflow.trim().isEmpty) {
      final models = await checkpoints();
      if (models.isEmpty) throw ComfyException(tr('ComfyUI 里还没有模型'));
      base = defaultWorkflow(models.first);
    } else {
      base = parseApiWorkflow(workflow);
    }
    base = adaptToServer(
      await _withUploads(base, uploads, checkCanceled),
      info,
    );
    checkCanceled();
    final filled = prepareWorkflow(
      base,
      prompt,
      size: size,
      loraSyntax: loraSyntax,
    );
    // 插件的出图前钩子:填好提示词、尺寸、种子之后,排队之前。
    final prepared = beforeQueue == null ? filled : await beforeQueue(filled);
    checkCanceled();
    // 进度按 client_id 发到对应的 WebSocket 上:先连上再排队。
    final clientId = 'penna-${Random().nextInt(1 << 32)}';
    String? id;
    final ready = Completer<void>();
    final stopWatching = onProgress == null
        ? () {}
        : await watchComfyProgress(
            _root,
            clientId,
            prepared,
            promptId: () => id,
            promptReady: ready.future,
            onProgress: onProgress,
            key: key,
          );
    final Object? outputs;
    try {
      checkCanceled();
      final queued = await _json('POST', '/prompt', {
        'prompt': prepared,
        'client_id': clientId,
      });
      final got = queued is Map ? queued['prompt_id'] : null;
      if (got is! String) throw ComfyException(tr('ComfyUI 没有返回任务编号'));
      id = got;
      ready.complete();
      outputs = await _wait(got, canceled);
    } finally {
      stopWatching();
    }
    checkCanceled();
    final files = pickOutputImages(outputs, videos: true);
    if (files.isEmpty) {
      throw ComfyException(tr('工作流跑完了,但没有出图:请确认里面有保存图像的节点'));
    }
    // 云端的传回来可能很慢:一张张报下到多少了。
    final images = <ComfyImage>[];
    for (final (i, f) in files.indexed) {
      final bytes = await download(
        f,
        onBytes: (got, total) {
          checkCanceled();
          onDownload?.call((
            file: i + 1,
            files: files.length,
            got: got,
            total: total,
          ));
        },
      );
      checkCanceled();
      images.add((name: f['filename'] as String, bytes: bytes));
    }
    return images;
  }

  /// 等单子做完,返回它的 outputs。
  Future<Object?> _wait(String id, bool Function()? canceled) async {
    final deadline = DateTime.now().add(comfyMaxWait);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(poll);
      if (canceled?.call() ?? false) {
        await _cancel(id);
        throw ComfyException(tr('已停止出图'), canceled: true);
      }
      // 做完之前是空的。
      final history = await _json('GET', '/history/$id');
      final entry = history is Map ? history[id] : null;
      if (entry is! Map) continue;
      final status = entry['status'];
      if (status is Map && status['status_str'] == 'error') {
        throw ComfyException(tr('工作流执行失败:{0}', [_failure(status)]));
      }
      return entry['outputs'];
    }
    throw ComfyException(tr('ComfyUI 超过 {0} 分钟没有出图', [comfyMaxWait.inMinutes]));
  }

  String _failure(Map status) {
    for (final m in status['messages'] as List? ?? const []) {
      if (m is List && m.length > 1 && m[0] == 'execution_error') {
        final d = m[1];
        if (d is Map) {
          return _cut('${d['node_type']}:${d['exception_message']}', 300);
        }
      }
    }
    return tr('未知错误');
  }

  /// 撤掉单子:还在排队就从队列里删,正在跑的才打断(老版本的 /interrupt 会打断别人的)。
  Future<void> _cancel(String id) async {
    try {
      final queue = await _json('GET', '/queue');
      final running = [
        if (queue is Map && queue['queue_running'] is List)
          for (final item in queue['queue_running'] as List)
            if (item is List && item.length > 1) item[1],
      ].contains(id);
      await _send('POST', '/queue', {
        'delete': [id],
      });
      if (running) await _send('POST', '/interrupt', {'prompt_id': id});
    } on ComfyException {
      // 撤不掉就让它跑完,结果不要了。
    }
  }
}

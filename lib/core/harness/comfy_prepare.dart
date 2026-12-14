part of 'comfyui.dart';

/// 随 Penna 带的标准工作流(名字、资源路径),「设置 → ComfyUI」里「内置工作流」加进列表。
/// 按组名协议标好;文件名留空的参考图是可选素材。
const standardWorkflows = [
  ('Penna General', 'assets/comfy/penna-general.json'),
  ('Qwen-Image 2.1 Edit', 'assets/comfy/qwen-image-2.1-edit.json'),
  ('MiniMax H3 Video', 'assets/comfy/minimax-h3-video.json'),
  ('SnapRef Moss', 'assets/comfy/snapref-moss.json'),
];

/// 没导入工作流时用的:最基本的文生图,模型用 ComfyUI 里的 [checkpoint]。
Map<String, Object?> defaultWorkflow(String checkpoint) => {
  '4': {
    'class_type': 'CheckpointLoaderSimple',
    'inputs': {'ckpt_name': checkpoint},
  },
  '6': {
    'class_type': 'CLIPTextEncode',
    'inputs': {
      'text': comfyPromptMark,
      'clip': ['4', 1],
    },
  },
  '7': {
    'class_type': 'CLIPTextEncode',
    'inputs': {
      'text': 'lowres, bad anatomy, bad hands, worst quality, low quality',
      'clip': ['4', 1],
    },
  },
  '5': {
    'class_type': 'EmptyLatentImage',
    'inputs': {'width': 1024, 'height': 1024, 'batch_size': 1},
  },
  '3': {
    'class_type': 'KSampler',
    'inputs': {
      'seed': 0,
      'steps': 25,
      'cfg': 6,
      'sampler_name': 'euler_ancestral',
      'scheduler': 'normal',
      'denoise': 1,
      'model': ['4', 0],
      'positive': ['6', 0],
      'negative': ['7', 0],
      'latent_image': ['5', 0],
    },
  },
  '8': {
    'class_type': 'VAEDecode',
    'inputs': {
      'samples': ['3', 0],
      'vae': ['4', 2],
    },
  },
  '9': {
    'class_type': 'SaveImage',
    'inputs': {
      'filename_prefix': 'Penna',
      'images': ['8', 0],
    },
  },
};

int _byId(String a, String b) {
  final x = int.tryParse(a), y = int.tryParse(b);
  return x != null && y != null ? x.compareTo(y) : a.compareTo(b);
}

_Node? _linked(Map<String, Object?> wf, Object? link) =>
    link is List && link.isNotEmpty ? wf['${link[0]}'] as _Node? : null;

_Node _inputs(Object? node) =>
    (node as Map)['inputs'] as _Node? ?? <String, Object?>{};

/// 正面提示词框:从采样器的 positive(Flux 的 BasicGuider 是 conditioning)顺着线往上找,
/// 最多走 4 个节点(中间可以隔着 FluxGuidance 这类),碰到第一个有文字框的节点。
_Node? _positiveTextNode(Map<String, Object?> wf) {
  final ids = wf.keys.toList()..sort(_byId);
  for (final id in ids) {
    final node = wf[id] as Map;
    final inputs = _inputs(node);
    var at = _linked(
      wf,
      inputs['positive'] ??
          (node['class_type'] == 'BasicGuider' ? inputs['conditioning'] : null),
    );
    for (var hops = 0; at != null && hops < 4; hops++) {
      final own = _inputs(at);
      if (own['text'] is String || own['text_g'] is String) return own;
      at = _linked(wf, own['conditioning']);
    }
  }
  return null;
}

/// 出图的宽高(区域控制的画板尺寸)。
typedef ComfySize = ({int width, int height});

/// 空白画布节点(EmptyLatentImage、EmptySD3LatentImage 这类)。
final _emptyLatent = RegExp(r'^Empty.*Latent');

/// 出图尺寸在哪几个节点上(编号):标了 `Penna.Latent` 组的,没有就是所有空白画布节点。
List<String> latentNodeIds(Map<String, Object?> wf) {
  final all = [
    for (final MapEntry(key: id, value: node) in wf.entries)
      if (node is Map &&
          _inputs(node)['width'] is num &&
          _inputs(node)['height'] is num)
        (id, node),
  ];
  final marked = [
    for (final (id, n) in all)
      if ('${(n['_meta'] as Map?)?['title'] ?? ''}'.startsWith('Penna.Latent'))
        id,
  ];
  if (marked.isNotEmpty) return marked;
  return [
    for (final (id, n) in all)
      if (_emptyLatent.hasMatch('${n['class_type']}')) id,
  ];
}

/// ComfyUI 的潜空间按 8 像素一格:取最近的 8 的倍数。
int snapLatent(int v) => max(16, (v / 8).round() * 8);

/// 准备好排队的一份工作流(不改原来的):
/// - 提示词放进写着 `{{prompt}}` 的地方;没有这个记号就放进正面提示词框;
/// - 所有 seed / noise_seed 换成随机数,不然 ComfyUI 把重复的单子当成做过的,什么都不出;
/// - 给了 [size] 就把空白画布的宽高换成它(区域控制的画板尺寸)。
/// 两处都找不到放提示词的地方时抛 [ComfyException]。
Map<String, Object?> prepareWorkflow(
  Map<String, Object?> workflow,
  String prompt, {
  Random? random,
  ComfySize? size,
  String loraSyntax = '',
}) {
  final wf = jsonDecode(jsonEncode(workflow)) as Map<String, Object?>;
  final dice = random ?? Random();
  if (size != null) {
    for (final id in latentNodeIds(wf)) {
      final inputs = _inputs(wf[id]);
      inputs['width'] = snapLatent(size.width);
      inputs['height'] = snapLatent(size.height);
    }
  }
  var marked = false;
  final now = DateTime.now();
  for (final node in wf.values) {
    final inputs = _inputs(node);
    for (final key in inputs.keys.toList()) {
      final value = inputs[key];
      // LoRA 语法先换:写着 {{lora}} 的框只由这里改,别的节点一概不碰。
      if (value is String && value.contains(comfyLoraMark)) {
        inputs[key] = value.replaceAll(comfyLoraMark, loraSyntax);
      }
      final after = inputs[key];
      if (key == 'filename_prefix' && after is String) {
        inputs[key] = expandComfyText(after, workflow, now);
      } else if (after is String && after.contains(comfyPromptMark)) {
        inputs[key] = after.replaceAll(comfyPromptMark, prompt);
        marked = true;
      } else if ((key == 'seed' || key == 'noise_seed') && after is num) {
        inputs[key] = dice.nextInt(1 << 32);
      }
    }
  }
  if (marked) return wf;
  final box = _positiveTextNode(wf);
  if (box == null) {
    throw ComfyException(
      tr('找不到正面提示词框:在那个框里写上 {0},再导出 (API)', [comfyPromptMark]),
    );
  }
  for (final key in const ['text', 'text_g', 'text_l']) {
    if (box[key] is String) box[key] = prompt;
  }
  return wf;
}

/// 跑过的工作流里正面提示词框的字;找不到是空串。
String positivePromptOf(Map<String, Object?> workflow) {
  final box = _positiveTextNode(workflow);
  return '${box?['text'] ?? box?['text_g'] ?? ''}'.trim();
}

/// 认得的视频后缀。ComfyUI 出视频时,官方 SaveVideo 记在 `images`(带 `animated`),
/// VideoHelperSuite 的 Video Combine 记在 `gifs`,有的节点记在 `videos` / `video`。
const videoExtensions = {'mp4', 'webm', 'mov', 'mkv', 'avi', 'm4v'};

/// [name] 是视频文件吗(看后缀)。
bool isVideoFile(String name) => videoExtensions.contains(
  name.substring(name.lastIndexOf('.') + 1).toLowerCase(),
);

/// 一次运行的结果里要下载的图:有存下来的(SaveImage,type 是 output)就只要它们,
/// 没有才要预览图(PreviewImage,type 是 temp)。[videos] 时连视频一起要(出图时);
/// 档案库的图片分区只要图。
List<Map<String, Object?>> pickOutputImages(
  Object? outputs, {
  bool videos = false,
}) {
  final keys = videos
      ? const ['images', 'gifs', 'videos', 'video']
      : const ['images'];
  final files = [
    if (outputs is Map)
      for (final out in outputs.values)
        if (out is Map)
          for (final key in keys)
            if (out[key] is List)
              for (final f in out[key] as List)
                if (f is Map && f['filename'] is String)
                  f.cast<String, Object?>(),
  ];
  final saved = files.where((f) => f['type'] == 'output').toList();
  return saved.isNotEmpty ? saved : files;
}

/// ComfyUI 校验不过时会写明哪个节点哪个输入不对:留下这部分,截短。
String describeComfyError(String body) {
  try {
    final json = jsonDecode(body);
    if (json is Map) {
      final nodes = [
        if (json['node_errors'] is Map)
          for (final n in (json['node_errors'] as Map).values)
            if (n is Map && n['errors'] is List)
              for (final e in n['errors'] as List)
                if (e is Map)
                  '${n['class_type']}:${e['message']} ${e['details'] ?? ''}'
                      .trim(),
      ];
      final error = json['error'];
      final message = error is Map ? '${error['message'] ?? ''}' : '';
      final all = [message, ...nodes].where((s) => s.isNotEmpty).join(tr(';'));
      if (all.isNotEmpty) return _cut(all, 300);
    }
  } on FormatException {
    // 不是 JSON:下面照原文截短。
  }
  return _cut(body, 160);
}

String _cut(String s, int n) => s.length > n ? '${s.substring(0, n)}…' : s;

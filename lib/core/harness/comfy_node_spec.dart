part of 'comfyui.dart';

// 一台 ComfyUI 的节点资料(2026-12-14,模拟画布和 Agent 改工作流用):每种节点有哪些输入、
// 输出、默认值。从 `/object_info` 读,原文压缩后存一份在本机,没开 ComfyUI 时也能加节点。

/// 节点的一个输入。[options] 不是 null 的是下拉;[isWidget] 的在节点上直接填,别的要接线。
class NodeInput {
  const NodeInput({
    required this.name,
    required this.type,
    this.options,
    this.initial,
    this.min,
    this.max,
    this.optional = false,
    this.multiline = false,
    this.seed = false,
    this.linkOnly = false,
  });

  final String name, type;
  final List<String>? options;
  final Object? initial;
  final num? min, max;
  final bool optional, multiline;

  /// 种子:后面跟着「生成后怎么变」那个控件。
  final bool seed;

  /// 写明了只能接线(forceInput)。
  final bool linkOnly;

  bool get isWidget =>
      !linkOnly &&
      (options != null ||
          const {'INT', 'FLOAT', 'STRING', 'BOOLEAN'}.contains(type));

  /// 新加节点时填的值。
  Object? get start =>
      initial ??
      switch (type) {
        _ when options != null => options!.firstOrNull ?? '',
        'INT' || 'FLOAT' => min ?? 0,
        'BOOLEAN' => false,
        _ => '',
      };
}

typedef NodeOutput = ({String name, String type});

/// 一种节点。
class NodeSpec {
  const NodeSpec({
    required this.type,
    required this.title,
    required this.category,
    required this.inputs,
    required this.outputs,
    this.words = '',
  });

  final String type, title, category;
  final List<NodeInput> inputs;
  final List<NodeOutput> outputs;

  /// 搜索用:类型、名字、分类、别名,小写。
  final String words;

  NodeInput? input(String name) =>
      inputs.where((i) => i.name == name).firstOrNull;
}

typedef NodeSpecs = Map<String, NodeSpec>;

/// 接线两头的类型对得上吗(`*` 什么都接,`INT,FLOAT` 是哪个都行)。
bool sameComfyType(String a, String b) =>
    a == '*' ||
    b == '*' ||
    a.split(',').toSet().intersection(b.split(',').toSet()).isNotEmpty;

NodeSpecs parseNodeSpecs(Object? json) {
  // 几百个节点带着同一份模型名单:只留一份。
  final lists = <String, List<String>>{};
  List<String>? shared(List<String>? names) =>
      names == null ? null : lists.putIfAbsent(names.join('\n'), () => names);
  NodeInput input(String name, Object? spec, bool optional) {
    final first = spec is List && spec.isNotEmpty ? spec[0] : null;
    final more = spec is List && spec.length > 1 && spec[1] is Map
        ? spec[1] as Map
        : const <Object?, Object?>{};
    final options = shared(_comboOf(spec));
    return NodeInput(
      name: name,
      type: options != null ? 'COMBO' : '$first',
      options: options,
      initial: switch (more['default']) {
        final num v => v,
        final bool v => v,
        final String v => v,
        _ => null,
      },
      min: more['min'] as num?,
      max: more['max'] as num?,
      optional: optional,
      multiline: more['multiline'] == true,
      seed: more['control_after_generate'] == true,
      linkOnly: more['forceInput'] == true,
    );
  }

  return {
    if (json is Map)
      for (final MapEntry(key: type, :value) in json.entries)
        if (value is Map)
          '$type': NodeSpec(
            type: '$type',
            title: '${value['display_name'] ?? type}',
            category: '${value['category'] ?? ''}',
            inputs: [
              for (final group in const ['required', 'optional'])
                if ((value['input'] as Map?)?[group] case final Map inputs)
                  for (final MapEntry(:key, value: spec) in inputs.entries)
                    input('$key', spec, group == 'optional'),
            ],
            outputs: [
              if (value['output'] case final List types)
                for (final (i, t) in types.indexed)
                  (
                    name:
                        '${(value['output_name'] as List?)?.elementAtOrNull(i) ?? t}',
                    type: t is List ? 'COMBO' : '$t',
                  ),
            ],
            words: [
              type,
              value['display_name'],
              value['category'],
              if (value['search_aliases'] case final List more) ...more,
            ].join(' ').toLowerCase(),
          ),
  };
}

/// 按几个词找节点(每个词都要对上),名字里就有的排前面。
List<NodeSpec> searchNodes(NodeSpecs specs, String query, {int limit = 60}) {
  final words = query.toLowerCase().split(RegExp(r'[\s,，]+'))
    ..removeWhere((w) => w.isEmpty);
  int rank(NodeSpec s) {
    final name = '${s.type} ${s.title}'.toLowerCase();
    if (words.isEmpty) return 2;
    if (s.type.toLowerCase() == words.join() ||
        s.title.toLowerCase() == words.join(' ')) {
      return 0;
    }
    return words.every(name.contains) ? 1 : 2;
  }

  final hits = [
    for (final s in specs.values)
      if (words.every(s.words.contains)) (rank(s), s.title.length, s),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final h in hits.take(limit)) h.$3];
}

/// 本机存着的节点资料;没有、读不了是 null。
Future<(ComfyNodeInfo, NodeSpecs)?> readNodeCache(String path) async {
  if (!File(path).existsSync()) return null;
  try {
    return await Isolate.run(() {
      final json = jsonDecode(
        utf8.decode(gzip.decode(File(path).readAsBytesSync())),
      );
      return (parseNodeInfo(json), parseNodeSpecs(json));
    });
  } on Object {
    // 写到一半断过、旧格式:当没有,下次连上重读。
    return null;
  }
}

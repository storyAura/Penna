part of 'comfyui.dart';

// 插件教 Penna 认的 ComfyUI 节点(2026-12-14 用户要求:SnapRef 这类角色参考做成插件,不内置):
// 清单的 `nodes` 写明一种节点有哪几个放图的格子、哪些参数能在侧栏调、怎么提醒 Agent
// (docs/plugin-spec.md「认识新节点」)。工作流里有这种节点时,侧栏、对话附图、Agent 才有这些。

/// 按语言写的字(至少有 zh)。
typedef NodeLabel = Map<String, String>;

String nodeLabel(NodeLabel label) =>
    label[currentLanguage == 'zh-Hans' ? 'zh' : currentLanguage] ??
    label['zh']!;

/// 什么时候用得上:这个节点别的输入 → 几种写法,对上一种就行。`*` 代表任意一段,
/// `!` 开头的是不能是它(换成不支持的模型文件时,把那几项收起来)。空的是一直用得上。
typedef NodeWhen = Map<String, List<String>>;

/// 能在侧栏调的一个参数。[key] 是 Agent 写 `<comfy-set>` 用的名字(空的不给 Agent 改);
/// [image] 写着哪个放图的格子时,至少放了两张、而且那一格放了图才显示。
typedef NodeParam = ({
  String input,
  NodeLabel label,
  num min,
  num max,
  String key,
  String image,
  NodeWhen when,
});

/// 一个选项:[value] 写进节点,[key] 是 Agent 用的词(不带空格)。
typedef NodeOption = ({Object value, NodeLabel label, String key});

/// 能在侧栏选的一个参数(模式、开关这类;2026-12-23 SnapRef v4)。[key]、[image] 同 [NodeParam]。
class NodeChoice {
  const NodeChoice({
    required this.input,
    required this.label,
    required this.options,
    required this.fallback,
    this.key = '',
    this.image = '',
    this.item = 0,
    this.when = const {},
  });

  final String input, key, image;
  final NodeLabel label;
  final List<NodeOption> options;

  /// 工作流里没写、写的不在 [options] 里、眼前用不上时当成它。
  final NodeOption fallback;

  /// [input] 是逗号隔开的一串(每张图的用途)时,是第几项,从 1 数;0 是整个值。
  final int item;
  final NodeWhen when;

  /// 选着哪个;没写、认不出是 null。
  NodeOption? read(Map<String, Object?> inputs) {
    final raw = inputs[input];
    final value = item == 0
        ? raw
        : '${raw ?? ''}'.split(',').elementAtOrNull(item - 1)?.trim();
    return options.where((o) => o.value == value).firstOrNull;
  }

  /// 选了 [option] 之后 [input] 整个该写成什么。
  Object write(Map<String, Object?> inputs, NodeOption option) {
    if (item == 0) return option.value;
    final all = '${inputs[input] ?? ''}'.split(',');
    return [
      for (var i = 0; i < max(all.length, item); i++)
        i == item - 1 ? option.value : (all.elementAtOrNull(i) ?? '').trim(),
    ].join(',');
  }
}

/// 一种节点怎么认。
class NodeSupport {
  const NodeSupport({
    required this.type,
    required this.label,
    this.images = const {},
    this.empty = '',
    this.files = const {},
    this.params = const [],
    this.choices = const [],
    this.prompt = '',
    this.prompts = const [],
  });

  /// 节点类型;以 `*` 结尾时开头对上就算。
  final String type;

  /// 侧栏那一块的标题。
  final NodeLabel label;

  /// 放图的格子:输入名 → 显示的名字。没放图时格子里写 [empty]。
  final Map<String, NodeLabel> images;
  final String empty;

  /// 能换的模型文件:输入名 → 显示的名字。
  final Map<String, NodeLabel> files;
  final List<NodeParam> params;
  final List<NodeChoice> choices;

  /// 接进 Agent 系统提示的话,`{slots}` 换成有几个放图的格子、`{filled}` 换成放了几张。不翻译。
  /// [prompts] 里第一条对上的先用,都对不上用 [prompt]。
  final String prompt;
  final List<({NodeWhen when, String text})> prompts;

  /// 节点真正会用的输入:没写的、认不出的、眼前用不上的选项换成默认的,接了线的不动。
  /// 不改原来的:换回支持的模型文件时,原来选的还在。
  Map<String, Object?> settle(Map<String, Object?> inputs) {
    final out = {...inputs};
    for (final c in choices) {
      if (out[c.input] is List) continue;
      if (c.read(out) == null || !fits(c.when, out)) {
        out[c.input] = c.write(out, c.fallback);
      }
    }
    return out;
  }

  /// [inputs] 要先经过 [settle]。
  static bool fits(NodeWhen when, Map<String, Object?> inputs) =>
      when.entries.every((e) {
        final value = '${inputs[e.key]}';
        bool hit(String pattern) => RegExp(
          '^${pattern.split('*').map(RegExp.escape).join('.*')}\$',
          caseSensitive: false,
        ).hasMatch(value);
        final not = [
          for (final p in e.value)
            if (p.startsWith('!')) p.substring(1),
        ];
        final any = e.value.where((p) => !p.startsWith('!'));
        return !not.any(hit) && (any.isEmpty || any.any(hit));
      });

  bool matches(Object? nodeType) => type.endsWith('*')
      ? '$nodeType'.startsWith(type.substring(0, type.length - 1))
      : '$nodeType' == type;
}

/// 眼前认得哪些(开着的插件带来的),`main()` 接到 `PluginHost.nodeSupports`。
// ponytail: 一个全局的取法:[uploadSlots] 这类纯函数到处在用,都加一个参数不值得。
List<NodeSupport> Function() nodeSupports = () => const [];

NodeSupport? nodeSupportOf(Object? type) =>
    nodeSupports().where((s) => s.matches(type)).firstOrNull;

/// 工作流里的一个插件教过的节点:编号、怎么认、眼前用得上的参数和选项现在的值、给 Agent 的话。
typedef SupportedNode = ({
  String node,
  NodeSupport support,
  Map<NodeParam, num> values,
  Map<NodeChoice, NodeOption> picks,
  String prompt,
});

/// 工作流里插件教过的节点。
List<SupportedNode> supportedNodes(Map<String, Object?> wf) => [
  for (final id in wf.keys.toList()..sort(_byId))
    if (wf[id] case final Map node)
      if (nodeSupportOf(node['class_type']) case final support?)
        _supported(id, support, support.settle(_inputs(node))),
];

SupportedNode _supported(
  String id,
  NodeSupport support,
  Map<String, Object?> inputs,
) => (
  node: id,
  support: support,
  values: {
    for (final p in support.params)
      if (inputs[p.input] case final num v
          when NodeSupport.fits(p.when, inputs))
        p: v,
  },
  picks: {
    for (final c in support.choices)
      if (c.read(inputs) case final o? when NodeSupport.fits(c.when, inputs))
        c: o,
  },
  prompt:
      support.prompts
          .where((p) => NodeSupport.fits(p.when, inputs))
          .firstOrNull
          ?.text ??
      support.prompt,
);

/// 交给 ComfyUI 之前:插件教过的节点换成真正会用的输入(见 [NodeSupport.settle]),不改原来的。
Map<String, Object?> settleNodes(Map<String, Object?> wf) => {
  for (final MapEntry(key: id, value: node) in wf.entries)
    id: switch (node is Map ? nodeSupportOf(node['class_type']) : null) {
      final support? => <String, Object?>{
        ...(node! as Map).cast<String, Object?>(),
        'inputs': support.settle(_inputs(node)),
      },
      null => node,
    },
};

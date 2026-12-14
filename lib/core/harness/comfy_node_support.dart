part of 'comfyui.dart';

// 插件教 Penna 认的 ComfyUI 节点(2026-12-14 用户要求:SnapRef 这类角色参考做成插件,不内置):
// 清单的 `nodes` 写明一种节点有哪几个放图的格子、哪些参数能在侧栏调、怎么提醒 Agent
// (docs/plugin-spec.md「认识新节点」)。工作流里有这种节点时,侧栏、对话附图、Agent 才有这些。

/// 按语言写的字(至少有 zh)。
typedef NodeLabel = Map<String, String>;

String nodeLabel(NodeLabel label) =>
    label[currentLanguage == 'zh-Hans' ? 'zh' : currentLanguage] ??
    label['zh']!;

/// 能在侧栏调的一个参数。[key] 是 Agent 写 `<comfy-set>` 用的名字(空的不给 Agent 改);
/// [image] 写着哪个放图的格子时,至少放了两张、而且那一格放了图才显示。
typedef NodeParam = ({
  String input,
  NodeLabel label,
  num min,
  num max,
  String key,
  String image,
});

/// 一种节点怎么认。
class NodeSupport {
  const NodeSupport({
    required this.type,
    required this.label,
    this.images = const {},
    this.empty = '',
    this.files = const {},
    this.params = const [],
    this.prompt = '',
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

  /// 接进 Agent 系统提示的话,`{slots}` 换成有几个放图的格子、`{filled}` 换成放了几张。不翻译。
  final String prompt;

  bool matches(Object? nodeType) => type.endsWith('*')
      ? '$nodeType'.startsWith(type.substring(0, type.length - 1))
      : '$nodeType' == type;
}

/// 眼前认得哪些(开着的插件带来的),`main()` 接到 `PluginHost.nodeSupports`。
// ponytail: 一个全局的取法:[uploadSlots] 这类纯函数到处在用,都加一个参数不值得。
List<NodeSupport> Function() nodeSupports = () => const [];

NodeSupport? nodeSupportOf(Object? type) =>
    nodeSupports().where((s) => s.matches(type)).firstOrNull;

/// 工作流里插件教过的节点:编号、怎么认、能调的参数现在的值。
List<({String node, NodeSupport support, Map<NodeParam, num> values})>
supportedNodes(Map<String, Object?> wf) => [
  for (final id in wf.keys.toList()..sort(_byId))
    if (wf[id] case final Map node)
      if (nodeSupportOf(node['class_type']) case final support?)
        (
          node: id,
          support: support,
          values: {
            for (final p in support.params)
              if (_inputs(node)[p.input] case final num v) p: v,
          },
        ),
];

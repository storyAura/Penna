part of 'comfy_canvas.dart';

// 能一步步改、能撤销的工作流(2026-12-14 用户要求:不用打开 ComfyUI 也能改):
// 模拟画布(`ui/features/flow/flow_canvas.dart`)和 Agent 改工作流([applyFlowOps])共用。
// 直接改画布格式的 JSON,所以存回去、交给 ComfyUI 打开都是原样。
// ponytail: 一步存一份全文用来撤销(几十 KB 一份,最多 [_maxUndo] 份);子图里面的不能改;
// 动态增减输入的节点(COMFY_AUTOGROW、下拉换一项多出几个控件的)只认已经在工作流里的那几个,
// 要增减时切到 ComfyUI 网页。

const _maxUndo = 60;

/// 节点上的一个接口;[link] 是接着哪条线。
typedef FlowPort = ({String name, String type, Object? link, bool widget});

/// 节点上能填的一项。
typedef FlowField = ({String name, Object? value});

/// 一条线:从 [from] 的第 [slot] 个输出到 [to] 的输入 [input]。
typedef FlowWire = ({
  String from,
  int slot,
  String to,
  String input,
  String type,
});

typedef FlowGroup = ({
  String title,
  double x,
  double y,
  double w,
  double h,
  String? color,
});

/// 画布上的一个节点。[mode]:0 正常、2 静音、4 绕过。
class FlowNode {
  const FlowNode({
    required this.id,
    required this.type,
    required this.title,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.mode,
    required this.collapsed,
    required this.inputs,
    required this.outputs,
    required this.fields,
  });

  final String id, type, title;
  final double x, y, w, h;
  final int mode;

  /// 收成一条标题。
  final bool collapsed;
  final List<FlowPort> inputs, outputs;
  final List<FlowField> fields;

  bool get off => mode == 2 || mode == 4;

  /// 说明卡片。
  bool get note => type == 'Note' || type == 'MarkdownNote';
}

class FlowDoc {
  /// [json] 是画布格式的工作流,里面会原地改(交进来的要是自己的一份)。
  FlowDoc(this.json, {this.specs = const {}});

  /// 读工作流全文:画布格式直接用;API 格式(没有排版)的排一遍。读不了返回 null。
  static FlowDoc? parse(String text, {NodeSpecs specs = const {}}) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    if (isCanvasWorkflow(json)) return FlowDoc(json, specs: specs);
    final laid = canvasFromApi(json, specs);
    return laid == null ? null : FlowDoc(laid, specs: specs);
  }

  Map<String, Object?> json;
  NodeSpecs specs;

  final _undo = <String>[], _redo = <String>[];
  List<FlowNode>? _nodes;
  List<FlowWire>? _wires;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  String get text => jsonEncode(json);

  List<FlowNode> get nodes => _nodes ??= [
    for (final n in json['nodes']! as List)
      if (n is Map) _read(n.cast<String, Object?>()),
  ];

  FlowNode? node(String id) => nodes.where((n) => n.id == id).firstOrNull;

  FlowNode _read(_Json n) {
    final type = '${n['type']}';
    final pos = n['pos'], size = n['size'];
    List<FlowPort> ports(Object? list, {required bool input}) => [
      for (final p in list as List? ?? const [])
        if (p is Map)
          (
            name: '${p['name']}',
            type: p['type'] is String ? p['type'] as String : '*',
            link: input ? p['link'] : (p['links'] as List?)?.firstOrNull,
            widget: p['widget'] is Map,
          ),
    ];
    Map<String, Object?> widgets;
    try {
      widgets = _widgets(n, type);
    } on ComfyException {
      widgets = const {};
    }
    return FlowNode(
      id: '${n['id']}',
      type: type,
      title: '${n['title'] ?? specs[type]?.title ?? type}',
      x: _isPair(pos) ? _at(pos, 0) : 0,
      y: _isPair(pos) ? _at(pos, 1) : 0,
      w: _isPair(size) ? _at(size, 0) : 240,
      h: _isPair(size) ? _at(size, 1) : 60,
      mode: (n['mode'] as num?)?.toInt() ?? 0,
      collapsed: (n['flags'] as Map?)?['collapsed'] == true,
      inputs: ports(n['inputs'], input: true),
      outputs: ports(n['outputs'], input: false),
      fields: [
        // 说明卡片的字没有按名字存的也要看得到。
        if (widgets.isEmpty && n['widgets_values'] is List)
          if ((n['widgets_values']! as List).firstOrNull case final String t)
            (name: 'text', value: t),
        for (final MapEntry(:key, :value) in widgets.entries)
          if (value is Map ? value['lora'] is String : value is! List)
            // 有资料时,资料里没有的(上传按钮、专用面板存的东西)不列;带点的是动态控件。
            if (value is Map ||
                specs[type] == null ||
                specs[type]!.input(key) != null ||
                key.contains('.'))
              (name: key, value: value),
      ],
    );
  }

  List<FlowWire> get wires {
    if (_wires case final known?) return known;
    final byId = {for (final n in nodes) n.id: n};
    final out = <FlowWire>[];
    for (final l in json['links']! as List) {
      final (
        Object? from,
        Object? slot,
        Object? to,
        Object? at,
        Object? type,
      ) = switch (l) {
        final List v when v.length > 4 => (
          v[1],
          v[2],
          v[3],
          v[4],
          v.elementAtOrNull(5),
        ),
        final Map v => (
          v['origin_id'],
          v['origin_slot'],
          v['target_id'],
          v['target_slot'],
          v['type'],
        ),
        _ => (null, null, null, null, null),
      };
      if (slot is! num || at is! num || byId['$from'] == null) continue;
      final port = byId['$to']?.inputs.elementAtOrNull(at.toInt());
      if (port == null) continue;
      out.add((
        from: '$from',
        slot: slot.toInt(),
        to: '$to',
        input: port.name,
        type: type is String ? type : '*',
      ));
    }
    return _wires = out;
  }

  List<FlowGroup> get groups => [
    for (final g in json['groups'] as List? ?? const [])
      if (g is Map)
        if (g['bounding'] case [
          final num x,
          final num y,
          final num w,
          final num h,
          ...,
        ])
          (
            title: '${g['title'] ?? ''}',
            x: x.toDouble(),
            y: y.toDouble(),
            w: w.toDouble(),
            h: h.toDouble(),
            color: g['color'] as String?,
          ),
  ];

  /// [type] 这种节点这台 ComfyUI 没装(一点资料都没有时不知道,算装了)。只在画布上用的
  /// (Reroute、Set / Get、rgthree 的开关面板)本来就不在节点资料里,不算。
  bool missing(String type) =>
      specs.isNotEmpty &&
      !specs.containsKey(type) &&
      !_virtualTypes.contains(type) &&
      !type.endsWith('(rgthree)');

  /// 节点 [id] 的 [field] 是哪种输入(下拉、数字的范围);没有资料是 null。
  NodeInput? inputOf(String id, String field) =>
      specs[node(id)?.type]?.input(field);

  void _touched() {
    _nodes = null;
    _wires = null;
  }

  /// 改一步:先留一份用来撤销。
  T _step<T>(T Function(_CanvasEdit edit) change) {
    _undo.add(text);
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
    final result = change(_CanvasEdit(json));
    _touched();
    return result;
  }

  void undo() => _travel(_undo, _redo);
  void redo() => _travel(_redo, _undo);

  void _travel(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(text);
    json = jsonDecode(from.removeLast()) as Map<String, Object?>;
    _touched();
  }

  /// 开始一段连着的改动(拖动):这之前的样子留一份。
  void mark() => _step((_) {});

  /// 挪 [ids] 这几个。不另记一步:开始拖时先 [mark]。
  void move(Set<String> ids, double dx, double dy) {
    for (final n in json['nodes']! as List) {
      if (n is Map && ids.contains('${n['id']}') && _isPair(n['pos'])) {
        n['pos'] = [_at(n['pos'], 0) + dx, _at(n['pos'], 1) + dy];
      }
    }
    _touched();
  }

  /// 填 [id] 的 [field];写不进去返回 false(不记这一步)。
  bool setField(String id, String field, Object? value) {
    final ok = _step((edit) {
      final n = edit.nodes[id]!;
      final values = n['widgets_values'];
      // Power Lora Loader 的一项:按第几个算。
      if (value is Map && value['lora'] is String && values is List) {
        final at = [
          for (final (i, v) in values.indexed)
            if (v is Map && v['lora'] is String) i,
        ].elementAtOrNull((int.tryParse(field.split('_').last) ?? 0) - 1);
        if (at == null) return false;
        values[at] = value;
        final named = n['widgets_values_named'];
        if (named is Map && named.containsKey(field)) named[field] = value;
        return true;
      }
      if (edit._setWidget(n, field, value)) return true;
      // 说明卡片没有按名字存的字。
      if (values is List && values.length == 1) {
        values[0] = value;
        return true;
      }
      return false;
    });
    if (!ok) _undo.removeLast();
    return ok;
  }

  void connect(String from, int slot, String to, String input) =>
      _step((edit) => edit._connect(to, input, from, slot));

  void disconnect(String to, String input) =>
      _step((edit) => edit._disconnect(to, input));

  void remove(Set<String> ids) => _step((edit) {
    for (final id in ids) {
      if (edit.nodes.containsKey(id)) edit._removeNode(id);
    }
  });

  /// 绕过([on])或重新打开。
  void bypass(Set<String> ids, {required bool on}) => _step((edit) {
    for (final id in ids) {
      edit.nodes[id]?['mode'] = on ? 4 : 0;
    }
  });

  /// 收成一条标题([on])或展开。
  void collapse(Set<String> ids, {required bool on}) => _step((edit) {
    for (final id in ids) {
      final n = edit.nodes[id];
      if (n == null) continue;
      final flags = {...?(n['flags'] as Map?)};
      on ? flags['collapsed'] = true : flags.remove('collapsed');
      n['flags'] = flags;
    }
  });

  /// 加一个 [type] 节点(要有它的资料),返回它的编号。
  String add(String type, double x, double y) => _step((edit) {
    final id = _nextNodeId();
    edit.addMade(id, _makeNode(id, specs[type]!, x, y, const {}));
    return id;
  });

  String _nextNodeId() {
    var last = (json['last_node_id'] as num?)?.toInt() ?? 0;
    for (final n in json['nodes']! as List) {
      if (n is Map && n['id'] is num && (n['id'] as num) > last) {
        last = (n['id'] as num).toInt();
      }
    }
    return '${last + 1}';
  }

  /// 照样再来一份(不带连线),返回新的编号。
  Set<String> duplicate(Set<String> ids) => _step((edit) {
    final made = <String>{};
    for (final id in ids) {
      final n = edit.nodes[id];
      if (n == null) continue;
      final copy = _clone(n), next = _nextNodeId();
      copy['id'] = int.parse(next);
      if (_isPair(n['pos'])) {
        copy['pos'] = [_at(n['pos'], 0) + 40, _at(n['pos'], 1) + 40];
      }
      for (final i in copy['inputs'] as List? ?? const []) {
        if (i is Map) i['link'] = null;
      }
      for (final o in copy['outputs'] as List? ?? const []) {
        if (o is Map) o['links'] = null;
      }
      edit.addMade(next, copy);
      made.add(next);
    }
    return made;
  });
}

/// 照节点资料做一个画布节点:接口、控件、默认值都齐,[values] 里有的用它。
_Json _makeNode(
  String id,
  NodeSpec spec,
  double x,
  double y,
  Map<String, Object?> values,
) {
  final widgets = <String, Object?>{};
  for (final i in spec.inputs) {
    if (!i.isWidget) continue;
    widgets[i.name] = values.containsKey(i.name) ? values[i.name] : i.start;
    if (i.seed) widgets['control_after_generate'] = 'randomize';
  }
  // 资料里没写的(动态多出来的控件):照原样带上。
  for (final MapEntry(:key, :value) in values.entries) {
    if (spec.input(key) == null && !_isLink(value)) widgets[key] = value;
  }
  final links = spec.inputs.where((i) => !i.isWidget).length;
  final wide = spec.inputs.any((i) => i.options != null || i.multiline);
  return {
    'id': int.tryParse(id) ?? id,
    'type': spec.type,
    'pos': [x, y],
    'size': [
      wide ? 320.0 : 260.0,
      40.0 +
          22 * math.max(links, spec.outputs.length) +
          26 * widgets.length +
          (spec.inputs.any((i) => i.multiline) ? 120 : 0),
    ],
    'flags': <String, Object?>{},
    'order': 0,
    'mode': 0,
    'inputs': <Object?>[
      for (final i in spec.inputs)
        <String, Object?>{
          'name': i.name,
          'type': i.type,
          if (i.isWidget) 'widget': {'name': i.name},
          'link': null,
        },
    ],
    'outputs': <Object?>[
      for (final o in spec.outputs)
        <String, Object?>{'name': o.name, 'type': o.type, 'links': null},
    ],
    'properties': {'Node name for S&R': spec.type},
    'widgets_values': <Object?>[...widgets.values],
    'widgets_values_named': widgets,
  };
}

/// 没有排版的 [api] 排成画布:从左到右按先后一列列放。排出来转回去和原来对不上返回 null。
Map<String, Object?>? canvasFromApi(Map<String, Object?> api, NodeSpecs specs) {
  final plain = _plainApi(api);
  if (plain.isEmpty) return null;
  final json = <String, Object?>{
    'last_node_id': 0,
    'last_link_id': 0,
    'nodes': <Object?>[],
    'links': <Object?>[],
    'groups': <Object?>[],
    'config': <String, Object?>{},
    'extra': <String, Object?>{},
    'version': 0.4,
  };
  final edit = _CanvasEdit(json);
  final depth = <String, int>{};
  int depthOf(String id, [Set<String> above = const {}]) {
    if (above.contains(id) || !plain.containsKey(id)) return 0;
    return depth[id] ??= [
      0,
      for (final v in _plainOf(plain, id).values)
        if (_isLink(v)) 1 + depthOf((v! as List)[0] as String, {...above, id}),
    ].reduce(math.max);
  }

  final column = <int, double>{};
  for (final id in plain.keys.toList()..sort(_byId)) {
    final type = '${plain[id]!['class_type']}';
    final inputs = _plainOf(plain, id);
    final spec = specs[type];
    if (spec == null || inputs.containsKey(_loraList)) {
      edit._addNode(id, plain[id]!);
    } else {
      edit.addMade(
        id,
        _makeNode(id, spec, 0, 0, {
          for (final MapEntry(:key, :value) in inputs.entries)
            if (!_isLink(value)) key: value,
        }),
      );
    }
    final node = edit.nodes[id]!;
    if (inputs[_loraList] case final List loras) {
      node['widgets_values'] = <Object?>[
        <String, Object?>{},
        {'type': 'PowerLoraLoaderHeaderWidget'},
        ...loras,
        <String, Object?>{},
        '',
      ];
      node.remove('widgets_values_named');
      node['size'] = [340.0, 120.0 + 26 * loras.length];
    }
    // 组名记号(`Penna.Latent` 这类)记在标题上,转回去时还认得。
    final title = '${((api[id]! as Map)['_meta'] as Map?)?['title'] ?? ''}';
    if (title.isNotEmpty && title != type) node['title'] = title;
    final y = column[depthOf(id)] ?? 0;
    node['pos'] = [depthOf(id) * 400.0, y];
    column[depthOf(id)] = y + _at(node['size'], 1) + 70;
  }
  for (final MapEntry(key: id, value: node) in plain.entries) {
    for (final MapEntry(:key, :value) in (node['inputs']! as _Json).entries) {
      if (value is! List || !_isLink(value)) continue;
      final from = value[0] as String;
      if (!plain.containsKey(from)) continue;
      edit._connect(id, key, from, (value[1] as num).toInt());
    }
  }
  edit._settleTypes([...plain.keys]);
  // 资料里有、原来没写的可选参数会多出来,不算不一样。
  try {
    final back = _plainApi(canvasToApi(json));
    final same = plain.entries.every((e) {
      final got = back[e.key];
      return got != null &&
          (e.value['inputs']! as _Json).entries.every(
            (i) => _same(i.value, (got['inputs']! as _Json)[i.key]),
          );
    });
    return same ? json : null;
  } on ComfyException {
    return null;
  }
}

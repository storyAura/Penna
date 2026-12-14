part of 'comfy_canvas.dart';

// 把改动写回画布格式(2026-12-14 用户要求:改一点参数不再丢画布排版、不用重新导入导出)。
//
// 侧栏和 Agent 照旧在 API 格式上改([canvasToApi] 转出来的),这里比出改了哪些,写回画布:
// 控件的值、连线、加的和去掉的节点、Power Lora Loader 的几项。写完再转一次 API 核对,
// 和要的不一样就返回 null,由调用方照旧存 API 格式(出图不受影响,只是没有排版)。
//
// 和 ComfyUI 里的文件同步时也用它:[mergeIntoCanvas] 把 Penna 这边改过的几处带到新版文件上,
// 同一处两边都改了时听文件的(后存的)。

/// 节点的 Power Lora 项收成的一个输入名:几项的编号会变,当一整份名单比。
const _loraList = '\u0000loras';

/// 比较用的样子:只留类型和输入;Power Lora Loader 的 lora_N 收成一份名单。
Map<String, _Json> _plainApi(_Json api) => {
  for (final MapEntry(key: id, :value) in api.entries)
    if (value is Map)
      id: {
        'class_type': '${value['class_type']}',
        'inputs': _plainInputs(
          (value['inputs'] as Map? ?? const {}).cast<String, Object?>(),
          '${value['class_type']}',
        ),
      },
};

_Json _plainInputs(_Json inputs, String type) {
  // 已经收过的原样:再收一遍会把 LoRA 名单当成没有([mergeIntoCanvas] 合好的又交给
  // [patchCanvas])。2026-12-14 用户反馈同步之后 LoRA 全没了。
  if (!type.contains('Power Lora Loader') || inputs.containsKey(_loraList)) {
    return {...inputs};
  }
  // 「导出 (API)」的还带着标题行、「添加」按钮这些不算参数的:只要连线和 LoRA。
  return {
    for (final MapEntry(:key, :value) in inputs.entries)
      if (_isLink(value)) key: value,
    _loraList: [
      for (final v in inputs.values)
        if (v is Map && v['lora'] is String)
          {for (final MapEntry(:key, :value) in v.entries) key: ?value},
    ],
  };
}

_Json _plainOf(Map<String, _Json> api, String id) =>
    api[id]!['inputs']! as _Json;

/// 两份 JSON 的值一样吗(1 和 1.0 算一样;Map 不看先后)。
bool _same(Object? a, Object? b) => switch ((a, b)) {
  (final Map x, final Map y) =>
    x.length == y.length &&
        x.keys.every((k) => y.containsKey(k) && _same(x[k], y[k])),
  (final List x, final List y) =>
    x.length == y.length &&
        [for (var i = 0; i < x.length; i++) i].every((i) => _same(x[i], y[i])),
  _ => a == b,
};

/// 是连线(`["节点编号", 第几个输出]`)吗。
bool _isLink(Object? v) =>
    v is List && v.length == 2 && v[0] is String && v[1] is num;

_Json _clone(Object? json) =>
    (jsonDecode(jsonEncode(json)) as Map).cast<String, Object?>();

/// 把画布 [canvas] 改成转出来正好是 [want](API 格式)的样子,排版、分组、说明都留着;
/// 写不成(核对对不上)返回 null。都不改原来的。
/// [bypass] 为真时多出来的节点改成绕过,不删(找回排版时用:那些节点本来就在文件里)。
Map<String, Object?>? patchCanvas(
  Map<String, Object?> canvas,
  Map<String, Object?> want, {
  bool bypass = false,
}) {
  try {
    final edit = _CanvasEdit(_clone(canvas));
    return edit.apply(_plainApi(want), bypass: bypass) ? edit.json : null;
  } on ComfyException {
    return null;
  } on TypeError {
    // 文件里的某个节点缺胳膊少腿:当写不成。
    return null;
  }
}

/// 给丢了排版的 [api] 找回画布:[canvas] 是它当初的底稿(节点编号、类型大多对得上)时,
/// 把 [api] 和底稿不同的地方写上去。不是同一个工作流、或写不成返回 null。
Map<String, Object?>? restoreCanvas(
  Map<String, Object?> canvas,
  Map<String, Object?> api,
) => sameOrigin(canvas, api) ? patchCanvas(canvas, api, bypass: true) : null;

/// 两份 API 格式的工作流,跑起来一样吗。
bool sameWorkflow(Map<String, Object?> a, Map<String, Object?> b) =>
    _same(_plainApi(a), _plainApi(b));

/// [flow](画布或 API 格式)和 [api] 是同一个工作流的不同版本吗:八成以上的节点编号、
/// 类型都一样。
bool sameOrigin(Map<String, Object?> flow, Map<String, Object?> api) {
  final own = {
    if (flow['nodes'] case final List nodes) ...{
      for (final n in nodes)
        if (n is Map) '${n['id']}': '${n['type']}',
    } else
      for (final MapEntry(:key, :value) in flow.entries)
        if (value is Map) key: '${value['class_type']}',
  };
  final nodes = _plainApi(api);
  final hits = nodes.entries
      .where((e) => own[e.key] == e.value['class_type'])
      .length;
  return nodes.isNotEmpty && hits >= nodes.length * 0.8;
}

/// 新加一个工作流并换过去。LoRA 配置跟着工作流的 id 走,所以同一个工作流改过之后又导入、
/// 又从 ComfyUI 加一次时,把原来那份的几套配置抄过来(2026-12-14 用户反馈:改好工作流,
/// LoRA 配置全没了)。先看眼前这个,再从后加的往前找。
ComfySettings addFlow(ComfySettings settings, ComfyFlow flow) {
  final next = settings.putFlow(flow).copyWith(flowId: flow.id);
  final raw = (jsonDecode(flow.text) as Map).cast<String, Object?>();
  final flows = [?settings.flow, ...settings.flows.reversed];
  for (final old in flows) {
    final presets = [
      for (final p in settings.loraPresets)
        if (p.flow == old.id)
          (server: p.server, flow: flow.id, name: p.name, loras: p.loras),
    ];
    if (presets.isEmpty) continue;
    try {
      if (!sameOrigin(raw, parseApiWorkflow(old.text))) continue;
    } on ComfyException {
      continue;
    }
    return next.copyWith(loraPresets: [...next.loraPresets, ...presets]);
  }
  return next;
}

/// ComfyUI 里的文件改过了:新的画布 [theirs],带上 Penna 这边从 [base](上次同步时的 API)
/// 到 [mine](现在的 API)改过的几处。同一处文件也改了的听文件的。合不到一起返回 null,
/// 由调用方决定留哪一份:不能悄悄拿一份盖掉另一份。
Map<String, Object?>? mergeIntoCanvas(
  Map<String, Object?> theirs,
  Map<String, Object?> base,
  Map<String, Object?> mine,
) {
  final from = _plainApi(base), now = _plainApi(mine);
  final file = _plainApi(canvasToApi(theirs));
  // Penna 加的节点编号和文件里新加的撞了:换一个。
  final taken = {
    for (final n in theirs['nodes'] as List)
      if (n is Map) '${n['id']}',
  };
  final ours = _freeIds(now, {...from.keys}, taken);
  final out = {for (final MapEntry(:key, :value) in file.entries) key: value};
  for (final MapEntry(key: id, value: node) in ours.entries) {
    if (!from.containsKey(id)) {
      out[id] = node;
      continue;
    }
    final theirNode = file[id];
    if (theirNode == null || theirNode['class_type'] != node['class_type']) {
      continue;
    }
    final a = _plainOf(from, id), b = _plainOf(ours, id);
    final c = {..._plainOf(file, id)};
    for (final key in {...a.keys, ...b.keys}) {
      if (_same(a[key], b[key]) || !_same(a[key], c[key])) continue;
      b.containsKey(key) ? c[key] = b[key] : c.remove(key);
    }
    out[id] = {...theirNode, 'inputs': c};
  }
  bool used(String id) => out.values.any(
    (n) => (n['inputs']! as Map).values.any((v) => _isLink(v) && v[0] == id),
  );
  // Penna 去掉的、Penna 加了但文件里已经没地方接的:没人用就不要。
  for (final id in [...from.keys, ...ours.keys]) {
    final gone = from.containsKey(id) && !ours.containsKey(id);
    final added = !from.containsKey(id) && ours.containsKey(id);
    if ((gone || added) && out.containsKey(id) && !used(id)) out.remove(id);
  }
  final whole = out.values.every(
    (n) => (n['inputs']! as Map).values.every(
      (v) => !_isLink(v) || out.containsKey((v as List)[0]),
    ),
  );
  return whole ? patchCanvas(theirs, out) : null;
}

/// [api] 里不在 [known] 的节点,编号和 [taken] 撞了的换成没用过的(连线跟着换)。
Map<String, _Json> _freeIds(
  Map<String, _Json> api,
  Set<String> known,
  Set<String> taken,
) {
  var next = [
    ...taken,
    ...api.keys,
  ].map(int.tryParse).nonNulls.fold(0, (a, b) => a > b ? a : b);
  final moved = {
    for (final id in api.keys)
      if (!known.contains(id) && taken.contains(id)) id: '${++next}',
  };
  if (moved.isEmpty) return api;
  return {
    for (final MapEntry(key: id, value: node) in api.entries)
      moved[id] ?? id: {
        ...node,
        'inputs': {
          for (final MapEntry(:key, :value)
              in (node['inputs']! as _Json).entries)
            key: _isLink(value) && moved.containsKey((value as List)[0])
                ? [moved[value[0]], value[1]]
                : value,
        },
      },
  };
}

/// 一份画布,和对它的改法(原地改 [json],只在这个文件里用)。
class _CanvasEdit {
  _CanvasEdit(this.json) {
    for (final n in json['nodes'] as List) {
      if (n is Map) nodes['${n['id']}'] = n.cast<String, Object?>();
    }
  }

  final _Json json;
  final nodes = <String, _Json>{};

  List<Object?> get _links => json['links'] as List<Object?>;

  bool apply(Map<String, _Json> want, {required bool bypass}) {
    var base = _plainApi(canvasToApi(json));
    // 要的节点在画布上,只是被静音、绕过了:打开它,不另加一个。
    for (final id in want.keys) {
      final n = nodes[id];
      if (n != null &&
          !base.containsKey(id) &&
          n['type'] == want[id]!['class_type']) {
        n['mode'] = 0;
      }
    }
    if (bypass) {
      for (final id in base.keys) {
        if (!want.containsKey(id)) nodes[id]!['mode'] = 4;
      }
    }
    base = _plainApi(canvasToApi(json));
    final target = _freeIds(want, {...base.keys}, {...nodes.keys});
    if (bypass) _keepPromptMark(base, target);
    final added = [
      for (final id in target.keys)
        if (!base.containsKey(id)) id,
    ];
    for (final id in base.keys) {
      if (!target.containsKey(id)) _removeNode(id);
    }
    for (final id in added) {
      _addNode(id, target[id]!);
    }
    for (final MapEntry(key: id, value: node) in target.entries) {
      final old = base[id];
      if (old != null && old['class_type'] != node['class_type']) return false;
      final before = old == null
          ? const <String, Object?>{}
          : _plainOf(base, id);
      final after = node['inputs']! as _Json;
      for (final key in {...before.keys, ...after.keys}) {
        if (_same(before[key], after[key])) continue;
        final to = after[key];
        if (_isLink(to)) {
          _connect(id, key, '${(to as List)[0]}', (to[1] as num).toInt());
          continue;
        }
        if (_isLink(before[key])) _disconnect(id, key);
        if (key == _loraList) {
          if (!_setLoras(nodes[id]!, to as List? ?? const [])) return false;
        } else if (after.containsKey(key) &&
            !added.contains(id) &&
            !_setWidget(nodes[id]!, key, to)) {
          return false;
        }
      }
    }
    _settleTypes(added);
    return _same(_plainApi(canvasToApi(json)), target);
  }

  /// 找回排版时:`Penna.Prompt.positive` 组里的文字框出图时总会换成提示词,
  /// [target] 里存着的旧提示词不算不一样。
  void _keepPromptMark(Map<String, _Json> base, Map<String, _Json> target) {
    for (final MapEntry(key: id, value: node) in target.entries) {
      if (!base.containsKey(id)) continue;
      final now = node['inputs']! as _Json;
      for (final MapEntry(:key, :value) in _plainOf(base, id).entries) {
        if (value == comfyPromptMark && now[key] is String) {
          now[key] = comfyPromptMark;
        }
      }
    }
  }

  /// 控件的值:按名字存的那份和按先后存的那份一起改(ComfyUI 读的是按先后的)。
  bool _setWidget(_Json node, String key, Object? value) {
    if (value is Map && value['__value__'] is List) value = value['__value__'];
    final values = node['widgets_values'];
    if (values is Map) {
      values[key] = value;
      return true;
    }
    if (values is! List) return false;
    final named = node['widgets_values_named'];
    final int at;
    if (named is Map) {
      at = named.keys.toList().indexOf(key);
      if (at < 0 || named.length != values.length) return false;
      named[key] = value;
    } else {
      at = _widgetAt(node, key);
      if (at < 0) return false;
    }
    values[at] = value;
    return true;
  }

  /// 没有按名字存的旧文件:[key] 是第几个控件,数法同 [_widgets]。
  int _widgetAt(_Json node, String key) {
    final values = node['widgets_values']! as List;
    var v = 0;
    for (final i in _inputsOf(node)) {
      if (i['widget'] is! Map) continue;
      if (v >= values.length) break;
      if ((i['widget']! as Map)['name'] == key) return v;
      final seed = values[v] is num;
      v++;
      if (seed && v < values.length && _controlValues.contains(values[v])) v++;
    }
    return -1;
  }

  /// Power Lora Loader 的几项换成 [loras],标题行、分隔线、「添加」按钮留在原处。
  bool _setLoras(_Json node, List<Object?> loras) {
    final values = node['widgets_values'];
    if (values is! List) return false;
    bool isLora(Object? v) => v is Map && v['lora'] is String;
    bool isHeader(Object? v) =>
        v is Map && v['type'] == 'PowerLoraLoaderHeaderWidget';
    var at = values.indexWhere(isLora);
    if (at < 0) at = values.indexWhere(isHeader) + 1;
    final named = node['widgets_values_named'];
    if (named is Map) {
      final entries = named.entries.toList();
      final rest = [
        for (final e in entries)
          if (!isLora(e.value)) e,
      ];
      node['widgets_values_named'] = <String, Object?>{
        for (final e in rest.take(at)) '${e.key}': e.value,
        for (final (i, l) in loras.indexed) 'lora_${i + 1}': l,
        for (final e in rest.skip(at)) '${e.key}': e.value,
      };
    }
    values
      ..removeWhere(isLora)
      ..insertAll(at, loras);
    return true;
  }

  _Json? _input(String id, String key) {
    for (final i in nodes[id]!['inputs'] as List? ?? const []) {
      if (i is Map && i['name'] == key) return i.cast<String, Object?>();
    }
    return null;
  }

  /// 去掉一条线,连同两头记着的编号。
  void _dropLink(Object? link) {
    _links.removeWhere((l) => (l is List ? l[0] : (l! as Map)['id']) == link);
    for (final n in nodes.values) {
      for (final i in n['inputs'] as List? ?? const []) {
        if (i is Map && i['link'] == link) i['link'] = null;
      }
      for (final o in n['outputs'] as List? ?? const []) {
        if (o is Map && o['links'] is List) (o['links'] as List).remove(link);
      }
    }
  }

  void _disconnect(String id, String key) {
    final link = _input(id, key)?['link'];
    if (link != null) _dropLink(link);
  }

  void _connect(String id, String key, String from, int slot) {
    _disconnect(id, key);
    var input = _input(id, key);
    if (input == null) {
      input = {'name': key, 'type': '*', 'link': null};
      ((nodes[id]!['inputs'] ??= <Object?>[]) as List).add(input);
    }
    final outputs = (nodes[from]!['outputs'] ??= <Object?>[]) as List;
    while (outputs.length <= slot) {
      outputs.add(<String, Object?>{'name': '*', 'type': '*', 'links': null});
    }
    final out = outputs[slot] as Map;
    final link = _nextLink();
    input['link'] = link;
    out['links'] = [...?(out['links'] as List?), link];
    final origin = nodes[from]!['id'], target = nodes[id]!['id'];
    final at = (nodes[id]!['inputs']! as List).indexWhere(
      (i) => i is Map && i['name'] == key,
    );
    final type = out['type'] == '*' ? input['type'] : out['type'];
    _links.add(
      _links.firstOrNull is Map
          ? {
              'id': link,
              'origin_id': origin,
              'origin_slot': slot,
              'target_id': target,
              'target_slot': at,
              'type': type,
            }
          : [link, origin, slot, target, at, type],
    );
  }

  int _nextLink() {
    var last = (json['last_link_id'] as num?)?.toInt() ?? 0;
    for (final l in _links) {
      final id = l is List ? l[0] : (l! as Map)['id'];
      if (id is num && id > last) last = id.toInt();
    }
    json['last_link_id'] = last + 1;
    if (json['state'] case final Map state) state['lastLinkId'] = last + 1;
    return last + 1;
  }

  void _removeNode(String id) {
    final node = nodes[id]!;
    for (final i in node['inputs'] as List? ?? const []) {
      if (i is Map && i['link'] != null) _dropLink(i['link']);
    }
    for (final o in node['outputs'] as List? ?? const []) {
      if (o is Map && o['links'] is List) {
        [...o['links'] as List].forEach(_dropLink);
      }
    }
    nodes.remove(id);
    (json['nodes']! as List).removeWhere((n) => n is Map && '${n['id']}' == id);
  }

  /// 放一个做好的节点上去。
  void addMade(String id, _Json node) {
    nodes[id] = node;
    (json['nodes']! as List).add(node);
    final number = int.tryParse(id);
    if (number != null && number > ((json['last_node_id'] as num?) ?? 0)) {
      json['last_node_id'] = number;
    }
  }

  /// 新加的节点放在画布最上面一排的上方,不压着别的、也不落进哪个组里。
  void _addNode(String id, _Json node) {
    final widgets = {
      for (final MapEntry(:key, :value) in (node['inputs']! as _Json).entries)
        if (!_isLink(value) && key != _loraList) key: value,
    };
    final boxes = [
      for (final n in nodes.values)
        if (_isPair(n['pos'])) (_at(n['pos'], 0), _at(n['pos'], 1)),
      for (final g in json['groups'] as List? ?? const [])
        if (g is Map && g['bounding'] is List)
          (_at(g['bounding'], 0), _at(g['bounding'], 1)),
    ];
    double low(Iterable<double> v) =>
        v.isEmpty ? 0 : v.reduce((a, b) => a < b ? a : b);
    final height = 60.0 + 26 * widgets.length;
    final number = int.tryParse(id);
    final made = <String, Object?>{
      'id': number ?? id,
      'type': node['class_type'],
      'pos': [
        low(boxes.map((b) => b.$1)),
        low(boxes.map((b) => b.$2)) - height - 60,
      ],
      'size': [360, height],
      'flags': <String, Object?>{},
      'order': nodes.length,
      'mode': 0,
      'inputs': <Object?>[
        for (final key in widgets.keys)
          {
            'name': key,
            'type': '*',
            'widget': {'name': key},
            'link': null,
          },
      ],
      'outputs': <Object?>[],
      'properties': {'Node name for S&R': node['class_type']},
      'widgets_values': [...widgets.values],
      'widgets_values_named': {...widgets},
    };
    nodes[id] = made;
    (json['nodes']! as List).add(made);
    if (number != null && number > ((json['last_node_id'] as num?) ?? 0)) {
      json['last_node_id'] = number;
    }
  }

  /// 新节点的接口还不知道类型(`*`):照线的另一头填上。
  void _settleTypes(List<String> added) {
    for (var pass = 0; pass < added.length + 1; pass++) {
      for (final l in _links) {
        if (l is! List || l.length < 6) continue;
        final out = (nodes['${l[1]}']?['outputs'] as List?)?.elementAtOrNull(
          (l[2] as num).toInt(),
        );
        final into = (nodes['${l[3]}']?['inputs'] as List?)?.elementAtOrNull(
          (l[4] as num).toInt(),
        );
        if (out is! Map || into is! Map) continue;
        final type = out['type'] != '*' ? out['type'] : into['type'];
        if (out['type'] == '*') {
          out['type'] = type;
          out['name'] = type;
        }
        if (into['type'] == '*') into['type'] = type;
        l[5] = type;
      }
    }
  }
}

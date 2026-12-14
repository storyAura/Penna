part of 'comfy_canvas.dart';

// Agent 改工作流(2026-12-14 用户要求):它写一串改动,这里在一份副本上做一遍,
// 做得成才给用户看「要改哪几处」,用户点同意才真的换上。每一步都照节点资料核对:
// 节点装没装、输入叫什么、线的类型对不对、下拉里有没有这个值、数字在不在范围里。

/// 做完的结果:[changes] 是给人看的每一处改动,[problems] 不是空的就是做不成
/// (交回给模型让它改,所以是写给模型看的,不翻译)。
typedef FlowEditResult = ({List<String> changes, List<String> problems});

/// 模型写的改动:一个 JSON 数组(外面包着 ``` 或 `{"ops": […]}` 也认)。读不出是 null。
List<Object?>? parseFlowOps(String text) {
  final bare = text.trim().replaceAll(RegExp(r'^```\w*\s*|\s*```$'), '');
  try {
    return switch (jsonDecode(bare)) {
      final List<Object?> ops => ops,
      {'ops': final List<Object?> ops} => ops,
      final Map<String, Object?> one when one['op'] != null => [one],
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// 一次最多改几处。
const _maxFlowOps = 60;

/// 在 [doc] 上做 [ops],整串算一步(撤销一次全退)。有一处不成,整串都不算,[doc] 回到原样。
///
/// 一处改动是一个 JSON 对象:
/// - `{"op":"add","id":"up","type":"类型","inputs":{"控件":值,"接口":["来源编号",第几个输出]}}`,
///   `id` 自己起,后面的改动用它指这个新节点;
/// - `{"op":"set","node":"8","inputs":{…}}`,值是 null 就断开那条线;
/// - `{"op":"remove","node":"12"}`,接着它的地方按类型接回它的上一个;
/// - `{"op":"bypass","node":"12","on":true}`。
FlowEditResult applyFlowOps(FlowDoc doc, List<Object?> ops) {
  final before = doc.text;
  doc.mark();
  final run = _FlowOps(doc)..all(ops);
  doc._touched();
  if (run.problems.isEmpty) run.check();
  if (run.problems.isNotEmpty) {
    doc.json = jsonDecode(before) as Map<String, Object?>;
    doc._undo.removeLast();
    doc._touched();
  }
  return (changes: run.changes, problems: run.problems);
}

class _FlowOps {
  _FlowOps(this.doc) : edit = _CanvasEdit(doc.json);

  final FlowDoc doc;
  final _CanvasEdit edit;
  final changes = <String>[], problems = <String>[];

  /// 模型给新节点起的编号 → 真的编号。
  final made = <String, String>{};

  String _idOf(Object? v) => made['$v'] ?? '$v';

  String _label(String id) {
    final n = edit.nodes[id];
    final type = '${n?['type']}';
    return '#$id ${n?['title'] ?? doc.specs[type]?.title ?? type}';
  }

  void all(List<Object?> ops) {
    if (ops.isEmpty) problems.add('没有写要改什么');
    if (ops.length > _maxFlowOps) problems.add('一次最多改 $_maxFlowOps 处,分几次来');
    for (final op in ops.take(_maxFlowOps)) {
      op is Map ? _one(op) : problems.add('每一处改动要是一个 JSON 对象');
    }
  }

  void _one(Map<Object?, Object?> op) {
    final kind = '${op['op']}';
    final inputs = op['inputs'] is Map ? op['inputs']! as Map : const {};
    if (kind == 'add') {
      final type = '${op['type']}';
      final spec = doc.specs[type];
      if (spec == null) {
        problems.add('这台 ComfyUI 没有「$type」节点,用 <find-nodes> 找找别的');
        return;
      }
      final id = doc._nextNodeId();
      edit.addMade(id, _makeNode(id, spec, 0, 0, const {}));
      made['${op['id'] ?? id}'] = id;
      for (final MapEntry(:key, :value) in inputs.entries) {
        _put(id, '$key', value, say: false);
      }
      _place(id);
      changes.add(tr('加上 {0}', [_label(id)]));
      return;
    }
    final id = _idOf(op['node']);
    if (!edit.nodes.containsKey(id)) {
      problems.add('工作流里没有 ${op['node']} 号节点');
      return;
    }
    switch (kind) {
      case 'set':
        for (final MapEntry(:key, :value) in inputs.entries) {
          _put(id, '$key', value, say: true);
        }
      case 'remove':
        changes.add(tr('去掉 {0}', [_label(id)]));
        _bridge(id);
        edit._removeNode(id);
      case 'bypass':
        final on = op['on'] != false;
        edit.nodes[id]!['mode'] = on ? 4 : 0;
        changes.add(
          on ? tr('绕过 {0}', [_label(id)]) : tr('启用 {0}', [_label(id)]),
        );
      default:
        problems.add('不认得的改动「$kind」,只有 add、set、remove、bypass');
    }
  }

  Map<String, Object?> _fields(String id) {
    final node = edit.nodes[id]!;
    try {
      return _widgets(node, '${node['type']}');
    } on ComfyException {
      return const {};
    }
  }

  /// 填一个输入(值或连线)。[say] 时记成一处改动。
  void _put(String id, String key, Object? value, {required bool say}) {
    final type = '${edit.nodes[id]!['type']}';
    final spec = doc.specs[type]?.input(key);
    final port = edit._input(id, key);
    if (spec == null && port == null && !_fields(id).containsKey(key)) {
      final known = {
        for (final i in doc.specs[type]?.inputs ?? const <NodeInput>[]) i.name,
        ..._fields(id).keys,
      };
      problems.add('$type 没有叫「$key」的输入,它有:${known.join('、')}');
      return;
    }
    if (value == null) {
      edit._disconnect(id, key);
      if (say) changes.add(tr('{0}:断开 {1}', [_label(id), key]));
    } else if (value is List) {
      _link(id, key, value, spec?.type ?? '${port?['type'] ?? '*'}', say: say);
    } else {
      _fill(id, key, value, spec, say: say);
    }
  }

  void _link(
    String id,
    String key,
    List<Object?> to,
    String need, {
    required bool say,
  }) {
    final from = to.isEmpty ? '' : _idOf(to[0]);
    final source = edit.nodes[from];
    if (source == null) {
      problems.add('找不到「$key」要接的节点 ${to.firstOrNull}');
      return;
    }
    if (from == id) {
      problems.add('${_label(id)} 的「$key」不能接它自己');
      return;
    }
    final outs = [
      for (final o in source['outputs'] as List? ?? const [])
        if (o is Map) ('${o['name']}', '${o['type']}'),
    ];
    final want = to.elementAtOrNull(1) ?? 0;
    final slot = want is num
        ? want.toInt()
        : outs.indexWhere((o) => o.$1 == '$want' || o.$2 == '$want');
    if (slot < 0 || slot >= outs.length) {
      problems.add(
        '${source['type']} 没有第 $want 个输出,它有:'
        '${[for (final (i, o) in outs.indexed) '$i ${o.$2}'].join('、')}',
      );
      return;
    }
    if (!sameComfyType(outs[slot].$2, need)) {
      problems.add(
        '${_label(id)} 的「$key」要接 $need,'
        '$from 的第 $slot 个输出是 ${outs[slot].$2}',
      );
      return;
    }
    edit._connect(id, key, from, slot);
    if (say) {
      changes.add(
        tr('{0}:{1} 接到 {2} 的 {3}', [
          _label(id),
          key,
          _label(from),
          outs[slot].$2,
        ]),
      );
    }
  }

  void _fill(
    String id,
    String key,
    Object value,
    NodeInput? spec, {
    required bool say,
  }) {
    final node = edit.nodes[id]!;
    final name = '${node['type']} 的「$key」';
    Object next = value;
    if (value is Map) {
      problems.add('$name不能填对象');
      return;
    }
    if (spec?.options case final options? when options.isNotEmpty) {
      final own = serverName('$value', options);
      if (own == null) {
        problems.add(
          '$name没有「$value」,能选:${options.take(30).join('、')}'
          '${options.length > 30 ? '…' : ''}',
        );
        return;
      }
      next = own;
    } else if (spec != null && const {'INT', 'FLOAT'}.contains(spec.type)) {
      final n = value is num ? value : num.tryParse('$value');
      if (n == null ||
          n < (spec.min ?? double.negativeInfinity) ||
          n > (spec.max ?? double.infinity)) {
        problems.add(
          '$name要 ${spec.min ?? ''} 到 ${spec.max ?? ''} 的数字,不能是「$value」',
        );
        return;
      }
      next = spec.type == 'INT' ? n.round() : n;
    } else if (spec?.type == 'BOOLEAN' && value is! bool) {
      next = '$value'.toLowerCase() == 'true';
    } else if (spec != null && !spec.isWidget) {
      problems.add('$name要接线(${spec.type}),不能填值');
      return;
    }
    String short(Object? v) {
      final s = '$v'.replaceAll(RegExp(r'\s+'), ' ');
      return s.length > 60 ? '${s.substring(0, 60)}…' : s;
    }

    final old = _fields(id)[key];
    edit._disconnect(id, key);
    if (!edit._setWidget(node, key, next)) {
      problems.add('$name改不了');
      return;
    }
    if (say) {
      changes.add(
        tr('{0}:{1} {2} → {3}', [_label(id), key, short(old), short(next)]),
      );
    }
  }

  /// 去掉 [id] 之前,把接在它后面的按类型接到它的上一个。
  void _bridge(String id) {
    doc._touched();
    final wires = doc.wires;
    for (final out in wires.where((w) => w.from == id).toList()) {
      final through = wires
          .where((w) => w.to == id && w.type == out.type)
          .firstOrNull;
      if (through != null) {
        edit._connect(out.to, out.input, through.from, through.slot);
      }
    }
  }

  /// 节点框:左、上(连标题栏)、宽、高。
  (double, double, double, double) _box(_Json n) {
    final pos = n['pos'], size = n['size'];
    final w = _isPair(size) ? _at(size, 0) : 240.0;
    final h = _isPair(size) ? _at(size, 1) : 60.0;
    if (!_isPair(pos)) return (0, 0, w, h);
    return (_at(pos, 0), _at(pos, 1) - _titleHeight, w, h + _titleHeight);
  }

  /// 新节点放在它接着的那个右边,往下找一块空地。
  void _place(String id) {
    final node = edit.nodes[id]!;
    final others = [
      for (final MapEntry(:key, :value) in edit.nodes.entries)
        if (key != id) _box(value),
    ];
    doc._touched();
    final sources = [
      for (final w in doc.wires)
        if (w.to == id) _box(edit.nodes[w.from]!),
    ];
    final (_, _, w, h) = _box(node);
    var x = 0.0, y = 0.0;
    if (sources.isNotEmpty) {
      final last = sources.reduce((a, b) => a.$1 + a.$3 >= b.$1 + b.$3 ? a : b);
      x = last.$1 + last.$3 + 60;
      y = last.$2;
    } else if (others.isNotEmpty) {
      x = others.map((b) => b.$1).reduce(math.min);
      y = others.map((b) => b.$2 + b.$4).reduce(math.max) + 60;
    }
    for (var tries = 0; tries < 200; tries++) {
      final hit = others.where(
        (b) =>
            x < b.$1 + b.$3 + 20 &&
            x + w + 20 > b.$1 &&
            y < b.$2 + b.$4 + 20 &&
            y + h + 20 > b.$2,
      );
      if (hit.isEmpty) break;
      y = hit.map((b) => b.$2 + b.$4).reduce(math.max) + 40;
    }
    node['pos'] = [x, y + _titleHeight];
  }

  /// 都做完之后看整份:新节点必须接的线接了没有,接没接到会输出的节点上。
  void check() {
    for (final id in made.values) {
      final type = '${edit.nodes[id]?['type']}';
      for (final i in doc.specs[type]?.inputs ?? const <NodeInput>[]) {
        if (!i.optional &&
            !i.isWidget &&
            edit._input(id, i.name)?['link'] == null) {
          problems.add('新加的 $type 的「${i.name}」(${i.type})还没接线');
        }
      }
    }
    if (problems.isNotEmpty) return;
    try {
      final api = canvasToApi(doc.json);
      for (final MapEntry(:key, :value) in made.entries) {
        if (!api.containsKey(value)) {
          problems.add('新加的节点 $key 没有接到会输出的节点上,不起作用');
        }
      }
    } on ComfyException catch (e) {
      problems.add(e.message);
    }
  }
}

/// 写给 Agent 看的整份工作流:一个节点一行。
String describeFlow(FlowDoc doc) {
  String value(Object? v) {
    final s = v is String || v is Map ? jsonEncode(v) : '$v';
    return s.length > 160 ? '${s.substring(0, 160)}…' : s;
  }

  final from = {for (final w in doc.wires) '${w.to}|${w.input}': w};
  return [
    for (final n in doc.nodes)
      if (!n.note)
        [
          '#${n.id} ${n.type}',
          if (n.title != n.type) '「${n.title}」',
          if (n.mode == 4) '(绕过了)' else if (n.mode == 2) '(静音了)',
          ':',
          [
            for (final p in n.inputs)
              if (from['${n.id}|${p.name}'] case final w?)
                '${p.name}=["${w.from}",${w.slot}]'
              else if (!p.widget)
                '${p.name}=没接(${p.type})',
            for (final f in n.fields)
              if (from['${n.id}|${f.name}'] == null)
                '${f.name}=${value(f.value)}',
          ].join(' '),
          if (n.outputs.isNotEmpty)
            ' → ${[for (final (i, o) in n.outputs.indexed) '$i ${o.type}'].join('、')}',
        ].join(),
  ].join('\n');
}

/// 写给 Agent 看的几种节点:输入(要接线的写类型,能填的写默认值、范围、选项)和输出。
String describeNodes(List<NodeSpec> specs) {
  String input(NodeInput i) {
    final need = i.optional ? '(可选)' : '';
    if (!i.isWidget) return '${i.name}:接 ${i.type}$need';
    final options = i.options;
    if (options == null) {
      final range = i.min == null && i.max == null
          ? ''
          : ' ${i.min ?? ''}~${i.max ?? ''}';
      return '${i.name}=${jsonEncode(i.start)} ${i.type}$range$need';
    }
    final more = options.length > 25 ? '|…共 ${options.length} 个' : '';
    return '${i.name}=${jsonEncode(i.start)} '
        '选项[${options.take(25).join('|')}$more]$need';
  }

  return [
    for (final s in specs)
      '${s.type}(${s.title},${s.category})\n'
          '  输入:${s.inputs.map(input).join(';')}\n'
          '  输出:${s.outputs.isEmpty ? '没有' : [for (final (i, o) in s.outputs.indexed) '$i ${o.type}'].join('、')}',
  ].join('\n');
}

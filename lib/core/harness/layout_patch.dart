part of 'layout.dart';

// Agent 局部改布局(2026-12-23 群友建议、用户转达:改一处不该把整份 JSON 重写一遍):
// <edit-layout> 里一项一处——set 改几个字段、replace 换一段字、add 加一块、remove 删一块。
// 程序照眼前的布局拼出改好的整份草稿 JSON,后面走的还是 <layout> 那条路。

const editLayoutTag = 'edit-layout';

final _editBlock = RegExp(r'<edit-layout(\s[^>]*)?>([\s\S]*?)</edit-layout>');
const _editOpen = '<edit-layout';

/// 拆回复里的 `<edit-layout>`:[prose] 是去掉它们之后给人看的话(没写完的先不显示),
/// [edits] 是写完了的几份:开始标签上的属性(原样)和里面的内容。
/// 没写 page 的几份都是改眼前这页,合成一份。
({String prose, List<({String attrs, String spec})> edits}) splitEditLayout(
  String reply,
) {
  final edits = <({String attrs, String spec})>[];
  for (final m in _editBlock.allMatches(reply)) {
    final attrs = m[1] ?? '', spec = m[2]!.trim();
    if (spec.isEmpty) continue;
    final at = attrs.contains('page=')
        ? -1
        : edits.indexWhere((e) => !e.attrs.contains('page='));
    if (at < 0) {
      edits.add((attrs: attrs, spec: spec));
    } else {
      edits[at] = (attrs: edits[at].attrs, spec: '${edits[at].spec}\n$spec');
    }
  }
  var prose = reply.replaceAll(_editBlock, '');
  final half = prose.indexOf(_editOpen);
  if (half >= 0) {
    prose = prose.substring(0, half);
  } else {
    // 开始标签只到了一半(流式生成中)。
    for (var n = _editOpen.length - 1; n > 1; n--) {
      if (prose.endsWith(_editOpen.substring(0, n))) {
        prose = prose.substring(0, prose.length - n);
        break;
      }
    }
  }
  return (prose: prose.trim(), edits: edits);
}

/// 回复里交了布局:整份的 `<layout>` 或局部改的 `<edit-layout>`,写完了的才算。
bool hasLayoutIn(String reply) =>
    splitLayout(reply).complete || splitEditLayout(reply).edits.isNotEmpty;

/// 发给模型的旧回复里,`<edit-layout>…</edit-layout>` 换成一句话(同 [forgetLayouts])。
String _forgetEdits(String reply, bool placed) => reply.replaceAll(
  _editBlock,
  placed
      ? '〔程序注:这里局部改过布局,已改到画板上,内容省略;现在的样子看【布局画板】。这是程序写的记号,不要照抄〕'
      : '〔程序注:这里原有一份局部改动,写在查资料的回复里,没有改到画板上;要改就重新写〕',
);

/// 读 `<edit-layout>` 里的几项:一个 JSON 数组、几个接连的数组,或一行一个对象都认。
/// 读不了返回 null。
List<Map<String, Object?>>? parseLayoutEdits(String spec) {
  final text = spec.replaceAll(RegExp(r'^\s*```.*$', multiLine: true), '');
  final out = <Map<String, Object?>>[];
  var depth = 0, start = -1;
  var inString = false, escaped = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (c == r'\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      continue;
    }
    if (c == '"') {
      inString = true;
    } else if (c == '{') {
      if (depth++ == 0) start = i;
    } else if (c == '}' && depth > 0 && --depth == 0) {
      try {
        out.add(
          (jsonDecode(text.substring(start, i + 1)) as Map)
              .cast<String, Object?>(),
        );
      } on FormatException {
        return null;
      }
    }
  }
  return depth != 0 || out.isEmpty ? null : out;
}

/// 改完的整份草稿 JSON;[changed] 是做成了几处,[problems] 是没做成的和原因(发给模型看的话)。
typedef LayoutPatch = ({String json, int changed, List<String> problems});

const _itemFields = {
  'name', 'layer', 'label', 'caption', 'text', 'bbox', 'shape', 'body', //
};
const _summaryFields = {'caption', 'style', 'cast', 'meta', 'canvas'};

/// 比例写法(0–1000)的一项改动换成画布像素:底稿一直是像素,没动的块才不会差一个像素。
/// 有数超出 1000 的是照像素写的,原样留着。
Map<String, Object?> _toPixels(Map<String, Object?> e, Layout l) {
  Object? conv(Object? v) {
    if (v is! List) return v;
    final flat = v.expand((p) => p is List ? p : [p]);
    if (flat.any((n) => n is! num || n > 1000)) return v;
    num side(int i, Object? n) =>
        (n as num) * (i.isEven ? l.width : l.height) / 1000;
    return [
      for (final (i, p) in v.indexed)
        p is List ? [for (final (j, n) in p.indexed) side(j, n)] : side(i, p),
    ];
  }

  return {
    for (final MapEntry(:key, :value) in e.entries)
      key: switch (key) {
        'bbox' || 'shape' => conv(value),
        'item' when value is Map => _toPixels(value.cast(), l),
        _ => value,
      },
  };
}

/// 在 [l] 上做 [edits]。`at` 是块的名字、【布局画板】里的序号,或 "summary"(整体)。
/// [ratio] 为真时改动里的坐标是 0–1000 的比例(见 [mossLayoutJson])。
LayoutPatch patchLayout(
  Layout l,
  List<Map<String, Object?>> edits, {
  bool ratio = false,
}) {
  final root = jsonDecode(mossLayoutJson(l, draft: true)) as Map;
  final summary = root['summary'] as Map;
  // 序号照【布局画板】数(镜头外的、关掉的也占号),所以每块带着原来的序号。
  final items = <({int no, Map<Object?, Object?> item})>[
    for (final (k, i) in [
      for (final (i, b) in l.boxes.indexed)
        if (!b.skipped) i,
    ].indexed)
      (no: i + 1, item: (root['items'] as List)[k] as Map),
  ];
  // 没动的块不带体块:照原来那块接上,免得换算一趟漂一点。没名字的对不上号,留着。
  for (final e in items) {
    if (e.item['name'] != null) e.item.remove('body');
  }
  final problems = <String>[];
  var changed = 0;

  ({int no, Map<Object?, Object?> item})? find(Object? at) {
    if (at is num) return items.where((e) => e.no == at).firstOrNull;
    final name = '${at ?? ''}'.trim();
    if (name.isEmpty) return null;
    return items.where((e) => e.item['name'] == name).firstOrNull ??
        items.where((e) => '${e.no}' == name).firstOrNull;
  }

  for (final (n, raw) in edits.indexed) {
    final e = ratio ? _toPixels(raw, l) : raw;
    final at = e['at'];
    void fail(String why) => problems.add('第 ${n + 1} 项($at):$why');
    final whole = at == 'summary' || at == '整体';
    if (e['op'] == 'add') {
      final item = e['item'] is Map
          ? {...e['item'] as Map}
          : {
              for (final k in _itemFields)
                if (e.containsKey(k)) k: e[k],
            };
      if (item['bbox'] is! List) {
        fail('add 要写 bbox');
        continue;
      }
      // 新块默认在同一层的最前面。
      items.insert(0, (no: 0, item: item));
      changed++;
      continue;
    }
    final hit = whole ? null : find(at);
    if (!whole && hit == null) {
      fail('没有这一块');
      continue;
    }
    final target = hit?.item ?? summary;
    switch (e['op']) {
      case 'remove' when !whole:
        items.remove(hit);
        changed++;
      case 'replace':
        final from = e['find'], to = e['with'];
        final key = e['field'] is String ? e['field'] as String : 'caption';
        final old = target[key];
        if (from is! String || from.isEmpty || to is! String) {
          fail('replace 要写 find 和 with');
        } else if (old is! String || !old.contains(from)) {
          fail('原文里没有「$from」');
        } else {
          target[key] = old.replaceFirst(from, to);
          changed++;
        }
      case 'set' || null:
        final fields = {
          for (final k in whole ? _summaryFields : _itemFields)
            if (e.containsKey(k)) k: e[k],
        };
        if (fields.isEmpty) {
          fail('没写要改的字段');
        } else {
          target.addAll(fields);
          changed++;
        }
      default:
        fail('op 只有 set、replace、add、remove');
    }
  }
  root['items'] = [for (final e in items) e.item];
  return (json: jsonEncode(root), changed: changed, problems: problems);
}

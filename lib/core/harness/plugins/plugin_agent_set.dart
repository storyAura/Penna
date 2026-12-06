import 'plugin_host.dart';
import 'plugin_manifest.dart';

/// Agent 改出图插件面板里的参数(模型、尺寸、步数、参考图的强度这类)。
/// 写法和改 ComfyUI 参数的 `<comfy-set>键=值 …</comfy-set>` 是同一个标签:选了插件出图时,
/// 标签里的键是插件清单里的设置项。能改的是数字、选项、开关;列表里的一项写
/// `键.第几项.子键=值`,整项停用写 `键.第几项.on=false`。
/// 文字(前后缀、负面提示词)和图片(参考图本身)不让 Agent 动:前者是用户定的画风,
/// 后者要用户自己放图。
extension PluginAgentSet on PluginHost {
  InstalledPlugin? get _backend {
    final id = config.config.imageBackend;
    if (id.isEmpty || !on) return null;
    return backends.where((p) => p.id == id).firstOrNull;
  }

  static const _editable = {'number', 'bool', 'choice'};

  /// 面板里眼前显示着的设置项(写了 `when`、这会儿藏着的不算),按面板的先后。
  List<PluginField> _shown(InstalledPlugin p) {
    final backend = p.manifest.backend!;
    final fields = {for (final f in p.manifest.settings) f.key: f};
    Object? at(String key) =>
        fields[key] == null ? null : valueOf(p, fields[key]!);
    return [
      for (final key in [
        ...backend.settings,
        for (final fold in backend.folds) ...fold.settings,
      ])
        if (fields[key] case final f? when f.shownFor(at)) f,
    ];
  }

  /// 标签里一个「键=值」是一个词,值里不能有空格:选项里的空格写成下划线(V4.5_Full)。
  static String _word(Object? v) => '$v'.replaceAll(' ', '_');

  static String _plain(String v) =>
      v.replaceAll(RegExp('[ _]'), '').toLowerCase();

  static String _range(PluginField f) => switch (f.type) {
    'choice' => f.options.map(_word).join('|'),
    'bool' => 'true|false',
    _ => '${f.min ?? ''}~${f.max ?? ''}',
  };

  /// 写给 Agent 看的:眼前用哪个插件出图、每个能改的参数现在是多少、能取什么值。
  /// 用 ComfyUI 时是空串。
  String get backendSettingsForAgent {
    final p = _backend;
    if (p == null) return '';
    final language = config.config.language;
    final lines = <String>[];
    final all = {for (final f in p.manifest.settings) f.key: f};
    Object? top(String key) => all[key] == null ? null : valueOf(p, all[key]!);
    for (final f in _shown(p)) {
      final v = valueOf(p, f);
      if (_editable.contains(f.type)) {
        lines.add('${f.key}=${_word(v)}(${f.labelIn(language)};${_range(f)})');
      }
      if (f.type != 'list' || v is! List) continue;
      for (final (i, item) in v.indexed) {
        if (item is! Map) continue;
        final parts = [
          if (f.toggle) 'on=${item['_on'] != false}',
          for (final x in f.fields)
            // 列表里的项写的 when 看的是外面的设置项(换模型时换一组强度)。
            if (_editable.contains(x.type) && x.shownFor(top))
              '${x.key}=${_word(item[x.key] ?? x.fallback ?? x.empty)}'
                  '(${_range(x)})',
        ];
        if (parts.isNotEmpty) {
          lines.add(
            '${f.key}.${i + 1}(${f.labelIn(language)} ${i + 1}): '
            '${parts.join(' ')}',
          );
        }
      }
    }
    final name = p.manifest.backend!.nameIn(language);
    return '【出图参数】现在用 $name 出图,不是 ComfyUI:没有工作流可换,不要写换工作流的标签。'
        '眼前的参数(键=现在的值(名字;能取的值)):\n${lines.join('\n')}\n'
        '用户要改这些时写 <comfy-set>键=值 …</comfy-set>,值只能取括号里的(一个键=值是一个词,中间不能有空格);'
        '列表里的一项写「键.第几项.子键=值」(如 refs.1.strength=0.8),'
        '停用或启用一项写「键.第几项.on=false」。和出图可以写在同一条回复里(先改再出)。'
        '参考图、底图本身和固定前后缀、负面提示词由用户在右侧栏里定,你改不了,用户要换时请他自己放。'
        '用户没提的参数不要改。';
  }

  /// 一个值照设置项的类型收下:不合规矩时抛出一句说明。
  static Object _coerce(PluginField f, String raw) {
    switch (f.type) {
      case 'bool':
        final v = raw.toLowerCase();
        if (const ['true', 'on', '1', 'yes'].contains(v)) return true;
        if (const ['false', 'off', '0', 'no'].contains(v)) return false;
        throw '${f.key}: true|false';
      case 'choice':
        final hit = f.options
            .where((o) => _plain(o) == _plain(raw))
            .firstOrNull;
        if (hit == null) throw '${f.key}: ${_range(f)}';
        return hit;
      default:
        final n = num.tryParse(raw);
        if (n == null) throw '${f.key}: ${_range(f)}';
        final low = f.min, high = f.max;
        final kept = n < (low ?? n) ? low! : (n > (high ?? n) ? high! : n);
        return kept == kept.roundToDouble() ? kept.toInt() : kept;
    }
  }

  /// 照 Agent 写的「键=值 …」改选用中的出图插件的参数。一处不对就都不改,[problem] 说哪里不对;
  /// 没选插件出图时返回 null(交回给 ComfyUI 的那一套)。
  ({List<String> changed, String? problem})? applyBackendSet(String spec) {
    final p = _backend;
    if (p == null) return null;
    final shown = {for (final f in _shown(p)) f.key: f};
    final next = <String, Object?>{};
    final changed = <String>[];
    try {
      for (final token in spec.split(RegExp(r'\s+'))) {
        if (token.isEmpty) continue;
        final eq = token.indexOf('=');
        if (eq <= 0) throw token;
        final path = token.substring(0, eq).split('.');
        final raw = token.substring(eq + 1);
        final f = shown[path.first];
        if (f == null) throw '${path.first}: ${shown.keys.join(', ')}';
        if (path.length == 1) {
          if (!_editable.contains(f.type)) throw '${f.key}: read-only';
          next[f.key] = _coerce(f, raw);
        } else {
          final index = int.tryParse(path[1]);
          final list = [
            ...(next[f.key] ?? valueOf(p, f)) as List? ?? const <Object?>[],
          ];
          if (f.type != 'list' ||
              path.length != 3 ||
              index == null ||
              index < 1 ||
              index > list.length ||
              list[index - 1] is! Map) {
            throw '${token.substring(0, eq)}: 1~${list.length}';
          }
          final item = {...list[index - 1] as Map};
          if (path[2] == 'on' && f.toggle) {
            item['_on'] = _coerce(
              const PluginField(key: 'on', label: {}, type: 'bool'),
              raw,
            );
          } else {
            final x = f.fields.where((x) => x.key == path[2]).firstOrNull;
            if (x == null || !_editable.contains(x.type)) {
              throw '${token.substring(0, eq)}: '
                  '${[for (final x in f.fields)
                    if (_editable.contains(x.type)) x.key].join(', ')}';
            }
            item[x.key] = _coerce(x, raw);
          }
          list[index - 1] = item;
          next[f.key] = list;
        }
        changed.add(token);
      }
    } on String catch (problem) {
      return (changed: const [], problem: problem);
    }
    for (final MapEntry(:key, :value) in next.entries) {
      setValue(p, shown[key]!, value, restart: false);
    }
    if (changed.isNotEmpty) refreshStatus(p);
    return (changed: changed, problem: null);
  }
}

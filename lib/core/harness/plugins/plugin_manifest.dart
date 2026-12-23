import 'dart:convert';

import '../../../l10n/l10n.dart';
import '../comfyui.dart' show NodeChoice, NodeOption, NodeParam, NodeSupport;
import '../update/updater.dart' show compareVersions;

/// 这版 Penna 认得的插件规范版本(docs/plugin-spec.md)。
const pluginApiVersion = 1;

/// 插件能要的权限(规范第 6 节)。
const pluginPermissions = {
  'agent.tools',
  'hook.beforeQueue',
  'hook.afterImage',
  'comfy.generate',
  'image.backend',
  'story.illustrate',
  'draft.read',
  'draft.write',
  'prompt.complete',
};

/// 按钮能放的位置(规范第 8 节)。
const pluginPlaces = {
  'image.menu',
  'comfy.panel',
  'prompt.card',
  'backend.panel',
};

/// 设置项、表单字段的类型(规范第 7 节)。
const _fieldTypes = {
  'string',
  'number',
  'bool',
  'choice',
  'secret',
  'image',
  'position',
  'list',
};

/// 插件包或清单有问题;[message] 给用户看。
class PluginException implements Exception {
  const PluginException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 按钮上的字、设置项的名字可以按语言写:界面语言 → 规范里的语言键。
String pluginLang(String language) => language == 'zh-Hans' ? 'zh' : language;

/// 一个设置项或表单字段。
class PluginField {
  const PluginField({
    required this.key,
    required this.label,
    required this.type,
    this.fallback,
    this.options = const [],
    this.optionLabels = const {},
    this.min,
    this.max,
    this.multiline = false,
    this.fields = const [],
    this.toggle = false,
    this.when = const {},
  });

  final String key;
  final Map<String, String> label;
  final String type;

  /// 清单里写的默认值(`default`)。
  final Object? fallback;
  final List<String> options;

  /// `choice` 的选项在界面上显示的名字,按语言一组,和 [options] 一一对应(清单的
  /// `optionLabels`);没写的语言用 zh 那组,都没写就显示选项本身。存的、交给插件的仍是选项本身。
  final Map<String, List<String>> optionLabels;
  final num? min;
  final num? max;
  final bool multiline;

  /// `list` 类型每一项里的字段(不能再套 list)。
  final List<PluginField> fields;

  /// `list` 类型:每张卡片标题行带一个开关,关掉的项值里写 `"_on": false`。
  final bool toggle;

  /// 什么时候显示(清单的 `when`):键是另一个设置项,值是它取哪几个值时才显示这一项;
  /// 写了几个键就要都符合。空的是一直显示。藏起来的项值照旧存着、照旧交给插件。
  final Map<String, List<String>> when;

  /// 眼前要不要显示;[valueOf] 给出别的设置项眼前的值。
  bool shownFor(Object? Function(String key) valueOf) =>
      when.entries.every((e) => e.value.contains(asText(valueOf(e.key))));

  String labelIn(String language) => _pick(label, language);

  /// 选项 [option] 在界面上显示的名字。
  String optionLabelIn(String option, String language) {
    final names = optionLabels[pluginLang(language)] ?? optionLabels['zh'];
    final i = options.indexOf(option);
    return names == null || i < 0 ? option : names[i];
  }

  /// 选项换成插件眼下交来的 [choices](hook_backend_status 的 `choices`:模型这类要问过网站才知道的)。
  PluginField withChoices(List<({String value, String label})> choices) =>
      PluginField(
        key: key,
        label: label,
        type: type,
        fallback: fallback,
        options: List.unmodifiable([for (final c in choices) c.value]),
        optionLabels: {
          'zh': List.unmodifiable([for (final c in choices) c.label]),
        },
        min: min,
        max: max,
        multiline: multiline,
        fields: fields,
        toggle: toggle,
        when: when,
      );

  /// 没存过值、清单里也没写默认值时用的。
  Object? get empty => switch (type) {
    'bool' => false,
    'choice' => options.first,
    'list' => const <Object?>[],
    'position' => 'auto',
    _ => '',
  };

  /// 交给插件程序的文字形式:bool 是 true / false,数字是数字的文字,list 是 JSON。
  static String asText(Object? value) => switch (value) {
    null => '',
    final num n when n == n.roundToDouble() => '${n.toInt()}',
    List() || Map() => jsonEncode(value),
    _ => '$value',
  };
}

/// 一个放在界面上的按钮。
class PluginButton {
  const PluginButton({
    required this.id,
    required this.where,
    required this.label,
    required this.tool,
    this.form = const [],
    this.view = '',
  });

  final String id;
  final String where;
  final Map<String, String> label;
  final String tool;
  final List<PluginField> form;

  /// 点了打开什么:空的是照常调工具、结果显示在小窗口里;`gallery` 是画廊窗口(规范第 8 节)。
  final String view;

  String labelIn(String language) => _pick(label, language);
}

/// 出图插件面板顶上的状态(规范「hook_backend_status」):一句话 [text],
/// 画成一颗颗小标签的 [items](插件没分就按「 · 」拆开)。
class PluginStatus {
  PluginStatus({
    required this.text,
    required this.warn,
    required this.items,
    this.choices = const {},
    this.eta,
    DateTime? at,
  }) : at = at ?? DateTime(0);

  /// 插件交回的 JSON;`items` 里每项 `{ "text": "…", "tone": "good" | "warn" | "" }`。
  factory PluginStatus.parse(Map<String, Object?> out) {
    final text = '${out['text'] ?? ''}';
    final warn = out['warn'] == true;
    final choices = <String, List<({String value, String label})>>{};
    if (out['choices'] case final Map m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is! List) continue;
        final list = [
          for (final c in value)
            if (c is Map && c['value'] != null)
              (value: '${c['value']}', label: '${c['label'] ?? c['value']}')
            else if (c is String)
              (value: c, label: c),
        ];
        if (list.isNotEmpty) choices['$key'] = List.unmodifiable(list);
      }
    }
    final items = <({String text, String tone})>[
      for (final x in out['items'] is List ? out['items'] as List : const [])
        if (x is Map && '${x['text'] ?? ''}'.trim().isNotEmpty)
          (text: '${x['text']}'.trim(), tone: '${x['tone'] ?? ''}'),
    ];
    final eta = out['eta'];
    return PluginStatus(
      text: text,
      warn: warn,
      choices: Map.unmodifiable(choices),
      eta: eta is num && eta >= 0 ? Duration(seconds: eta.round()) : null,
      at: DateTime.now(),
      items: items.isNotEmpty
          ? items
          : [
              for (final part in text.split(' · '))
                if (part.trim().isNotEmpty)
                  (text: part.trim(), tone: warn ? 'warn' : ''),
            ],
    );
  }

  final String text;

  /// 整行标红(余额不够这类)。
  final bool warn;
  final List<({String text, String tone})> items;

  /// 设置项 key → 眼下的选项(`choice` 类型的项照它列,清单里写的 options 只在问到之前用)。
  final Map<String, List<({String value, String label})>> choices;

  /// 插件估的、眼前这一单大约还要多久(`eta`,秒);不知道是 null。
  final Duration? eta;

  /// 什么时候问到的([eta] 从这时算起)。
  final DateTime at;
}

/// 面板里一个默认收起的折叠块:标题和里面的设置项。
typedef PluginFold = ({Map<String, String> label, List<String> settings});

/// `position` 类型的值:`auto`(让模型决定)或 5×5 格子里的一格,列 A–E、行 1–5,如 `C3`。
final pluginPositionPattern = RegExp(r'^(auto|[A-E][1-5])$');

/// 插件当出图后端(规范「出图后端」一节):右侧栏多一个它的面板,[settings] 是面板里
/// 直接显示的设置项,[folds] 是收在折叠块里的。
class PluginBackend {
  const PluginBackend({
    required this.name,
    required this.settings,
    this.folds = const [],
    this.prompt = '',
    this.ownQueue = false,
    this.wait = const Duration(minutes: 5),
    this.emphasis = '',
  });

  final Map<String, String> name;

  /// 清单 `"emphasis"`:这个后端认哪种权重写法,插件在跑时成稿按它上色。现在只认 `nai`
  /// (`{}` `[]` 和 `1.5::…::`,2026-12-11 用户要求)。
  final String emphasis;

  /// 清单写了 `"queue": "own"`:它的出图排在自己的队列里,和 ComfyUI 的队列各出各的
  /// (2026-12-11 用户要求:Nibbles 这类在线排队、一张要等很久的,别堵住 ComfyUI)。
  final bool ownQueue;

  /// `hook_generate` 最多等多久(清单 `"wait"`,分钟,1 到 120;没写是 5 分钟)。
  final Duration wait;
  final List<String> settings;
  final List<PluginFold> folds;

  /// 选用它出图时接在 Agent 系统提示里的话(告诉 Agent 这个后端要怎么写)。发给模型的,不翻译。
  final String prompt;

  String nameIn(String language) => _pick(name, language);

  static String foldLabel(PluginFold f, String language) =>
      _pick(f.label, language);
}

/// 读好的 plugin.json。
class PluginManifest {
  const PluginManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    this.author = '',
    this.homepage = '',
    this.minPenna = '',
    this.skills = const [],
    this.presets = const [],
    this.workflows = const [],
    this.command,
    this.args = const [],
    this.permissions = const {},
    this.settings = const [],
    this.buttons = const [],
    this.backend,
    this.nodes = const [],
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final String author;
  final String homepage;
  final String minPenna;
  final List<String> skills;
  final List<String> presets;
  final List<String> workflows;

  /// 插件程序的启动命令;只带内容的插件是 null。
  final String? command;
  final List<String> args;
  final Set<String> permissions;
  final List<PluginField> settings;
  final List<PluginButton> buttons;

  /// 教 Penna 认的 ComfyUI 节点(规范「认识新节点」)。
  final List<NodeSupport> nodes;

  /// 能当出图后端;不能是 null。
  final PluginBackend? backend;

  /// 带程序:安装时要弹安全提醒。
  bool get hasServer => command != null;

  /// 附带的全部文件(相对插件根目录),安装前核对它们都在。
  Iterable<String> get files => [...skills, ...presets, ...workflows];
}

final _idPattern = RegExp(r'^[a-z0-9][a-z0-9-]{1,38}[a-z0-9]$');
final _versionPattern = RegExp(r'^\d+\.\d+\.\d+$');

/// 读 plugin.json 并核对(规范第 2 节)。[pennaVersion] 是这个 Penna 的版本。
/// 不合规时抛 [PluginException],说明哪一项不对。
PluginManifest parseManifest(String text, {required String pennaVersion}) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw PluginException(tr('plugin.json 不是有效的 JSON'));
  }
  if (json is! Map) throw PluginException(tr('plugin.json 不是有效的 JSON'));
  final m = json.cast<String, Object?>();
  Never bad(String field) =>
      throw PluginException(tr('plugin.json 的「{0}」不对', [field]));
  String need(String key) {
    final v = m[key];
    if (v is! String || v.trim().isEmpty) bad(key);
    return v.trim();
  }

  final api = m['apiVersion'];
  if (api is! int) bad('apiVersion');
  if (api > pluginApiVersion) {
    throw PluginException(tr('这个插件要更新版本的 Penna'));
  }
  final id = need('id');
  if (!_idPattern.hasMatch(id)) bad('id');
  final version = need('version');
  if (!_versionPattern.hasMatch(version)) bad('version');
  final minPenna = m['minPenna'] is String ? (m['minPenna'] as String) : '';
  // 只比三段数字:1.0.5 的测试版已经有 1.0.5 的功能(更新时正式版才比测试版新)。
  final have = pennaVersion.split('-').first;
  if (minPenna.isNotEmpty && compareVersions(minPenna, have) > 0) {
    throw PluginException(tr('这个插件要 Penna {0} 或更新的版本', [minPenna]));
  }

  final contents = m['contents'] is Map
      ? (m['contents'] as Map).cast<String, Object?>()
      : const <String, Object?>{};
  List<String> files(String key) {
    final v = contents[key];
    if (v == null) return const [];
    if (v is! List || v.any((f) => f is! String)) bad('contents.$key');
    return List.unmodifiable(v.cast<String>());
  }

  String? command;
  var args = const <String>[];
  if (m['server'] case final Object server) {
    if (server is! Map || server['command'] is! String) bad('server');
    command = (server['command'] as String).trim();
    if (command.isEmpty) bad('server.command');
    final a = server['args'] ?? const [];
    if (a is! List || a.any((x) => x is! String)) bad('server.args');
    args = List.unmodifiable(a.cast<String>());
  }

  final perms = m['permissions'] ?? const [];
  if (perms is! List || perms.any((p) => !pluginPermissions.contains(p))) {
    bad('permissions');
  }

  final buttons = [for (final b in _list(m['ui'], 'ui', bad)) _button(b, bad)];
  final settings = [
    for (final f in _list(m['settings'], 'settings', bad))
      _field(f, 'settings', bad),
  ];
  PluginBackend? backend;
  final settingKeys = {for (final f in settings) f.key};
  for (final f in [...settings, for (final s in settings) ...s.fields]) {
    if (f.when.keys.any((k) => !settingKeys.contains(k) || k == f.key)) {
      bad('settings.when');
    }
  }
  if (m['backend'] case final Object b) {
    if (b is! Map || command == null || !perms.contains('image.backend')) {
      bad('backend');
    }
    final known = {for (final f in settings) f.key};
    List<String> keysOf(Object? v, String field) {
      final keys = v ?? const [];
      if (keys is! List || keys.any((k) => !known.contains(k))) bad(field);
      return List.unmodifiable(keys.cast<String>());
    }

    backend = PluginBackend(
      name: _label(b['name'], 'backend.name', bad),
      settings: keysOf(b['settings'], 'backend.settings'),
      prompt: b['prompt'] is String ? (b['prompt'] as String).trim() : '',
      ownQueue: b['queue'] == 'own',
      emphasis: b['emphasis'] == 'nai' ? 'nai' : '',
      wait: Duration(
        minutes: switch (b['wait']) {
          final num n => n.round().clamp(1, 120),
          _ => 5,
        },
      ),
      folds: List.unmodifiable([
        for (final f in _list(b['folds'], 'backend.folds', bad))
          (
            label: _label(f['label'], 'backend.folds.label', bad),
            settings: keysOf(f['settings'], 'backend.folds.settings'),
          ),
      ]),
    );
  }
  if (buttons.isNotEmpty && command == null) bad('ui');
  if ({for (final b in buttons) b.id}.length != buttons.length) bad('ui.id');

  return PluginManifest(
    id: id,
    name: need('name'),
    version: version,
    description: need('description'),
    author: m['author'] is String ? m['author'] as String : '',
    homepage: m['homepage'] is String ? m['homepage'] as String : '',
    minPenna: minPenna,
    skills: files('skills'),
    presets: files('presets'),
    workflows: files('workflows'),
    command: command,
    args: args,
    permissions: Set.unmodifiable(perms.cast<String>()),
    settings: List.unmodifiable(settings),
    buttons: List.unmodifiable(buttons),
    backend: backend,
    nodes: List.unmodifiable([
      for (final n in _list(m['nodes'], 'nodes', bad)) _node(n, bad),
    ]),
  );
}

List<Map<String, Object?>> _list(
  Object? v,
  String field,
  Never Function(String) bad,
) {
  if (v == null) return const [];
  if (v is! List || v.any((x) => x is! Map)) bad(field);
  return [for (final x in v) (x as Map).cast<String, Object?>()];
}

/// 按钮上的字、字段名:一个字符串,或按语言写的表(至少有 zh)。
Map<String, String> _label(
  Object? v,
  String field,
  Never Function(String) bad,
) {
  if (v is String && v.trim().isNotEmpty) return {'zh': v.trim()};
  if (v is Map && v['zh'] is String && v.values.every((x) => x is String)) {
    return Map.unmodifiable(v.cast<String, String>());
  }
  bad(field);
}

String _pick(Map<String, String> label, String language) =>
    label[pluginLang(language)] ?? label['zh']!;

PluginField _field(
  Map<String, Object?> f,
  String where,
  Never Function(String) bad,
) {
  final key = f['key'];
  final type = f['type'];
  if (key is! String || !RegExp(r'^[A-Za-z0-9_]+$').hasMatch(key)) {
    bad('$where.key');
  }
  if (type is! String || !_fieldTypes.contains(type)) bad('$where.type');
  final options = f['options'] ?? const [];
  if (options is! List || options.any((o) => o is! String)) {
    bad('$where.options');
  }
  if (type == 'choice' && options.isEmpty) bad('$where.options');
  final optionLabels = <String, List<String>>{};
  final rawLabels = f['optionLabels'];
  if (rawLabels != null) {
    if (rawLabels is! Map) bad('$where.optionLabels');
    for (final e in rawLabels.entries) {
      final names = e.value;
      if (names is! List ||
          names.length != options.length ||
          names.any((n) => n is! String || n.trim().isEmpty)) {
        bad('$where.optionLabels');
      }
      optionLabels['${e.key}'] = List.unmodifiable(names.cast<String>());
    }
  }
  final fields = type == 'list'
      ? [
          for (final x in _list(f['fields'], '$where.fields', bad))
            _field(x, '$where.fields', bad),
        ]
      : const <PluginField>[];
  if (type == 'list' &&
      (fields.isEmpty || fields.any((x) => x.type == 'list'))) {
    bad('$where.fields');
  }
  return PluginField(
    key: key,
    label: _label(f['label'], '$where.label', bad),
    type: type,
    fallback: f['default'],
    options: List.unmodifiable(options.cast<String>()),
    optionLabels: Map.unmodifiable(optionLabels),
    min: f['min'] is num ? f['min'] as num : null,
    max: f['max'] is num ? f['max'] as num : null,
    multiline: f['multiline'] == true,
    fields: List.unmodifiable(fields),
    toggle: type == 'list' && f['toggle'] == true,
    when: _when(f['when'], '$where.when', bad),
  );
}

/// `when`:`{ "别的设置项": "值" 或 ["值", …] }`。
Map<String, List<String>> _when(
  Object? v,
  String field,
  Never Function(String) bad,
) {
  if (v == null) return const {};
  if (v is! Map) bad(field);
  final out = <String, List<String>>{};
  for (final e in v.entries) {
    final values = e.value is List ? e.value as List : [e.value];
    if (values.isEmpty ||
        values.any((x) => x is! String && x is! num && x is! bool)) {
      bad(field);
    }
    out['${e.key}'] = List.unmodifiable([
      for (final x in values) PluginField.asText(x),
    ]);
  }
  return Map.unmodifiable(out);
}

/// `nodes` 的一项。
NodeSupport _node(Map<String, Object?> n, Never Function(String) bad) {
  final type = n['type'];
  if (type is! String || !RegExp(r'^[^*\s][^*]*\*?$').hasMatch(type)) {
    bad('nodes.type');
  }
  Map<String, Map<String, String>> named(String key) {
    final out = <String, Map<String, String>>{};
    for (final x in _list(n[key], 'nodes.$key', bad)) {
      final input = x['input'];
      if (input is! String || input.isEmpty) bad('nodes.$key.input');
      out[input] = _label(x['label'], 'nodes.$key.label', bad);
    }
    return Map.unmodifiable(out);
  }

  final images = named('images'), files = named('files');
  final rawParams = _list(n['params'], 'nodes.params', bad);
  final rawChoices = _list(n['choices'], 'nodes.choices', bad);
  final inputs = {
    ...images.keys,
    ...files.keys,
    for (final p in [...rawParams, ...rawChoices]) p['input'],
  };
  Map<String, List<String>> when(Object? v, String field) {
    final out = _when(v, field, bad);
    if (out.keys.any((k) => !inputs.contains(k))) bad(field);
    return out;
  }

  // 参数和选项都有的三样:输入名、给 Agent 的键、跟着哪张图。
  (String, String, String) common(Map<String, Object?> p, String field) {
    final input = p['input'], key = p['key'] ?? '', image = p['image'] ?? '';
    if (input is! String || input.isEmpty) bad('$field.input');
    // Agent 写 `键=值`,键只认小写字母、数字和下划线;不能占用 Penna 自己的。
    if (key is! String ||
        key.isNotEmpty && !RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(key) ||
        _ownSetKeys.contains(key)) {
      bad('$field.key');
    }
    if (image is! String || image.isNotEmpty && !images.containsKey(image)) {
      bad('$field.image');
    }
    return (input, key, image);
  }

  final params = <NodeParam>[];
  for (final p in rawParams) {
    final (input, key, image) = common(p, 'nodes.params');
    final min = p['min'], max = p['max'];
    if (min is! num || max is! num || min > max) bad('nodes.params.min');
    params.add((
      input: input,
      label: _label(p['label'], 'nodes.params.label', bad),
      min: min,
      max: max,
      key: key,
      image: image,
      when: when(p['when'], 'nodes.params.when'),
    ));
  }
  final choices = <NodeChoice>[];
  for (final c in rawChoices) {
    final (input, key, image) = common(c, 'nodes.choices');
    final options = <NodeOption>[];
    for (final o in _list(c['options'], 'nodes.choices.options', bad)) {
      final value = o['value'], word = o['key'] ?? '';
      if (value is! String && value is! num && value is! bool ||
          word is! String ||
          !RegExp(r'^[a-z0-9_]*$').hasMatch(word) ||
          key.isNotEmpty && word.isEmpty) {
        bad('nodes.choices.options');
      }
      options.add((
        value: value!,
        label: _label(o['label'], 'nodes.choices.options.label', bad),
        key: word,
      ));
    }
    final fallback = options.where((o) => o.value == c['default']).firstOrNull;
    if (fallback == null) bad('nodes.choices.default');
    final item = c['item'] ?? 0;
    if (item is! int || item < 0) bad('nodes.choices.item');
    choices.add(
      NodeChoice(
        input: input,
        label: _label(c['label'], 'nodes.choices.label', bad),
        options: List.unmodifiable(options),
        fallback: fallback,
        key: key,
        image: image,
        item: item,
        when: when(c['when'], 'nodes.choices.when'),
      ),
    );
  }
  final prompt = n['prompt'] ?? '', empty = n['empty'] ?? '';
  if (prompt is! String || prompt.length > 2000) bad('nodes.prompt');
  if (empty is! String) bad('nodes.empty');
  final prompts = <({Map<String, List<String>> when, String text})>[];
  for (final p in _list(n['prompts'], 'nodes.prompts', bad)) {
    final text = p['text'];
    if (text is! String || text.length > 2000) bad('nodes.prompts.text');
    prompts.add((
      when: when(p['when'], 'nodes.prompts.when'),
      text: text.trim(),
    ));
  }
  return NodeSupport(
    type: type,
    label: _label(n['label'], 'nodes.label', bad),
    images: images,
    empty: empty,
    files: files,
    params: List.unmodifiable(params),
    choices: List.unmodifiable(choices),
    prompt: prompt.trim(),
    prompts: List.unmodifiable(prompts),
  );
}

/// Penna 自己在 `<comfy-set>` 里用的键。
const _ownSetKeys = {
  'size',
  'ratio',
  'duration',
  'length',
  'steps',
  'cfg',
  'denoise',
  'sampler',
  'sampler_name',
  'scheduler',
  'batch',
  'series_batch',
  'count',
};

PluginButton _button(Map<String, Object?> b, Never Function(String) bad) {
  final id = b['id'];
  final where = b['where'];
  final tool = b['tool'];
  if (id is! String || id.trim().isEmpty) bad('ui.id');
  if (where is! String || !pluginPlaces.contains(where)) bad('ui.where');
  if (tool is! String || !tool.startsWith('ui_')) bad('ui.tool');
  final view = b['view'] ?? '';
  if (view != '' && view != 'gallery') bad('ui.view');
  return PluginButton(
    view: view as String,
    id: id,
    where: where,
    label: _label(b['label'], 'ui.label', bad),
    tool: tool,
    form: List.unmodifiable([
      for (final f in _list(b['form'], 'ui.form', bad))
        _field(f, 'ui.form', bad),
    ]),
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/harness/chat_peek.dart';
import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';

/// 撤销最多记几步;最多同时搭几个角色。
const _maxUndo = 100, makerMax = 20;

/// 打字时连着改同一样东西,这么久之内算同一步撤销。
const _typingGap = Duration(seconds: 1);

typedef _Snapshot = ({List<CharacterDesign> designs, int at});

/// 一个角色存进角色库以后:那张卡的 id、已经带过去的图。
typedef MakerSaved = ({String card, List<String> images});

/// 角色创作工作台的状态:搭着的几个角色、眼前是哪一个、打开了哪一格、撤销重做、出过的图。
/// 存在「文档\Penna\maker.json」。
class MakerBoard extends ChangeNotifier {
  MakerBoard({this.dir, this.words = const {}}) {
    _designs = List.unmodifiable([_blank()]);
  }

  /// 存盘的文件夹;null 时不存(测试用)。
  final Directory? dir;

  /// 词库(哪一类 → 它的词)。
  final Map<String, List<MakerWord>> words;

  late List<CharacterDesign> _designs;
  int _at = 0;
  List<_Snapshot> _undo = const [], _redo = const [];
  String? _typing;
  DateTime _typedAt = DateTime(0);
  int _revision = 0;

  /// 出过的图和提示词,按角色 id;不进撤销(图是后来才到的)。
  Map<String, List<MakerShot>> _shots = {};
  Map<String, MakerSaved> _saved = {};

  /// 打开的是哪一格;看的是设定还是搭配(都不存盘)。
  String _part = 'base';
  bool _showing = false;

  /// 提示词写成英文句子(否则写标签)。
  bool _nl = false;

  /// 用户展开或收起过的:选词栏的一项(项 id)、左边的部位清单(`list`);没动过的照默认。
  Map<String, bool> _open = const {};

  /// 用户点了「出图」、等 Agent 写提示词的图(`角色 id/哪一种`);写来就出。
  final asked = <String>{};

  /// 正在出、排着队的图:`角色 id/哪一种` → 几张。
  final _drawing = <String, int>{};

  List<CharacterDesign> get designs => _designs;
  int get index => _at;
  CharacterDesign get design => _designs[_at];
  MakerPart get part => makerPartById[_part]!;
  bool get showing => _showing;
  bool get nl => _nl;
  bool isOpen(String id, {required bool usual}) => _open[id] ?? usual;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get full => _designs.length >= makerMax;

  /// 外面(撤销、Agent、换角色)改了内容就加一:输入框靠它换成新的字。
  int get revision => _revision;

  /// 眼前这个角色出过的图,照 [makerShots] 的先后。
  List<MakerShot> get shots => shotsOf(design.id);
  List<MakerShot> shotsOf(String id) => _shots[id] ?? const [];
  MakerShot? shot(String kind) =>
      shots.where((s) => s.kind == kind).firstOrNull;
  MakerSaved? get saved => _saved[design.id];

  /// 眼前这个角色的「[kind]」还有几张没出完。
  int drawing(String kind) => _drawing['${design.id}/$kind'] ?? 0;

  static CharacterDesign _blank() =>
      CharacterDesign(id: '${DateTime.now().microsecondsSinceEpoch}');

  String nameOf(int i) =>
      _designs[i].name.isEmpty ? tr('角色 {0}', [i + 1]) : _designs[i].name;

  void openPart(String id) {
    _part = id;
    _showing = false;
    notifyListeners();
  }

  void show(bool on) {
    _showing = on;
    notifyListeners();
  }

  void setNl(bool on) {
    _nl = on;
    _changed();
  }

  void fold(Map<String, bool> open) {
    _open = Map.unmodifiable({..._open, ...open});
    _changed();
  }

  void select(int i) {
    if (i == _at) return;
    _at = i;
    _typing = null;
    _revision++;
    _changed();
  }

  /// 另起一个角色;眼前这个还空着、或满了时不加。
  void add() {
    if (design.isBlank || full) return;
    _commit([..._designs, _blank()], at: _designs.length);
    _part = 'base';
    _showing = false;
    notifyListeners();
  }

  /// 去掉第 [i] 个(能撤销);最后一个去掉后换成空白的。
  void remove(int i) {
    final rest = [..._designs]..removeAt(i);
    if (rest.isEmpty) rest.add(_blank());
    _commit(rest, at: (_at > i ? _at - 1 : _at).clamp(0, rest.length - 1));
  }

  /// 选一个词;再点一下同一个就是取消。
  void pick(String dim, MakerPick? value) =>
      _put(design.withPicks({dim: design.picks[dim] == value ? null : value}));

  /// 清空一格。
  void clearPart(MakerPart part) =>
      _put(design.withPicks({for (final d in part.dims) d.id: null}));

  void setText(String key, String value) =>
      _put(design.copyWith(texts: {...design.texts, key: value}), typing: key);

  void setDescription(String value) =>
      _put(design.copyWith(nl: value, nlOld: false), typing: 'nl');

  void _put(CharacterDesign next, {String? typing}) => _commit([
    for (final d in _designs) d.id == next.id ? next : d,
  ], typing: typing);

  void _commit(List<CharacterDesign> next, {int? at, String? typing}) {
    final now = DateTime.now();
    if (typing == null ||
        typing != _typing ||
        now.difference(_typedAt) >= _typingGap) {
      _undo = List.unmodifiable(
        [
          ..._undo,
          (designs: _designs, at: _at),
        ].skip(_undo.length + 1 > _maxUndo ? 1 : 0),
      );
    }
    _typing = typing;
    _typedAt = now;
    _redo = const [];
    _designs = List.unmodifiable(next);
    _at = at ?? _at;
    if (typing == null) _revision++;
    _changed();
  }

  void undo() => _step(from: _undo, back: true);
  void redo() => _step(from: _redo, back: false);

  void _step({required List<_Snapshot> from, required bool back}) {
    if (from.isEmpty) return;
    final now = (designs: _designs, at: _at);
    final rest = List<_Snapshot>.unmodifiable(from.take(from.length - 1));
    _undo = back ? rest : List.unmodifiable([..._undo, now]);
    _redo = back ? List.unmodifiable([..._redo, now]) : rest;
    _designs = from.last.designs;
    _at = from.last.at;
    _typing = null;
    _revision++;
    _changed();
  }

  // ── Agent ──

  /// 编号是 [id] 的角色;不给就是眼前的。已经删掉的是 null。
  CharacterDesign? designOf(String? id) =>
      id == null ? design : _designs.where((d) => d.id == id).firstOrNull;

  /// 回复里的 `<character-design>` 放进角色 [id](说话时眼前的那个,用户可能已经换到别的了)。
  /// 没有标签、那个角色已经删了返回 null;[note] 是记在回复上的话,[draw] 是现在就该出的几张图。
  ({String note, List<MakerShot> draw})? applyReply(
    String reply, [
    String? id,
  ]) {
    final found = splitToolTag(reply, characterDesignTag).queries;
    final design = designOf(id);
    if (found.isEmpty || design == null) return null;
    final r = applyDesignReply(design, found.last, words: words);
    if (r == null) {
      return (note: tr('角色设计读不了,没放上'), draw: const <MakerShot>[]);
    }
    final parts = {for (final d in r.dims) partOfDim(d)!.name};
    if (r.design != design) _put(r.design);
    for (final s in r.shots) {
      _setShot(design.id, s.kind, prompt: s.prompt);
    }
    final draw = [
      for (final s in r.shots)
        // 先问再去掉:写了提示词的不管这次出不出,都不再等。
        if (asked.remove('${design.id}/${s.kind}') || r.draw) s,
    ];
    _changed();
    return (
      note: [
        if (parts.isNotEmpty)
          tr('改了 {0} 格:{1}', [parts.length, parts.map(tr).join(tr('、'))]),
        if (r.shots.isNotEmpty)
          tr('写了提示词:{0}', [r.shots.map((s) => tr(s.kind)).join(tr('、'))]),
      ].join(' · '),
      draw: draw,
    );
  }

  void _setShot(
    String id,
    String kind, {
    String? prompt,
    List<String> images = const [],
  }) {
    final old = shotsOf(id).where((s) => s.kind == kind).firstOrNull;
    final now = (
      kind: kind,
      prompt: prompt ?? old?.prompt ?? '',
      images: List<String>.unmodifiable([...?old?.images, ...images]),
    );
    final all = {for (final s in shotsOf(id)) s.kind: s, kind: now};
    _shots = {
      ..._shots,
      id: List.unmodifiable([for (final k in makerShots) ?all[k]]),
    };
  }

  /// 「[kind]」多排了([by] 是 1)或出完了(-1)一张。
  void setDrawing(String id, String kind, int by) {
    _drawing.update('$id/$kind', (n) => n + by, ifAbsent: () => by);
    notifyListeners();
  }

  /// 「[kind]」出好了几张,贴到角色 [id] 上(它可能已经不是眼前这个)。
  void addImages(String id, String kind, List<String> images) {
    if (images.isEmpty) return;
    _setShot(id, kind, images: images);
    _changed();
  }

  /// 从设定页上拿掉一张图(文件不动)。
  void removeImage(String kind, String path) {
    _shots = {
      ..._shots,
      design.id: List.unmodifiable([
        for (final s in shots)
          s.kind != kind
              ? s
              : (
                  kind: s.kind,
                  prompt: s.prompt,
                  images: List<String>.unmodifiable(
                    s.images.where((i) => i != path),
                  ),
                ),
      ]),
    };
    _changed();
  }

  /// 眼前的角色存进了角色库的 [card]。
  void markSaved(String card) {
    _saved = {
      ..._saved,
      design.id: (
        card: card,
        images: List.unmodifiable([for (final s in shots) ...s.images]),
      ),
    };
    _changed();
  }

  /// 写给 Agent 看的:角色 [id](不给就是眼前的)搭成什么样、打开的是哪一格、提示词写成哪一种。
  String agentView([String? id]) {
    final d = designOf(id) ?? design;
    String one(MakerPick p) => p.en.isEmpty || p.en == noWord || p.en == p.zh
        ? p.zh
        : '${p.zh}(${p.en})';
    final lines = [
      for (final part in makerParts)
        if ([
              for (final dim in part.dims)
                if (d.picks[dim.id] case final p?)
                  '${dim.id} ${dim.name}=${one(p)}',
            ]
            case final set when set.isNotEmpty)
          '- ${part.name}:${set.join(';')}',
    ];
    final empty = [
      for (final part in makerParts)
        if (!part.dims.any((x) => d.picks.containsKey(x.id))) part.name,
    ];
    final texts = [
      for (final MapEntry(:key, :value) in makerTexts.entries)
        if (d.text(key).trim().isNotEmpty) '$value:${d.text(key).trim()}',
    ];
    return [
      '【眼前的角色】${lines.isEmpty ? '还什么都没选。' : '\n${lines.join('\n')}'}',
      if (empty.isNotEmpty) '还空着的格:${empty.join('、')}',
      if (texts.isNotEmpty) '【设定】\n${texts.join('\n')}',
      if (d.nl.isNotEmpty)
        '【英文描述】${d.nlOld ? '(写好以后又改过搭配,已经旧了)' : ''}\n${d.nl}',
      for (final s in shotsOf(d.id))
        if (s.prompt.isNotEmpty) '【${s.kind}现在的提示词】\n${s.prompt}',
      '【用户打开的格】${part.name}',
      '【出图提示词写成】${_nl ? '英文自然语言' : '英文标签(Tag),逗号隔开'}',
    ].join('\n\n');
  }

  // ── 存盘 ──

  Timer? _saveTimer;

  File? get _file => dir == null
      ? null
      : File('${dir!.path}${Platform.pathSeparator}maker.json');

  void _changed() {
    if (_file != null) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 600), _save);
    }
    notifyListeners();
  }

  void _save() {
    final file = _file;
    if (file == null) return;
    final kept = {for (final d in _designs) d.id};
    try {
      file.parent.createSync(recursive: true);
      File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            'designs': [for (final d in _designs) d.toJson()],
            'at': _at,
            'nl': _nl,
            'open': _open,
            'shots': {
              for (final MapEntry(:key, :value) in _shots.entries)
                if (kept.contains(key))
                  key: [
                    for (final s in value)
                      {'kind': s.kind, 'prompt': s.prompt, 'images': s.images},
                  ],
            },
            'saved': {
              for (final MapEntry(:key, :value) in _saved.entries)
                if (kept.contains(key))
                  key: {'card': value.card, 'images': value.images},
            },
          }),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException catch (e) {
      debugPrint(tr('角色设计没存上:{0}', [e.message]));
    }
  }

  Future<void> load() async {
    final file = _file;
    if (file == null || !file.existsSync()) return;
    try {
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final designs = [
        for (final d in j['designs'] as List)
          CharacterDesign.fromJson(d as Map<String, dynamic>),
      ];
      List<String> paths(Object? v) =>
          List.unmodifiable([for (final p in v as List? ?? const []) '$p']);
      final shots = {
        for (final MapEntry(:key, :value)
            in (j['shots'] as Map<String, dynamic>? ?? const {}).entries)
          key: List<MakerShot>.unmodifiable([
            for (final s in value as List)
              if (makerShots.contains((s as Map)['kind']))
                (
                  kind: '${s['kind']}',
                  prompt: '${s['prompt'] ?? ''}',
                  images: paths(s['images']),
                ),
          ]),
      };
      final saved = {
        for (final MapEntry(:key, :value)
            in (j['saved'] as Map<String, dynamic>? ?? const {}).entries)
          key: (
            card: '${(value as Map)['card']}',
            images: paths(value['images']),
          ),
      };
      if (designs.isNotEmpty) _designs = List.unmodifiable(designs);
      _at = (j['at'] is int ? j['at'] as int : 0).clamp(0, _designs.length - 1);
      _nl = j['nl'] == true;
      _open = Map.unmodifiable({
        for (final MapEntry(:key, :value)
            in (j['open'] as Map? ?? const {}).entries)
          '$key': value == true,
      });
      _shots = shots;
      _saved = saved;
    } on Object {
      // 读不了就从空白开始;文件先改名留底,不让下一次保存把它盖掉。
      try {
        file.renameSync(
          '${file.path}.bad-${DateTime.now().millisecondsSinceEpoch}',
        );
      } on FileSystemException {
        // 留底失败也不拦着程序启动。
      }
    }
  }

  /// 关窗时不等计时器,马上存。
  void flush() {
    _saveTimer?.cancel();
    _save();
  }

  @override
  void dispose() {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _save();
    }
    super.dispose();
  }
}

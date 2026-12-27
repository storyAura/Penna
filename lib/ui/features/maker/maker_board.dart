import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/chat_peek.dart';
import '../../../core/harness/maker/character_design.dart';
import '../../../core/harness/maker/maker_parts.dart';
import '../../../l10n/l10n.dart';
import 'maker_doll_paint.dart';
import 'maker_where.dart';

/// 撤销最多记几步;最多同时搭几个角色。
const _maxUndo = 100, makerMax = 20;

/// 自己放的参考图最多几张(加上小人那张,正好是一条消息能带的)。
const makerRefs = maxAttachments - 1;

/// 打字时连着改同一样东西,这么久之内算同一步撤销。
const _typingGap = Duration(seconds: 1);

typedef _Snapshot = ({List<CharacterDesign> designs, int at});

/// 一个角色存进角色库以后:那张卡的 id、已经带过去的图、卡里小人的样子是哪个文件。
typedef MakerSaved = ({String card, List<String> images, String doll});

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

  /// 写英文描述时给 Agent 看的参考图,按角色 id;也不进撤销。
  Map<String, List<Attachment>> _refs = {};

  /// 打开的是哪一格;看的是设定还是搭配(都不存盘)。
  String _part = 'base';
  bool _showing = false;

  /// 正在挑、正在挪的那一件(`hat.kind#2`);没点过是 null。
  String? _item;

  /// 提示词写成英文句子(否则写标签)。
  bool _nl = false;

  /// 用户展开或收起过的:选词栏的一项(项 id)、左边的部位清单(`list`);没动过的照默认。
  Map<String, bool> _open = const {};

  /// 用户点了「出图」、等 Agent 写提示词的图(`角色 id/哪一种`);写来就出。
  final asked = <String>{};

  /// 随 Penna 带的案例角色加过了(2026-12-27 用户要求内置「绿芒」);去掉了不再加回来。
  bool _exampleSeen = false;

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

  /// 设定页眼前看的是哪一种图;没点过的先看有图的那种。
  String get shotKind =>
      _shotKind ??
      shots.where((s) => s.images.isNotEmpty).firstOrNull?.kind ??
      makerShots.first;
  String? _shotKind;

  void openShot(String kind) {
    _shotKind = kind;
    notifyListeners();
  }

  List<Attachment> get refs => _refs[design.id] ?? const [];

  /// 写英文描述时带不带小人现在的样子;模型看不了图时用户会关掉。
  bool get sendFigure => isOpen('figure', usual: true);

  /// 选中的那一件;还没戴上的不算。
  String? get item => design.picks.containsKey(_item) ? _item : null;

  /// 能戴好几件的 [dim] 里正在挑哪一件:选中的,或点了「再加一个」还空着的;没点过是第一件。
  String itemOf(String dim) {
    final worn = wornOf(design.picks, dim);
    return [...worn, _next(dim)].contains(_item)
        ? _item!
        : worn.firstOrNull ?? dim;
  }

  /// 选词栏里的 [dim] 这一项写到哪个键上:颜色跟着正在挑的那一件。
  String keyOf(String dim) {
    final kind = dim.replaceFirst('.color', '.kind');
    if (!makerMany.contains(kind)) return dim;
    return kind == dim ? itemOf(kind) : colorKey(itemOf(kind))!;
  }

  String _next(String dim) {
    final n = wornOf(design.picks, dim).length + 1;
    return n == 1 ? dim : '$dim#$n';
  }

  /// 眼前这个角色的「[kind]」还有几张没出完。
  int drawing(String kind) => _drawing['${design.id}/$kind'] ?? 0;

  /// 编号照时间排,同一瞬间建的两个也不一样。
  static CharacterDesign _blank() =>
      CharacterDesign(id: '${_lastId = math.max(_lastId + 1, _now)}');
  static int _lastId = 0;
  static int get _now => DateTime.now().microsecondsSinceEpoch;

  String nameOf(int i) =>
      _designs[i].name.isEmpty ? tr('角色 {0}', [i + 1]) : _designs[i].name;

  /// 打开一格;[item] 是点中的那一件,它那一项收着就展开。
  void openPart(String id, {String? item}) {
    _part = id;
    _showing = false;
    _item = item;
    if (item == null) return notifyListeners();
    fold({baseDim(item): true});
  }

  /// 换一件来改。
  void editItem(String item) {
    _item = item;
    notifyListeners();
  }

  /// 「再加一个」:接下来选的词算新的一件。
  void addItem(String dim) => editItem(_next(dim));

  void removeItem(String item) =>
      _put(design.withPicks({item: null, ?colorKey(item): null}));

  /// 挪一件([fit] 是 null 就放回原处);拖着不放算一步撤销。
  void moveItem(String item, MakerFit? fit) =>
      _put(design.withFit(item, fit), typing: 'fit $item');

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
    _item = null;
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
  void pick(String dim, MakerPick? value) {
    final key = keyOf(dim);
    if (makerMany.contains(dim)) _item = key;
    _put(design.withPicks({key: design.picks[key] == value ? null : value}));
  }

  /// 眼睛的 [dim](`eyes.color`、`eyes.pupil`)换成 [to]:[right] 是画面右边那只、左边那只,
  /// null 是两只一起。改一只时另一只留着原来的样子;改完两只一样就不再分开记。
  void pickEye(String dim, bool? right, List<MakerPick> to) {
    final picks = design.picks, other = makerEyes[dim]!;
    final left = right == true ? eyeOf(picks, dim, right: false) : to;
    var own = right == false ? eyeOf(picks, dim, right: true) : to;
    // 右边的空着就算和左边一样:要「这只什么都没有」得明说。
    if (own.isEmpty && left.isNotEmpty && makerMix.contains(dim)) {
      own = const [(zh: '普通', en: noWord, hex: '')];
    }
    Map<String, MakerPick?> row(String dim, List<MakerPick> list) => {
      for (var i = 0; i < makerMost; i++)
        i == 0 ? dim : '$dim#${i + 1}': list.elementAtOrNull(i),
    };
    _put(
      design.withPicks({
        ...row(dim, left),
        ...row(other, listEquals(left, own) ? const [] : own),
      }),
    );
  }

  /// 清空一格。
  void clearPart(MakerPart part) => _put(
    design.withPicks({
      for (final key in design.picks.keys)
        if (partOfDim(key) == part) key: null,
    }),
  );

  void addRef(Attachment image) => _setRefs([...refs, image]);
  void removeRef(int i) => _setRefs([...refs]..removeAt(i));

  void _setRefs(List<Attachment> images) {
    _refs = {..._refs, design.id: List.unmodifiable(images)};
    _changed();
  }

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

  List<String> _fixed(CharacterDesign d, {bool bust = false}) =>
      fixedLook(d, DollImages.shared.loaded, bust: bust);

  /// 提词器里的字直接出图时,也带上头发多长、小件戴在哪。
  String fixed(String text) => withFixed(text, _fixed(design));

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
    // Agent 照的是改之前的那几句。
    String fix(String text, {bool bust = false}) =>
        withFixed(text, _fixed(r.design, bust: bust), _fixed(design));
    final next = r.design.nl == design.nl
        ? r.design
        : r.design.copyWith(nl: fix(r.design.nl));
    if (next != design) _put(next);
    final shots = [
      for (final s in r.shots)
        (
          kind: s.kind,
          idea: s.idea,
          prompt: fix(s.prompt, bust: s.kind == '半身立绘'),
          images: s.images,
        ),
    ];
    for (final s in shots) {
      _setShot(design.id, s.kind, idea: s.idea, prompt: s.prompt);
    }
    final draw = [
      for (final s in shots)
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
    String? idea,
    String? prompt,
    List<String> images = const [],
  }) {
    final old = shotsOf(id).where((s) => s.kind == kind).firstOrNull;
    final now = (
      kind: kind,
      // 提示词重写了,旧的那句就对不上了。
      idea: idea ?? old?.idea ?? '',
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
                  idea: s.idea,
                  prompt: s.prompt,
                  images: List<String>.unmodifiable(
                    s.images.where((i) => i != path),
                  ),
                ),
      ]),
    };
    _changed();
  }

  /// 眼前的角色存进了角色库的 [card],小人的样子存成了 [doll]。
  void markSaved(String card, String doll) {
    _saved = {
      ..._saved,
      design.id: (
        card: card,
        images: List.unmodifiable([for (final s in shots) ...s.images]),
        doll: doll,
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
                for (final MapEntry(:key, value: p) in d.picks.entries)
                  if (baseDim(key) == dim.id)
                    '$key ${dim.name}=${one(p)}${_place(d.fits[key])}',
            ]
            case final set when set.isNotEmpty)
          '- ${part.name}:${set.join(';')}',
    ];
    final empty = [
      for (final part in makerParts)
        if (!d.picks.keys.any((k) => partOfDim(k) == part)) part.name,
    ];
    final texts = [
      for (final MapEntry(:key, :value) in makerTexts.entries)
        if (d.text(key).trim().isNotEmpty) '$value:${d.text(key).trim()}',
    ];
    return [
      '【眼前的角色】${lines.isEmpty ? '还什么都没选。' : '\n${lines.join('\n')}'}',
      if (empty.isNotEmpty) '还空着的格:${empty.join('、')}',
      if (texts.isNotEmpty) '【设定】\n${texts.join('\n')}',
      if (_fixed(d) case final fixed when fixed.isNotEmpty)
        '【写死的几句】\n${fixed.join('\n')}',
      if (d.nl.isNotEmpty)
        '【英文描述】${d.nlOld ? '(写好以后又改过搭配,已经旧了)' : ''}\n${d.nl}',
      for (final s in shotsOf(d.id))
        if (s.prompt.isNotEmpty) '【${s.kind}现在的提示词】\n${s.prompt}',
      '【用户打开的格】${part.name}',
      '【出图提示词写成】${_nl ? '英文自然语言' : '英文标签(Tag),逗号隔开'}',
    ].join('\n\n');
  }

  /// 挪过的一件在哪,写成给 Agent 看的一句。
  static String _place(MakerFit? f) {
    if (f == null) return '';
    String n(double v) => v.abs().toStringAsFixed(v.abs() < 3 ? 1 : 0);
    final how = [
      if (f.flip) '换到身子另一边',
      if (f.x.abs() >= 0.5) '往画面${f.x > 0 ? '右' : '左'} ${n(f.x)} 格',
      if (f.y.abs() >= 0.5) '往${f.y > 0 ? '下' : '上'} ${n(f.y)} 格',
      if ((f.size - 1).abs() >= 0.05) '大小 ${n(f.size)} 倍',
      if (f.turn.abs() >= 3) '${f.turn > 0 ? '顺' : '逆'}时针转 ${n(f.turn)} 度',
    ];
    return how.isEmpty ? '' : '(挪过:${how.join('、')})';
  }

  // ── 存盘 ──

  Timer? _saveTimer;

  /// 参考图复制一份放在「文档\Penna\maker_refs\」。
  late final _files = dir == null
      ? null
      : AttachmentFiles(
          Directory('${dir!.path}${Platform.pathSeparator}maker_refs'),
        );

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
            if (_exampleSeen) 'example': true,
            'open': _open,
            'shots': {
              for (final MapEntry(:key, :value) in _shots.entries)
                if (kept.contains(key))
                  key: [
                    for (final s in value)
                      {
                        'kind': s.kind,
                        'idea': s.idea,
                        'prompt': s.prompt,
                        'images': s.images,
                      },
                  ],
            },
            'refs': {
              for (final MapEntry(:key, :value) in _refs.entries)
                if (kept.contains(key) && value.isNotEmpty)
                  key: [for (final a in value) _files!.put(a)],
            },
            'saved': {
              for (final MapEntry(:key, :value) in _saved.entries)
                if (kept.contains(key))
                  key: {
                    'card': value.card,
                    'images': value.images,
                    'doll': value.doll,
                  },
            },
          }),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException catch (e) {
      debugPrint(tr('角色设计没存上:{0}', [e.message]));
    }
  }

  /// 读回上次的;[example] 是随 Penna 带的案例角色,第一次给了就加进来。
  Future<void> load({CharacterDesign? example}) async {
    await _read();
    if (example == null || _exampleSeen) return;
    _exampleSeen = true;
    if (_designs.every((d) => d.isBlank)) {
      _designs = List.unmodifiable([example]);
      _at = 0;
    } else if (!full && _designs.every((d) => d.name != example.name)) {
      _designs = List.unmodifiable([..._designs, example]);
    }
  }

  Future<void> _read() async {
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
                  idea: '${s['idea'] ?? ''}',
                  prompt: '${s['prompt'] ?? ''}',
                  images: paths(s['images']),
                ),
          ]),
      };
      final refs = {
        for (final MapEntry(:key, :value)
            in (j['refs'] as Map<String, dynamic>? ?? const {}).entries)
          key: List<Attachment>.unmodifiable([
            for (final a in value as List) ?_files!.get(a),
          ]),
      };
      final saved = {
        for (final MapEntry(:key, :value)
            in (j['saved'] as Map<String, dynamic>? ?? const {}).entries)
          key: (
            card: '${(value as Map)['card']}',
            images: paths(value['images']),
            doll: '${value['doll'] ?? ''}',
          ),
      };
      if (designs.isNotEmpty) _designs = List.unmodifiable(designs);
      _at = (j['at'] is int ? j['at'] as int : 0).clamp(0, _designs.length - 1);
      _nl = j['nl'] == true;
      _exampleSeen = j['example'] == true;
      _open = Map.unmodifiable({
        for (final MapEntry(:key, :value)
            in (j['open'] as Map? ?? const {}).entries)
          '$key': value == true,
      });
      _shots = shots;
      _refs = refs;
      _files!.sweep();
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

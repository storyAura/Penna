import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../l10n/l10n.dart';
import 'character_json.dart';
import 'store_images.dart';

export 'character_json.dart';

/// 角色库里用户自己存的一个角色:名字、作品([ip])、特征([prompt],长相)、默认穿着([clothing])、
/// 另几套服装([outfits]),和一张图([image] 是文件路径,没有就是空串)。
/// [alias] 是别的叫法(逗号隔开),[intro] 是简介,[persona] 是原创角色的设定,
/// [sheets] 是封面以外的几张设定图(正面、背面、表情……)。
typedef CharacterCard = ({
  String id,
  String name,
  String ip,
  String alias,
  String intro,
  String prompt,
  String clothing,
  String clothingName,
  List<CharacterOutfit> outfits,
  String custom,
  String tag,
  CharacterPersona persona,
  String image,
  List<String> sheets,
  DateTime time,
});

/// [c] 去掉编号、图、时间,只剩内容(导出用)。
CharacterEntry entryOf(CharacterCard c) => (
  name: c.name,
  ip: c.ip,
  alias: c.alias,
  intro: c.intro,
  prompt: c.prompt,
  clothing: c.clothing,
  clothingName: c.clothingName,
  outfits: c.outfits,
  custom: c.custom,
  tag: c.tag,
  persona: c.persona,
);

/// 出图用的整条:性别、年龄、特征接上默认穿着(拆成部件的接回一整套)。
String fullPromptOf(CharacterCard c) => joinPhrases([
  looksOf(c.persona.gender, c.persona.age, c.prompt),
  flatOutfit(c.clothing),
]);

/// 一张要存进角色库的图:内容和扩展名(不带点)。
typedef CharacterImage = ({List<int> bytes, String ext});

/// 窗口里排着的一张设定图:已经存着的([fresh] 是 null,[path] 是它的文件),
/// 或新加的([fresh] 是要存的内容,[path] 只拿来预览)。
typedef CharacterShot = ({String path, CharacterImage? fresh});

/// [c] 的封面和设定图,封面在前。
List<String> shotsOf(CharacterCard c) => [
  if (c.image.isNotEmpty) c.image,
  ...c.sheets,
];

/// 随 Penna 带的角色「故事」的编号。
const storyExample = 'example-story';

/// 明说是角色「故事」:加了引号、花括号,或点明是角色。
final _namesStory = RegExp(
  r'[「『“"{]\s*(?:故事|story)\s*[」』”"}]|角色[:：]\s*(?:故事|story)|(?:故事|story)\s*(?:这个|这位)角色',
  caseSensitive: false,
);

/// 图片的大小上限(字节)。找立绘存原图,超过 15 MB 时用户还能选不压缩,所以放宽些。
const maxCharacterImageBytes = 64 * 1024 * 1024;

/// 角色库里用户自己的那部分:存在「文档\Penna\characters.json」,图片在旁边的 characters 文件夹里。
/// 和档案库是两回事:档案库存的是整条成稿,这里存的是能反复拿来用的角色。
class CharacterStore extends ChangeNotifier {
  /// [dir] 是「文档\Penna」;为 null 时只在内存里、图片不存(测试用)。
  CharacterStore([this.dir]);

  final Directory? dir;
  late final _images = dir == null ? null : StoreImages(dir!, 'characters');

  List<CharacterCard> _cards = const [];

  /// 显示的顺序(新加的在前,拖过的照拖完的)。
  List<CharacterCard> get cards => _cards;

  /// 现在的存档,条目是标准 JSON(`characterToJson`)加上 id、image、time。
  File? get _file => _fileOf('my_characters.json');

  /// 旧版本的存档(名字 + prompt + outfits)。新存档还没有时从它搬过来;它本身不动,
  /// 正式版和测试版共用一个数据文件夹,旧版本还在读它。
  File? get _legacyFile => _fileOf('characters.json');

  /// 收藏另存一个文件:「我的」那份还是原来的列表格式,旧版本也读得了。
  File? get _favFile => _fileOf('character_favorites.json');

  File? _fileOf(String name) =>
      dir == null ? null : File('${dir!.path}${Platform.pathSeparator}$name');

  List<String> _favSeries = const [];
  List<String> _favCharacters = const [];

  /// 收藏的内置系列、内置角色(都按名字记),新收藏的在前。
  List<String> get favoriteSeries => _favSeries;
  List<String> get favoriteCharacters => _favCharacters;

  bool isFavoriteSeries(String name) => _favSeries.contains(name);
  bool isFavoriteCharacter(String name) => _favCharacters.contains(name);

  /// 收藏或取消收藏一个系列。
  bool toggleSeries(String name) =>
      _setFavorites(_toggled(_favSeries, name), _favCharacters);

  /// 收藏或取消收藏一个内置角色。
  bool toggleCharacter(String name) =>
      _setFavorites(_favSeries, _toggled(_favCharacters, name));

  static List<String> _toggled(List<String> list, String name) =>
      List.unmodifiable(
        list.contains(name) ? list.where((n) => n != name) : [name, ...list],
      );

  bool _setFavorites(List<String> series, List<String> characters) {
    final favorites = {
      'series': series,
      'characters': characters,
      if (_examplesSeen) 'examples': true,
    };
    if (!_write(_favFile, favorites, tr('收藏没存上:{0}'))) return false;
    _favSeries = series;
    _favCharacters = characters;
    notifyListeners();
    return true;
  }

  /// 随 Penna 带的案例加过了(记在收藏那个文件里)。
  bool get examplesSeen => _examplesSeen;
  bool _examplesSeen = false;

  /// 加进随 Penna 带的案例,接在用户自己的后面;同名的已经有了就跳过。只加这一次。
  void addExamples(
    Iterable<({String id, CharacterEntry entry, CharacterImage? image})> all,
  ) {
    if (_examplesSeen) return;
    final now = DateTime.now(), had = {for (final c in _cards) _key(c.name)};
    final added = <CharacterCard>[];
    for (final (:id, :entry, :image) in all) {
      if (had.contains(_key(entry.name))) continue;
      final images = _images;
      final path = image == null || images == null
          ? ''
          : _saveImage(images, image, now);
      // 图没存上:下次启动再加。
      if (path == null) return;
      added.add((
        id: id,
        name: entry.name,
        ip: entry.ip,
        alias: entry.alias,
        intro: entry.intro,
        prompt: entry.prompt,
        clothing: entry.clothing,
        clothingName: entry.clothingName,
        outfits: _cleanOutfits(entry.outfits),
        custom: entry.custom,
        tag: entry.tag,
        persona: entry.persona,
        image: path,
        sheets: const [],
        time: now,
      ));
    }
    if (added.isNotEmpty && !_set([..._cards, ...added])) return;
    _examplesSeen = true;
    _setFavorites(_favSeries, _favCharacters);
  }

  String _key(String name) => name.trim().toLowerCase();

  /// 按名字或别名找:名字里有 [query],或 [query] 里提到了名字。不分大小写。
  List<CharacterCard> find(String query) {
    final q = _key(query);
    if (q.isEmpty) return const [];
    bool hit(String n) => n.isNotEmpty && (n.contains(q) || q.contains(n));
    return [
      for (final c in _cards)
        if (hit(_key(c.name)) || aliasesOf(c).map(_key).any(hit)) c,
    ];
  }

  /// 一句话里提到的角色。「通用」不是人;随 Penna 带的「故事」是平常说话也会用的词,
  /// 明说是这个角色时才算(「写个故事」不算)。
  List<CharacterCard> mentionedIn(String text) => [
    for (final c in find(text))
      if (c.name != sharedCard &&
          (c.id != storyExample || _namesStory.hasMatch(text)))
        c,
  ];

  /// 名字或别名就是 [name]、又有图的那个;括号里的不算(「维尔汀(司辰)」就是「维尔汀」)。
  CharacterCard? pictured(String name) {
    String bare(String n) => _key(n.split(RegExp('[((]')).first);
    final q = bare(name);
    if (q.isEmpty) return null;
    return _cards
        .where(
          (c) =>
              c.image.isNotEmpty &&
              [c.name, ...aliasesOf(c)].any((n) => bare(n) == q),
        )
        .firstOrNull;
  }

  /// [c] 的几个别名(中英文逗号、顿号都算分隔)。
  static List<String> aliasesOf(CharacterCard c) => [
    for (final a in c.alias.split(RegExp('[,，、]')))
      if (a.trim().isNotEmpty) a.trim(),
  ];

  /// 存一个角色。给了 [id] 就是改那一个;没给时同名的算同一个(换掉特征),否则新增。
  /// [image]、[ip]、[alias]、[intro]、[clothing]、[outfits]、[custom]、[tag]、[persona] 不给就留着原来的。
  /// [image] 只换封面;[shots] 给了就是全部的图换成这几张,第一张当封面。
  /// 名字或特征为空([sharedCard] 不用写特征)、或图片和索引无法存下时返回 null。
  CharacterCard? put({
    String? id,
    required String name,
    required String prompt,
    String? ip,
    String? alias,
    String? intro,
    String? clothing,
    String? clothingName,
    List<CharacterOutfit>? outfits,
    String? custom,
    String? tag,
    CharacterPersona? persona,
    CharacterImage? image,
    List<CharacterShot>? shots,
    DateTime? now,
  }) {
    if (name.trim().isEmpty) return null;
    if (prompt.trim().isEmpty && name.trim() != sharedCard) return null;
    final time = now ?? DateTime.now();
    final old = _cards
        .where((c) => id == null ? _key(c.name) == _key(name) : c.id == id)
        .firstOrNull;
    // 一次导入好几个时可能落在同一微秒里:编号撞了就往后挪。
    var stamp = time.microsecondsSinceEpoch;
    while (old == null && _cards.any((c) => c.id == '$stamp')) {
      stamp++;
    }
    final cardId = old?.id ?? '$stamp';
    final previous = old == null ? const <String>[] : shotsOf(old);
    final images = _images;
    final written = <String>[];
    String? keep(CharacterImage? fresh, String path) {
      if (fresh == null || images == null) return path;
      final saved = _saveImage(images, fresh, time);
      if (saved != null) written.add(saved);
      return saved;
    }

    var nextImage = old?.image ?? '';
    var nextSheets = old?.sheets ?? const <String>[];
    if (shots != null) {
      final paths = <String>[];
      for (final s in shots) {
        final path = keep(s.fresh, s.path);
        if (path == null) {
          for (final w in written) {
            images?.remove(w);
          }
          return null;
        }
        if (path.isNotEmpty) paths.add(path);
      }
      nextImage = paths.firstOrNull ?? '';
      nextSheets = List.unmodifiable(paths.skip(1));
    } else if (image != null) {
      final path = keep(image, nextImage);
      if (path == null) return null;
      nextImage = path;
    }
    final card = (
      id: cardId,
      name: name.trim(),
      ip: (ip ?? old?.ip ?? '').trim(),
      alias: (alias ?? old?.alias ?? '').trim(),
      intro: (intro ?? old?.intro ?? '').trim(),
      prompt: prompt.trim(),
      clothing: (clothing ?? old?.clothing ?? '').trim(),
      clothingName: (clothingName ?? old?.clothingName ?? '').trim(),
      outfits: outfits == null
          ? old?.outfits ?? const <CharacterOutfit>[]
          : _cleanOutfits(outfits),
      custom: (custom ?? old?.custom ?? '').trim(),
      tag: (tag ?? old?.tag ?? '').trim(),
      persona: persona == null
          ? old?.persona ?? noPersona
          : _cleanPersona(persona),
      image: nextImage,
      sheets: nextSheets,
      time: time,
    );
    // 改的留在原位(用户可能拖着排过顺序),新加的放最前。
    final saved = _set(
      old == null
          ? [card, ..._cards]
          : [for (final c in _cards) c.id == cardId ? card : c],
    );
    if (saved) {
      final now = shotsOf(card);
      previous.where((p) => !now.contains(p)).forEach(_retireImage);
    } else {
      for (final w in written) {
        images?.remove(w);
      }
    }
    return saved ? card : null;
  }

  /// 导入一批角色(导入的文件、Agent 写的 JSON):同名的改那一个,图和位置留着;
  /// 空着的项不盖掉原来的。返回存上的名字。[shots] 不空时图也换成这几张(搬家包一次导一个)。
  List<String> importAll(
    Iterable<CharacterEntry> entries, {
    List<CharacterShot> shots = const [],
  }) {
    String? given(String s) => s.isEmpty ? null : s;
    return [
      for (final e in entries)
        if (put(
              name: e.name,
              prompt: e.prompt,
              ip: given(e.ip),
              alias: given(e.alias),
              intro: given(e.intro),
              clothing: given(e.clothing),
              clothingName: given(e.clothingName),
              outfits: e.outfits.isEmpty ? null : e.outfits,
              custom: given(e.custom),
              tag: given(e.tag),
              persona: _mergedPersona(e),
              shots: shots.isEmpty ? null : shots,
            )
            case final card?)
          card.name,
    ];
  }

  /// 导入的 [e] 只写了性别、没写性格时,原来的性格留着。
  CharacterPersona? _mergedPersona(CharacterEntry e) {
    final p = e.persona;
    if (p == noPersona) return null;
    final old =
        _cards
            .where((c) => _key(c.name) == _key(e.name))
            .firstOrNull
            ?.persona ??
        noPersona;
    String pick(String now, String was) => now.isEmpty ? was : now;
    return (
      gender: pick(p.gender, old.gender),
      age: pick(p.age, old.age),
      original: p.original || old.original,
      personality: pick(p.personality, old.personality),
      catchphrase: pick(p.catchphrase, old.catchphrase),
      palette: pick(p.palette, old.palette),
    );
  }

  /// 导出「我的」全部角色:标准 JSON 数组(不带图)。
  String exportJson() => exportCharacters(_cards.map(entryOf));

  static CharacterPersona _cleanPersona(CharacterPersona p) => (
    gender: p.gender.trim(),
    age: p.age.trim(),
    original: p.original,
    personality: p.personality.trim(),
    catchphrase: p.catchphrase.trim(),
    palette: p.palette.trim(),
  );

  /// 去掉名字和提示词都没写的服装,其余去掉首尾空白。
  static List<CharacterOutfit> _cleanOutfits(List<CharacterOutfit> outfits) =>
      List.unmodifiable([
        for (final o in outfits)
          if (o.name.trim().isNotEmpty || o.prompt.trim().isNotEmpty)
            (name: o.name.trim(), prompt: o.prompt.trim()),
      ]);

  /// 把 [id] 挪到 [before] 前面(拖着换顺序)。
  bool move(String id, String before) {
    if (id == before) return true;
    final moving = _cards.where((c) => c.id == id).firstOrNull;
    if (moving == null) return false;
    final rest = _cards.where((c) => c.id != id).toList();
    final at = rest.indexWhere((c) => c.id == before);
    if (at < 0) return false;
    return _set([...rest.take(at), moving, ...rest.skip(at)]);
  }

  /// 只去掉图,别的不动。没有图或没存上时返回 false。
  bool removeImage(String id) {
    final old = _cards.where((c) => c.id == id).firstOrNull;
    if (old == null || old.image.isEmpty) return false;
    final card = (
      id: old.id,
      name: old.name,
      ip: old.ip,
      alias: old.alias,
      intro: old.intro,
      prompt: old.prompt,
      clothing: old.clothing,
      clothingName: old.clothingName,
      outfits: old.outfits,
      custom: old.custom,
      tag: old.tag,
      persona: old.persona,
      image: '',
      sheets: old.sheets,
      time: old.time,
    );
    if (!_set([for (final c in _cards) c.id == id ? card : c])) return false;
    _retireImage(old.image);
    return true;
  }

  bool remove(String id) {
    final previous = _cards;
    if (!_set(previous.where((c) => c.id != id))) return false;
    for (final c in previous.where((c) => c.id == id)) {
      shotsOf(c).forEach(_retireImage);
    }
    return true;
  }

  String? _saveImage(StoreImages images, CharacterImage image, DateTime time) {
    final ext = image.ext.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    if (ext.isEmpty ||
        image.bytes.isEmpty ||
        image.bytes.length > maxCharacterImageBytes) {
      return null;
    }
    try {
      return images.write(image.bytes, ext, time).path;
    } on FileSystemException catch (e) {
      debugPrint(tr('角色的图没存上:{0}', [e.message]));
      return null;
    }
  }

  void _retireImage(String path) {
    if (path.isEmpty || _cards.any((c) => shotsOf(c).contains(path))) return;
    final legacy = _legacyFile;
    // 迁移旧角色只复制索引;旧版本还会用同一张图。
    try {
      if (legacy != null && legacy.existsSync()) {
        final rows = jsonDecode(legacy.readAsStringSync());
        if (rows is! List ||
            rows.whereType<Map>().any((r) => r['image'] == path)) {
          return;
        }
      }
    } on FileSystemException {
      return;
    } on FormatException {
      return;
    }
    _images?.remove(path);
  }

  bool _set(Iterable<CharacterCard> next) {
    final cards = List<CharacterCard>.unmodifiable(next);
    if (!_save(cards)) return false;
    _cards = cards;
    notifyListeners();
    return true;
  }

  // ponytail: 每次改动都把整个文件重写一遍;存到几千个嫌慢时再改。
  bool _save(List<CharacterCard> cards) => _write(_file, [
    for (final c in cards)
      {
        'id': c.id,
        ...characterToJson(entryOf(c)),
        'image': c.image,
        if (c.sheets.isNotEmpty) 'sheets': c.sheets,
        'time': c.time.toIso8601String(),
      },
  ], tr('角色库没存上:{0}'));

  /// 把 [json] 写进 [file];[failed] 是写不了时记进日志的话({0} 是原因)。
  bool _write(File? file, Object json, String failed) {
    if (file == null) return true;
    try {
      file.parent.createSync(recursive: true);
      // 先写临时文件再改名:写到一半断电也不会留下半个文件。
      File('${file.path}.tmp')
        ..writeAsStringSync(jsonEncode(json), flush: true)
        ..renameSync(file.path);
      return true;
    } on FileSystemException catch (e) {
      debugPrint(failed.replaceAll('{0}', e.message));
      return false;
    }
  }

  Future<void> load() async {
    final legacy = _legacyFile;
    if (_file?.existsSync() == false && legacy != null && legacy.existsSync()) {
      // 第一次用新版本:把旧格式搬成新格式另存,旧文件留给旧版本。
      await _read(legacy, (json) => _cards = _fromLegacy(json));
      if (_cards.isNotEmpty) _save(_cards);
    } else {
      await _read(_file, (json) {
        _cards = List.unmodifiable([
          for (final c in (json as List).cast<Map<String, dynamic>>())
            if (characterFromJson(c) case final e?)
              (
                id: c['id'] as String,
                name: e.name,
                ip: e.ip,
                alias: e.alias,
                intro: e.intro,
                prompt: e.prompt,
                clothing: e.clothing,
                clothingName: e.clothingName,
                outfits: e.outfits,
                custom: e.custom,
                tag: e.tag,
                persona: e.persona,
                image: c['image'] as String? ?? '',
                sheets: List<String>.unmodifiable(
                  (c['sheets'] as List? ?? const []).whereType<String>(),
                ),
                time: DateTime.parse(c['time'] as String),
              ),
        ]);
      });
    }
    await _read(_favFile, (json) {
      final map = json as Map<String, dynamic>;
      List<String> names(String key) =>
          List.unmodifiable((map[key] as List? ?? const []).cast<String>());
      _favSeries = names('series');
      _favCharacters = names('characters');
      _examplesSeen = map['examples'] == true;
    });
    notifyListeners();
  }

  /// 旧格式:整条 prompt 当特征(里面可能带着穿着,分不开就不分),outfits 当另几套服装。
  static List<CharacterCard> _fromLegacy(Object? json) => List.unmodifiable([
    for (final c in (json as List).cast<Map<String, dynamic>>())
      (
        id: c['id'] as String,
        name: c['name'] as String,
        ip: '',
        alias: c['alias'] as String? ?? '',
        intro: c['intro'] as String? ?? '',
        prompt: c['prompt'] as String,
        clothing: '',
        clothingName: '',
        outfits: List<CharacterOutfit>.unmodifiable([
          for (final o
              in (c['outfits'] as List? ?? const [])
                  .cast<Map<String, dynamic>>())
            (name: o['name'] as String, prompt: o['prompt'] as String),
        ]),
        custom: '',
        tag: '',
        persona: noPersona,
        image: c['image'] as String? ?? '',
        sheets: const <String>[],
        time: DateTime.parse(c['time'] as String),
      ),
  ]);

  /// 读 [file] 交给 [use];读不了的文件留个底,不让下一次保存把它盖掉。
  Future<void> _read(File? file, void Function(Object? json) use) async {
    if (file == null || !file.existsSync()) return;
    try {
      use(jsonDecode(await file.readAsString()));
    } on Object {
      // 读不了的文件留个底再重新开始,不让下一次保存把它盖掉。
      try {
        file.renameSync(
          '${file.path}.bad-${DateTime.now().millisecondsSinceEpoch}',
        );
      } on FileSystemException {
        // 留底失败也不拦着程序启动。
      }
    }
  }
}

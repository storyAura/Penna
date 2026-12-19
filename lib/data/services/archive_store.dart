import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../l10n/l10n.dart';
import 'store_images.dart';

/// 档案库里的一条:用户主动存下来的一份成稿([kind] 是 [archivePrompt]),
/// 或区域控制工作台上的一份布局([kind] 是 [archiveLayout],[text] 是 `Layout.toJson` 的 JSON)。
/// [image] 是用户上传的预览图(WebP 文件的路径),没有就是空串。
typedef ArchiveEntry = ({
  String id,
  DateTime time,
  String category,
  String title,
  String text,
  String kind,
  String image,
});

/// 档案库的分区:成稿、区域控制的布局、漫画分镜(一整部作品,`MangaProject.toJson` 的 JSON)、
/// 故事(漫画「故事」里存的,同一种 JSON,只有设定、角色和故事)。
const archivePrompt = 'prompt',
    archiveLayout = 'layout',
    archiveManga = 'manga',
    archiveStory = 'story';

/// 没填分类时归到这里。
const uncategorized = '未分类';

/// 档案库:用户点「保存」存下来的成稿,带时间和分类。存在「文档\Penna\archive.json」,
/// 预览图在旁边的 archive 文件夹里。顺序就是显示的顺序:新存的在最前,用户能拖着换。
class ArchiveStore extends ChangeNotifier {
  /// [file] 为 null 时只在内存里(测试用)。
  ArchiveStore([this.file]);

  final File? file;
  late final _images = file == null
      ? null
      : StoreImages(file!.parent, 'archive');

  List<ArchiveEntry> _entries = const [];

  /// 显示的顺序(新存的在前,拖过的照拖完的)。
  List<ArchiveEntry> get entries => _entries;

  /// [kind] 这个分区里用过的分类,按最近用到的先后。
  /// 最近存过东西的在前(按存的时刻,不按拖过的位置),「未分类」放最后
  /// (2026-11-11 用户反馈:按条目的位置排,分类一多就乱)。
  List<String> categoriesOf(String kind) {
    final latest = <String, DateTime>{};
    for (final e in _entries) {
      if (e.kind != kind) continue;
      final t = latest[e.category];
      if (t == null || e.time.isAfter(t)) latest[e.category] = e.time;
    }
    int rank(String c) => c == uncategorized ? 1 : 0;
    return latest.keys.toList()..sort(
      (a, b) => rank(a) != rank(b)
          ? rank(a) - rank(b)
          : latest[b]!.compareTo(latest[a]!),
    );
  }

  /// [kind] 这个分区里每个分类有几条。
  Map<String, int> countsOf(String kind) {
    final out = <String, int>{};
    for (final e in _entries) {
      if (e.kind == kind) out[e.category] = (out[e.category] ?? 0) + 1;
    }
    return out;
  }

  /// 存一条,返回它的 id。正文为空或写盘失败返回 null。
  String? add({
    required String text,
    String title = '',
    String category = '',
    String kind = archivePrompt,
    DateTime? now,
  }) => addPages(
    [(title: title, text: text)],
    category: category,
    kind: kind,
    now: now,
  )?.single;

  /// 按页序一次存下整组。返回同序的 id;含空白页或写盘失败时整组不变。
  List<String>? addPages(
    List<({String title, String text})> pages, {
    String category = '',
    String kind = archivePrompt,
    DateTime? now,
  }) {
    if (pages.isEmpty) return const [];
    if (pages.any((p) => p.text.trim().isEmpty)) return null;
    final time = now ?? DateTime.now();
    var stamp = time.microsecondsSinceEpoch;
    final used = {for (final e in _entries) e.id};
    final name = category.trim();
    final added = <ArchiveEntry>[];
    for (final page in pages) {
      while (used.contains('$stamp')) {
        stamp++;
      }
      added.add((
        id: '${stamp++}',
        time: time,
        category: name.isEmpty ? uncategorized : name,
        title: page.title.trim(),
        text: page.text,
        kind: kind,
        image: '',
      ));
    }
    return _set([...added, ..._entries]) ? [for (final e in added) e.id] : null;
  }

  bool remove(String id) => _removeWhere((e) => e.id == id);

  /// [kind] 分区里分类在 [from] 里的条目都改成分类 [to](改名、合并几个系列)。
  bool recategorize(String kind, Set<String> from, String to) =>
      renameCategories(kind, {for (final name in from) name: to});

  /// 按原分类一次换名,两个分类交换名字时各自的条目仍归各自。
  bool renameCategories(String kind, Map<String, String> names) {
    final targets = names.map((from, to) {
      final name = to.trim();
      return MapEntry(from, name.isEmpty ? uncategorized : name);
    });
    return _set([
      for (final e in _entries)
        if (e.kind == kind && targets.containsKey(e.category))
          (
            id: e.id,
            time: e.time,
            category: targets[e.category]!,
            title: e.title,
            text: e.text,
            kind: e.kind,
            image: e.image,
          )
        else
          e,
    ]);
  }

  /// 删掉 [kind] 分区里分类在 [categories] 里的全部条目(连预览图)。
  bool removeCategories(String kind, Set<String> categories) =>
      _removeWhere((e) => e.kind == kind && categories.contains(e.category));

  bool _removeWhere(bool Function(ArchiveEntry) gone) {
    final previous = _entries;
    if (!_set(previous.where((e) => !gone(e)))) return false;
    final retained = {for (final e in _entries) e.image};
    for (final e in previous.where(gone)) {
      if (!retained.contains(e.image)) _images?.remove(e.image);
    }
    return true;
  }

  /// 把 [id] 挪到 [before] 前面(拖着换顺序)。
  bool move(String id, String before) {
    if (id == before) return true;
    final moving = _entries.where((e) => e.id == id).firstOrNull;
    if (moving == null) return false;
    final rest = _entries.where((e) => e.id != id).toList();
    final at = rest.indexWhere((e) => e.id == before);
    if (at < 0) return false;
    return _set([...rest.take(at), moving, ...rest.skip(at)]);
  }

  /// 换上一张预览图([webp] 是已经转好的 WebP)。只在内存里时不存图,返回 false。
  bool setImage(String id, Uint8List webp) {
    final images = _images;
    final old = _entries.where((e) => e.id == id).firstOrNull;
    if (images == null || old == null) return false;
    try {
      final image = images.write(webp, 'webp', DateTime.now());
      final saved = _set([
        for (final e in _entries)
          e.id == id
              ? (
                  id: e.id,
                  time: e.time,
                  category: e.category,
                  title: e.title,
                  text: e.text,
                  kind: e.kind,
                  image: image.path,
                )
              : e,
      ]);
      if (!saved) {
        images.remove(image.path);
      } else if (old.image.isNotEmpty &&
          !_entries.any((e) => e.image == old.image)) {
        images.remove(old.image);
      }
      return saved;
    } on FileSystemException catch (e) {
      debugPrint(tr('预览图没存上:{0}', [e.message]));
      return false;
    }
  }

  bool _set(Iterable<ArchiveEntry> next) {
    final entries = List<ArchiveEntry>.unmodifiable(next);
    if (!_save(entries)) return false;
    _entries = entries;
    notifyListeners();
    return true;
  }

  // ponytail: 每次改动都把整个文件重写一遍;存到几千条嫌慢时再改成追加或换数据库。
  bool _save(List<ArchiveEntry> entries) {
    final file = this.file;
    if (file == null) return true;
    try {
      file.parent.createSync(recursive: true);
      // 先写临时文件再改名:写到一半断电也不会留下半个文件。
      final temp = File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode([
            for (final e in entries)
              {
                'id': e.id,
                'time': e.time.toIso8601String(),
                'category': e.category,
                'title': e.title,
                'text': e.text,
                'kind': e.kind,
                if (e.image.isNotEmpty) 'image': e.image,
              },
          ]),
          flush: true,
        );
      temp.renameSync(file.path);
      return true;
    } on FileSystemException catch (e) {
      debugPrint(tr('档案库没存上:{0}', [e.message]));
      return false;
    }
  }

  Future<void> load() async {
    final file = this.file;
    if (file == null || !file.existsSync()) return;
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      _entries = List.unmodifiable([
        for (final e in list.cast<Map<String, dynamic>>())
          (
            id: e['id'] as String,
            time: DateTime.parse(e['time'] as String),
            category: e['category'] as String? ?? uncategorized,
            title: e['title'] as String? ?? '',
            text: e['text'] as String,
            kind: e['kind'] as String? ?? archivePrompt,
            image: e['image'] as String? ?? '',
          ),
      ]);
      notifyListeners();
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

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import 'character_store.dart';

// 「我的」角色的搬家包(2026-12-23 用户要求:导出「我的」用于迁移):一个 zip,
// characters.json 是标准 JSON 加上 images(包里的路径,第一张是封面),图在 images/ 里。

const _index = 'characters.json';
const _pictures = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'};

String _extOf(String path) => path.split('.').last.toLowerCase();

/// 把 [cards] 连图写成 [path] 这个 zip。图边读边写,不全放进内存;
/// 先写临时文件再改名,写到一半出错不留下半个包。图文件不在了的跳过。
Future<void> writeCharacterPack(List<CharacterCard> cards, String path) async {
  final part = File('$path.part');
  final zip = ZipFileEncoder()..create(part.path, level: ZipFileEncoder.store);
  try {
    final rows = <Map<String, Object>>[];
    for (final (i, c) in cards.indexed) {
      final images = <String>[];
      for (final shot in shotsOf(c)) {
        final file = File(shot);
        if (!_pictures.contains(_extOf(shot)) || !file.existsSync()) continue;
        final name = 'images/${i + 1}-${images.length + 1}.${_extOf(shot)}';
        await zip.addFile(file, name);
        images.add(name);
      }
      rows.add({
        ...characterToJson(entryOf(c)),
        if (images.isNotEmpty) 'images': images,
      });
    }
    zip.addArchiveFile(
      ArchiveFile.string(
        _index,
        const JsonEncoder.withIndent('  ').convert(rows),
      ),
    );
    await zip.close();
    await part.rename(path);
  } on Object {
    try {
      zip.closeSync();
    } on Object {
      // 已经关了。
    }
    if (part.existsSync()) part.deleteSync();
    rethrow;
  }
}

/// 导入 [path]:搬家包,或标准 JSON 文件。同名的改那一个,包里带图的换成包里的图。
/// 返回 [total] 个角色里存上的 [names];不是这两种文件抛 [FormatException]。
Future<({List<String> names, int total})> importCharacterFile(
  CharacterStore store,
  String path,
) async {
  if (_extOf(path) != 'zip') {
    final entries = parseCharacters(await File(path).readAsString());
    return (names: store.importAll(entries), total: entries.length);
  }
  final input = InputFileStream(path);
  try {
    final Archive zip;
    final Object? rows;
    try {
      zip = ZipDecoder().decodeStream(input);
      rows = switch (zip.findFile(_index)) {
        final f? => jsonDecode(utf8.decode(f.content)),
        null => null,
      };
    } on FileSystemException {
      rethrow;
    } on Object {
      throw const FormatException('not a character pack');
    }
    if (rows is! List) throw const FormatException('not a character pack');
    final names = <String>[];
    var total = 0;
    // 新加的都放最前:倒着放,顺序才和导出时一样。
    for (final row in rows.reversed) {
      final entry = characterFromJson(row);
      if (entry == null) continue;
      total++;
      // 只按清单里写的名字从包里取图,包里别的文件不碰、也不往外解。
      final images = (row as Map)['images'];
      final shots = <CharacterShot>[
        if (images is List)
          for (final name in images.whereType<String>())
            if (_pictures.contains(_extOf(name)))
              if (zip.findFile(name) case final f?
                  when f.isFile &&
                      f.size > 0 &&
                      f.size <= maxCharacterImageBytes)
                (path: '', fresh: (bytes: f.content, ext: _extOf(name))),
      ];
      names.addAll(store.importAll([entry], shots: shots));
    }
    return (names: names.reversed.toList(), total: total);
  } finally {
    await input.close();
  }
}

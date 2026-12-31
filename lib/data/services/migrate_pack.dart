import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';

// 迁移包(2026-12-31 用户要求:一键导出,给安卓版导入):整包用密码加密(ZIP 的 AES-256)。
// config.json 是设置(接口、Preset、ComfyUI 的工作流和 LoRA 配置……),keys.json 是各种 Key;
// 角色库、档案库、记事本是各自的存档原样,里面的图片路径改成包里的,图在同名文件夹;
// skills/ 是用户自己的 Skill。安卓版的 `lib/phone/migrate.dart` 读它,改了格式两边一起改。

/// 要搬的存档 → 它的图片文件夹(数据文件夹里和包里同名),没有图的是空串。
const migrateStores = {
  'my_characters.json': 'characters',
  'archive.json': 'archive',
  'notebooks.json': '',
};

/// 收藏的内置系列和角色。
const migrateFavorites = 'character_favorites.json';

/// 存档里的一条 [row] 换掉图片路径:[to] 给新的,给空串就是没有这张图。
Map<String, dynamic> withImages(
  Map<String, dynamic> row,
  String Function(String path) to,
) => {
  ...row,
  if (row['image'] case final String p when p.isNotEmpty) 'image': to(p),
  if (row['sheets'] case final List<dynamic> all)
    'sheets': [
      for (final p in all.whereType<String>())
        if (to(p) case final next when next.isNotEmpty) next,
    ],
};

/// 随机的密码,四个字一组。Key 在包里,所以不让用户自己起短的;去掉了长得像的 0o1li。
String newMigratePassword() {
  const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  String four() =>
      [for (var i = 0; i < 4; i++) letters[random.nextInt(31)]].join();
  return [four(), four(), four()].join('-');
}

/// 用户照着敲的密码:空格、短横、大小写都不计较。
String tidyMigratePassword(String typed) =>
    typed.replaceAll(RegExp(r'[\s\-－—]'), '').toLowerCase();

/// 把 [home](「文档\Penna」)里的东西打成 [path] 这个迁移包。[config] 是设置的 JSON 全文。
/// 先写临时文件再改名,写到一半出错不留下半个包;图不在了的跳过。
Future<void> writeMigratePack(
  Directory home, {
  required String config,
  required Map<String, String> secrets,
  required String password,
  required String path,
}) {
  final from = home.path;
  // 几百张图边加密边写要好几秒,别卡着界面。
  return Isolate.run(() => _write(from, config, secrets, password, path));
}

void _write(
  String home,
  String config,
  Map<String, String> secrets,
  String password,
  String path,
) {
  final part = File('$path.part');
  final zip = ZipFileEncoder(password: tidyMigratePassword(password))
    ..create(part.path);
  void text(String name, String body) =>
      zip.addArchiveFile(ArchiveFile.string(name, body));
  try {
    text('config.json', config);
    text('keys.json', jsonEncode(secrets));
    for (final MapEntry(key: name, value: folder) in migrateStores.entries) {
      final file = File('$home/$name');
      if (!file.existsSync()) continue;
      final packed = <String, String>{}, taken = <String>{};
      String pack(String image) => packed[image] ??= () {
        if (!File(image).existsSync()) return '';
        // 数据文件夹搬过家时,两张不同的图可能同名。
        var base = image.split(RegExp(r'[\\/]')).last;
        while (!taken.add(base.toLowerCase())) {
          base = '_$base';
        }
        zip.addFileSync(File(image), '$folder/$base', ZipFileEncoder.store);
        return '$folder/$base';
      }();
      final rows = jsonDecode(file.readAsStringSync()) as List;
      text(
        name,
        jsonEncode([
          for (final row in rows.cast<Map<String, dynamic>>())
            withImages(row, pack),
        ]),
      );
    }
    final stars = File('$home/$migrateFavorites');
    if (stars.existsSync()) text(migrateFavorites, stars.readAsStringSync());
    final skills = Directory('$home/skills');
    if (skills.existsSync()) {
      for (final f in skills.listSync(recursive: true).whereType<File>()) {
        final name = f.path.substring(home.length + 1).replaceAll(r'\', '/');
        zip.addFileSync(f, name);
      }
    }
    zip.closeSync();
    part.renameSync(path);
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

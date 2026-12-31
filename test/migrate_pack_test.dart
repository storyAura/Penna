import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/data/services/archive_store.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/data/services/migrate_pack.dart';
import 'package:penna/data/services/notebook_store.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('penna_migrate'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('迁移包:设置、Key、角色、档案、记事本、Skill 都在,图换成包里的路径', () async {
    final home = Directory('${tmp.path}/old')..createSync();
    CharacterShot shot(List<int> b) =>
        (path: '', fresh: (bytes: b, ext: 'png'));
    final cards = CharacterStore(home)
      ..put(
        name: '小绿',
        prompt: 'green hair',
        clothing: '【上】white shirt【下】skirt',
        shots: [
          shot([1, 2, 3]),
          shot([4, 5]),
          shot([6]),
        ],
      )
      ..toggleCharacter('hatsune miku');
    File(cards.cards.single.sheets.last).deleteSync();
    final archive = ArchiveStore(File('${home.path}/archive.json'));
    final id = archive.add(text: '一条', category: '月亮')!;
    archive
      ..setImage(id, utf8.encode('webp'))
      ..add(text: '没图的');
    NotebookStore(File('${home.path}/notebooks.json'))
        .putNote('风格', '水彩', 'watercolor');
    File('${home.path}/skills/mine/SKILL.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('正文');

    final path = '${tmp.path}/pack.zip';
    final password = newMigratePassword();
    expect(password, matches(RegExp(r'^[a-z2-9]{4}-[a-z2-9]{4}-[a-z2-9]{4}$')));
    await writeMigratePack(
      home,
      config: '{"a":1}',
      secrets: const {'llm.x.key': 'sk-secret'},
      password: password,
      path: path,
    );
    expect(File('$path.part').existsSync(), isFalse);

    final bytes = File(path).readAsBytesSync();
    expect(latin1.decode(bytes), isNot(contains('sk-secret')));
    final zip = ZipDecoder().decodeBytes(
      bytes,
      password: tidyMigratePassword(' ${password.toUpperCase()} '),
    );
    String read(String name) => utf8.decode(zip.findFile(name)!.content);
    expect(read('config.json'), '{"a":1}');
    expect(jsonDecode(read('keys.json')), {'llm.x.key': 'sk-secret'});
    expect(read('skills/mine/SKILL.md'), '正文');
    expect(read(migrateFavorites), contains('hatsune miku'));
    expect(read('notebooks.json'), contains('watercolor'));

    final card = (jsonDecode(read('my_characters.json')) as List).single as Map;
    expect(card['Clothing'], '【上】white shirt【下】skirt');
    expect(zip.findFile(card['image'] as String)!.content, [1, 2, 3]);
    // 文件已经不在了的那张不写进去。
    expect(card['sheets'], hasLength(1));
    final entries = (jsonDecode(read('archive.json')) as List).cast<Map>();
    expect(entries.map((e) => e['text']), ['没图的', '一条']);
    expect(read(entries.last['image'] as String), 'webp');
    expect(entries.first.containsKey('image'), isFalse);

    expect(
      () => ZipDecoder()
          .decodeBytes(bytes, password: 'nope')
          .findFile('keys.json')!
          .content,
      throwsA(anything),
    );
  });

  test('存档读不了:报错,不留下半个包', () async {
    final home = Directory('${tmp.path}/bad')..createSync();
    File('${home.path}/archive.json').writeAsStringSync('{坏的');
    final path = '${tmp.path}/bad.zip';
    await expectLater(
      writeMigratePack(
        home,
        config: '{}',
        secrets: const {},
        password: 'x',
        path: path,
      ),
      throwsFormatException,
    );
    expect(tmp.listSync().map((f) => f.uri.pathSegments), hasLength(1));
  });
}

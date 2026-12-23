import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/data/services/character_pack.dart';
import 'package:penna/data/services/character_store.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('penna_pack'));
  tearDown(() => tmp.deleteSync(recursive: true));

  CharacterStore store(String name) =>
      CharacterStore(Directory('${tmp.path}/$name')..createSync());
  CharacterShot shot(List<int> bytes, [String ext = 'png']) =>
      (path: '', fresh: (bytes: bytes, ext: ext));

  test('搬家包:换台电脑导入后内容、几张图、顺序都一样;再导一次不会多出来', () async {
    final from = store('old')
      ..put(
        name: '小绿',
        prompt: 'green hair',
        custom: 'A girl',
        shots: [
          shot([1, 2, 3]),
          shot([4, 5], 'jpg'),
        ],
      )
      ..put(name: '没图', prompt: 'x', outfits: [(name: '泳装', prompt: 'swim')])
      ..put(
        name: '丢图',
        prompt: 'y',
        shots: [
          shot([9]),
        ],
      );
    File(from.cards.first.image).deleteSync();
    final path = '${tmp.path}/pack.zip';
    await writeCharacterPack(from.cards, path);
    expect(File('$path.part').existsSync(), isFalse);

    final to = store('new')
      ..put(
        name: '小绿',
        prompt: 'old',
        shots: [
          shot([7]),
        ],
      );
    final replaced = to.cards.single.image;
    for (var i = 0; i < 2; i++) {
      final (:names, :total) = await importCharacterFile(to, path);
      expect(names, ['丢图', '没图', '小绿']);
      expect(total, 3);
      expect(to.cards.map((c) => c.name), ['丢图', '没图', '小绿']);
      expect(
        to.cards.map(entryOf).toList().toString(),
        from.cards.map(entryOf).toList().toString(),
      );
      final green = to.cards.last;
      expect(
        [for (final p in shotsOf(green)) File(p).readAsBytesSync()],
        [
          [1, 2, 3],
          [4, 5],
        ],
      );
      expect(green.image, contains('new'));
      expect(to.cards.first.image, isEmpty);
      expect(File(replaced).existsSync(), isFalse);
    }
    // 存盘的也是新的。
    final again = CharacterStore(Directory('${tmp.path}/new'));
    await again.load();
    expect(again.cards, hasLength(3));
  });

  test('别的 zip、坏文件说不是角色文件;清单里指到别处的、不是图的不收;JSON 照旧能导', () async {
    Future<void> bad(List<int> bytes) async {
      final f = File('${tmp.path}/bad.zip')..writeAsBytesSync(bytes);
      await expectLater(
        importCharacterFile(store('s'), f.path),
        throwsFormatException,
      );
    }

    await bad([1, 2, 3]);
    await bad(
      ZipEncoder().encodeBytes(
        Archive()..add(ArchiveFile.string('a.txt', 'x')),
      ),
    );
    final odd = File('${tmp.path}/odd.zip')
      ..writeAsBytesSync(
        ZipEncoder().encodeBytes(
          Archive()
            ..add(ArchiveFile.string('run.exe', 'MZ'))
            ..add(
              ArchiveFile.string(
                'characters.json',
                '[{"Name": "甲", "Traits": "x", "images": ["run.exe", "../../a.png", 5]}, {"no": 1}]',
              ),
            ),
        ),
      );
    final s = store('odd');
    expect((await importCharacterFile(s, odd.path)).names, ['甲']);
    expect(shotsOf(s.cards.single), isEmpty);
    final json = File('${tmp.path}/a.json')
      ..writeAsStringSync('[{"Name": "乙", "Traits": "y"}]');
    expect((await importCharacterFile(s, json.path)).names, ['乙']);
  });
}

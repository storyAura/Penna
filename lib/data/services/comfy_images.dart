import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// 用户的「下载」文件夹(Windows 认系统设置里挪过的位置);取不到时用 主目录\Downloads。
Future<Directory> downloadsDir() async {
  final got = await getDownloadsDirectory();
  if (got != null) return got;
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
  return Directory('$home${Platform.pathSeparator}Downloads');
}

/// ComfyUI 出的图的文件名都以它开头;换位置时只搬这些,文件夹里别的东西不碰。
const comfyImagePrefix = 'Penna-';

/// 出的图默认放在数据文件夹(「文档\Penna」)下的 images 里。
String defaultImageDir(Directory home) =>
    '${home.path}${Platform.pathSeparator}images';

/// 把一张图存进 [dir],文件名带着时刻;[name] 是 ComfyUI 里的文件名,只取它的后缀。
File saveComfyImage(String dir, String name, Uint8List bytes, DateTime time) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? 'png' : name.substring(dot + 1).toLowerCase();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${time.year}${two(time.month)}${two(time.day)}-'
      '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  final sep = Platform.pathSeparator;
  Directory(dir).createSync(recursive: true);
  for (var n = 1; ; n++) {
    final file = File('$dir$sep$comfyImagePrefix$stamp-$n.$ext');
    if (file.existsSync()) continue;
    file.writeAsBytesSync(bytes, flush: true);
    return file;
  }
}

/// [dir] 里每张 Penna 存的图是什么时候出的(照文件名),补以前的统计用。
List<DateTime> savedImageTimes(String dir) {
  final folder = Directory(dir);
  if (!folder.existsSync()) return const [];
  final stamp = RegExp('^$comfyImagePrefix(\\d{8})-(\\d{6})-');
  return [
    for (final f in folder.listSync())
      if (stamp.firstMatch(f.uri.pathSegments.last) case final m?)
        ?DateTime.tryParse('${m[1]}T${m[2]}'),
  ];
}

/// 云端原图的大文件夹:[picked]\Penna_Image,[picked] 空的是「下载」。
Future<String> cloudImageDir(String picked) async =>
    '${picked.isEmpty ? (await downloadsDir()).path : picked}'
    '${Platform.pathSeparator}Penna_Image';

/// 一个名字变成能当文件夹名的样子:Windows 不许的字符换成 `_`,去掉两头的空格和末尾的点;
/// 剩下空的、或是 Windows 留着自己用的名字(CON、NUL…)就返回空串。
String folderNameOf(String name) {
  final clean = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .trim()
      .replaceFirst(RegExp(r'[. ]+$'), '');
  final reserved = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
    caseSensitive: false,
  );
  return reserved.hasMatch(clean) ? '' : clean;
}

/// 云端出的原图另存一份到 [root]\<yy_mm_dd>\,当天的图都在一个文件夹,
/// 文件名照 ComfyUI 的(2026-11-28 用户要求);重名加 (1)、(2)…
///
/// [folder] 给了(出图插件按系列分:同一套图放一个文件夹,隔天接着出也在一起)就存进
/// [root]\<folder>\,不按天分;名字里文件夹不能用的字符换成 `_`。
/// [suffix] 给了接在文件夹名后面(出图插件的名字:「系列_NovelAI」「26_12_11_NovelAI」)。
File saveCloudCopy(
  String root,
  String name,
  Uint8List bytes,
  DateTime time, {
  String? folder,
  String? prompt,
  String? suffix,
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final sep = Platform.pathSeparator;
  final sub = folderNameOf(folder ?? '');
  final tail = folderNameOf(suffix ?? '');
  final base = sub.isNotEmpty
      ? sub
      : '${two(time.year % 100)}_${two(time.month)}_${two(time.day)}';
  final dir = '$root$sep$base${tail.isEmpty ? '' : '_$tail'}';
  Directory(dir).createSync(recursive: true);
  name = name.split(RegExp(r'[\/]')).last;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var file = File('$dir$sep$name');
  for (var n = 1; file.existsSync(); n++) {
    file = File('$dir$sep$stem ($n)$ext');
  }
  file.writeAsBytesSync(bytes, flush: true);
  if (prompt != null && prompt.trim().isNotEmpty) {
    try {
      final index = File('$dir$sep$promptIndexName');
      index.writeAsStringSync(
        jsonEncode({
          ...readPromptIndex(dir),
          file.uri.pathSegments.last: prompt,
        }),
        flush: true,
      );
    } on FileSystemException {
      // 图存上了,提示词没记上不算失败。
    }
  }
  return file;
}

/// 每个放原图的文件夹里记提示词的小文件:文件名 → 出这张图用的提示词。
/// 出图插件的图没有 ComfyUI 的出图历史可查,档案库靠它才有「复制提示词」「放回成稿」。
const promptIndexName = '.penna.json';

/// 读 [dir] 里记的提示词;没有、读不了都是空的。
Map<String, String> readPromptIndex(String dir) {
  try {
    final text = File('$dir${Platform.pathSeparator}$promptIndexName')
        .readAsStringSync();
    return {
      for (final MapEntry(:key, :value) in (jsonDecode(text) as Map).entries)
        '$key': '$value',
    };
  } on Object {
    return {};
  }
}

/// [root](见 [cloudImageDir])里存着的云端原图:文件名(去掉重名加的 (1)、小写)→ 各份。
Future<Map<String, List<File>>> cloudCopies(String root) async {
  final dir = Directory(root);
  final out = <String, List<File>>{};
  if (!dir.existsSync()) return out;
  await for (final f in dir.list(recursive: true, followLinks: false)) {
    if (f is File) (out[_plainName(f)] ??= []).add(f);
  }
  return out;
}

String _plainName(File f) => f.uri.pathSegments.last.toLowerCase().replaceFirst(
  RegExp(r' \(\d+\)(?=\.[^.]*$|$)'),
  '',
);

/// [saved] 里云端那张 [name](ComfyUI 里的文件名)的一份。知道它是什么时候出的([time])时
/// 只认那天前后一天的文件夹:ComfyUI 清过输出文件夹后文件名会从头数,同名的不一定是同一张。
// ponytail: 按文件名和日子认,不比内容;两台云端同一天出了同名的会认错,只是多提醒一句。
File? cloudCopyOf(Map<String, List<File>> saved, String name, DateTime? time) {
  final all =
      saved[name.split(RegExp(r'[\\/]')).last.toLowerCase()] ?? const [];
  if (time == null) return all.firstOrNull;
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final days = {
    for (final d in const [-1, 0, 1])
      if (DateTime(local.year, local.month, local.day + d) case final at)
        '${two(at.year % 100)}_${two(at.month)}_${two(at.day)}',
  };
  return all
      .where(
        (f) => days.contains(
          f.parent.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
        ),
      )
      .firstOrNull;
}

/// 换存图的位置:把 [from] 里 Penna 出的图搬到 [to],返回搬了几张。
/// 跨盘时 rename 不行,就复制再删。重名的不盖掉,留在原处。
Future<int> moveComfyImages(String from, String to) async {
  final source = Directory(from);
  if (!source.existsSync() || _same(from, to)) return 0;
  await Directory(to).create(recursive: true);
  final sep = Platform.pathSeparator;
  var moved = 0;
  await for (final entity in source.list()) {
    final name = entity.uri.pathSegments.last;
    if (entity is! File || !name.startsWith(comfyImagePrefix)) continue;
    final target = File('$to$sep$name');
    if (target.existsSync()) continue;
    try {
      await entity.rename(target.path);
    } on FileSystemException {
      await entity.copy(target.path);
      await entity.delete();
    }
    moved++;
  }
  return moved;
}

/// 换云端原图的位置:把 [from] 里各天的文件夹连图搬进 [to],返回搬了几张。重名的留在原处。
Future<int> moveCloudImages(String from, String to) async {
  final source = Directory(from);
  if (!source.existsSync() || _same(from, to)) return 0;
  final sep = Platform.pathSeparator;
  var moved = 0;
  await for (final day in source.list()) {
    if (day is! Directory) continue;
    final into =
        '$to$sep${day.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}';
    await Directory(into).create(recursive: true);
    await for (final file in day.list()) {
      if (file is! File) continue;
      final target = File('$into$sep${file.uri.pathSegments.last}');
      // 记提示词的小文件:那边已经有一份时两份合起来,不算一张图。
      if (file.uri.pathSegments.last == promptIndexName) {
        final merged = {...readPromptIndex(day.path), ...readPromptIndex(into)};
        await target.writeAsString(jsonEncode(merged), flush: true);
        await file.delete();
        continue;
      }
      if (target.existsSync()) continue;
      try {
        await file.rename(target.path);
      } on FileSystemException {
        await file.copy(target.path);
        await file.delete();
      }
      moved++;
    }
    if (day.listSync().isEmpty) await day.delete();
  }
  return moved;
}

bool _same(String a, String b) => _norm(a) == _norm(b);

String _norm(String path) =>
    Directory(path).absolute.path
        .toLowerCase()
        .replaceAll(RegExp(r'[\\/]+$'), '');

import 'dart:io';

/// 档案或角色库自己的图片目录。换图时先写新文件,索引存好后才回收旧图。
class StoreImages {
  StoreImages(Directory home, String folder)
    : _dir = Directory.fromUri(home.uri.resolve('$folder/'));

  final Directory _dir;

  File write(List<int> bytes, String extension, DateTime time) {
    _dir.createSync(recursive: true);
    var stamp = time.microsecondsSinceEpoch;
    late File file;
    do {
      file = File.fromUri(_dir.uri.resolve('${stamp++}.$extension'));
    } while (file.existsSync());
    try {
      return file..writeAsBytesSync(bytes, flush: true);
    } on FileSystemException {
      remove(file.path);
      rethrow;
    }
  }

  void remove(String path) {
    if (path.isEmpty) return;
    try {
      final file = File(path);
      // 复制或迁移档案后,旧记录可能仍指向原数据目录。
      if (file.existsSync() &&
          FileSystemEntity.identicalSync(file.parent.path, _dir.path)) {
        file.deleteSync();
      }
    } on FileSystemException {
      // 索引已经提交,旧图可留到以后清理。
    }
  }
}

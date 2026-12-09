import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 找角色的官方立绘(实验性功能,2026-12-10 用户要求):萌娘百科按中文名、
/// Gelbooru 按「角色 tag + official_art + tachi-e」、Danbooru 按「角色 tag + tachi-e」,
/// 结果交给用户在小弹窗里挑一张。萌百的做法照用户的《萌娘百科立绘方案》:
/// 页面图片列表走 MediaWiki API,原图走 `Special:FilePath` 跳转(萌百限制了 imageinfo)。

/// Agent 请用户找立绘时写的标签:`<find-art>角色名</find-art>`,对话里画成一张卡片,
/// 用户点开挑图(实验性功能开着才教给 Agent,也才画)。
const findArtTag = 'find-art';

/// 三个来源的 id(存进设置的就是它),先后就是查的顺序。
const artMoegirl = 'moegirl',
    artGelbooru = 'gelbooru',
    artDanbooru = 'danbooru';
const artSources = [artMoegirl, artGelbooru, artDanbooru];

/// Gelbooru 的账号(API Key、User ID)存进 `AppConfig.secrets` 的键。
const gelbooruKeyName = 'art.gelbooru.key',
    gelbooruUserName = 'art.gelbooru.user';

/// Danbooru 的账号(API Key、登录名),可不填。
const danbooruKeyName = 'art.danbooru.key',
    danbooruUserName = 'art.danbooru.user';

/// Gelbooru 设置页「API Access Credentials」那一整行(`&api_key=…&user_id=…`):
/// 认得出时拆成 Key 和 User ID,认不出是 null。
({String key, String user})? parseGelbooruCredentials(String text) {
  final key = RegExp(r'api_key=([A-Za-z0-9]+)').firstMatch(text)?[1];
  final user = RegExp(r'user_id=(\d+)').firstMatch(text)?[1];
  return key == null || user == null ? null : (key: key, user: user);
}

/// 一张候选图:哪个来源、缩略图、原图地址;[official] 是 booru 上带着 official_art 的。
typedef ArtShot = ({String source, String thumb, String full, bool official});

/// 一个来源查完的结果:[shots] 是候选图;[note] 是没查成的原因(没有、连不上、没填账号)。
typedef ArtFound = ({String source, List<ArtShot> shots, String? note});

/// 请求带的 User-Agent:萌百要求能认出是谁在调,不带用户的任何信息。
const artUserAgent = 'Penna (character art lookup)';

/// 每个来源最多给几张。
const _maxShots = 12;

/// 原图最大多少字节(同角色库的图片上限)。
const maxArtBytes = 20 * 1024 * 1024;

/// 萌百的文件名一看就不是立绘的(表情包、图标、截图、联动客串……)。
final _notArt = RegExp(
  r'emoji|icon|logo|screenshot|截图|charapopstore|^(gbf|sv)[ _]|\.(svg|gif|ogg|mp3|webm)$',
  caseSensitive: false,
);
final _isImage = RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false);

/// 萌百页面上的图里像立绘的那些(先排名字里带「立绘」的),最多 [_maxShots] 张。
List<String> moegirlCandidates(Iterable<String> files) {
  final kept = [
    for (final f in files)
      if (_isImage.hasMatch(f) && !_notArt.hasMatch(f)) f,
  ];
  kept.sort((a, b) => (b.contains('立绘') ? 1 : 0) - (a.contains('立绘') ? 1 : 0));
  return kept.take(_maxShots).toList();
}

/// 角色在 booru 上的 tag:空格换成下划线。
String booruTag(String name) => name.trim().replaceAll(RegExp(r'\s+'), '_');

/// 三个来源的接口。地址能换(测试用本机的假服务器)。
class OfficialArt {
  OfficialArt({
    this.moegirl = 'https://zh.moegirl.org.cn',
    this.gelbooru = 'https://gelbooru.com',
    this.danbooru = 'https://danbooru.donmai.us',
  });

  final String moegirl, gelbooru, danbooru;
  final _http = HttpClient()
    ..userAgent = artUserAgent
    ..connectionTimeout = const Duration(seconds: 10);

  void close() => _http.close(force: true);

  /// 萌娘百科:中文名 [name] 那一页挂着的图,按文件名筛。页面不存在返回空的。
  Future<List<ArtShot>> fromMoegirl(String name) async {
    final files = <String>[];
    String? next;
    do {
      final json = await _json(
        Uri.parse('$moegirl/api.php').replace(
          queryParameters: {
            'action': 'query',
            'format': 'json',
            'prop': 'images',
            'imlimit': '500',
            'redirects': '1',
            'titles': name,
            'imcontinue': ?next,
          },
        ),
      );
      final pages = (json['query'] as Map?)?['pages'] as Map? ?? const {};
      for (final p in pages.values.whereType<Map>()) {
        for (final i in (p['images'] as List? ?? const []).whereType<Map>()) {
          final t = '${i['title'] ?? ''}';
          files.add(t.substring(t.indexOf(':') + 1));
        }
      }
      next = ((json['continue'] as Map?)?['imcontinue']) as String?;
      // 萌百要求请求之间至少隔 1 秒。
      if (next != null) await Future<void>.delayed(const Duration(seconds: 1));
    } while (next != null && files.length < 2000);
    return [
      for (final f in moegirlCandidates(files))
        (
          source: artMoegirl,
          thumb: _filePath(f, width: 300),
          full: _filePath(f),
          official: false,
        ),
    ];
  }

  String _filePath(String file, {int? width}) =>
      '$moegirl/Special:FilePath/${Uri.encodeComponent(file)}'
      '${width == null ? '' : '?width=$width'}';

  /// Gelbooru:三个 tag 一起搜,只要全年龄和轻微的。要账号([key]、[user])。
  Future<List<ArtShot>> fromGelbooru(
    String tag,
    String key,
    String user,
  ) async {
    final json = await _json(
      Uri.parse('$gelbooru/index.php').replace(
        queryParameters: {
          'page': 'dapi',
          's': 'post',
          'q': 'index',
          'json': '1',
          'limit': '$_maxShots',
          'tags':
              '${booruTag(tag)} official_art tachi-e '
              '-rating:questionable -rating:explicit',
          'api_key': key,
          'user_id': user,
        },
      ),
    );
    return [
      for (final p in (json['post'] as List? ?? const []).whereType<Map>())
        if ('${p['file_url'] ?? ''}'.isNotEmpty)
          (
            source: artGelbooru,
            thumb: '${p['preview_url'] ?? p['file_url']}',
            full: '${p['file_url']}',
            official: true,
          ),
    ];
  }

  /// Danbooru:带账号([login]、[key])时先三个 tag 一起搜;匿名或账号等级不够
  /// (免费账号也只能两个,服务器回 422)时搜「角色 + tachi-e」,带 official_art 的排前面。
  /// 分级都在这边筛。
  Future<List<ArtShot>> fromDanbooru(
    String tag, {
    String login = '',
    String key = '',
  }) async {
    Future<Map<String, Object?>> search(String tags, bool auth) => _json(
      Uri.parse('$danbooru/posts.json').replace(
        queryParameters: {
          'limit': '40',
          'tags': tags,
          if (auth) ...{'login': login, 'api_key': key},
        },
      ),
    );
    final auth = login.isNotEmpty && key.isNotEmpty;
    Map<String, Object?>? list;
    if (auth) {
      try {
        list = await search('${booruTag(tag)} official_art tachi-e', true);
      } on HttpException catch (e) {
        if (e.message != 'HTTP 422') rethrow;
      }
    }
    list ??= await search('${booruTag(tag)} tachi-e', auth);
    final shots = [
      for (final p in (list[''] as List? ?? const []).whereType<Map>())
        if (const {'g', 's'}.contains(p['rating']) &&
            '${p['file_url'] ?? ''}'.isNotEmpty)
          (
            source: artDanbooru,
            thumb: '${p['preview_file_url'] ?? p['file_url']}',
            full: '${p['file_url']}',
            official: ' ${p['tag_string'] ?? ''} '.contains(' official_art '),
          ),
    ]..sort((a, b) => (b.official ? 1 : 0) - (a.official ? 1 : 0));
    return shots.take(_maxShots).toList();
  }

  /// 下载一张图;超过 [maxArtBytes] 或不成功抛 [HttpException]。跟着跳转走。
  Future<Uint8List> download(String url) async {
    final req = await _http.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode}');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 60))) {
      out.add(chunk);
      if (out.length > maxArtBytes) throw const HttpException('too large');
    }
    return out.takeBytes();
  }

  /// GET 一个 JSON。数组包成 `{'': 数组}`;不成功抛 [HttpException]。
  Future<Map<String, Object?>> _json(Uri uri) async {
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final json = body.trim().isEmpty ? const {} : jsonDecode(body);
    return switch (json) {
      final Map m => m.cast<String, Object?>(),
      final List l => {'': l},
      _ => const {},
    };
  }
}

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

/// Gelbooru、Danbooru 几组汇总后最多给几张。
const _maxMerged = 24;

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

/// Danbooru 的用户名:空格写成下划线(2026-12-10 用户要求:Story Aura → Story_Aura)。
String danbooruLogin(String name) => booruTag(name);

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

  /// 角色之外搜的几组 tag(2026-12-10 用户要求:多搜几组、汇总给用户挑;
  /// Gelbooru 上「杏目 + official_art + tachi-e」一张都没有,换个组合就有)。
  static const _combos = [
    'official_art tachi-e',
    'tachi-e',
    'official_art transparent_background',
    'official_art white_background',
    'official_art',
  ];

  /// 只能两个 tag 时(Danbooru 匿名或免费账号)搜的两组,拿回来再按图上的 tag 排。
  static const _pairs = ['tachi-e', 'official_art'];

  /// 一张图排多前:立绘 → 透明底 → 白底 → 别的,同一档里官方图在前。
  static int _rank(String tags, bool official) {
    final t = ' $tags ';
    final kind = t.contains(' tachi-e ')
        ? 0
        : t.contains(' transparent_background ')
        ? 1
        : t.contains(' white_background ')
        ? 2
        : 3;
    return kind * 2 + (official ? 0 : 1);
  }

  /// 能存成角色图的静态图:jpg、png、webp。动图、视频、avif 转不了 WebP,不给。
  static bool _still(String url) => const {
    'jpg',
    'jpeg',
    'png',
    'webp',
  }.contains(url.split('?').first.split('.').last.toLowerCase());

  /// 几组的结果合在一起:按原图地址去重、按 [_rank] 排、最多 [_maxShots] 张。
  /// 一组都没搜成时抛第一个错。
  static List<ArtShot> _merge(
    List<({List<(ArtShot, String)> got, Object? error})> runs,
  ) {
    final seen = <String>{};
    final all = [
      for (final r in runs)
        for (final (shot, tags) in r.got)
          if (seen.add(shot.full)) (shot, _rank(tags, shot.official)),
    ];
    if (all.isEmpty) {
      final error = runs.map((r) => r.error).nonNulls.firstOrNull;
      if (error != null && runs.every((r) => r.error != null)) throw error;
    }
    // 稳定排序:同一档里保持搜到的先后。
    final order = [for (var i = 0; i < all.length; i++) i]
      ..sort((a, b) {
        final by = all[a].$2.compareTo(all[b].$2);
        return by != 0 ? by : a.compareTo(b);
      });
    return [for (final i in order.take(_maxMerged)) all[i].$1];
  }

  /// 跑一组,出错不往外抛,交给 [_merge] 统一看。
  static Future<({List<(ArtShot, String)> got, Object? error})> _run(
    Future<List<(ArtShot, String)>> Function() search,
  ) => search().then(
    (got) => (got: got, error: null),
    onError: (Object e) => (got: const <(ArtShot, String)>[], error: e),
  );

  /// Gelbooru:几组 tag 一起搜再汇总;只要全年龄和轻微的。要账号([key]、[user])。
  Future<List<ArtShot>> fromGelbooru(
    String tag,
    String key,
    String user,
  ) async {
    Future<List<(ArtShot, String)>> one(String extra) async {
      final json = await _gelbooru(
        '${booruTag(tag)} $extra -rating:questionable -rating:explicit',
        key,
        user,
        _maxShots,
      );
      return [
        for (final p in (json['post'] as List? ?? const []).whereType<Map>())
          if (_still('${p['file_url'] ?? ''}'))
            (
              (
                source: artGelbooru,
                thumb: '${p['preview_url'] ?? p['file_url']}',
                full: '${p['file_url']}',
                official: ' ${p['tags'] ?? ''} '.contains(' official_art '),
              ),
              '${p['tags'] ?? ''}',
            ),
      ];
    }

    return _merge(
      await Future.wait([for (final c in _combos) _run(() => one(c))]),
    );
  }

  Future<Map<String, Object?>> _gelbooru(
    String tags,
    String key,
    String user,
    int limit,
  ) => _json(
    Uri.parse('$gelbooru/index.php').replace(
      queryParameters: {
        'page': 'dapi',
        's': 'post',
        'q': 'index',
        'json': '1',
        'limit': '$limit',
        'tags': tags,
        'api_key': key.trim(),
        'user_id': user.trim(),
      },
    ),
  );

  /// Danbooru:几组 tag 搜完汇总。带账号时先试三个 tag 的那组,回 422(免费账号也只能两个)
  /// 就只搜「角色 + tachi-e」「角色 + official_art」两组,拿回来按图上的 tag 排。
  /// 账号没通过(401)就当匿名接着搜,[authFailed] 为真。分级在这边筛。
  Future<({List<ArtShot> shots, bool authFailed})> fromDanbooru(
    String tag, {
    String login = '',
    String key = '',
  }) async {
    final name = danbooruLogin(login);
    var auth = name.isNotEmpty && key.trim().isNotEmpty;
    var authFailed = false;
    Future<List<(ArtShot, String)>> search(String extra) async {
      Future<Map<String, Object?>> get() => _json(
        Uri.parse('$danbooru/posts.json').replace(
          queryParameters: {
            'limit': '60',
            'tags': '${booruTag(tag)} $extra',
            if (auth) ...{'login': name, 'api_key': key.trim()},
          },
        ),
      );
      Map<String, Object?> list;
      try {
        list = await get();
      } on HttpException catch (e) {
        if (!auth || e.message != 'HTTP 401') rethrow;
        auth = false;
        authFailed = true;
        list = await get();
      }
      return [
        for (final p in (list[''] as List? ?? const []).whereType<Map>())
          if (const {'g', 's'}.contains(p['rating']) &&
              _still('${p['file_url'] ?? ''}'))
            (
              (
                source: artDanbooru,
                thumb: '${p['preview_file_url'] ?? p['file_url']}',
                full: '${p['file_url']}',
                official: ' ${p['tag_string'] ?? ''} '.contains(
                  ' official_art ',
                ),
              ),
              '${p['tag_string'] ?? ''}',
            ),
      ];
    }

    // 三个 tag 的那组先单独试:看账号能不能三个一起搜,也顺带看账号通不通过。
    var combos = _pairs;
    final first = auth
        ? await _run(() => search(_combos.first))
        : (got: const <(ArtShot, String)>[], error: null);
    if (auth && first.error == null) combos = _combos.skip(1).toList();
    if (first.error case final e?
        when !(e is HttpException && e.message == 'HTTP 422')) {
      throw e;
    }
    final rest = await Future.wait([
      for (final c in combos) _run(() => search(c)),
    ]);
    return (shots: _merge([first, ...rest]), authFailed: authFailed);
  }

  /// 试一下 Danbooru 的账号(设置里的「测试」):通过返回账号等级(如 Member、Gold),
  /// 没通过抛 [HttpException](401 是用户名或 Key 不对)。
  Future<String> checkDanbooru(String login, String key) async {
    final me = await _json(
      Uri.parse('$danbooru/profile.json').replace(
        queryParameters: {'login': danbooruLogin(login), 'api_key': key.trim()},
      ),
    );
    return '${me['level_string'] ?? ''}';
  }

  /// 试一下 Gelbooru 的账号:搜一张图,没通过抛 [HttpException]。
  Future<void> checkGelbooru(String key, String user) =>
      _gelbooru('rating:general', key, user, 1);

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

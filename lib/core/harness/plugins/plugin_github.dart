import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../l10n/l10n.dart';
import 'plugin_manifest.dart' show PluginException;

/// 插件的 GitHub 来源(2026-12-07 用户要求:填 GitHub 地址安装,之后能检查更新):
/// 仓库(装最新 Release 里的 zip),或仓库里某个分支的一个文件夹(`/tree/分支/路径`)。
typedef GithubSource = ({String owner, String repo, String? ref, String path});

/// 认 `https://github.com/作者/仓库`、`…/tree/分支/路径` 和 `作者/仓库`;认不出是 null。
// ponytail: 分支名里不能带 `/`(`/tree/feature/x/路径` 会把 x 当成路径);要支持时得问 GitHub 有哪些分支。
GithubSource? parseGithubSource(String text) {
  var t = text.trim();
  if (t.isEmpty) return null;
  t = t.replaceFirst(RegExp(r'^(https?://)?(www\.)?github\.com/'), '');
  final parts = [
    for (final p in t.split(RegExp(r'[?#]')).first.split('/'))
      if (p.isNotEmpty) p,
  ];
  if (parts.length < 2) return null;
  final name = RegExp(r'^[A-Za-z0-9_.-]+$');
  final owner = parts[0];
  final repo = parts[1].replaceFirst(RegExp(r'\.git$'), '');
  if (!name.hasMatch(owner) || !name.hasMatch(repo)) return null;
  if (parts.length == 2) return (owner: owner, repo: repo, ref: null, path: '');
  if (parts[2] != 'tree' || parts.length < 4) return null;
  return (
    owner: owner,
    repo: repo,
    ref: parts[3],
    path: parts.skip(4).join('/'),
  );
}

/// 存进设置、显示给人看的写法。
String githubSourceText(GithubSource s) => [
  'https://github.com/${s.owner}/${s.repo}',
  if (s.ref != null) ...['tree', s.ref!, if (s.path.isNotEmpty) s.path],
].join('/');

/// 插件市场里的一个插件(storyAura/Penna-Plugin 的 index.json,2026-12-19 用户要求)。
/// [name]、[description] 按语言键(zh、en)写。
typedef MarketPlugin = ({
  String id,
  Map<String, String> name,
  Map<String, String> description,
  String author,
  String repo,
  bool program,
});

/// 读 index.json;缺字段或认不出仓库地址的那项跳过。
List<MarketPlugin> parseMarket(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw PluginException(tr('插件市场的目录读不出来'));
  }
  Map<String, String> words(Object? v) => {
    if (v is Map)
      for (final e in v.entries)
        if (e.value is String) '${e.key}': e.value as String,
  };
  final list = json is Map && json['plugins'] is List
      ? json['plugins'] as List
      : const [];
  return [
    for (final p in list.whereType<Map>())
      if (p['id'] is String &&
          words(p['name']).isNotEmpty &&
          parseGithubSource('${p['repo']}') != null)
        (
          id: p['id'] as String,
          name: words(p['name']),
          description: words(p['description']),
          author: '${p['author'] ?? ''}',
          repo: '${p['repo']}',
          program: p['program'] == true,
        ),
  ];
}

/// 按语言取一段字:没有这种语言用英文,再没有用随便哪种。
String marketText(Map<String, String> words, String lang) =>
    words[lang] ?? words['en'] ?? words.values.firstOrNull ?? '';

/// 最新版:版本号、zip 从哪下、插件在 zip 里的哪个文件夹(空的是最外层或唯一的那个文件夹)。
typedef GithubRelease = ({String version, Uri zip, String folder});

/// 查询次数用完(403 / 429)。
class _Limited extends PluginException {
  const _Limited(super.message);
}

/// 问 GitHub。四个地址测试时换成本机的假服务器。
class GithubPlugins {
  GithubPlugins({
    this.api = 'https://api.github.com',
    this.raw = 'https://raw.githubusercontent.com',
    this.codeload = 'https://codeload.github.com',
    this.web = 'https://github.com',
  });

  final String api, raw, codeload, web;

  static const _maxZip = 50 << 20;

  /// [s] 眼下最新的版本。仓库没有 Release 时用默认分支里的代码。
  /// 匿名查询每小时 60 次用完时(2026-12-19 实测装插件市场里的插件时碰上),改走网页。
  Future<GithubRelease> latest(GithubSource s) async {
    if (s.ref == null) {
      try {
        return await _apiLatest(s);
      } on _Limited {
        return _webLatest(s);
      }
    }
    return _branch(s);
  }

  /// 不走查询接口:`releases/latest` 跳到的地址给版本号,`expanded_assets` 页面里找 zip;
  /// 没有 Release 时用默认分支(`HEAD`)。
  // ponytail: 读的是网页,GitHub 改了网页的写法就找不到 zip(那时退回默认分支)。
  Future<GithubRelease> _webLatest(GithubSource s) async {
    final repo = '${s.owner}/${s.repo}';
    final at = await _redirect('$web/$repo/releases/latest');
    final tag = at == null
        ? null
        : RegExp(r'/releases/tag/([^/?#]+)$').firstMatch(at)?[1];
    if (tag != null) {
      final html = await _text(
        '$web/$repo/releases/expanded_assets/$tag',
        missing: true,
      );
      final zip = RegExp(
        'href="(/${RegExp.escape(repo)}/releases/download/[^"]+\\.zip)"',
        caseSensitive: false,
      ).firstMatch(html)?[1];
      if (zip != null) {
        return (
          version: Uri.decodeComponent(tag).replaceFirst(RegExp('^v'), ''),
          zip: Uri.parse('$web$zip'),
          folder: '',
        );
      }
    }
    return _branch((owner: s.owner, repo: s.repo, ref: 'HEAD', path: ''));
  }

  Future<GithubRelease> _apiLatest(GithubSource s) async {
    final release = await _json(
      '$api/repos/${s.owner}/${s.repo}/releases/latest',
      missing: true,
    );
    if (release != null) {
      final assets = release['assets'] is List
          ? release['assets'] as List
          : const [];
      final zip = assets
          .whereType<Map>()
          .where((a) => '${a['name']}'.toLowerCase().endsWith('.zip'))
          .firstOrNull;
      if (zip != null) {
        return (
          version: '${release['tag_name'] ?? ''}'.replaceFirst(
            RegExp('^v'),
            '',
          ),
          zip: Uri.parse('${zip['browser_download_url']}'),
          folder: '',
        );
      }
    }
    final repo = await _json('$api/repos/${s.owner}/${s.repo}');
    return _branch((
      owner: s.owner,
      repo: s.repo,
      ref: '${repo?['default_branch'] ?? 'main'}',
      path: '',
    ));
  }

  /// 某个分支([GithubSource.ref])里的插件:版本看 raw 上的 plugin.json,zip 是 codeload 整个分支。
  Future<GithubRelease> _branch(GithubSource s) async {
    final dir = s.path.isEmpty ? '' : '${s.path}/';
    final text = await _text(
      '$raw/${s.owner}/${s.repo}/${s.ref}/${dir}plugin.json',
    );
    final Object? manifest;
    try {
      manifest = jsonDecode(text);
    } on FormatException {
      throw PluginException(tr('那里的 plugin.json 读不出来'));
    }
    return (
      version: manifest is Map ? '${manifest['version'] ?? ''}' : '',
      zip: Uri.parse('$codeload/${s.owner}/${s.repo}/zip/${s.ref}'),
      // codeload 的 zip 最外层是「仓库-分支」一个文件夹。
      folder: s.path,
    );
  }

  /// 插件市场的目录。
  Future<List<MarketPlugin>> market() async =>
      parseMarket(await _text('$raw/storyAura/Penna-Plugin/main/index.json'));

  /// 下载 zip(最多 50 MB)。
  Future<List<int>> download(Uri zip) async {
    final bytes = <int>[];
    await _get(zip.toString(), (res) async {
      await for (final chunk in res) {
        bytes.addAll(chunk);
        if (bytes.length > _maxZip) {
          throw PluginException(tr('插件包太大(上限 50 MB)'));
        }
      }
    });
    return bytes;
  }

  Future<Map<String, Object?>?> _json(
    String url, {
    bool missing = false,
  }) async {
    final text = await _text(url, missing: missing);
    if (text.isEmpty) return null;
    final v = jsonDecode(text);
    return v is Map ? v.cast<String, Object?>() : null;
  }

  /// GET 一段文字;[missing] 为真时 404 返回空串(仓库没有 Release)。
  Future<String> _text(String url, {bool missing = false}) async {
    var out = '';
    await _get(url, (res) async {
      out = await res.transform(utf8.decoder).join();
    }, missing: missing);
    return out;
  }

  /// [url] 跳转到哪(不跟过去);没跳转是 null。
  Future<String?> _redirect(String url) async {
    String? to;
    await _get(
      url,
      (res) async {
        if (res.isRedirect) to = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
      },
      missing: true,
      follow: false,
    );
    return to;
  }

  Future<void> _get(
    String url,
    Future<void> Function(HttpClientResponse) read, {
    bool missing = false,
    bool follow = true,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = follow;
      // GitHub 的接口要求带 User-Agent。
      req.headers.set(HttpHeaders.userAgentHeader, 'Penna');
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode == 404 && missing) {
        await res.drain<void>();
        return;
      }
      if (res.statusCode == 404) {
        await res.drain<void>();
        throw PluginException(tr('GitHub 上找不到:{0}', [url]));
      }
      if (res.statusCode == 403 || res.statusCode == 429) {
        await res.drain<void>();
        throw _Limited(tr('GitHub 暂时不让查了,过一会儿再试'));
      }
      if (res.statusCode >= 400) {
        await res.drain<void>();
        throw PluginException(tr('GitHub 返回 {0}', [res.statusCode]));
      }
      await read(res);
    } on SocketException {
      throw PluginException(tr('连不上 GitHub'));
    } on TimeoutException {
      throw PluginException(tr('连不上 GitHub'));
    } on HttpException {
      throw PluginException(tr('连不上 GitHub'));
    } finally {
      client.close(force: true);
    }
  }
}

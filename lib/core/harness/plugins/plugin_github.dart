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

/// 最新版:版本号、zip 从哪下、插件在 zip 里的哪个文件夹(空的是最外层或唯一的那个文件夹)。
typedef GithubRelease = ({String version, Uri zip, String folder});

/// 问 GitHub。三个地址测试时换成本机的假服务器。
class GithubPlugins {
  GithubPlugins({
    this.api = 'https://api.github.com',
    this.raw = 'https://raw.githubusercontent.com',
    this.codeload = 'https://codeload.github.com',
  });

  final String api, raw, codeload;

  static const _maxZip = 50 << 20;

  /// [s] 眼下最新的版本。仓库没有 Release 时用默认分支里的代码。
  Future<GithubRelease> latest(GithubSource s) async {
    if (s.ref == null) {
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
      return latest((
        owner: s.owner,
        repo: s.repo,
        ref: '${repo?['default_branch'] ?? 'main'}',
        path: '',
      ));
    }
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

  Future<void> _get(
    String url,
    Future<void> Function(HttpClientResponse) read, {
    bool missing = false,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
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
        throw PluginException(tr('GitHub 暂时不让查了,过一会儿再试'));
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

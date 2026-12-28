import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:penna/core/harness/comfyui.dart' show ComfyException;
import 'package:penna/core/harness/mcp/mcp_client.dart';
import 'package:penna/core/harness/plugins/penna_api_server.dart';
import 'package:penna/core/harness/plugins/plugin_github.dart';
import 'package:penna/core/harness/plugins/plugin_agent_set.dart';
import 'package:penna/core/harness/plugins/plugin_host.dart';
import 'package:penna/data/services/comfy_images.dart';
import 'package:penna/core/harness/plugins/plugin_manifest.dart';

import 'fixtures.dart';

String _manifest(Map<String, Object?> extra) => jsonEncode({
  'apiVersion': 1,
  'id': 'demo-plugin',
  'name': '演示',
  'version': '1.0.0',
  'description': '测试用',
  ...extra,
});

File _zip(Map<String, String> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.addFile(ArchiveFile.typedData(key, utf8.encode(value)));
  }
  final file = File(
    '${Directory.systemTemp.createTempSync('penna_plugin_zip').path}'
    '${Platform.pathSeparator}p.zip',
  );
  file.writeAsBytesSync(ZipEncoder().encodeBytes(archive));
  return file;
}

PluginHost _host() {
  final root = Directory.systemTemp.createTempSync('penna_plugins');
  final config = tempConfig();
  return PluginHost(
      root: Directory('${root.path}${Platform.pathSeparator}plugins'),
      dataRoot: Directory('${root.path}${Platform.pathSeparator}data'),
      config: config,
      skills: tempSkills(),
    )
    ..originalsRoot = () async =>
        '${root.path}${Platform.pathSeparator}Penna_Image';
}

/// 假插件程序:钩子、按钮、给 Agent 的工具,还有一个回头调 Penna 接口的工具。
const _server = r'''
import 'dart:convert';
import 'dart:io';

Future<Object?> penna(String tool) async {
  final client = HttpClient();
  final req = await client.postUrl(Uri.parse(Platform.environment['PENNA_API_URL']!));
  req.headers.set('Authorization', 'Bearer ${Platform.environment['PENNA_TOKEN']}');
  req.headers.contentType = ContentType.json;
  req.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call',
      'params': {'name': tool, 'arguments': {}}}));
  final res = await req.close();
  final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
  client.close();
  return body['result'];
}

Map<String, Object?> text(Object? v) => {'content': [{'type': 'text', 'text': v is String ? v : jsonEncode(v)}]};

Future<Map<String, Object?>> call(String name, Map args) async {
  switch (name) {
    case 'hook_comfy_after_image':
      final path = args['path'] as String;
      final out = '$path.out.png';
      File(out).writeAsBytesSync([...File(path).readAsBytesSync(), 33]);
      return text({'path': out});
    case 'hook_comfy_before_queue':
      return text({'workflow': {...args['workflow'] as Map, 'added': {'class_type': 'X'}}});
    case 'ui_echo':
      return text({'message': 'hi ${(args['form'] as Map)['who']}'});
    case 'shout':
      return text((args['text'] as String).toUpperCase());
    case 'ask_penna':
      return text(await penna('draft_get'));
    case 'ask_forbidden':
      return text(await penna('comfy_generate'));
    case 'hook_backend_status':
      return text({'text': 'Anlas ${(args['settings'] as Map)['who']}', 'warn': true, 'eta': 90});
    case 'hook_generate':
      // 收到的参数写成一张「图」交回去,测试拆开看。
      final out = File('${Directory.systemTemp.createTempSync('penna-gen').path}/gen.png');
      out.writeAsStringSync(jsonEncode(args));
      return text({'images': [out.path]});
  }
  return {'content': [], 'isError': true};
}

void main() {
  stderr.writeln('setting=${Platform.environment['PENNA_SETTING_WHO']}');
  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) async {
    final m = jsonDecode(line) as Map;
    if (m['id'] == null) return;
    Object? result;
    switch (m['method']) {
      case 'initialize':
        result = {'protocolVersion': '2025-03-26'};
      case 'tools/list':
        result = {'tools': [
          for (final n in ['hook_comfy_after_image', 'hook_comfy_before_queue',
              'ui_echo', 'shout', 'ask_penna', 'ask_forbidden', 'hook_generate',
              'hook_backend_status'])
            {'name': n, 'inputSchema': {'type': 'object'}},
        ]};
      case 'tools/call':
        final p = m['params'] as Map;
        result = await call(p['name'] as String, (p['arguments'] ?? {}) as Map);
    }
    stdout.writeln(jsonEncode({'jsonrpc': '2.0', 'id': m['id'], 'result': result}));
  });
}
''';

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 600 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<Map<String, Object?>> _post(
  int port,
  Map<String, Object?> body, {
  String? token,
  String? origin,
  void Function(int status)? status,
}) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(Uri.parse('http://127.0.0.1:$port/mcp'));
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    if (origin != null) req.headers.set('Origin', origin);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final res = await req.close();
    status?.call(res.statusCode);
    final text = await res.transform(utf8.decoder).join();
    return text.isEmpty ? const {} : (jsonDecode(text) as Map).cast();
  } finally {
    client.close();
  }
}

Map<String, Object?> _callTool(String name) => {
  'jsonrpc': '2.0',
  'id': 7,
  'method': 'tools/call',
  'params': {'name': name, 'arguments': <String, Object?>{}},
};

void main() {
  group('清单', () {
    test('读出各项,按钮的字按语言取', () {
      final m = parseManifest(
        _manifest({
          'server': {
            'command': 'python',
            'args': ['main.py'],
          },
          'permissions': ['hook.afterImage'],
          'settings': [
            {'key': 'who', 'label': '名字', 'type': 'string', 'default': 'a'},
          ],
          'ui': [
            {
              'id': 'go',
              'where': 'image.menu',
              'label': {'zh': '加水印', 'en': 'Watermark'},
              'tool': 'ui_go',
            },
          ],
        }),
        pennaVersion: '1.0.5',
      );
      expect(m.hasServer, isTrue);
      expect(m.args, ['main.py']);
      expect(m.buttons.single.labelIn('en'), 'Watermark');
      expect(m.buttons.single.labelIn('ja'), '加水印');
      expect(m.buttons.single.labelIn('zh-Hans'), '加水印');
    });

    test('examples 里的示例插件清单都读得出', () {
      for (final dir in Directory('examples/plugins').listSync()) {
        final m = parseManifest(
          File('${dir.path}/plugin.json').readAsStringSync(),
          pennaVersion: '1.0.5',
        );
        expect(
          File('${dir.path}/${m.command}').existsSync() ||
              m.command == 'python',
          isTrue,
          reason: dir.path,
        );
      }
    });

    test('要求 1.0.5 的插件在 1.0.5 的测试版上也能装', () {
      final m = parseManifest(
        _manifest({'minPenna': '1.0.5'}),
        pennaVersion: '1.0.5-261203-1-dev',
      );
      expect(m.minPenna, '1.0.5');
      expect(
        () => parseManifest(
          _manifest({'minPenna': '1.0.6'}),
          pennaVersion: '1.0.5-261203-1-dev',
        ),
        throwsA(isA<PluginException>()),
      );
    });

    test('不合规的清单说清哪一项不对', () {
      void bad(Map<String, Object?> extra) => expect(
        () => parseManifest(_manifest(extra), pennaVersion: '1.0.5'),
        throwsA(isA<PluginException>()),
      );
      bad({'id': 'Bad_ID'});
      bad({'version': '1.0'});
      bad({'apiVersion': 2});
      bad({'minPenna': '9.0.0'});
      // 出图后端:要声明 image.backend、要带程序,点名的设置项要有。
      final server = {'command': 'python'};
      bad({
        'server': server,
        'backend': {'name': 'NAI', 'settings': []},
      });
      bad({
        'server': server,
        'permissions': ['image.backend'],
        'backend': {
          'name': 'NAI',
          'settings': ['nope'],
        },
      });
      final ok = parseManifest(
        _manifest({
          'server': server,
          'permissions': ['image.backend'],
          'settings': [
            {'key': 'token', 'label': '令牌', 'type': 'secret'},
          ],
          'backend': {
            'name': {'zh': 'NAI', 'en': 'NovelAI'},
            'settings': ['token'],
          },
        }),
        pennaVersion: '1.0.5',
      );
      expect(ok.backend!.nameIn('en'), 'NovelAI');
      // 默认排在 ComfyUI 那条、最多等 5 分钟;写了 queue: own 自己一条,wait 按分钟、最多 120。
      expect((ok.backend!.ownQueue, ok.backend!.wait.inMinutes), (false, 5));
      final slow = parseManifest(
        _manifest({
          'server': server,
          'permissions': ['image.backend'],
          'backend': {
            'name': 'Nibbles',
            'settings': [],
            'queue': 'own',
            'wait': 500,
          },
        }),
        pennaVersion: '1.0.5',
      );
      expect(
        (slow.backend!.ownQueue, slow.backend!.wait.inMinutes),
        (true, 120),
      );
      // list 要写子字段、不能再套 list;position 的值是 auto 或 A1–E5。
      bad({
        'settings': [
          {'key': 'chars', 'label': '角色', 'type': 'list'},
        ],
      });
      final listed = parseManifest(
        _manifest({
          'settings': [
            {
              'key': 'chars',
              'label': '角色',
              'type': 'list',
              'fields': [
                {'key': 'at', 'label': '位置', 'type': 'position'},
              ],
            },
          ],
        }),
        pennaVersion: '1.0.5',
      );
      expect(listed.settings.single.fields.single.empty, 'auto');
      expect(listed.settings.single.empty, isEmpty);
      expect(
        PluginField.asText([
          {'at': 'C3'},
        ]),
        '[{"at":"C3"}]',
      );
      expect(pluginPositionPattern.hasMatch('E5'), isTrue);
      expect(pluginPositionPattern.hasMatch('F1'), isFalse);
      expect(ok.settings.single.type, 'secret');
      bad({
        'permissions': ['root'],
      });
      // 有按钮就得有程序;按钮的工具要以 ui_ 开头。
      bad({
        'ui': [
          {'id': 'a', 'where': 'image.menu', 'label': 'x', 'tool': 'ui_a'},
        ],
      });
      bad({
        'server': {'command': 'x'},
        'ui': [
          {'id': 'a', 'where': 'image.menu', 'label': 'x', 'tool': 'go'},
        ],
      });
      bad({
        'settings': [
          {'key': 'k', 'label': 'x', 'type': 'choice'},
        ],
      });
      // 出图插件面板里的按钮;view 只认 gallery(画廊窗口)。
      bad({
        'server': {'command': 'x'},
        'ui': [
          {
            'id': 'a',
            'where': 'backend.panel',
            'label': 'x',
            'tool': 'ui_a',
            'view': 'web',
          },
        ],
      });
      final gallery = parseManifest(
        _manifest({
          'server': {'command': 'x'},
          'ui': [
            {
              'id': 'g',
              'where': 'backend.panel',
              'label': '画廊',
              'tool': 'ui_gallery',
              'view': 'gallery',
            },
          ],
        }),
        pennaVersion: '1.0.5',
      );
      expect(gallery.buttons.single.view, 'gallery');
    });

    test('下拉框的选项可以由插件在状态里交来(模型这类要问过网站才知道)', () {
      final status = PluginStatus.parse({
        'text': 'alice',
        'choices': {
          'model': [
            {'value': '', 'label': '网站默认'},
            {'value': '3', 'label': 'Nibiru 9EP'},
          ],
          'sampler': ['euler', 'er_sde'],
          'bad': 'x',
        },
      });
      expect(status.choices.keys, ['model', 'sampler']);
      const field = PluginField(
        key: 'model',
        label: {'zh': '模型'},
        type: 'choice',
        options: [''],
        fallback: '',
      );
      final model = field.withChoices(status.choices['model']!);
      expect(model.options, ['', '3']);
      expect(model.optionLabelIn('3', 'en'), 'Nibiru 9EP');
      expect(model.optionLabelIn('', 'zh-Hans'), '网站默认');
      expect(
        field
            .withChoices(status.choices['sampler']!)
            .optionLabelIn('er_sde', 'zh-Hans'),
        'er_sde',
      );
    });
  });

  group('从 GitHub 装插件', () {
    test('认几种地址', () {
      expect(parseGithubSource('https://github.com/a/b'), (
        owner: 'a',
        repo: 'b',
        ref: null,
        path: '',
      ));
      expect(parseGithubSource('a/b.git'), (
        owner: 'a',
        repo: 'b',
        ref: null,
        path: '',
      ));
      final tree = parseGithubSource(
        'https://github.com/storyAura/Penna/tree/dev/examples/plugins/novelai',
      )!;
      expect(tree.ref, 'dev');
      expect(tree.path, 'examples/plugins/novelai');
      expect(
        githubSourceText(tree),
        'https://github.com/storyAura/Penna/tree/dev/examples/plugins/novelai',
      );
      expect(parseGithubSource('https://example.com/x'), isNull);
      expect(parseGithubSource('https://github.com/a/b/issues/1'), isNull);
    });

    test('插件市场的目录:缺名字、地址不对的跳过;按语言取字,没有的退回英文', () {
      final list = parseMarket(
        jsonEncode({
          'version': 1,
          'plugins': [
            {
              'id': 'snapref',
              'name': {'zh': 'SnapRef 角色参考', 'en': 'SnapRef'},
              'description': {'en': 'Reference'},
              'author': 'storyAura',
              'repo': 'https://github.com/storyAura/Penna-SnapRef',
              'program': false,
            },
            {
              'id': 'bad',
              'name': {'en': 'x'},
              'repo': 'https://example.com',
            },
            {'id': 'noname', 'repo': 'https://github.com/a/b'},
          ],
        }),
      );
      expect(list.map((m) => m.id), ['snapref']);
      expect(marketText(list.single.name, 'zh'), 'SnapRef 角色参考');
      expect(marketText(list.single.description, 'zh'), 'Reference');
      expect(list.single.program, isFalse);
      expect(() => parseMarket('<html>'), throwsA(isA<PluginException>()));
    });

    test('从 Release、默认分支、子文件夹装;记住来源,检查更新查得到新版', () async {
      List<int> zipOf(Map<String, String> files) =>
          _zip(files).readAsBytesSync();
      String manifest(String id, String version) =>
          _manifest({'id': id, 'version': version});
      var release = '1.1.0';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      server.listen((r) async {
        final res = r.response;
        final path = r.uri.path;
        Future<void> send(Object body) async {
          body is List<int> ? res.add(body) : res.write(body);
          await res.close();
        }

        switch (path) {
          case '/api/repos/o/rel/releases/latest':
            return send(
              jsonEncode({
                'tag_name': 'v$release',
                'assets': [
                  {'name': 'p.zip', 'browser_download_url': '$base/dl/p.zip'},
                ],
              }),
            );
          case '/dl/p.zip':
            return send(
              zipOf({
                'rel-plugin/plugin.json': manifest('rel-plugin', release),
              }),
            );
          case '/api/repos/o/norel':
            return send(jsonEncode({'default_branch': 'main'}));
          case '/raw/o/norel/main/plugin.json':
            return send(manifest('no-release', '0.1.0'));
          case '/cl/o/norel/zip/main':
            return send(
              zipOf({
                'norel-main/plugin.json': manifest('no-release', '0.1.0'),
              }),
            );
          // 查询次数用完:接口一律 403,改走网页。
          case '/api/repos/o/lim/releases/latest' ||
              '/api/repos/o/limnorel/releases/latest':
            res.statusCode = 403;
            return send('');
          case '/web/o/lim/releases/latest':
            res.statusCode = 302;
            res.headers.set('location', '$base/web/o/lim/releases/tag/v3.0.0');
            return send('');
          case '/web/o/lim/releases/expanded_assets/v3.0.0':
            return send('<a href="/o/lim/releases/download/v3.0.0/l.zip">');
          case '/web/o/lim/releases/download/v3.0.0/l.zip':
            return send(zipOf({'plugin.json': manifest('lim', '3.0.0')}));
          case '/web/o/limnorel/releases/latest':
            res.statusCode = 302;
            res.headers.set('location', '$base/web/o/limnorel/releases');
            return send('');
          case '/raw/o/limnorel/HEAD/plugin.json':
            return send(manifest('lim-norel', '0.2.0'));
          case '/cl/o/limnorel/zip/HEAD':
            return send(
              zipOf({
                'limnorel-HEAD/plugin.json': manifest('lim-norel', '0.2.0'),
              }),
            );
          case '/raw/o/mono/dev/plugins/x/plugin.json':
            return send(manifest('sub-plugin', '2.0.0'));
          case '/cl/o/mono/zip/dev':
            return send(
              zipOf({
                'mono-dev/README.md': 'x',
                'mono-dev/plugins/x/plugin.json': manifest(
                  'sub-plugin',
                  '2.0.0',
                ),
              }),
            );
        }
        res.statusCode = 404;
        await res.close();
      });
      final host = _host()
        ..github = GithubPlugins(
          api: '$base/api',
          raw: '$base/raw',
          codeload: '$base/cl',
          web: '$base/web',
        );
      await host.load();

      final lim = await host.fetchGithub('o/lim');
      expect((lim.manifest.id, lim.manifest.version), ('lim', '3.0.0'));
      final limNorel = await host.fetchGithub('o/limnorel');
      expect(limNorel.manifest.id, 'lim-norel');

      final rel = await host.fetchGithub('https://github.com/o/rel');
      expect(rel.manifest.id, 'rel-plugin');
      await host.install(rel);
      final norel = await host.fetchGithub('o/norel');
      expect(norel.manifest.id, 'no-release');
      await host.install(norel);
      final sub = await host.fetchGithub(
        'https://github.com/o/mono/tree/dev/plugins/x',
      );
      expect(sub.manifest.id, 'sub-plugin');
      await host.install(sub);

      final installed = {for (final p in host.plugins) p.id: p};
      expect(
        host.sourceOf(installed['rel-plugin']!),
        'https://github.com/o/rel',
      );
      expect(
        host.sourceOf(installed['sub-plugin']!),
        'https://github.com/o/mono/tree/dev/plugins/x',
      );
      expect(await host.checkUpdate(installed['rel-plugin']!), isNull);

      release = '1.2.0';
      expect(await host.checkAllUpdates(), (updates: 1, failed: 0));
      expect(host.updateOf(installed['rel-plugin']!), '1.2.0');
      await host.install(
        await host.fetchGithub(host.sourceOf(installed['rel-plugin']!)!),
      );
      final updated = host.plugins.firstWhere((p) => p.id == 'rel-plugin');
      expect(updated.manifest.version, '1.2.0');
      expect(host.updateOf(updated), isNull);

      await expectLater(
        host.fetchGithub('https://github.com/o/missing'),
        throwsA(isA<PluginException>()),
      );
    });
  });

  group('Penna 接口', () {
    late PennaApiServer server;
    late int port;
    final calls = <(String, String?)>[];

    setUp(() async {
      calls.clear();
      server = PennaApiServer((tool, args, source) async {
        calls.add((tool, source));
        return {'draft': 'D'};
      });
      await server.open(0);
      port = server.port!;
      server.grants['read'] = (
        tools: pennaToolsFor(['draft.read']),
        source: '插件A',
      );
    });
    tearDown(() => server.close());

    test('没令牌、令牌不对、网页里发来的都拒绝', () async {
      final codes = <int>[];
      await _post(port, _callTool('draft_get'), status: codes.add);
      await _post(
        port,
        _callTool('draft_get'),
        token: 'nope',
        status: codes.add,
      );
      await _post(
        port,
        _callTool('draft_get'),
        token: 'read',
        origin: 'https://evil.example',
        status: codes.add,
      );
      expect(codes, [401, 401, 403]);
      expect(calls, isEmpty);
    });

    test('配对:用户允许才给令牌,拒绝回 403,外面网站的不问', () async {
      final asked = <(String, String)>[];
      var allow = true;
      server.onPair = (origin, name) async {
        asked.add((origin, name));
        return allow ? 'read' : null;
      };
      Future<(int, String)> pair(String origin) async {
        final client = HttpClient();
        try {
          final req = await client.postUrl(
            Uri.parse('http://127.0.0.1:$port/pair'),
          );
          req.headers
            ..set('Origin', origin)
            ..contentType = ContentType.json;
          req.write(jsonEncode({'name': 'SillyTavern'}));
          final res = await req.close();
          return (res.statusCode, await res.transform(utf8.decoder).join());
        } finally {
          client.close();
        }
      }

      final (code, body) = await pair('http://127.0.0.1:8000');
      expect(code, 200);
      expect(jsonDecode(body), {'token': 'read'});
      expect(asked.single, ('http://127.0.0.1:8000', 'SillyTavern'));
      allow = false;
      expect((await pair('http://localhost:8000')).$1, 403);
      expect((await pair('https://evil.example')).$1, 403);
      expect(asked, hasLength(2));
    });

    test('本机网页(SillyTavern)带令牌能调,先回预检、回复带允许跨域的头', () async {
      final client = HttpClient();
      try {
        final pre =
            await (await client.openUrl(
                    'OPTIONS',
                    Uri.parse('http://127.0.0.1:$port/mcp'),
                  )
                  ..headers.set('Origin', 'http://127.0.0.1:8000'))
                .close();
        expect(pre.statusCode, 204);
        expect(
          pre.headers.value('access-control-allow-origin'),
          'http://127.0.0.1:8000',
        );
        expect(
          pre.headers.value('access-control-allow-headers'),
          contains('authorization'),
        );
        await pre.drain<void>();
      } finally {
        client.close();
      }
      final body = await _post(
        port,
        _callTool('draft_get'),
        token: 'read',
        origin: 'http://localhost:8000',
      );
      expect((body['result'] as Map)['structuredContent'], {'draft': 'D'});
      expect(calls.single.$1, 'draft_get');
    });

    test('只列出、只让调令牌声明过的工具', () async {
      final list = await _post(port, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/list',
      }, token: 'read');
      final tools = (list['result'] as Map)['tools'] as List;
      expect([for (final t in tools) (t as Map)['name']], ['draft_get']);

      final denied = await _post(port, _callTool('draft_set'), token: 'read');
      expect((denied['result'] as Map)['isError'], isTrue);

      final ok = await _post(port, _callTool('draft_get'), token: 'read');
      expect((ok['result'] as Map)['structuredContent'], {'draft': 'D'});
      expect(calls, [('draft_get', '插件A')]);
    });
  });

  test('常驻连接:按编号对回复,服务端的 ping 有回应,取消后等的那边收到「已取消」', () async {
    final fromServer = StreamController<List<int>>();
    final toServer = StreamController<List<int>>();
    final sent = <Map<String, Object?>>[];
    toServer.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => sent.add((jsonDecode(l) as Map).cast()));
    final session = McpSession(fromServer.stream, toServer.sink);
    void reply(Object json) =>
        fromServer.add(utf8.encode('${jsonEncode(json)}\n'));

    final a = session.start('tools/list', null);
    final b = session.start('tools/call', {'name': 'x'});
    reply({'jsonrpc': '2.0', 'id': 99, 'method': 'ping'});
    reply({
      'jsonrpc': '2.0',
      'id': b.id,
      'result': {'n': 2},
    });
    final aFailed = expectLater(a.result, throwsA(isA<McpException>()));
    session.cancel(a.id);
    expect(await b.result, {'n': 2});
    await aFailed;
    await pumpEventQueue();
    expect(sent.any((m) => m['id'] == 99 && m['result'] != null), isTrue);
    expect(sent.any((m) => m['method'] == 'notifications/cancelled'), isTrue);
    await session.close();
  });

  test('工具结果:文字是 JSON 就用它,mcp 2.x 包成 {result: 字符串} 的也拆开', () {
    const json = '{"message": "ok"}';
    expect(
      mcpResultJson({
        'content': [
          {'type': 'text', 'text': json},
        ],
        'structuredContent': {'result': json},
      }),
      {'message': 'ok'},
    );
    expect(
      mcpResultJson({
        'content': <Object>[],
        'structuredContent': {'result': json},
      }),
      {'message': 'ok'},
    );
    expect(
      mcpResultJson({
        'content': [
          {'type': 'text', 'text': 'not json'},
        ],
        'structuredContent': {'images': <String>[]},
      }),
      {'images': <String>[]},
    );
  });

  test('只带内容的插件:装上带进 Skill、Preset、工作流,卸载时一起删掉', () async {
    final host = _host();
    await host.load();
    final zip = _zip({
      'demo/plugin.json': _manifest({
        'contents': {
          'skills': ['skills/tips.md'],
          'presets': ['presets/story.json'],
          'workflows': ['workflows/flux.json'],
        },
      }),
      'demo/skills/tips.md': '---\nname: 演示技巧\ndescription: 测试\n---\n正文',
      'demo/presets/story.json': jsonEncode({
        'name': '演示 Preset',
        'systemPrompt': 'hi',
      }),
      'demo/workflows/flux.json':
          '{"1": {"class_type": "KSampler", "inputs": {}}}',
    });
    final pkg = await host.inspect(zip);
    expect(pkg.manifest.hasServer, isFalse);
    await host.install(pkg);

    final cfg = host.config.config;
    expect(host.plugins.single.id, 'demo-plugin');
    expect(host.skills.all.any((s) => s.name == '演示技巧'), isTrue);
    expect(cfg.presets.any((p) => p.name == '演示 Preset'), isTrue);
    expect([for (final f in cfg.comfy.flows) f.name], contains('flux'));

    await host.uninstall(host.plugins.single);
    final after = host.config.config;
    expect(host.plugins, isEmpty);
    expect(host.skills.all.any((s) => s.name == '演示技巧'), isFalse);
    expect(after.presets.any((p) => p.name == '演示 Preset'), isFalse);
    expect(after.comfy.flows.any((f) => f.name == 'flux'), isFalse);
  });

  test('从文件夹装:复制一份进去,.git、缓存和日志不带;没有 plugin.json 不收', () async {
    final host = _host();
    await host.load();
    final dir = Directory.systemTemp.createTempSync('penna-plugin-dir');
    void put(String path, String text) => (File(
      '${dir.path}/$path',
    )..createSync(recursive: true)).writeAsStringSync(text);
    put('plugin.json', _manifest({}));
    put('skills/tips.md', '---\nname: 文件夹技巧\ndescription: 测试\n---\n正文');
    put('.git/HEAD', 'ref');
    put('server/__pycache__/x.pyc', 'x');
    put('plugin.log', 'old');
    final pkg = await host.inspectFolder(dir);
    expect(pkg.files.keys.toSet(), {'plugin.json', 'skills/tips.md'});
    await host.install(pkg);
    final into = host.plugins.single.dir.path;
    expect(into, isNot(dir.path), reason: '装的是复制的那份');
    expect(File('$into/skills/tips.md').existsSync(), isTrue);
    expect(Directory('$into/.git').existsSync(), isFalse);
    await expectLater(
      host.inspectFolder(Directory('${dir.path}/skills')),
      throwsA(isA<PluginException>()),
    );
  });

  test('教 Penna 认节点的插件:装上、开着才认,工作流一起进列表;停用这个插件就不认', () async {
    final host = _host();
    await host.load();
    final dir = Directory.systemTemp.createTempSync('penna-plugin-dir');
    File('${dir.path}/plugin.json').writeAsStringSync(
      File('test/fixtures/snapref-plugin.json')
          .readAsStringSync()
          .replaceFirst('"minPenna": "1.0.5"', '"minPenna": "1.0.0"'),
    );
    File('${dir.path}/workflows/SnapRef Moss.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        File('test/fixtures/snapref-moss.json').readAsStringSync(),
      );
    expect(host.nodeSupports, isEmpty);
    final pkg = await host.inspectFolder(dir);
    expect(pkg.manifest.hasServer, isFalse);
    await host.install(pkg);
    expect(host.nodeSupports.map((n) => n.type), [
      'SnapRefMoss',
      'SnapRefSimple',
    ]);
    expect(
      host.config.config.comfy.flows.map((f) => f.name),
      contains('SnapRef Moss'),
    );
    await host.setEnabled(host.plugins.single, false);
    expect(host.nodeSupports, isEmpty);
    await host.setEnabled(host.plugins.single, true);
    await host.uninstall(host.plugins.single);
    expect(host.nodeSupports, isEmpty);
    expect(host.config.config.comfy.flows, isEmpty);
  });

  test('补全插件交回的结果:换掉的字数不超过光标前的,没东西就是 null', () {
    final c = PluginCompletion.parse({
      'replace': 99,
      'items': [
        {'text': 'long hair, ', 'label': 'long hair', 'hint': '长发', 'count': 5},
        {'label': '没有 text 的不要'},
      ],
    }, 2)!;
    expect(c.replace, 2);
    expect(c.items, [
      (text: 'long hair, ', label: 'long hair', hint: '长发', count: 5),
    ]);
    expect(PluginCompletion.parse({'note': ' 下载中 '}, 3)!.note, '下载中');
    expect(PluginCompletion.parse({}, 3), isNull);
  });

  test('插件包里有跳出目录的路径时整包拒收', () async {
    final host = _host();
    await host.load();
    final zip = _zip({'plugin.json': _manifest({}), '../evil.txt': 'x'});
    await expectLater(host.inspect(zip), throwsA(isA<PluginException>()));
  });

  test('回调端口被占用时报告原因,释放后可重启,并发刷新不换端口', () async {
    final host = _host();
    addTearDown(host.stopAll);
    final busy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => busy.close(force: true));
    final port = busy.port;
    host.config.update(host.config.config.copyWith(pluginApiPort: port));
    await host.install(
      await host.inspect(
        _zip({
          'plugin.json': _manifest({
            'server': {
              'command': 'dart',
              'args': ['server/main.dart'],
            },
            'permissions': ['draft.read'],
          }),
          'server/main.dart': _server,
        }),
      ),
    );
    final p = host.plugins.single;
    await _until(() => p.run != PluginRun.starting);
    expect(p.run, PluginRun.failed);
    expect(p.problem, contains('$port'));
    expect(host.apiPort, isNull);
    await busy.close(force: true);
    await Future.wait([host.restart(p), host.refreshApi()]);
    expect(p.run, PluginRun.running);
    expect(host.apiPort, port);
    await host.setEnabled(p, false);
    expect(host.apiPort, isNull);
    final blocked = File('${host.dataRoot.path}/${p.id}');
    await Directory(blocked.path).delete();
    await blocked.create();
    await host.setEnabled(p, true);
    expect(p.run, PluginRun.failed);
    expect(p.problem, isNotEmpty);
    await blocked.delete();
    await host.restart(p);
    expect(p.run, PluginRun.running);
    await host.stopAll();
    expect(p.run, PluginRun.off);
    expect(host.apiPort, isNull);
  });

  test('带程序的插件:启动、钩子、按钮、Agent 工具、回头调 Penna 接口', () async {
    final host = _host();
    host.onApi = (tool, args, source) async => {'draft': 'D from $source'};
    // 由系统分配空闲端口,避免占用或保留端口让真子进程回调失败。
    host.config.update(host.config.config.copyWith(pluginApiPort: 0));
    await host.load();
    addTearDown(host.stopAll);
    final zip = _zip({
      'plugin.json': _manifest({
        'server': {
          'command': 'dart',
          'args': ['server/main.dart'],
        },
        'permissions': [
          'hook.afterImage',
          'hook.beforeQueue',
          'agent.tools',
          'draft.read',
          'image.backend',
        ],
        'settings': [
          {'key': 'who', 'label': '名字', 'type': 'string', 'default': 'cat'},
          {'key': 'token', 'label': '令牌', 'type': 'secret'},
          {
            'key': 'steps',
            'label': '步数',
            'type': 'number',
            'min': 1,
            'max': 50,
            'default': 23,
          },
          {
            'key': 'mode',
            'label': '模型',
            'type': 'choice',
            'options': ['V5 Full', 'V4.5 Full'],
          },
          {
            'key': 'refs',
            'label': '参考图',
            'type': 'list',
            'toggle': true,
            'fields': [
              {'key': 'image', 'label': '图', 'type': 'image'},
              {
                'key': 'strength',
                'label': '强度',
                'type': 'number',
                'min': 0,
                'max': 1,
                'default': 0.6,
                'when': {'mode': 'V4.5 Full'},
              },
            ],
          },
        ],
        'backend': {
          'name': '假出图',
          'settings': ['who', 'steps', 'mode', 'refs'],
          'folds': [
            {
              'label': '机密',
              'settings': ['token'],
            },
          ],
          'prompt': '人物各写一段',
        },
        'ui': [
          {
            'id': 'echo',
            'where': 'image.menu',
            'label': '打招呼',
            'tool': 'ui_echo',
          },
        ],
      }),
      'server/main.dart': _server,
    });
    await host.install(await host.inspect(zip));
    final p = host.plugins.single;
    await _until(() => p.run != PluginRun.starting && p.run != PluginRun.off);
    expect(p.run, PluginRun.running, reason: p.problem);

    // 安装或卸载别的包不应重启现有进程,也不能丢掉它的管理句柄。
    final other = await host.inspect(
      _zip({
        'plugin.json': _manifest({'id': 'extra-plugin'}),
      }),
    );
    await host.install(other);
    expect(host.plugins.firstWhere((item) => item.id == p.id), same(p));
    await host.uninstall(host.plugins.firstWhere((item) => item.id != p.id));
    expect(host.plugins.single, same(p));
    final image = await host.afterImage((
      name: 'a.png',
      bytes: Uint8List.fromList([1, 2]),
    ), 'prompt');
    expect(image.bytes, [1, 2, 33]);

    final wf = await host.beforeQueue({
      '1': {'class_type': 'KSampler'},
    }, 'prompt');
    expect(wf.containsKey('added'), isTrue);

    final spot = host.buttonsAt('image.menu').single;
    final pressed = host.press(spot.plugin, spot.button, {
      'path': 'x',
      'form': {'who': 'Penna'},
    });
    expect(await pressed.result, {'message': 'hi Penna'});

    // 给 Agent 的只有普通工具,钩子和按钮的不给。
    final names = [for (final t in host.agentTools) t.tool.name];
    expect(names, containsAll(['shout', 'ask_penna']));
    expect(
      names.where((n) => n.startsWith('hook_') || n.startsWith('ui_')),
      isEmpty,
    );
    expect(await host.callTool(p, 'shout', {'text': 'hello'}), 'HELLO');

    // 插件拿自己的令牌回头调 Penna:声明过的能调,没声明的不行。
    expect(await host.callTool(p, 'ask_penna', {}), contains('D from 演示'));
    expect(await host.callTool(p, 'ask_forbidden', {}), contains('isError'));

    // 设置项经环境变量交给插件程序。
    await _until(
      () => p.log.existsSync() && p.log.readAsStringSync().contains('setting='),
    );
    expect(p.log.readAsStringSync(), contains('setting=cat'));

    // 出图后端:没选它时走 ComfyUI;选了就交给它,眼前的设置(令牌也在)跟着参数过去。
    expect(host.backends.single, p);
    expect(host.generateVia('a cat'), isNull);
    final token = p.manifest.settings.firstWhere((f) => f.key == 'token');
    host.setValue(p, token, 'pst-secret-xyz', restart: false);
    expect(
      host.config.config.secrets[pluginSecretKey(p.id, 'token')],
      'pst-secret-xyz',
    );
    expect(
      jsonEncode(host.config.config.toJson()),
      isNot(contains('pst-secret')),
    );
    host.config.update(host.config.config.copyWith(imageBackend: p.id));
    expect(host.backendNote, '人物各写一段');
    // 面板顶上那一行:插件按眼前的设置给。
    expect(host.hasStatus(p), isTrue);
    host.refreshStatus(p);
    await _until(() => host.statusOf(p) != null);
    final status = host.statusOf(p)!;
    expect((status.text, status.warn), ('Anlas cat', true));
    expect(status.items, [(text: 'Anlas cat', tone: 'warn')]);
    // 插件估的预计时间:出图队列里显示,从问到那一刻往下减。
    expect(status.eta, const Duration(seconds: 90));
    final left = host.laneEta(p.id)!;
    expect(left <= const Duration(seconds: 90), isTrue);
    expect(left > const Duration(seconds: 80), isTrue);
    // 按钮点的是「出图」(ComfyUI)时排队记的是空串:面板里选着插件也不交给它。
    expect(
      host.generateVia('a cat', settings: host.backendSnapshot('')),
      isNull,
    );
    final made = await host.generateVia(
      'a cat',
      settings: host.backendSnapshot(),
      width: 832,
      height: 1216,
      draft: '【角色·A】a cat',
    )!;
    final sent = jsonDecode(utf8.decode(made.single.bytes)) as Map;
    expect(sent['prompt'], 'a cat');
    expect(sent['draft'], '【角色·A】a cat');
    expect(sent['width'], 832);
    expect(sent['settings'], {
      'who': 'cat',
      'token': 'pst-secret-xyz',
      'steps': 23,
      'mode': 'V5 Full',
      'refs': <Object?>[],
    });
    // 原图另存进 Penna_Image 下当天的文件夹(档案库「图片」读这里)。
    final kept = Directory(await host.originalsRoot!())
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => !f.path.endsWith(promptIndexName))
        .toList();
    expect(kept, hasLength(1));
    // 文件夹名带插件名的后缀,分得清是谁出的;卡片上关了「出图存到本地」就不存。
    final name = p.manifest.backend!.nameIn('en');
    expect(kept.single.parent.path, endsWith('_$name'));
    // 提示词记在旁边的小文件里。
    expect(readPromptIndex(kept.single.parent.path).values, ['a cat']);
    expect(kept.single.readAsBytesSync(), made.single.bytes);
    expect(p.run, PluginRun.running, reason: '面板里改设置不重启插件');

    // 设置里的图另附一张长边 256 的 WebP 缩略图(网站上传参考图要带),键是原图路径;关掉的那张不给。
    final big = File(
      '${Directory.systemTemp.createTempSync('penna-ref').path}/ref.png',
    )..writeAsBytesSync(img.encodePng(img.Image(width: 600, height: 300)));
    final refsField = p.manifest.settings.firstWhere((f) => f.key == 'refs');
    host.setValue(p, refsField, [
      {'_id': '1', 'image': big.path, 'strength': 0.6},
      {'_id': '2', 'image': 'off.png', '_on': false},
    ], restart: false);
    final withRef = await host.generateVia(
      'a dog',
      settings: host.backendSnapshot(),
    )!;
    final thumbs =
        (jsonDecode(utf8.decode(withRef.single.bytes)) as Map)['thumbs'] as Map;
    expect(thumbs.keys, [big.path]);
    final thumb = img.decodeWebP(
      base64Decode('${thumbs[big.path]}'.split(',').last),
    )!;
    expect((thumb.width, thumb.height), (256, 128));

    // Agent 改面板里的参数:数字夹在范围里,选项不分大小写,列表里的一项按第几项改;
    // 文字、图片、眼前藏着的项不让改;一处不对就都不改。
    final refs = p.manifest.settings.firstWhere((f) => f.key == 'refs');
    host.setValue(p, refs, [
      {'_id': '1', 'image': 'a.png', 'strength': 0.6},
    ], restart: false);
    Object? now(String key) =>
        host.valueOf(p, p.manifest.settings.firstWhere((f) => f.key == key));
    expect(host.backendSettingsForAgent, contains('steps=23(步数;1~50)'));
    expect(
      host.backendSettingsForAgent,
      contains('mode=V5_Full(模型;V5_Full|V4.5_Full)'),
    );
    expect(host.backendSettingsForAgent, isNot(contains('strength=0.6(')));
    expect(host.backendSettingsForAgent, isNot(contains('who=')));
    final done = host.applyBackendSet('steps=99 mode=V6')!;
    expect(done.problem, contains('V5_Full|V4.5_Full'), reason: '一处不对,整条不改');
    expect(now('steps'), 23);
    expect(host.applyBackendSet('mode=v4.5_full')!.problem, isNull);
    expect(now('mode'), 'V4.5 Full');
    expect(host.backendSettingsForAgent, contains('refs.1(参考图 1): on=true'));
    expect(host.backendSettingsForAgent, contains('strength=0.6(0~1)'));
    final ok = host.applyBackendSet(
      'steps=99 refs.1.strength=0.85 refs.1.on=false',
    )!;
    expect(ok.problem, isNull);
    expect(now('steps'), 50);
    expect(now('refs'), [
      {'_id': '1', 'image': 'a.png', 'strength': 0.85, '_on': false},
    ]);
    expect(host.applyBackendSet('who=dog')!.problem, isNotNull);
    expect(host.applyBackendSet('refs.2.strength=1')!.problem, isNotNull);
    expect(host.applyBackendSet('refs.1.image=b.png')!.problem, isNotNull);
    expect(now('who'), 'cat');

    final who = p.manifest.settings.firstWhere((f) => f.key == 'who');
    host.setValue(p, who, 'dog');
    host.setValue(p, who, 'fox');
    await _until(() => p.log.readAsStringSync().contains('setting=fox'));
    expect(p.log.readAsStringSync(), isNot(contains('setting=dog')));
    expect(p.log.readAsStringSync(), contains('setting=fox'));
    host.setValue(p, who, 'mouse');
    await host.setEnabled(p, false);
    expect(p.run, PluginRun.off);
    expect(host.buttonsAt('image.menu'), isEmpty);
    // 关掉插件后,之前排队的设置重启也不能把程序叫醒。
    expect(host.apiPort, isNull);
    // 选了它却没在跑:报错,不悄悄换回 ComfyUI。
    await expectLater(
      host.generateVia('x', settings: host.backendSnapshot()),
      throwsA(isA<ComfyException>()),
    );
  }, timeout: const Timeout(Duration(seconds: 120)));
}

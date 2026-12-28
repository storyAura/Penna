import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// 对外接口默认的端口(避开 ComfyUI 的 8188)。
const defaultPennaApiPort = 47860;

/// 一个请求最大多少字节。
const _maxBody = 10 << 20;

/// Penna 接口的一个工具:名字、说明、参数表、要哪个权限(规范第 5 节)。
typedef PennaApiTool = ({
  String name,
  String description,
  Map<String, Object?> schema,
  String permission,
});

final List<PennaApiTool> pennaApiTools = [
  (
    name: 'comfy_generate',
    description:
        'Generate images with Penna\'s ComfyUI queue. Waits until done and '
        'returns {"images": [file paths]}.',
    schema: {
      'type': 'object',
      'properties': {
        'prompt': {'type': 'string', 'description': 'Positive prompt'},
        'workflow': {
          'type': 'string',
          'description': 'Workflow name; omit to use the current one',
        },
        'count': {'type': 'integer', 'minimum': 1, 'maximum': 8},
        'inline': {
          'type': 'boolean',
          'description': 'Also return the files as base64 in "data"',
        },
      },
      'required': ['prompt'],
    },
    permission: 'comfy.generate',
  ),
  (
    name: 'story_illustrate',
    description:
        "Illustrate a piece of story (e.g. a roleplay reply) through Penna's "
        'workspace chat: the agent writes the prompt into a new page of the '
        '"SillyTavern" series with the current preset, then the current '
        'workflow generates. Waits until done and returns '
        '{"prompt": "...", "images": [file paths]}.',
    schema: {
      'type': 'object',
      'properties': {
        'text': {'type': 'string', 'description': 'The story text'},
        'context': {
          'type': 'string',
          'description': 'Background such as the character description',
        },
        'ask': {
          'type': 'string',
          'description':
              "The user's own message before the story; the agent reads it "
              'first to know what the user wants to see',
        },
        'inline': {
          'type': 'boolean',
          'description': 'Also return the files as base64 in "data"',
        },
      },
      'required': ['text'],
    },
    permission: 'story.illustrate',
  ),
  (
    name: 'draft_get',
    description:
        'Read the current page of Penna\'s workspace: series, page, draft '
        '(the sectioned text) and prompt (the final prompt).',
    schema: {'type': 'object', 'properties': <String, Object?>{}},
    permission: 'draft.read',
  ),
  (
    name: 'draft_set',
    description:
        'Propose a new draft for the current page. It becomes a pending '
        'change the user accepts or rejects.',
    schema: {
      'type': 'object',
      'properties': {
        'draft': {'type': 'string'},
        'note': {'type': 'string', 'description': 'One-line note'},
      },
      'required': ['draft'],
    },
    permission: 'draft.write',
  ),
];

/// 替接口做事:[tool] 是工具名,[source] 是谁调的(插件名,外部的是 null)。
/// 返回 JSON 结果;做不成时抛 [PennaApiError]。
typedef PennaApiCall = Future<Map<String, Object?>> Function(
  String tool,
  Map<String, Object?> args,
  String? source,
);

/// 工具做不成,[message] 交还给调用方。
class PennaApiError implements Exception {
  const PennaApiError(this.message);

  final String message;
}

/// 一把令牌能做什么:能用的工具,和调用方的名字(外部的是 null)。
typedef PennaApiGrant = ({Set<String> tools, String? source});

/// 随机令牌(32 字节,十六进制)。
String newPennaToken() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 32; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// 有了这些权限能用哪些工具。
Set<String> pennaToolsFor(Iterable<String> permissions) => {
  for (final t in pennaApiTools)
    if (permissions.contains(t.permission)) t.name,
};

/// Penna 在本机开的 MCP 接口(Streamable HTTP,无状态,只回普通 JSON;规范第 5、9 节)。
/// 只听 127.0.0.1,每个请求要带一把认得的令牌。网页里发来的(带 Origin)只收本机网页的
/// (SillyTavern 这类开在 127.0.0.1 / localhost 上的),外面网站的一律拒绝。
class PennaApiServer {
  PennaApiServer(this._call);

  final PennaApiCall _call;
  HttpServer? _server;

  /// 认得的令牌 → 能做什么。插件的令牌每次启动换一把,对外的那把在设置里。
  final grants = <String, PennaApiGrant>{};

  /// 配对:本机的程序或网页(SillyTavern 扩展)不带令牌来要一把,由这里决定给不给
  /// ([origin] 是网页的来源,不是网页时是空的;[name] 是它自报的名字)。没接上就一律不给。
  Future<String?> Function(String origin, String name)? onPair;

  /// 正在听的端口;没开是 null。
  int? get port => _server?.port;

  /// 开在 [port] 上(已经开在这个端口就不动)。开不了时抛 [SocketException]。
  Future<void> open(int port) async {
    if (_server != null && (port == 0 || _server!.port == port)) return;
    await close();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    server.listen((r) => unawaited(_handle(r)), onError: (Object _) {});
  }

  Future<void> close() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final res = request.response;
    try {
      final origin = request.headers.value('origin');
      if (origin != null) {
        if (!_localPage(origin)) {
          return await _status(res, HttpStatus.forbidden);
        }
        res.headers
          ..set('Access-Control-Allow-Origin', origin)
          ..set(HttpHeaders.varyHeader, 'Origin');
        // 浏览器带令牌发请求前先问一声(预检)。
        if (request.method == 'OPTIONS') {
          res.headers
            ..set('Access-Control-Allow-Methods', 'POST')
            ..set('Access-Control-Allow-Headers', 'authorization, content-type')
            ..set('Access-Control-Max-Age', '600');
          return await _status(res, HttpStatus.noContent);
        }
      }
      if (request.uri.path == '/pair' && request.method == 'POST') {
        return await _pairWith(request, origin ?? '');
      }
      if (request.uri.path != '/mcp') {
        return await _status(res, HttpStatus.notFound);
      }
      if (request.method != 'POST') {
        return await _status(res, HttpStatus.methodNotAllowed);
      }
      final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      final grant = auth.startsWith('Bearer ')
          ? grants[auth.substring(7).trim()]
          : null;
      if (grant == null) return await _status(res, HttpStatus.unauthorized);
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > _maxBody) {
          return await _status(res, HttpStatus.requestEntityTooLarge);
        }
      }
      final Object? message;
      try {
        message = jsonDecode(utf8.decode(bytes));
      } on FormatException {
        return await _reply(res, _error(null, -32700, 'Parse error'));
      }
      if (message is! Map) {
        return await _reply(res, _error(null, -32600, 'Invalid'));
      }
      final id = message['id'];
      // 通知不用回。
      if (id == null) return await _status(res, HttpStatus.accepted);
      final params = message['params'] is Map
          ? (message['params'] as Map).cast<String, Object?>()
          : const <String, Object?>{};
      return await _reply(
        res,
        await _answer(id, '${message['method']}', params, grant),
      );
    } on Object catch (e) {
      debugPrint('Penna 接口出错:${e.runtimeType}');
      try {
        return await _status(res, HttpStatus.internalServerError);
      } on Object {
        // 回复已经发出去一半,不管了。
      }
    }
  }

  Future<Map<String, Object?>> _answer(
    Object id,
    String method,
    Map<String, Object?> params,
    PennaApiGrant grant,
  ) async {
    Map<String, Object?> ok(Object result) => {
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    };
    switch (method) {
      case 'initialize':
        return ok({
          'protocolVersion': params['protocolVersion'] ?? '2025-03-26',
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': 'Penna', 'version': '1'},
        });
      case 'ping':
        return ok(const <String, Object?>{});
      case 'tools/list':
        return ok({
          'tools': [
            for (final t in pennaApiTools)
              if (grant.tools.contains(t.name))
                {
                  'name': t.name,
                  'description': t.description,
                  'inputSchema': t.schema,
                },
          ],
        });
      case 'tools/call':
        final name = '${params['name']}';
        if (!grant.tools.contains(name)) {
          return ok(_toolError('Not allowed: $name'));
        }
        final args = params['arguments'] is Map
            ? (params['arguments'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
        try {
          final result = await _call(name, args, grant.source);
          return ok({
            'content': [
              {'type': 'text', 'text': jsonEncode(result)},
            ],
            'structuredContent': result,
          });
        } on PennaApiError catch (e) {
          return ok(_toolError(e.message));
        }
      default:
        return _error(id, -32601, 'Method not found');
    }
  }

  /// `POST /pair`,正文 `{"name": "SillyTavern"}`:给了回 `{"token": …}`,不给回 403。
  Future<void> _pairWith(HttpRequest request, String origin) async {
    final res = request.response;
    final body = await utf8.decoder.bind(request).join();
    if (body.length > 4096) {
      return _status(res, HttpStatus.requestEntityTooLarge);
    }
    var name = '';
    try {
      final m = jsonDecode(body);
      if (m is Map && m['name'] is String) name = (m['name'] as String).trim();
    } on FormatException {
      // 没写名字也行。
    }
    final token = await onPair?.call(origin, name.isEmpty ? origin : name);
    if (token == null) return _status(res, HttpStatus.forbidden);
    return _reply(res, {'token': token});
  }

  /// 本机开的网页:http(s)://127.0.0.1、localhost、[::1],端口不限。
  static bool _localPage(String origin) {
    final host = Uri.tryParse(origin)?.host;
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  static Map<String, Object?> _toolError(String message) => {
    'content': [
      {'type': 'text', 'text': message},
    ],
    'isError': true,
  };

  static Map<String, Object?> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  static Future<void> _reply(HttpResponse res, Map<String, Object?> body) {
    res.headers.contentType = ContentType.json;
    res.add(utf8.encode(jsonEncode(body)));
    return res.close();
  }

  static Future<void> _status(HttpResponse res, int code) {
    res.statusCode = code;
    return res.close();
  }
}

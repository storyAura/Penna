import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/cli_provider.dart';
import 'package:penna/core/harness/providers/codex_models.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';

import 'fixtures.dart';

class _Catalog extends FakeProcess {
  _Catalog(this.reply) {
    _in.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final m = jsonDecode(line) as Map;
            sent.add(m);
            if (!m.containsKey('id')) return;
            emit({'method': 'notice'});
            if (m['method'] == 'initialize') {
              emit({'id': m['id'], 'result': {}});
            } else {
              final result = reply(m['params']);
              if (result != null) emit({'id': m['id'], ...result});
            }
          },
          onDone: () {
            _out.close();
            super.exit(0);
          },
        );
  }
  final Map? Function(Map) reply;
  final sent = <Map>[];
  final _in = StreamController<List<int>>();
  final _out = StreamController<List<int>>();
  @override
  late final stdin = IOSink(_in);
  @override
  Stream<List<int>> get stdout => _out.stream;
  void emit(Map m) => _out.add(utf8.encode('${jsonEncode(m)}\n'));
}

void main() {
  test('只握手和拉取可见文字模型,保留 default,分页去重,关掉进程输入', () async {
    final cli = _Catalog(
      (p) => {
        'result': p['cursor'] == null
            ? {
                'data': [
                  {'model': 'one'},
                  {'model': 'hidden', 'hidden': true},
                  {
                    'id': 'audio',
                    'inputModalities': ['audio'],
                  },
                ],
                'nextCursor': 'page2',
              }
            : {
                'data': [
                  {'model': 'one'},
                  {'id': 'two'},
                ],
              },
      },
    );
    expect(await listCodexModels(start: () async => cli), [
      'default',
      'one',
      'two',
    ]);
    expect(await cli.exitCode, 0);
    expect(cli.sent.map((m) => m['method']), [
      'initialize',
      'initialized',
      'model/list',
      'model/list',
    ]);
    expect(cli.sent.last['params'], {
      'cursor': 'page2',
      'includeHidden': false,
    });
    expect(await cliModels(protocolClaudeCode), ['haiku', 'opus', 'sonnet']);
  });

  test('空目录不伪装为 default;重复游标、无响应与 RPC 失败不回显隐私', () async {
    final empty = _Catalog(
      (_) => {
        'result': {'data': []},
      },
    );
    expect(await listCodexModels(start: () async => empty), isEmpty);
    for (final cli in [
      _Catalog(
        (_) => {
          'result': {'data': [], 'nextCursor': 'stuck'},
        },
      ),
      _Catalog(
        (_) => {
          'error': {'message': 'private'},
        },
      ),
      _Catalog((_) => null),
    ]) {
      await expectLater(
        listCodexModels(
          start: () async => cli,
          timeout: const Duration(milliseconds: 200),
        ),
        throwsA(
          isA<LlmException>().having(
            (e) => e.message,
            '本地说明',
            isNot(contains('private')),
          ),
        ),
      );
      expect(await cli.exitCode, 0);
    }
  });
}

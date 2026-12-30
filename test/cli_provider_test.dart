import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/cli_process.dart'
    show cliProtocolLines, readCliStderr;
import 'package:penna/core/harness/providers/cli_provider.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';

LlmRequest _req(String protocol, {String model = 'opus', String? effort}) =>
    LlmRequest(
      protocol: protocol,
      baseUrl: '',
      model: model,
      apiKey: '',
      effort: effort,
      messages: const [
        {'role': 'system', 'content': 'SYS'},
        {'role': 'user', 'content': '画只猫'},
        {'role': 'assistant', 'content': '好'},
        {'role': 'user', 'content': '再画只狗'},
      ],
      images: {
        3: [
          (mime: 'image/png', bytes: Uint8List.fromList([1, 2])),
        ],
      },
    );

void main() {
  test('Claude Code:系统提示另放,工具全关;对话拼成一段,图跟在后面', () {
    final req = _req(protocolClaudeCode, effort: 'high');
    final args = claudeCliArgs(req, 'sys.txt');
    expect(args, containsAllInOrder(['--system-prompt-file', 'sys.txt']));
    expect(args, containsAllInOrder(['--tools', '']));
    expect(args, containsAllInOrder(['--model', 'opus']));
    expect(args, containsAllInOrder(['--effort', 'high']));
    expect(cliSystem(req), 'SYS');

    final line = jsonDecode(claudeCliInput(req)) as Map;
    final content = line['message']['content'] as List;
    final text = content.first['text'] as String;
    expect(text, isNot(contains('SYS')));
    expect(text, contains('<user>\n画只猫\n</user>'));
    expect(text.indexOf('再画只狗'), greaterThan(text.indexOf('画只猫')));
    expect(content.last['source']['data'], base64Encode([1, 2]));
  });

  test('Codex:系统提示写进输入;default 不传模型;图走 -i', () {
    final req = _req(protocolCodex, model: cliDefaultModel);
    final args = codexCliArgs(req, ['a.png']);
    expect(args, isNot(contains('-m')));
    expect(args.sublist(args.length - 3), ['-', '-i', 'a.png']);
    expect(
      cliTranscript(req, withSystem: true),
      startsWith('<instructions>\nSYS'),
    );
  });

  test('读 Claude Code 的流:字、用量、出错', () {
    expect(
      parseClaudeCliLine(
        '{"type":"stream_event","event":{"type":"content_block_delta",'
        '"delta":{"type":"text_delta","text":"hi"}}}',
      ).delta,
      'hi',
    );
    final done = parseClaudeCliLine(
      '{"type":"result","is_error":false,"usage":{"input_tokens":2,'
      '"cache_creation_input_tokens":700,"cache_read_input_tokens":10,'
      '"output_tokens":4}}',
    );
    expect(done.usage, (input: 712, cached: 10, output: 4));
    expect(done.error, isNull);
    final failed = parseClaudeCliLine(
      '{"type":"result","is_error":true,"result":"Not logged in · Please run /login"}',
    );
    expect(
      cliProblem(protocolClaudeCode, failed.error!),
      contains('claude 登录'),
    );
    expect(parseClaudeCliLine('not json').delta, isNull);
  });

  test('读 Codex 的流:回复、用量、出错', () {
    expect(
      parseCodexLine(
        '{"type":"item.completed","item":{"id":"1","type":"agent_message","text":"好"}}',
      ).delta,
      '好',
    );
    expect(
      parseCodexLine(
        '{"type":"turn.completed","usage":{"input_tokens":5,'
        '"cached_input_tokens":1,"output_tokens":2}}',
      ).usage,
      (input: 5, cached: 1, output: 2),
    );
    expect(
      parseCodexLine('{"type":"turn.failed","error":{"message":"boom"}}').error,
      'boom',
    );
    expect(
      cliProblem(protocolCodex, 'unexpected status 401 Unauthorized'),
      contains('codex login'),
    );
  });

  test('订阅重连只由同次 turn.completed 解除，不吞掉真正的失败', () {
    final recovered = CodexCliTurn();
    const notice = '{"type":"error","message":"Reconnecting... 2/2"}';
    const done = '{"type":"turn.completed","usage":{"input_tokens":22}}';
    recovered.read(notice);
    final text = recovered.read(
      '{"type":"item.completed","item":{"type":"agent_message","text":"完成"}}',
    );
    expect(text.delta, '完成');
    expect(recovered.error, isNotNull);
    expect(recovered.read(done).usage!.input, 22);
    expect(recovered.error, isNull);
    final failed = CodexCliTurn()..read(notice);
    failed.read('{"type":"turn.failed","error":{"message":"disconnected"}}');
    failed.read(done);
    expect(failed.error, 'disconnected');
  });

  test('诊断按行区分 UTF-8 和系统编码，允许中文跨块', () async {
    final local = systemEncoding.encode('拒绝访问。');
    final bytes = [...utf8.encode('启动失败\n'), ...local, 13, 10];
    final detail = await readCliStderr(
      Stream.fromIterable([
        for (final byte in bytes) [byte],
      ]),
    );
    expect(detail, '启动失败\n${systemEncoding.decode(local)}');
    expect(
      cliProblem(protocolCodex, detail, local: true),
      'Codex CLI: $detail',
    );
    expect(cliProblem(protocolCodex, '401'), contains('codex login'));
    final clean = cliProblem(
      protocolCodex,
      '无法连接 Bearer sample-key api_key=fake-key',
    );
    expect(clean, contains('无法连接'));
    expect(clean, isNot(contains('sample-key')));
    expect(clean, isNot(contains('fake-key')));
  });

  test('逐行接收 JSON；分块和末行无换行都不丢字，非法字节不能变成回复', () async {
    final first = utf8.encode('{"text":"好"}');
    final output = cliProtocolLines(
      Stream.fromIterable([
        first.sublist(0, 10),
        [...first.sublist(10), 13, 10, ...utf8.encode('{"id":2}\n{"id":3}')],
      ]),
      protocolCodex,
    );
    expect(await output.map(jsonDecode).toList(), [
      {'text': '好'},
      {'id': 2},
      {'id': 3},
    ]);
    final broken = cliProtocolLines(
      Stream.value([...utf8.encode('{"private":"'), 255, 34, 125]),
      protocolCodex,
    );
    await expectLater(
      broken.toList(),
      throwsA(
        isA<LlmException>().having(
          (e) => e.message,
          '不回显损坏的协议数据',
          isNot(contains('private')),
        ),
      ),
    );
  });

  test('Antigravity:系统提示和旧对话写进没有工具的角色,最后一句另发,动作全拒', () {
    final req = LlmRequest(
      protocol: protocolAntigravity,
      baseUrl: '',
      model: 'gemini-4-carbon',
      apiKey: '',
      effort: 'high',
      messages: _req('').messages,
    );
    final role = antigravityRoleFile(req);
    expect(role, startsWith('---\nname: penna\n'));
    expect(role, contains('\ntools: []\nexcludeDefaultComponents: true\n---'));
    expect(role, contains('SYS'));
    expect(role, contains('<user>\n画只猫\n</user>'));
    expect(role, isNot(contains('再画只狗')));
    expect(jsonDecode(antigravityCliInput(req)), {
      'event': 'user',
      'message': {'content': '再画只狗'},
    });
    final args = antigravityCliArgs(req);
    expect(args, containsAllInOrder(['--agent', 'penna']));
    expect(args, containsAllInOrder(['--model', 'gemini-4-carbon']));
    expect(args, containsAllInOrder(['--effort', 'high']));
    final settings = jsonDecode(args[args.indexOf('--settings') + 1]) as Map;
    expect(
      settings['permissions']['deny'],
      containsAll(['read_file(*)', 'write_file(*)', 'command(*)']),
    );
    // 模型名里已经写了强度的不再传,两样一起给它会报错。
    expect(
      antigravityCliArgs(
        _req(protocolAntigravity, model: 'gemini-4-carbon-low', effort: 'high'),
      ),
      isNot(contains('--effort')),
    );
  });

  test('Antigravity:带图、太长的话发之前就说明白', () {
    Matcher says(String text) => throwsA(
      isA<LlmException>().having((e) => e.message, '', contains(text)),
    );
    expect(() => antigravityCliInput(_req(protocolAntigravity)), says('不支持图片'));
    final long = LlmRequest(
      protocol: protocolAntigravity,
      baseUrl: '',
      model: '',
      apiKey: '',
      messages: [
        {'role': 'user', 'content': '字' * 64000},
      ],
    );
    expect(() => antigravityCliInput(long), says('太长'));
  });

  test('读 Antigravity 的流:字、用量(缓存加进输入)、出错、对话编号', () {
    const id = 'c9119310-81d2-441a-8b3e-c028b77d6fdf';
    const delta =
        '{"event":"step_update","step_update":{"conversation_id":"$id",'
        '"step_index":1,"state":"ACTIVE","step_type":"agent_response","text_delta":"好"}}';
    expect(parseAntigravityLine(delta).delta, '好');
    expect(antigravityConversation(delta), id);
    expect(antigravityConversation('{"conversation_id":""}'), isNull);
    expect(
      parseAntigravityLine(
        '{"event":"step_update","step_update":{"step_type":"user_input","state":"DONE"}}',
      ).delta,
      isNull,
    );
    final done = parseAntigravityLine(
      '{"event":"result","result":{"status":"SUCCESS","response":"好",'
      '"usage":{"input_tokens":713,"output_tokens":507,"thinking_tokens":503,'
      '"cache_read_tokens":100,"total_tokens":1220}}}',
    );
    expect(done.usage, (input: 813, cached: 100, output: 507));
    expect(done.error, isNull);
    expect(
      parseAntigravityLine(
        '{"event":"result","result":{"status":"ERROR","response":"","error":"boom"}}',
      ).error,
      'boom',
    );
    expect(
      cliProblem(protocolAntigravity, 'authentication required'),
      contains('agy login'),
    );
    expect(
      cliProblem(
        protocolAntigravity,
        'flag provided but not defined: -input-format',
        local: true,
      ),
      contains('agy update'),
    );
  });

  test('Antigravity 的模型名单:同一个模型的几档强度合成一个', () {
    expect(
      parseAntigravityModels(
        'Fetching available models...\n'
        'gemini-4-carbon-medium\tGemini Carbon (Medium)\n'
        'gemini-4-carbon-high\tGemini Carbon (High)\n'
        'gemini-pro-orchestrator\tOrchestrator (Carbon)\n'
        'claude-opus-5-5-low\n',
      ),
      [
        cliDefaultModel,
        'gemini-4-carbon',
        'gemini-pro-orchestrator',
        'claude-opus-5-5',
      ],
    );
  });

  test('设置里存得住这几种协议', () {
    for (final p in [protocolClaudeCode, protocolCodex, protocolAntigravity]) {
      final l = LlmProfile(
        id: 'x',
        name: 'x',
        baseUrl: '',
        model: 'm',
        protocol: p,
      );
      expect(LlmProfile.fromJson(l.toJson()).protocol, p);
    }
  });
}

part of 'cli_provider.dart';

// Antigravity 订阅(2026-12-30 用户要求):调本机装好并登录过的官方命令行 agy,不碰登录令牌
// (条款明文禁止拿令牌在别的程序里用)。条款允许无界面模式和自定义角色,但不许当「纯模型中转」
// 给外部 Agent 用,Penna 很可能算这种;用户看过之后仍要接,所以卡片上写明可能停用。
// 直接问时它每次带 4 万多 token 自己的说明,还会自己读文件、跑命令;所以在临时文件夹里放一个
// 没有工具、去掉自带说明的角色,系统提示写进它的正文(实测只剩约 700 token),再用设置拒掉全部动作。

const _antigravityRole = 'penna';

/// 一条用户消息最多多少字节:实测约 19.1 万字节之后的被它截掉,模型看不到。
const _antigravityMaxMessage = 190000;

/// 不许它动手:角色里没有工具,这里再拦一道。
final _antigravitySettings = jsonEncode({
  'permissions': {
    'deny': [
      for (final action in [
        'read_file',
        'write_file',
        'command',
        'read_url',
        'execute_url',
        'mcp',
      ])
        '$action(*)',
    ],
  },
});

/// 模型名自带强度(gemini-4-carbon-low)时不能再传 --effort,会冲突。
final _effortSuffix = RegExp(r'-(none|low|medium|high|xhigh|max)$');

List<Map<String, String>> _turnsOf(LlmRequest req) => [
  for (final m in req.messages)
    if (m['role'] != 'system') m,
];

/// 角色文件:系统提示和之前的几轮都写在正文里(正文不会被截断),最后一句另外发。
String antigravityRoleFile(LlmRequest req) {
  final turns = _turnsOf(req);
  return [
    '---\nname: $_antigravityRole\ndescription: Penna\ntools: []\n'
        'excludeDefaultComponents: true\n---',
    cliSystem(req),
    if (turns.length > 1) '下面是到现在为止的对话,接着回复用户接下来说的话,只写回复本身。',
    for (final m in turns.take(turns.length - 1))
      '<${m['role']}>\n${m['content'] ?? ''}\n</${m['role']}>',
  ].join('\n\n');
}

List<String> antigravityCliArgs(LlmRequest req) => [
  '-p',
  '',
  '--input-format',
  'stream-json',
  '--output-format',
  'stream-json',
  '--disable-slash-commands',
  // 不连常驻的后台服务:停止时结束这个进程就全停了。
  '--no-server',
  '--agent',
  _antigravityRole,
  '--settings',
  _antigravitySettings,
  if (req.model.isNotEmpty && req.model != cliDefaultModel) ...[
    '--model',
    req.model,
  ],
  if (req.effort case final effort?
      when !_effortSuffix.hasMatch(req.model)) ...[
    '--effort',
    effort,
  ],
];

/// 发给 agy 的那一行:用户最后说的话。图和太长的话它收不了,直接说明白。
String antigravityCliInput(LlmRequest req) {
  if (req.images.values.any((l) => l.isNotEmpty)) {
    throw LlmException(tr('Antigravity 不支持图片,请换用其他接口'));
  }
  final text = _turnsOf(req).lastOrNull?['content'] ?? '';
  if (utf8.encode(text).length > _antigravityMaxMessage) {
    throw LlmException(tr('这条消息太长,Antigravity 收不下'));
  }
  return jsonEncode({
    'event': 'user',
    'message': {'content': text},
  });
}

CliEvent parseAntigravityLine(String line) {
  switch (_json(line)) {
    case {
      'event': 'step_update',
      'step_update': {
        'step_type': 'agent_response',
        'text_delta': final String text,
      },
    }:
      return (delta: text, usage: null, error: null);
    case {'event': 'result', 'result': final Map result}:
      final u = result['usage'];
      return (
        delta: null,
        usage: u is Map
            ? (
                // input_tokens 不含命中缓存的那部分;output_tokens 已含思考。
                input: _n(u['input_tokens']) + _n(u['cache_read_tokens']),
                cached: _n(u['cache_read_tokens']),
                output: _n(u['output_tokens']),
              )
            : null,
        error: result['status'] == 'SUCCESS'
            ? null
            : '${result['error'] ?? result['status']}',
      );
    default:
      return _nothing;
  }
}

/// 模型没有这一档思考强度、或不能调强度:当成接口不收参数,退一档再问。
bool _rejectsEffort(String error) =>
    error.contains('invalid model selection') && error.contains('effort');

Future<Process> _startAntigravity(List<String> args, String cwd) async {
  try {
    return await Process.start('agy', args, workingDirectory: cwd);
  } on ProcessException {
    throw LlmException(tr('没找到 agy 命令:先安装 Antigravity CLI 并登录'));
  }
}

/// `agy models` 的每一行:模型名、制表符、显示名;同一个模型按思考强度分成几行,
/// 强度由 Penna 的「思考强度」管,所以合成一个。
List<String> parseAntigravityModels(String output) => {
  cliDefaultModel,
  for (final line in const LineSplitter().convert(output))
    if (RegExp(r'^([\w.-]+)(\t|\s*$)').firstMatch(line)?[1] case final name?)
      name.replaceFirst(_effortSuffix, ''),
}.toList();

Future<List<String>> _listAntigravityModels() async {
  final process = await _startAntigravity([
    'models',
  ], Directory.systemTemp.path);
  process.stdin.close().ignore();
  final errors = readCliStderr(process.stderr);
  try {
    final (lines, code) = await (
      cliProtocolLines(process.stdout, protocolAntigravity).toList(),
      process.exitCode,
    ).wait.timeout(const Duration(seconds: 30));
    final models = parseAntigravityModels(lines.join('\n'));
    if (code == 0 && models.length > 1) return models;
  } on TimeoutException {
    process.kill();
    throw LlmException(tr('模型接口超时'));
  }
  throw LlmException(
    cliProblem(protocolAntigravity, await errors, local: true),
  );
}

final _conversationId = RegExp(
  r'"conversation_id":"([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})"',
);

/// 这一行里的对话编号;不是完整的编号返回 null。
String? antigravityConversation(String line) =>
    _conversationId.firstMatch(line)?[1];

/// agy 没有「不存记录」的开关:每问一句它就存一场对话。问完按编号删掉自己刚建的那一场。
/// **[id] 一定要是完整的编号**:不带编号的 clean 会去清别的对话。
Future<void> _forgetAntigravity(String id) async {
  try {
    await Process.run('agy', ['conversations', 'clean', '--yes', id]);
  } on ProcessException {
    // 删不掉只是历史里多一条。
  }
}

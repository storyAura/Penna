import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/comfy_runner.dart';

/// 「编辑工作流」(2026-12-14 用户要求):整页内嵌 ComfyUI 自己的画布,打开的是侧栏选着的工作流,
/// 改了自动存回 Penna。第一次切到这一页才开网页,离开后让它歇着(不占显卡和处理器)。
///
/// 只有 Windows 能内嵌(系统自带的 WebView2);别的系统在浏览器里打开,
/// 存了由 [ComfySync.syncFlow] 同步回来。和网页传话的脚本是 `assets/comfy/penna-editor.js`。
class FlowEditorPage extends StatefulWidget {
  const FlowEditorPage({
    super.key,
    required this.active,
    required this.runner,
    required this.prompt,
  });

  /// 眼前是不是这一页。
  final bool active;
  final ComfyRunner runner;

  /// 眼前的最终提示词:在画布上点「运行」时填进 `{{prompt}}`。
  final String Function() prompt;

  @override
  State<FlowEditorPage> createState() => _FlowEditorPageState();
}

/// 离开这一页多久后让网页歇着(等它把最后的改动传完)。
const _restAfter = Duration(seconds: 2);

/// 离开多久后把网页关掉(它要占近 1 GB 内存),再进来重新打开。
const _closeAfter = Duration(minutes: 5);

/// 放一个工作流上去最多等多久。
const _openWait = Duration(seconds: 20);

/// 一份画布的内容,不算看到哪、放多大这些:一样就不用重新放一遍。
String _signature(String text) {
  try {
    final json = jsonDecode(text);
    if (json is! Map) return text;
    return jsonEncode({
      for (final MapEntry(:key, :value) in json.entries)
        if (!const {'extra', 'revision', 'id', 'version'}.contains(key))
          key: value,
    });
  } on FormatException {
    return text;
  }
}

/// 浏览器内核只能设一次数据放哪。
Future<void>? _environment;

class _FlowEditorPageState extends State<FlowEditorPage> {
  WebviewController? _web;
  final _subs = <StreamSubscription<Object?>>[];

  /// 网页开的是哪台。
  String? _url;

  /// 网页里的脚本接上了。
  bool _ready = false;
  bool _opening = false;

  /// 打不开的原因。
  String? _error;

  /// 画布上放着哪个工作流、什么内容([_signature])。
  (String, String)? _shown;

  /// 画布上的改动存没存上:存上的时刻,或者为什么没存。
  DateTime? _savedAt;
  String? _problem;

  /// 用户在 ComfyUI 里切到了别的标签页:那一页的路径。
  String? _foreign;

  Timer? _rest;

  /// 等网页报「放好了」。
  Completer<void>? _opened;

  ComfyRunner get runner => widget.runner;

  @override
  void initState() {
    super.initState();
    runner.addListener(_sync);
    runner.config.addListener(_sync);
    if (widget.active) _enter();
  }

  @override
  void didUpdateWidget(FlowEditorPage old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) widget.active ? _enter() : _leave();
  }

  @override
  void dispose() {
    runner.removeListener(_sync);
    runner.config.removeListener(_sync);
    _rest?.cancel();
    _close();
    super.dispose();
  }

  void _enter() {
    _rest?.cancel();
    if (!Platform.isWindows) return;
    final web = _web;
    if (web == null) {
      unawaited(_start());
    } else {
      unawaited(web.resume().then((_) => _sync()));
    }
  }

  void _leave() {
    final web = _web;
    if (web == null || !_ready) return;
    unawaited(_run('window.__penna?.flush()'));
    _rest = Timer(_restAfter, () {
      unawaited(web.suspend());
      _rest = Timer(_closeAfter, () => setState(_close));
    });
  }

  /// 关掉网页,把内存还回去。
  void _close() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _web?.dispose();
    _web = null;
    _ready = false;
    _shown = null;
    _foreign = null;
    _problem = null;
  }

  /// 开网页。失败写进 [_error],页面上给「重试」。
  Future<void> _start() async {
    final web = _web = WebviewController();
    setState(() => _error = null);
    try {
      final local = Platform.environment['LOCALAPPDATA'];
      await (_environment ??= WebviewController.initializeEnvironment(
        userDataPath: local == null ? null : '$local\\Penna\\webview2',
      ));
      await web.initialize();
      await web.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await web.setBackgroundColor(const Color(0xFF1A1A1A));
      await web.addScriptToExecuteOnDocumentCreated(
        await rootBundle.loadString('assets/comfy/penna-editor.js'),
      );
      _subs
        ..add(web.webMessage.listen(_onMessage))
        ..add(
          web.onLoadError.listen((_) {
            if (mounted) setState(() => _error = tr('打不开 ComfyUI 的网页'));
          }),
        );
      if (_web != web) return;
      await _load(web);
      if (mounted) setState(() {});
    } on PlatformException {
      _fail(web, tr('没有装 WebView2,先在浏览器里打开'));
    } on MissingPluginException {
      _fail(web, tr('没有装 WebView2,先在浏览器里打开'));
    }
  }

  void _fail(WebviewController web, String why) {
    _environment = null;
    if (!mounted || _web != web) return;
    setState(() {
      _close();
      _error = why;
    });
  }

  Future<void> _load(WebviewController web) {
    _ready = false;
    _shown = null;
    _foreign = null;
    _problem = null;
    _url = runner.config.config.comfy.server.url;
    return web.loadUrl(_url!);
  }

  /// 重新打开网页(ComfyUI 重启过、卡住了)。
  Future<void> _retry() async {
    setState(() => _error = null);
    final web = _web;
    if (web == null) return _start();
    await _load(web);
    if (mounted) setState(() {});
  }

  Future<Object?> _run(String js) async {
    try {
      return await _web?.executeScript(js);
    } on PlatformException catch (e) {
      debugPrint('编辑工作流:脚本没跑成(${e.code})');
      return null;
    }
  }

  void _onMessage(Object? message) {
    if (!mounted || message is! Map) return;
    switch (message['type']) {
      case 'ready':
        // 网页自己刷新过也会再报一次:画布上是空的,重新放。
        _ready = true;
        _shown = null;
        _sync();
        setState(() {});
      case 'opened':
        _opened?.complete();
        _opened = null;
      case 'change':
        final key = message['key'], text = message['text'];
        if (key is! String || text is! String) return;
        // 存之前先记下:存的时候会通知到 [_sync],别又放一遍。
        if (_shown?.$1 == key) _shown = (key, _signature(text));
        final problem = runner.putCanvas(key, text);
        setState(() {
          _problem = problem;
          if (problem == null) _savedAt = DateTime.now();
        });
      case 'tab':
        setState(
          () => _foreign = message['ours'] == true
              ? null
              : '${message['path'] ?? ''}',
        );
    }
  }

  /// 侧栏换了工作流、改了参数、文件同步过、换了一台:画布跟上。
  void _sync() {
    if (!mounted || !widget.active || _web == null) return;
    final comfy = runner.config.config.comfy;
    if (_url != null && _url != comfy.server.url) {
      unawaited(_retry());
      return;
    }
    if (!_ready || _opening) return;
    unawaited(_run('window.__penna.prompt=${jsonEncode(widget.prompt())}'));
    final flow = comfy.flow;
    if (flow == null) return;
    final want = (flow.id, _signature(flow.text));
    if (want != _shown) unawaited(_show(flow.id, flow.name, flow.text, want));
  }

  Future<void> _show(
    String id,
    String name,
    String text,
    (String, String) want,
  ) async {
    _opening = true;
    if (mounted) setState(() {});
    // 连着文件的开在那个文件的标签页里:在画布上按 Ctrl+S 就存进那个文件。
    final path =
        runner.flowLink?.path.replaceAll(RegExp(r'\.json$'), '') ??
        name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final opened = _opened = Completer<void>();
    // 打开的提示词、路径都当字符串交过去;工作流全文本身就是 JSON。
    await _run(
      'window.__penna.open(${jsonEncode(id)},${jsonEncode(path)},$text);0',
    );
    await opened.future.timeout(_openWait, onTimeout: () => _opened = null);
    _opening = false;
    if (!mounted) return;
    setState(() {
      _shown = want;
      _foreign = null;
      _problem = null;
      _savedAt = null;
    });
    // 放的时候又换了。
    _sync();
  }

  /// 把画布上开着的这个(不是 Penna 里的)加进来。
  Future<void> _adopt() async {
    final got = await _run('window.__penna.current()');
    if (got is! String || !mounted) return;
    final json = jsonDecode(got) as Map;
    final path = '${json['path']}'.replaceFirst('workflows/', '');
    final text = '${json['text']}';
    final name = path.split('/').last.replaceAll(RegExp(r'\.json$'), '');
    final problem = await runner.adoptCanvas(
      name,
      text,
      path: json['saved'] == true ? path : null,
    );
    if (problem != null && mounted) showToast(context, problem, warn: true);
  }

  /// 回到侧栏选着的那个工作流。
  void _back() {
    _shown = null;
    _sync();
  }

  Future<void> _openBrowser() {
    final url = runner.config.config.comfy.server.url;
    return Process.run(
      Platform.isWindows ? 'rundll32' : 'xdg-open',
      Platform.isWindows ? ['url.dll,FileProtocolHandler', url] : [url],
    );
  }

  Future<void> _pickFlow(BuildContext button) async {
    final box = button.findRenderObject()! as RenderBox;
    final flows = runner.flowChoices;
    final picked = await popMenu(
      context,
      box.localToGlobal(Offset(0, box.size.height)),
      [for (final f in flows) f.name],
    );
    final flow = flows.where((f) => f.name == picked).firstOrNull;
    if (flow != null) runner.selectFlow(flow.id);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListenableBuilder(
        listenable: Listenable.merge([runner, runner.config]),
        builder: (context, _) => _bar(),
      ),
      Divider(height: 1, color: PennaColors.border),
      Expanded(child: _body()),
    ],
  );

  Widget _bar() {
    final foreign = _foreign;
    return Container(
      color: PennaColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Builder(
            builder: (button) => PennaButton(
              label: runner.workflowName,
              icon: Icons.account_tree_outlined,
              borderColor: PennaColors.border,
              tooltip: tr('换一个工作流'),
              onPressed: () => _pickFlow(button),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: _status()),
          if (foreign != null) ...[
            PennaButton(
              label: tr('在 Penna 里用它'),
              icon: Icons.add,
              background: PennaColors.primary,
              foreground: Colors.white,
              onPressed: _adopt,
            ),
            const SizedBox(width: 6),
            PennaButton(
              label: tr('回到「{0}」', [runner.workflowName]),
              borderColor: PennaColors.border,
              onPressed: _back,
            ),
            const SizedBox(width: 6),
          ],
          if (Platform.isWindows) ...[
            PennaButton(
              label: tr('重新打开'),
              icon: Icons.refresh,
              borderColor: PennaColors.border,
              onPressed: _retry,
            ),
            const SizedBox(width: 6),
          ],
          PennaButton(
            label: tr('在浏览器里打开'),
            icon: Icons.open_in_new,
            borderColor: PennaColors.border,
            onPressed: _openBrowser,
          ),
        ],
      ),
    );
  }

  Widget _status() {
    final at = _savedAt;
    String two(int n) => '$n'.padLeft(2, '0');
    final name = _foreign?.split('/').last.replaceAll(RegExp(r'\.json$'), '');
    final problem = _problem;
    final text = name != null
        ? tr('正在看「{0}」', [name])
        : problem != null
        ? tr('这样还用不了,没存:{0}', [problem])
        : !_ready || _opening
        ? ''
        : at == null
        ? tr('改了自动存进 Penna')
        : tr('已存进 Penna · {0}', ['${two(at.hour)}:${two(at.minute)}']);
    return Tooltip(
      message: text,
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          color: problem != null && name == null
              ? PennaColors.diffDelText
              : PennaColors.slate500,
        ),
      ),
    );
  }

  Widget _body() {
    if (!Platform.isWindows) return _notice(tr('在浏览器里改好保存,Penna 自动更新'));
    if (_error case final error?) return _notice(error, retry: true);
    final web = _web;
    if (web == null || !web.value.isInitialized) return _notice('');
    return Stack(
      fit: StackFit.expand,
      children: [
        Webview(
          web,
          // 界面放大时跟着放大,画布不糊。
          scaleFactor: MediaQuery.devicePixelRatioOf(context),
        ),
        if (!_ready) _notice(''),
      ],
    );
  }

  /// 盖在画布那块上的话;[text] 空着是正在打开。
  Widget _notice(String text, {bool retry = false}) => ColoredBox(
    color: PennaColors.bg,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text.isEmpty)
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Text(text, style: TextStyle(color: PennaColors.slate500)),
          const SizedBox(height: 12),
          if (text.isEmpty)
            Text(
              tr('正在打开 ComfyUI'),
              style: TextStyle(fontSize: 12, color: PennaColors.slate400),
            )
          else if (retry)
            PennaButton(
              label: tr('重试'),
              icon: Icons.refresh,
              borderColor: PennaColors.border,
              onPressed: _retry,
            ),
        ],
      ),
    ),
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../../../core/harness/comfy_canvas.dart';
import '../../../core/harness/comfyui.dart' show NodeSpecs;
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../../data/models/comfy_settings.dart' show ComfyFlow;
import '../studio/comfy_runner.dart';
import 'flow_canvas.dart';

/// 「编辑工作流」(2026-12-14 用户要求,实验性功能):整页改侧栏选着的工作流。改的先是草稿,
/// 点「保存修改」才换上(同日用户要求要确认)。
/// 两种改法,顶栏切换(`AppConfig.flowWeb`):
///
/// - 模拟画布([FlowCanvas],默认):Penna 自己画,不用打开 ComfyUI;
/// - ComfyUI 网页:内嵌它自己的画布。第一次用才开网页,离开后让它歇着(不占显卡和处理器)。
///   只有 Windows 能内嵌(系统自带的 WebView2);别的系统在浏览器里打开,存了由
///   [ComfySync.syncFlow] 同步回来。和网页传话的脚本是 `assets/comfy/penna-editor.js`。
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

  /// 模拟画布上的工作流,和它是哪个、什么内容(同 [_shown])。
  FlowDoc? _doc;
  (String, String)? _docOf;

  /// 眼前这台的节点资料;还没读过是 null。
  NodeSpecs? _specs;

  late bool _wasWeb = _useWeb;

  /// 改了还没点「保存修改」的:工作流 id → 开始改时的全文、改成的样子。换到别的工作流、
  /// 换改法、离开这一页都留着。
  // ponytail: 只在内存里,关掉软件就没了。
  final _drafts = <String, ({String start, String text})>{};

  /// 画布上该放的:有草稿放草稿。
  String _textOf(ComfyFlow flow) {
    final draft = _drafts[flow.id];
    if (draft == null) return flow.text;
    // 已经一样了(在 ComfyUI 里按 Ctrl+S 存过、同步回来了)。
    if (_signature(draft.text) == _signature(flow.text)) {
      _drafts.remove(flow.id);
      return flow.text;
    }
    return draft.text;
  }

  /// 画布上改过:记成草稿。
  void _note(String id, String text) {
    final flow = runner.config.config.comfy.flows
        .where((f) => f.id == id)
        .firstOrNull;
    if (flow == null) return;
    setState(() {
      _drafts[id] = (start: _drafts[id]?.start ?? flow.text, text: text);
      _problem = runner.checkCanvas(text);
    });
  }

  /// 眼前工作流的草稿。
  ({String start, String text})? get _draft =>
      _drafts[runner.config.config.comfy.flow?.id];

  void _save() {
    final id = runner.config.config.comfy.flow?.id, draft = _draft;
    if (id == null || draft == null) return;
    // 先拿掉草稿再存:存的时候会通知到 [_sync]。
    _drafts.remove(id);
    final problem = runner.saveCanvas(id, start: draft.start, text: draft.text);
    if (problem != null) _drafts[id] = draft;
    setState(() {
      _problem = problem;
      if (problem == null) _savedAt = DateTime.now();
    });
  }

  void _discard() {
    setState(() {
      _drafts.remove(runner.config.config.comfy.flow?.id);
      _problem = null;
    });
    _sync();
  }

  /// 用 ComfyUI 网页改(不是模拟画布)。
  bool get _useWeb => runner.config.config.flowWeb;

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
    if (!_useWeb) return _syncDoc();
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
        // 画布上已经是这样了,别又放一遍。
        if (_shown?.$1 == key) _shown = (key, _signature(text));
        _note(key, text);
      case 'tab':
        setState(
          () => _foreign = message['ours'] == true
              ? null
              : '${message['path'] ?? ''}',
        );
    }
  }

  /// 模拟画布跟上侧栏选着的工作流;节点资料没读过、换了一台时先读。
  void _syncDoc() {
    unawaited(
      runner.nodeSpecs().then((specs) {
        if (!mounted || identical(specs, _specs)) return;
        setState(() => _specs = specs);
        _doc?.specs = specs;
        _showDoc();
      }),
    );
    if (_specs != null) _showDoc();
  }

  void _showDoc() {
    final flow = runner.config.config.comfy.flow;
    final text = flow == null ? '' : _textOf(flow);
    final want = flow == null ? null : (flow.id, _signature(text));
    if (!mounted || want == _docOf) return;
    setState(() {
      _doc = flow == null
          ? null
          : FlowDoc.parse(text, specs: _specs ?? const {});
      if (_docOf?.$1 != want?.$1) _savedAt = null;
      _docOf = want;
      _problem = _draft == null ? null : runner.checkCanvas(text);
    });
  }

  /// 模拟画布上改完一步:记进草稿。
  void _docChanged() {
    final id = _docOf?.$1, text = _doc?.text;
    if (id == null || text == null) return;
    // 画布上已经是这样了,别又重读一遍(会丢撤销)。
    _docOf = (id, _signature(text));
    _note(id, text);
  }

  /// 换一种改法。
  void _setWeb(bool web) {
    final config = runner.config;
    if (web == config.config.flowWeb) return;
    config.update(config.config.copyWith(flowWeb: web));
  }

  /// 侧栏换了工作流、改了参数、文件同步过、换了一台:画布跟上。
  void _sync() {
    if (!mounted || !widget.active) return;
    if (_wasWeb != _useWeb) {
      _wasWeb = _useWeb;
      setState(() {
        _problem = null;
        _savedAt = null;
      });
      // 离开网页时把最后的改动传完;传回来会再通知到这里,模拟画布跟着更新。
      if (!_useWeb) _leave();
      return _enter();
    }
    if (!_useWeb) return _syncDoc();
    if (_web == null) return;
    final comfy = runner.config.config.comfy;
    if (_url != null && _url != comfy.server.url) {
      unawaited(_retry());
      return;
    }
    if (!_ready || _opening) return;
    unawaited(_run('window.__penna.prompt=${jsonEncode(widget.prompt())}'));
    final flow = comfy.flow;
    if (flow == null) return;
    final text = _textOf(flow);
    final want = (flow.id, _signature(text));
    if (want != _shown) unawaited(_show(flow.id, flow.name, text, want));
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
      _problem = _draft == null ? null : runner.checkCanvas(text);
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runner.config,
    builder: (context, _) => _page(),
  );

  Widget _page() => Column(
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
    final foreign = _useWeb ? _foreign : null;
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
          const SizedBox(width: 8),
          _modes(),
          const SizedBox(width: 12),
          Expanded(child: _status()),
          if (foreign == null && _draft != null) ...[
            PennaButton(
              label: tr('放弃修改'),
              borderColor: PennaColors.border,
              onPressed: _discard,
            ),
            const SizedBox(width: 6),
            PennaButton(
              label: tr('保存修改'),
              icon: Icons.check,
              background: PennaColors.primary,
              foreground: Colors.white,
              onPressed: _problem == null ? _save : null,
            ),
            const SizedBox(width: 6),
          ],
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
          if (_useWeb && Platform.isWindows) ...[
            PennaButton(
              label: tr('重新打开'),
              icon: Icons.refresh,
              borderColor: PennaColors.border,
              onPressed: _retry,
            ),
            const SizedBox(width: 6),
          ],
          if (_useWeb)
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

  /// 「模拟画布 / ComfyUI 网页」。
  Widget _modes() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (web, label, tip) in [
        (false, tr('模拟画布'), tr('不用打开 ComfyUI')),
        (true, tr('ComfyUI 网页'), tr('要先打开 ComfyUI')),
      ]) ...[
        Tooltip(
          message: tip,
          child: PennaChip(
            label: label,
            selected: web == _useWeb,
            onTap: () => _setWeb(web),
          ),
        ),
        const SizedBox(width: 6),
      ],
    ],
  );

  Widget _status() {
    final at = _savedAt;
    String two(int n) => '$n'.padLeft(2, '0');
    final name = (_useWeb ? _foreign : null)
        ?.split('/')
        .last
        .replaceAll(RegExp(r'\.json$'), '');
    final problem = _problem;
    final text = name != null
        ? tr('正在看「{0}」', [name])
        : problem != null
        ? tr('这样还用不了:{0}', [problem])
        : _draft != null
        ? tr('有修改没保存')
        : (_useWeb ? !_ready || _opening : _doc == null)
        ? ''
        : at == null
        ? tr('改好点「保存修改」')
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

  Widget _simulated() {
    if (runner.config.config.comfy.flow == null) {
      return _notice(tr('还没导入,出图用内置文生图'));
    }
    if (_specs == null) return _notice('');
    final doc = _doc;
    if (doc == null) return _notice(tr('这个工作流读不了,换成 ComfyUI 网页试试'));
    return FlowCanvas(
      doc: doc,
      view: _docOf!.$1,
      onChanged: _docChanged,
      onSave: _problem == null ? _save : null,
    );
  }

  Widget _body() {
    if (!_useWeb) return _simulated();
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
              _useWeb ? tr('正在打开 ComfyUI') : tr('正在读取'),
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

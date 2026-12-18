import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/plugins/plugin_github.dart';
import '../../../core/harness/plugins/plugin_host.dart';
import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../data/services/comfy_images.dart' show cloudImageDir;
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/native_drop.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../plugins/plugin_api.dart';
import '../plugins/plugin_backend_panel.dart' show PluginStatusChip;
import '../plugins/plugin_buttons.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

part 'settings_plugin_market.dart';

/// 安全提醒里每个权限的说法(规范第 6 节)。
Map<String, String> get _permissionText => {
  'agent.tools': tr('让 Agent 调用插件的工具'),
  'hook.beforeQueue': tr('出图前修改工作流'),
  'hook.afterImage': tr('出图后修改图片'),
  'comfy.generate': tr('用 ComfyUI 出图'),
  'image.backend': tr('替 Penna 出图(在右侧栏选用)'),
  'prompt.complete': tr('成稿和对话框里打字时给出补全'),
  'story.illustrate': tr('让 Agent 给故事配图'),
  'draft.read': tr('读取成稿'),
  'draft.write': tr('提交成稿修改(要你采纳)'),
};

const _zipTypes = [
  XTypeGroup(label: 'ZIP', extensions: ['zip']),
];

/// 「设置 → 插件」(2026-12-19 用户要求移出实验性功能、单独一页,一直开着)。
class PluginsPage extends StatelessWidget {
  const PluginsPage({super.key, required this.service});

  final ConfigService service;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeading(tr('插件'), tr('扩展 Penna 的功能')),
      PluginSection(service: service),
    ],
  );
}

/// 装好的插件、安装(docs/plugin-spec.md)。
class PluginSection extends StatefulWidget {
  const PluginSection({super.key, required this.service});

  final ConfigService service;

  @override
  State<PluginSection> createState() => _PluginSectionState();
}

class _PluginSectionState extends State<PluginSection> {
  var _over = false;

  /// 眼下是「插件市场」页签(不然是「已安装」)。
  var _market = false;
  var _busy = false;

  Future<void> _pick() async {
    final file = await openFile(acceptedTypeGroups: _zipTypes);
    if (file != null) await _install(File(file.path));
  }

  Future<void> _install(File zip) => _run((host) => host.inspect(zip));

  /// 选一个插件文件夹,复制一份装进去(2026-12-11 用户要求)。
  Future<void> _pickFolder() async {
    final dir = await getDirectoryPath();
    if (dir != null) await _installFolder(Directory(dir));
  }

  Future<void> _installFolder(Directory dir) =>
      _run((host) => host.inspectFolder(dir));

  /// 填 GitHub 地址,装最新版(2026-12-07 用户要求)。
  Future<void> _fromGithub() async {
    final url = await askName(
      context,
      tr('从 GitHub 安装'),
      '',
      label: tr('GitHub 地址'),
      hint: tr('https://github.com/作者/仓库'),
    );
    if (url == null || url.trim().isEmpty) return;
    await _run((host) => host.fetchGithub(url));
  }

  /// 更新一个从 GitHub 装的插件:取最新版,照样核对、权限变多时提醒。
  Future<void> _update(InstalledPlugin p) async {
    final source = activePlugins?.sourceOf(p);
    if (source != null) await _run((host) => host.fetchGithub(source));
  }

  var _checking = false;

  Future<void> _checkAll() async {
    final host = activePlugins;
    if (host == null || _checking) return;
    setState(() => _checking = true);
    final (:updates, :failed) = await host.checkAllUpdates();
    if (!mounted) return;
    setState(() => _checking = false);
    showToast(
      context,
      [
        updates > 0 ? tr('{0} 个插件有新版本', [updates]) : tr('都是最新的'),
        if (failed > 0) tr('{0} 个没查成', [failed]),
      ].join(' · '),
      warn: failed > 0,
    );
  }

  /// 取一个插件包([get]:本地 zip 或 GitHub),核对、提醒,再装上。
  Future<void> _run(Future<PluginPackage> Function(PluginHost) get) async {
    final host = activePlugins;
    if (host == null || _busy) return;
    setState(() => _busy = true);
    try {
      final pkg = await get(host);
      final m = pkg.manifest;
      // 带程序的:新装、或更新后要的权限变多了,先提醒(规范第 6 节)。
      if (m.hasServer &&
          (pkg.installed == null || pkg.newPermissions.isNotEmpty) &&
          mounted &&
          !await _confirm(pkg)) {
        return;
      }
      await host.install(pkg);
      if (mounted) {
        showToast(
          context,
          pkg.installed == null
              ? tr('已安装「{0}」', [m.name])
              : tr('已更新「{0}」', [m.name]),
        );
      }
    } on PluginException catch (e) {
      if (mounted) showToast(context, e.message, warn: true);
    } on FileSystemException {
      if (mounted) showToast(context, tr('读写文件失败'), warn: true);
    } on FormatException {
      if (mounted) showToast(context, tr('GitHub 返回的内容读不出来'), warn: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(PluginPackage pkg) async {
    final m = pkg.manifest;
    final perms = [
      for (final p in pkg.newPermissions) '· ${_permissionText[p] ?? p}',
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          pkg.installed == null
              ? tr('安装「{0}」?', [m.name])
              : tr('更新「{0}」?', [m.name]),
          style: const TextStyle(fontSize: 16),
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('这个插件会在本机运行程序,和你本人一样能读写文件、联网。只安装信得过的来源。'),
                style: TextStyle(fontSize: 13, color: PennaColors.diffDelText),
              ),
              const SizedBox(height: 10),
              Text(
                [
                  if (m.author.isNotEmpty) tr('作者:{0}', [m.author]),
                  if (m.homepage.isNotEmpty) m.homepage,
                ].join('\n'),
                style: hintStyle,
              ),
              if (perms.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(tr('它要:'), style: const TextStyle(fontSize: 13)),
                Text(perms.join('\n'), style: const TextStyle(fontSize: 13)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(pkg.installed == null ? tr('安装') : tr('更新')),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final host = activePlugins;
    if (host == null) return const SizedBox.shrink();
    return PennaDropTarget(
      onHover: (over) => setState(() => _over = over),
      onDrop: (d) {
        final zip = d.files
            .where((f) => f.path.toLowerCase().endsWith('.zip'))
            .firstOrNull;
        if (zip != null) return unawaited(_install(File(zip.path)));
        final folder = d.files
            .where((f) => Directory(f.path).existsSync())
            .firstOrNull;
        if (folder != null) unawaited(_installFolder(Directory(folder.path)));
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([host, widget.service]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              children: [
                PennaChip(
                  label: tr('已安装 · {0}', [host.plugins.length]),
                  selected: !_market,
                  onTap: () => setState(() => _market = false),
                ),
                PennaChip(
                  label: tr('插件市场'),
                  selected: _market,
                  onTap: () => setState(() => _market = true),
                ),
              ],
            ),
            gap,
            if (_market)
              _MarketList(
                host: host,
                busy: _busy,
                onInstall: (repo) =>
                    unawaited(_run((host) => host.fetchGithub(repo))),
              )
            else
              ..._installed(host),
          ],
        ),
      ),
    );
  }

  List<Widget> _installed(PluginHost host) => [
    for (final p in host.plugins) ...[
      _PluginCard(
        key: ValueKey(p.id),
        host: host,
        plugin: p,
        onUpdate: _busy ? null : () => _update(p),
      ),
      gap,
    ],
    for (final MapEntry(:key, :value) in host.broken.entries) ...[
      PennaCard(
        borderColor: PennaColors.diffDelText,
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(key, style: titleStyle),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 12,
                      color: PennaColors.diffDelText,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('删除'),
              iconSize: 18,
              icon: const Icon(Icons.delete_outline),
              color: PennaColors.slate500,
              onPressed: () => host.removeBroken(key),
            ),
          ],
        ),
      ),
      gap,
    ],
    AnimatedContainer(
      duration: Motion.snap,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _over ? PennaColors.primaryBg : null,
        border: Border.all(
          color: _over ? PennaColors.primary : PennaColors.border,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      // 按钮放不下时换行(日文的按钮更长,2026-12-11 用户反馈挤出卡片),
      // 拖放的提示单独一行。
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PennaButton(
                label: _busy ? tr('安装中…') : tr('安装插件'),
                icon: Icons.add,
                background: PennaColors.primary,
                foreground: Colors.white,
                onPressed: _busy ? null : _pick,
              ),
              PennaButton(
                label: tr('从文件夹安装'),
                icon: Icons.folder_open_outlined,
                background: PennaColors.slate100,
                onPressed: _busy ? null : _pickFolder,
              ),
              PennaButton(
                label: tr('从 GitHub 安装'),
                icon: Icons.cloud_download_outlined,
                background: PennaColors.slate100,
                onPressed: _busy ? null : _fromGithub,
              ),
              PennaButton(
                label: _checking ? tr('检查中…') : tr('检查全部更新'),
                icon: Icons.update,
                background: PennaColors.slate100,
                onPressed: _busy || _checking ? null : _checkAll,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(tr('或把插件的 .zip 或文件夹拖到这里'), style: hintStyle),
        ],
      ),
    ),
  ];
}

/// 一个装好的插件:状态、开关、重启、导出、日志、卸载,下面是它的设置项。
/// 一个插件的卡片:名字、状态、几个按钮,下面是它的设置项(默认收起;
/// 出图后端放在右侧栏面板里的那些不在这里重复,2026-12-07 用户要求)。
class _PluginCard extends StatefulWidget {
  const _PluginCard({
    super.key,
    required this.host,
    required this.plugin,
    required this.onUpdate,
  });

  final PluginHost host;
  final InstalledPlugin plugin;

  /// 装最新版(从 GitHub 装的才有用);正在安装别的时是 null。
  final VoidCallback? onUpdate;

  @override
  State<_PluginCard> createState() => _PluginCardState();
}

class _PluginCardState extends State<_PluginCard> {
  bool _open = false;
  bool _checking = false;

  /// 「检测」的结果(出图插件:登录、余额这类通不通);正在检测时 [_testing] 为真。
  PluginStatus? _test;
  bool _testing = false;

  Future<void> _runTest() async {
    setState(() => _testing = true);
    // 刚改了账号时插件停手 1 秒后重启:等它起来再问。
    for (var i = 0; i < 30 && !host.hasStatus(plugin); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final r = await host.checkStatus(plugin);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _test = r ?? PluginStatus.parse({'text': tr('插件没有在运行'), 'warn': true});
    });
  }

  PluginHost get host => widget.host;

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final v = await host.checkUpdate(plugin);
      if (mounted && v == null) showToast(context, tr('已经是最新版'));
    } on PluginException catch (e) {
      if (mounted) showToast(context, e.message, warn: true);
    } on FormatException {
      if (mounted) showToast(context, tr('GitHub 返回的内容读不出来'), warn: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  InstalledPlugin get plugin => widget.plugin;

  String get _status => switch (plugin.run) {
    _ when plugin.manifest.command == null => tr('只带内容'),
    _ when !host.enabled(plugin) => tr('已关闭'),
    PluginRun.starting => tr('启动中…'),
    PluginRun.running => tr('运行中'),
    PluginRun.failed => plugin.problem ?? tr('出错了'),
    PluginRun.off => tr('已停止'),
  };

  Future<void> _export(BuildContext context) async {
    final m = plugin.manifest;
    final to = await getSaveLocation(
      suggestedName: '${m.id}-${m.version}.zip',
      acceptedTypeGroups: _zipTypes,
    );
    if (to == null) return;
    try {
      await host.export(plugin, to.path);
      if (context.mounted) showToast(context, tr('已导出'));
    } on FileSystemException {
      if (context.mounted) showToast(context, tr('导出失败'), warn: true);
    }
  }

  void _openFolder() {
    final dir = plugin.dir.path;
    unawaited(
      Platform.isWindows
          ? Process.run('explorer', [dir])
          : Process.run('xdg-open', [dir]),
    );
  }

  Future<void> _uninstall(BuildContext context) async {
    final ok = await confirmDelete(
      context,
      tr('卸载「{0}」?', [plugin.name]),
      tr('插件文件、它带进来的 Skill / Preset / 工作流和它自己存的数据都会删除。'),
      action: tr('卸载'),
    );
    if (ok) await host.uninstall(plugin);
  }

  @override
  Widget build(BuildContext context) {
    final m = plugin.manifest;
    final on = host.enabled(plugin);
    final failed = on && plugin.run == PluginRun.failed;
    final language = host.config.config.language;
    final inPanel = {
      ...?m.backend?.settings,
      for (final f in m.backend?.folds ?? const <PluginFold>[]) ...f.settings,
    };
    // secret 不进侧栏面板,所以清单里点名了也留在卡片里。
    final settings = [
      for (final f in m.settings)
        if (!inPanel.contains(f.key) || f.type == 'secret') f,
    ];
    // 写了 when 的项只在它点名的设置项取那几个值时显示。
    Object? valueOfKey(String key) {
      final f = m.settings.where((f) => f.key == key).firstOrNull;
      return f == null ? null : host.valueOf(plugin, f);
    }

    return PennaCard(
      borderColor: on ? PennaColors.primaryBorder : PennaColors.border,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        m.name,
                        m.version,
                        if (m.author.isNotEmpty) m.author,
                      ].join(' · '),
                      style: titleStyle,
                    ),
                    Text(m.description, style: hintStyle),
                  ],
                ),
              ),
              if (m.hasServer)
                IconButton(
                  tooltip: tr('重启'),
                  iconSize: 18,
                  icon: const Icon(Icons.refresh),
                  color: PennaColors.slate500,
                  onPressed: on ? () => host.restart(plugin) : null,
                ),
              if (host.sourceOf(plugin) != null)
                IconButton(
                  tooltip: tr('检查更新'),
                  iconSize: 18,
                  icon: const Icon(Icons.update),
                  color: PennaColors.slate500,
                  onPressed: _checking ? null : _check,
                ),
              IconButton(
                tooltip: tr('打开文件夹'),
                iconSize: 18,
                icon: const Icon(Icons.folder_open_outlined),
                color: PennaColors.slate500,
                onPressed: _openFolder,
              ),
              IconButton(
                tooltip: tr('导出'),
                iconSize: 18,
                icon: const Icon(Icons.ios_share_outlined),
                color: PennaColors.slate500,
                onPressed: () => _export(context),
              ),
              IconButton(
                tooltip: tr('卸载'),
                iconSize: 18,
                icon: const Icon(Icons.delete_outline),
                color: PennaColors.slate500,
                onPressed: () => _uninstall(context),
              ),
              if (settings.isNotEmpty)
                IconButton(
                  tooltip: _open ? tr('收起') : tr('设置'),
                  iconSize: 18,
                  icon: AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Motion.of(context, Motion.base),
                    child: const Icon(Icons.expand_more),
                  ),
                  color: PennaColors.slate500,
                  onPressed: () => setState(() => _open = !_open),
                ),
              if (m.hasServer)
                Transform.scale(
                  scale: 0.8,
                  child: Switch(
                    value: on,
                    onChanged: (v) => host.setEnabled(plugin, v),
                  ),
                ),
            ],
          ),
          if (host.sourceOf(plugin) case final source?)
            Text(source, style: hintStyle, overflow: TextOverflow.ellipsis),
          if (host.updateOf(plugin) case final version?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PennaButton(
                  label: tr('更新到 {0}', [version]),
                  icon: Icons.system_update_alt,
                  background: PennaColors.primary,
                  foreground: Colors.white,
                  onPressed: widget.onUpdate,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            _status,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: failed ? PennaColors.diffDelText : PennaColors.accent,
            ),
          ),
          for (final f in _open ? settings : const <PluginField>[])
            if (f.shownFor(valueOfKey)) ...[
              gap,
              PluginFieldInput(
                key: ValueKey(f.key),
                field: f,
                value: host.valueOf(plugin, f),
                language: language,
                onChanged: (v) => host.setValue(plugin, f, v),
              ),
            ],
          if (_open && m.backend != null) ...[
            gap,
            _SaveImagesRow(host: host, plugin: plugin),
          ],
          // 出图插件:填好账号后点一下,看登录、余额通不通(2026-12-11 用户要求)。
          if (_open && on && (m.backend != null || host.hasStatus(plugin))) ...[
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PennaButton(
                  label: tr('检测'),
                  icon: Icons.network_check,
                  background: PennaColors.slate100,
                  onPressed: _testing ? null : _runTest,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _testing
                      ? Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(tr('检测中…'), style: hintStyle),
                        )
                      : Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: [
                              for (final item in _test?.items ?? const [])
                                PluginStatusChip(
                                  text: item.text,
                                  tone: item.tone,
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 出图插件卡片上的「出图存到本地」(同「设置 → ComfyUI」的「云端出图存到本地」,
/// 2026-12-11 用户要求):原图存进 Penna_Image,文件夹名带插件名的后缀;位置和云端的共用。
class _SaveImagesRow extends StatelessWidget {
  const _SaveImagesRow({required this.host, required this.plugin});

  final PluginHost host;
  final InstalledPlugin plugin;

  Future<void> _open() async {
    final dir = await cloudImageDir(host.config.config.comfy.cloudDir);
    Directory(dir).createSync(recursive: true);
    unawaited(Process.run(Platform.isWindows ? 'explorer' : 'xdg-open', [dir]));
  }

  @override
  Widget build(BuildContext context) {
    final suffix = plugin.manifest.backend!.nameIn('en');
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('出图存到本地'), style: const TextStyle(fontSize: 13)),
              Text(
                tr('原图存进 Penna_Image,文件夹名带「_{0}」', [suffix]),
                style: hintStyle,
              ),
            ],
          ),
        ),
        PennaButton(
          label: tr('打开'),
          icon: Icons.folder_open_outlined,
          borderColor: PennaColors.border,
          onPressed: _open,
        ),
        const SizedBox(width: 6),
        Switch(
          value: host.savesImages(plugin),
          onChanged: (v) => host.setSavesImages(plugin, v),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/plugins/plugin_host.dart';
import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/native_drop.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../plugins/plugin_api.dart';
import '../plugins/plugin_buttons.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

/// 安全提醒里每个权限的说法(规范第 6 节)。
Map<String, String> get _permissionText => {
  'agent.tools': tr('让 Agent 调用插件的工具'),
  'hook.beforeQueue': tr('出图前修改工作流'),
  'hook.afterImage': tr('出图后修改图片'),
  'comfy.generate': tr('用 ComfyUI 出图'),
  'image.backend': tr('替 Penna 出图(在右侧栏选用)'),
  'story.illustrate': tr('让 Agent 给故事配图'),
  'draft.read': tr('读取成稿'),
  'draft.write': tr('提交成稿修改(要你采纳)'),
};

const _zipTypes = [
  XTypeGroup(label: 'ZIP', extensions: ['zip']),
];

/// 「设置 → 实验性功能」里插件开着时显示的一块:装好的插件、安装、对外接口(docs/plugin-spec.md)。
class PluginSection extends StatefulWidget {
  const PluginSection({super.key, required this.service});

  final ConfigService service;

  @override
  State<PluginSection> createState() => _PluginSectionState();
}

class _PluginSectionState extends State<PluginSection> {
  var _over = false;
  var _busy = false;

  Future<void> _pick() async {
    final file = await openFile(acceptedTypeGroups: _zipTypes);
    if (file != null) await _install(File(file.path));
  }

  Future<void> _install(File zip) async {
    final host = activePlugins;
    if (host == null || _busy) return;
    setState(() => _busy = true);
    try {
      final pkg = await host.inspect(zip);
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
        if (zip != null) unawaited(_install(File(zip.path)));
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([host, widget.service]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ApiCard(service: widget.service, host: host),
            gap,
            for (final p in host.plugins) ...[
              _PluginCard(key: ValueKey(p.id), host: host, plugin: p),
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
              child: Row(
                children: [
                  PennaButton(
                    label: _busy ? tr('安装中…') : tr('安装插件'),
                    icon: Icons.add,
                    background: PennaColors.primary,
                    foreground: Colors.white,
                    onPressed: _busy ? null : _pick,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(tr('或把插件的 .zip 拖到这里'), style: hintStyle),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一个装好的插件:状态、开关、重启、导出、日志、卸载,下面是它的设置项。
class _PluginCard extends StatelessWidget {
  const _PluginCard({super.key, required this.host, required this.plugin});

  final PluginHost host;
  final InstalledPlugin plugin;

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
          for (final f in m.settings) ...[
            gap,
            PluginFieldInput(
              key: ValueKey(f.key),
              field: f,
              value: host.valueOf(plugin, f),
              language: language,
              onChanged: (v) => host.setValue(plugin, f, v),
            ),
          ],
        ],
      ),
    );
  }
}

/// 对外接口(规范第 9 节):默认关;开着时显示地址和令牌。
class _ApiCard extends StatefulWidget {
  const _ApiCard({required this.service, required this.host});

  final ConfigService service;
  final PluginHost host;

  @override
  State<_ApiCard> createState() => _ApiCardState();
}

class _ApiCardState extends State<_ApiCard> {
  Timer? _portTimer;

  @override
  void dispose() {
    _portTimer?.cancel();
    super.dispose();
  }

  ConfigService get _service => widget.service;

  void _set({bool? on, int? port}) {
    _service.update(
      _service.config.copyWith(pluginApi: on, pluginApiPort: port),
    );
    unawaited(widget.host.refreshApi());
  }

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    showToast(context, tr('已复制'));
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _service.config;
    final url = 'http://127.0.0.1:${cfg.pluginApiPort}/mcp';
    final token = cfg.secrets[pluginApiTokenKey] ?? '';
    final problem = widget.host.apiProblem;
    return PennaCard(
      borderColor: cfg.pluginApi
          ? PennaColors.primaryBorder
          : PennaColors.border,
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('对外接口'), style: titleStyle),
                    Text(tr('本机的其他 Agent 可用 Penna 出图、读写成稿'), style: hintStyle),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: cfg.pluginApi,
                  onChanged: (on) => _set(on: on),
                ),
              ),
            ],
          ),
          if (cfg.pluginApi) ...[
            const SizedBox(height: 8),
            _line(tr('地址'), url, () => _copy(url)),
            _line(
              tr('令牌'),
              token.isEmpty ? '' : '${token.substring(0, 6)}••••••',
              token.isEmpty ? null : () => _copy(token),
              extra: IconButton(
                tooltip: tr('重新生成'),
                iconSize: 16,
                icon: const Icon(Icons.autorenew),
                color: PennaColors.slate500,
                onPressed: widget.host.newApiToken,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
              child: SizedBox(
                width: 160,
                child: PennaField(
                  label: tr('端口'),
                  value: '${cfg.pluginApiPort}',
                  onChanged: (v) {
                    final port = int.tryParse(v.trim());
                    if (port == null || port < 1024 || port > 65535) return;
                    _portTimer?.cancel();
                    _portTimer = Timer(
                      const Duration(milliseconds: 800),
                      () => _set(port: port),
                    );
                  },
                ),
              ),
            ),
          ],
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                problem,
                style: TextStyle(fontSize: 12, color: PennaColors.diffDelText),
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(
    String label,
    String value,
    VoidCallback? copy, {
    Widget? extra,
  }) => Row(
    children: [
      SizedBox(width: 44, child: Text(label, style: hintStyle)),
      Expanded(child: SelectableText(value, style: monoStyle)),
      ?extra,
      IconButton(
        tooltip: tr('复制'),
        iconSize: 16,
        icon: const Icon(Icons.copy_outlined),
        color: PennaColors.slate500,
        onPressed: copy,
      ),
    ],
  );
}

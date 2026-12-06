import 'package:flutter/material.dart';

import '../../../core/harness/plugins/plugin_host.dart';
import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import 'plugin_api.dart';
import 'plugin_fields.dart';

/// 能当出图后端的插件(NovelAI 这类),右侧栏里每个一个图标;没装插件时是空的。
List<InstalledPlugin> pluginBackends() => activePlugins?.backends ?? const [];

/// 出图后端插件的名字(照界面语言)。
String pluginBackendName(InstalledPlugin p, ConfigService config) =>
    p.manifest.backend!.nameIn(config.config.language);

/// 右侧栏里出图后端插件的面板(规范「出图后端」):开关「用它出图」,
/// 下面是清单 backend.settings 点名的设置项。这里改的不重启插件,出图时跟着参数交过去。
class PluginBackendPanel extends StatelessWidget {
  const PluginBackendPanel({
    super.key,
    required this.pluginId,
    required this.config,
  });

  final String pluginId;
  final ConfigService config;

  @override
  Widget build(BuildContext context) {
    final host = activePlugins;
    if (host == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([host, config]),
      builder: (context, _) {
        final p = host.backends.where((p) => p.id == pluginId).firstOrNull;
        if (p == null) {
          return Center(
            child: Text(
              tr('插件没有在运行'),
              style: TextStyle(fontSize: 12, color: PennaColors.slate400),
            ),
          );
        }
        final cfg = config.config;
        final language = cfg.language;
        final fields = {for (final f in p.manifest.settings) f.key: f};
        final backend = p.manifest.backend!;
        List<Widget> rows(List<String> keys) => [
          for (final key in keys)
            // 令牌这类(secret)只在设置页的插件卡片里填,侧栏不放(2026-12-07 用户要求)。
            if (fields[key]!.type != 'secret')
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: PluginCompactField(
                  key: ValueKey('$pluginId.$key'),
                  field: fields[key]!,
                  value: host.valueOf(p, fields[key]!),
                  language: language,
                  onChanged: (v) {
                    host.setValue(p, fields[key]!, v, restart: false);
                    // 改了尺寸、步数这类,预计花费跟着变。
                    host.refreshStatus(
                      p,
                      delay: const Duration(milliseconds: 800),
                    );
                  },
                ),
              ),
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 40),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('用 {0} 出图', [pluginBackendName(p, config)]),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Transform.scale(
                  scale: 0.8,
                  child: Switch(
                    value: cfg.imageBackend == p.id,
                    onChanged: (on) => config.update(
                      cfg.copyWith(imageBackend: on ? p.id : ''),
                    ),
                  ),
                ),
              ],
            ),
            if (host.hasStatus(p)) _StatusLine(host: host, plugin: p),
            const SizedBox(height: 4),
            ...rows(backend.settings),
            for (final fold in backend.folds)
              PluginFoldBox(
                key: ValueKey('$pluginId.fold.${fold.settings.join(',')}'),
                title: PluginBackend.foldLabel(fold, language),
                summary: pluginFoldSummary(
                  [for (final key in fold.settings) fields[key]!],
                  (f) => host.valueOf(p, f),
                  language,
                ),
                children: rows(fold.settings),
              ),
          ],
        );
      },
    );
  }
}

/// 面板顶上那一行(插件的 hook_backend_status:余额、这张预计花多少)和刷新按钮。
/// 第一次画出来时去问一次。
class _StatusLine extends StatefulWidget {
  const _StatusLine({required this.host, required this.plugin});

  final PluginHost host;
  final InstalledPlugin plugin;

  @override
  State<_StatusLine> createState() => _StatusLineState();
}

class _StatusLineState extends State<_StatusLine> {
  @override
  void initState() {
    super.initState();
    widget.host.refreshStatus(widget.plugin);
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.host.statusOf(widget.plugin);
    final style = TextStyle(
      fontSize: 12,
      color: status?.warn == true
          ? PennaColors.diffDelText
          : PennaColors.slate500,
    );
    // 插件用「 · 」隔开的几项各是一段:换行只在两项之间,不把「V5 用量 97%」拆成两行。
    final parts = (status?.text ?? tr('查询中…')).split(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              runSpacing: 2,
              children: [
                for (final (i, part) in parts.indexed)
                  Text(i < parts.length - 1 ? '$part · ' : part, style: style),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: tr('刷新'),
          iconSize: 14,
          visualDensity: VisualDensity.compact,
          color: PennaColors.slate400,
          icon: const Icon(Icons.refresh),
          onPressed: () => widget.host.refreshStatus(widget.plugin),
        ),
      ],
    );
  }
}

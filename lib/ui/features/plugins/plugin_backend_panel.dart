import 'package:flutter/material.dart';

import '../../../core/harness/plugins/plugin_host.dart';
import '../../../core/harness/plugins/plugin_manifest.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'plugin_api.dart';
import 'plugin_buttons.dart';
import 'plugin_fields.dart';
import 'plugin_gallery.dart';

/// 能当出图后端的插件(NovelAI 这类),右侧栏里每个一个图标;没装插件时是空的。
List<InstalledPlugin> pluginBackends() => activePlugins?.backends ?? const [];

/// 出图后端插件的名字(照界面语言)。
String pluginBackendName(InstalledPlugin p, ConfigService config) =>
    p.manifest.backend!.nameIn(config.config.language);

/// 眼前用谁出图:选了出图插件是它的名字,不然是 ComfyUI。
String imageBackendName(ConfigService config) {
  final id = config.config.imageBackend;
  final p = pluginBackends().where((p) => p.id == id).firstOrNull;
  return p == null ? 'ComfyUI' : pluginBackendName(p, config);
}

/// 面板上开着「用它出图」、正在跑的出图插件;没有是 null。开着时各处出图按钮旁多一个用它出的
/// (2026-12-11 用户要求),原来的按钮照旧用 ComfyUI;Agent 出图跟着这个开关走。
InstalledPlugin? activeBackend(ConfigService config) {
  final id = config.config.imageBackend;
  return id.isEmpty
      ? null
      : pluginBackends().where((p) => p.id == id).firstOrNull;
}

/// 出图按钮要跟着重画的:设置(面板开关)和插件(启停)。
Listenable backendListenable(ConfigService config) =>
    Listenable.merge([config, ?activePlugins]);

/// 面板开着出图插件时,在 [context] 那个按钮下面问一句用谁出:返回空串是 ComfyUI、插件 id
/// 是它,点空白处是 null(不出)。没开插件时直接是 ComfyUI。
Future<String?> pickBackend(BuildContext context, ConfigService config) async {
  final p = activeBackend(config);
  if (p == null) return '';
  final box = context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(box.size.bottomLeft(Offset.zero));
  final comfy = tr('用 {0} 出图', ['ComfyUI']);
  final plugin = tr('用 {0} 出图', [pluginBackendName(p, config)]);
  final picked = await popMenu(context, at, [
    plugin,
    comfy,
  ], above: box.localToGlobal(Offset.zero).dy);
  return picked == null ? null : (picked == comfy ? '' : p.id);
}

/// 右侧栏里出图后端插件的面板(规范「出图后端」):开关「用它出图」,
/// 下面是清单 backend.settings 点名的设置项。这里改的不重启插件,出图时跟着参数交过去。
class PluginBackendPanel extends StatelessWidget {
  const PluginBackendPanel({
    super.key,
    required this.pluginId,
    required this.config,
    this.footer,
  });

  /// 用它出图时固定在面板最下面的一条(出图按钮):改完参数不用离开面板就能出一张看。
  final Widget? footer;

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
        // 选项要问过网站才知道的(模型这类):照插件在状态里交来的 choices 列。
        final choices = host.statusOf(p)?.choices ?? const {};
        final fields = {
          for (final f in p.manifest.settings)
            f.key: f.type == 'choice' && choices[f.key] != null
                ? f.withChoices(choices[f.key]!)
                : f,
        };
        final backend = p.manifest.backend!;
        // 清单里写了 when 的项:它点名的那个设置项眼前是那几个值时才显示(换了模型,
        // 只有别的模型才有的参数就收起来)。
        Object? valueOfKey(String key) =>
            fields[key] == null ? null : host.valueOf(p, fields[key]!);
        bool shown(PluginField f) => f.shownFor(valueOfKey);
        List<Widget> rows(List<String> keys) => [
          for (final key in keys)
            // 令牌这类(secret)只在设置页的插件卡片里填,侧栏不放(2026-12-07 用户要求)。
            if (fields[key]!.type != 'secret' && shown(fields[key]!))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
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
        final active = cfg.imageBackend == p.id;
        final main = rows(backend.settings);
        final list = ListView(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 40),
          children: [
            // 开关和状态是一张卡片;开着时卡片是亮的,一眼看得出现在用谁出图。
            AnimatedContainer(
              duration: Motion.of(context, Motion.base),
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
              decoration: BoxDecoration(
                color: active ? PennaColors.primaryBg : PennaColors.card,
                border: Border.all(
                  color: active
                      ? PennaColors.primaryBorder
                      : PennaColors.border,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      SizedBox(
                        height: 30,
                        child: FittedBox(
                          child: Switch(
                            value: active,
                            onChanged: (on) => config.update(
                              cfg.copyWith(imageBackend: on ? p.id : ''),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                  if (host.hasStatus(p)) _StatusLine(host: host, plugin: p),
                ],
              ),
            ),
            for (final s in host.buttonsAt('backend.panel'))
              if (s.plugin.id == p.id)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: PennaButton(
                    label: pluginButtonLabel(s),
                    icon: s.button.view == 'gallery'
                        ? Icons.photo_library_outlined
                        : Icons.extension_outlined,
                    background: PennaColors.card,
                    borderColor: PennaColors.border,
                    onPressed: () => s.button.view == 'gallery'
                        ? showPluginGallery(context, s)
                        : runPluginButton(context, s, const {}),
                  ),
                ),
            if (main.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                decoration: BoxDecoration(
                  color: PennaColors.card,
                  border: Border.all(color: PennaColors.border),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: main,
                ),
              ),
            for (final fold in backend.folds)
              // 里面的项眼前都不显示的折叠块整块不画。
              if (fold.settings.any((key) => shown(fields[key]!)))
                PluginFoldBox(
                  key: ValueKey('$pluginId.fold.${fold.settings.join(',')}'),
                  title: PluginBackend.foldLabel(fold, language),
                  summary: pluginFoldSummary(
                    [
                      for (final key in fold.settings)
                        if (shown(fields[key]!)) fields[key]!,
                    ],
                    (f) => host.valueOf(p, f),
                    language,
                  ),
                  children: rows(fold.settings),
                ),
          ],
        );
        return PluginFieldScope(
          valueOf: valueOfKey,
          pasteDir: host.dataDirOf(p).path,
          emphasis: p.manifest.backend?.emphasis == 'nai',
          child: footer == null || !active
              ? list
              : Column(
                  children: [
                    Expanded(child: list),
                    footer!,
                  ],
                ),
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
    final items = status?.items ?? [(text: tr('查询中…'), tone: '')];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 一项一颗小标签,换行只在两颗之间;刷新按钮一直在右上角。
          Expanded(
            child: Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final item in items)
                  PluginStatusChip(text: item.text, tone: item.tone),
              ],
            ),
          ),
          SizedBox.square(
            dimension: 24,
            child: IconButton(
              tooltip: tr('刷新'),
              iconSize: 14,
              padding: EdgeInsets.zero,
              color: PennaColors.slate500,
              icon: const Icon(Icons.refresh),
              onPressed: () => widget.host.refreshStatus(widget.plugin),
            ),
          ),
        ],
      ),
    );
  }
}

/// 状态里的一项。[tone] 是 good(这张免费这类,绿的)、warn(不够、不支持,红的),其余是平常的。
class PluginStatusChip extends StatelessWidget {
  const PluginStatusChip({super.key, required this.text, required this.tone});

  final String text, tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      'good' => (PennaColors.diffAddText, PennaColors.diffAdd),
      'warn' => (PennaColors.diffDelText, PennaColors.diffDel),
      _ => (PennaColors.slate700, PennaColors.slate100),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: monoStyle.copyWith(fontSize: 11.5, color: fg, height: 1.3),
      ),
    );
  }
}

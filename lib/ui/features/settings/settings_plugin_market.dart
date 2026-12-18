part of 'settings_plugin_section.dart';

/// 插件市场的目录读过一次就留着,切页签回来不再问 GitHub。
List<MarketPlugin>? _marketCache;

const _marketRepo = 'https://github.com/storyAura/Penna-Plugin';

void _openLink(String url) => unawaited(
  Process.run(
    Platform.isWindows ? 'rundll32' : 'xdg-open',
    Platform.isWindows ? ['url.dll,FileProtocolHandler', url] : [url],
  ),
);

/// 「插件市场」页签(2026-12-19 用户从三张样稿里挑的 A:一行一张卡)。
/// 目录是 storyAura/Penna-Plugin 的 index.json,装和更新走「从 GitHub 安装」那条路。
class _MarketList extends StatefulWidget {
  const _MarketList({
    required this.host,
    required this.busy,
    required this.onInstall,
  });

  final PluginHost host;
  final bool busy;
  final void Function(String repo) onInstall;

  @override
  State<_MarketList> createState() => _MarketListState();
}

class _MarketListState extends State<_MarketList> {
  var _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_marketCache == null) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.host.github.market();
      _marketCache = list;
    } on PluginException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final items = _marketCache;
    final language = widget.host.config.config.language;
    final lang = language.startsWith('zh') ? 'zh' : pluginLang(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading && items == null)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(tr('加载中…'), style: hintStyle),
          ),
        if (_error case final error?)
          PennaCard(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    error,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: PennaColors.diffDelText,
                    ),
                  ),
                ),
                PennaButton(
                  label: tr('重试'),
                  icon: Icons.refresh,
                  background: PennaColors.slate100,
                  onPressed: _loading ? null : _load,
                ),
              ],
            ),
          ),
        for (final m in items ?? const <MarketPlugin>[]) ...[
          _MarketCard(
            plugin: m,
            lang: lang,
            installed: widget.host.plugins
                .where((p) => p.id == m.id)
                .firstOrNull,
            update: (p) => widget.host.updateOf(p),
            onInstall: widget.busy ? null : () => widget.onInstall(m.repo),
          ),
          gap,
        ],
        Row(
          children: [
            if (items != null)
              PennaButton(
                label: _loading ? tr('加载中…') : tr('刷新'),
                icon: Icons.refresh,
                background: PennaColors.slate100,
                onPressed: _loading ? null : _load,
              ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _openLink(_marketRepo),
              icon: const Icon(Icons.open_in_new, size: 14),
              label: Text(tr('登记插件'), style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      ],
    );
  }
}

class _MarketCard extends StatelessWidget {
  const _MarketCard({
    required this.plugin,
    required this.lang,
    required this.installed,
    required this.update,
    required this.onInstall,
  });

  final MarketPlugin plugin;
  final String lang;
  final InstalledPlugin? installed;
  final String? Function(InstalledPlugin) update;

  /// 正在装别的时是 null。
  final VoidCallback? onInstall;

  static const _tints = [
    Color(0xFF1E293B),
    Color(0xFFDB2777),
    Color(0xFF0891B2),
    Color(0xFF7C3AED),
    Color(0xFF16A34A),
    Color(0xFFEA580C),
  ];

  @override
  Widget build(BuildContext context) {
    final name = marketText(plugin.name, lang);
    final mine = installed;
    final newer = mine == null ? null : update(mine);
    final tint = _tints[plugin.id.codeUnits.fold(0, (a, b) => a + b) % 6];
    final Widget action;
    if (mine == null) {
      action = PennaButton(
        label: tr('安装'),
        icon: Icons.download_outlined,
        background: PennaColors.primary,
        foreground: Colors.white,
        onPressed: onInstall,
      );
    } else if (newer != null) {
      action = PennaButton(
        label: tr('更新到 {0}', [newer]),
        icon: Icons.system_update_alt,
        background: PennaColors.primary,
        foreground: Colors.white,
        onPressed: onInstall,
      );
    } else {
      action = PennaButton(
        label: tr('已安装 {0}', [mine.manifest.version]),
        background: PennaColors.slate100,
        onPressed: null,
      );
    }
    return PennaCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              marketText(plugin.name, 'en').characters.first.toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(name, style: titleStyle),
                    if (plugin.author.isNotEmpty)
                      Text(plugin.author, style: hintStyle),
                    _Badge(
                      plugin.program ? tr('带程序') : tr('只带内容'),
                      warn: plugin.program,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(marketText(plugin.description, lang), style: hintStyle),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => _openLink(plugin.repo),
            icon: const Icon(Icons.open_in_new, size: 14),
            label: Text(tr('原链接'), style: const TextStyle(fontSize: 12.5)),
          ),
          const SizedBox(width: 4),
          action,
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.warn});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      color: warn ? PennaColors.lock : PennaColors.slate100,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        color: warn ? PennaColors.lockText : PennaColors.slate500,
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/plugins/plugin_host.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

/// 对外接口(规范第 9 节):默认关;开着时显示地址和令牌。放在「设置 → MCP」里,
/// 不跟着「插件」总开关走(2026-12-07 用户要求:对外接口不属于插件)。
class PennaApiCard extends StatefulWidget {
  const PennaApiCard({super.key, required this.service, required this.host});

  final ConfigService service;
  final PluginHost host;

  @override
  State<PennaApiCard> createState() => _ApiCardState();
}

class _ApiCardState extends State<PennaApiCard> {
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

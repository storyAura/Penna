part of 'chat_pane.dart';

/// 「思考强度」卡片底下的生成速度:首选模型是 Codex 订阅时才有,改了直接记进设置。
class _CodexSpeedPicker extends StatelessWidget {
  const _CodexSpeedPicker(this.config);

  final ConfigService config;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: config,
    builder: (context, _) {
      final cfg = config.config;
      final first = cfg.agentChain
          .where((l) => l.models.isNotEmpty)
          .firstOrNull;
      if (first?.protocol != protocolCodex) return const SizedBox.shrink();
      Widget choice(String speed, String label) {
        final active = cfg.codexSpeed == speed;
        return PennaButton(
          key: ValueKey('codex-speed-$speed'),
          label: label,
          icon: speed == 'fast' ? Icons.bolt_rounded : null,
          foreground: active ? PennaColors.primary : PennaColors.slate700,
          background: active ? PennaColors.primaryBg : PennaColors.slate50,
          borderColor: active ? PennaColors.primaryBorder : null,
          onPressed: () {
            if (!active) {
              config.update(config.config.copyWith(codexSpeed: speed));
            }
          },
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 26, color: PennaColors.border),
          Row(
            children: [
              Text(
                tr('生成速度'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('快速需模型支持,可能消耗更多额度'),
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              choice('', tr('跟随 Codex')),
              choice('standard', tr('标准')),
              choice('fast', tr('快速')),
            ],
          ),
        ],
      );
    },
  );
}

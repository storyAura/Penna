import '../../data/models/app_config.dart';

/// 读回复里 `<new-preset>` 的正文:开头一段 `---` 包着 name / base / temperature,
/// 后面整段是系统提示。base 是照着哪个已有的 Preset 做(温度、Top P、工具跟它),
/// 没写或对不上就跟 [fallback](眼前用的那个)。同名的已有 Preset 沿用它的 id,替换时就是改它。
/// 没有名字或系统提示时返回 null。
AgentPreset? presetFromText(
  String text, {
  required List<AgentPreset> all,
  required AgentPreset fallback,
}) {
  final head = RegExp(r'^---\s*\n([\s\S]*?)\n---\s*(?:\n|$)')
      .firstMatch(text.trimLeft());
  if (head == null) return null;
  final fields = <String, String>{
    for (final line in head[1]!.split('\n'))
      if (line.indexOf(':') case final at when at > 0)
        line.substring(0, at).trim().toLowerCase(): line
            .substring(at + 1)
            .trim(),
  };
  final name = fields['name'] ?? '';
  final body = text.trimLeft().substring(head.end).trim();
  if (name.isEmpty || body.isEmpty) return null;
  AgentPreset? named(String? key) => key == null || key.isEmpty
      ? null
      : all
            .where((p) => p.name == key || p.displayName == key || p.id == key)
            .firstOrNull;
  final base = named(fields['base']) ?? fallback;
  final temperature = double.tryParse(fields['temperature'] ?? '');
  return base.copyWith(
    id: named(name)?.id ?? 'custom-${DateTime.now().microsecondsSinceEpoch}',
    name: name,
    systemPrompt: body,
    temperature: temperature?.clamp(0, 2).toDouble(),
  );
}

/// 交给「写 Preset」参考的已有 Preset:名字、温度和系统提示全文。
String presetsForAgent(List<AgentPreset> all, String activeId) => [
  '【已有的 Preset】下面是用户现在有的 Preset,可以照着改、拿来做 base。',
  for (final p in all)
    '<preset name="${p.name.replaceAll('"', "'")}" '
        'temperature="${p.temperature.toStringAsFixed(1)}"'
        '${p.id == activeId ? ' active="yes"' : ''}>\n'
        '${p.systemPrompt.replaceAll('</preset>', '</ preset>')}\n</preset>',
].join('\n\n');

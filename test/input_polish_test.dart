import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

void main() {
  test('提示词润色:默认用对话的模型、不带穿甲弹;指定模型、打开穿甲弹时照按模型的规则', () async {
    final service = tempConfig();
    service.update(
      service.config
          .putLlm(
            const LlmProfile(
              id: 'a',
              name: 'A',
              baseUrl: 'http://a',
              model: 'm',
            ),
          )
          .putLlm(
            const LlmProfile(
              id: 'b',
              name: 'B',
              baseUrl: 'http://b',
              model: 'n',
            ),
          )
          .copyWith(
            activeLlmId: () => 'a',
            piercing: true,
            piercingPrompt: '甲',
            piercingSaved: const [
              (name: '默认', text: '甲'),
              (name: '酒馆', text: '乙'),
            ],
            piercingName: '默认',
            piercingRules: const [
              (model: 'n', mode: piercingModePrompt, name: '酒馆'),
            ],
          ),
    );
    final sent = <LlmRequest>[];
    final vm = StudioViewModel(
      config: service,
      streamChat: (r) {
        sent.add(r);
        return Stream.value(
          '<think>想一想</think>\n<input>a girl, smiling softly</input>',
        );
      },
    );

    // 默认:对话的模型 m,全局穿甲弹开着也不带。
    final first = await vm.polishInput('a girl');
    expect(first.text, 'a girl, smiling softly');
    expect(sent.last.model, 'm');
    expect(
      sent.last.messages.first['content'],
      startsWith('你是 Penna 的提示词润色助手'),
    );
    expect(sent.last.messages.last['content'], '<input>\na girl\n</input>');

    // 指定 B 的 n、打开穿甲弹:n 按规则用「酒馆」那段。
    service.update(
      service.config.copyWith(
        inputPolish: const InputPolish(
          on: true,
          llmId: 'b',
          model: 'n',
          piercing: true,
          prompt: '只改语气',
        ),
      ),
    );
    await vm.polishInput('a girl');
    expect(sent.last.model, 'n');
    expect(sent.last.messages.first['content'], startsWith('乙\n\n只改语气'));

    // 设置存得住。
    final back = AppConfig.fromJson(service.config.toJson()).inputPolish;
    expect(
      (back.on, back.llmId, back.model, back.piercing, back.prompt),
      (true, 'b', 'n', true, '只改语气'),
    );
    expect(const InputPolish().promptText, defaultInputPolishPrompt);
  });
}

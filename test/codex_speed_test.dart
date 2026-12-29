import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/cli_provider.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/core/theme.dart';
import 'package:penna/ui/features/maker/maker_board.dart';
import 'package:penna/ui/features/studio/chat_pane.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _profile = LlmProfile(
  id: 'local',
  name: 'Codex',
  baseUrl: '',
  model: cliDefaultModel,
  protocol: protocolCodex,
);

void main() {
  test('旧配置跟随 CLI，标准显式覆盖本机 Fast；只影响主聊天所选的 Codex', () async {
    final service = tempConfig();
    final requests = <LlmRequest>[];
    final vm = StudioViewModel(
      config: service,
      streamChat: (r) {
        requests.add(r);
        if (r.model == 'first') return const Stream.empty();
        return Stream.value('收到');
      },
    );
    addTearDown(vm.dispose);
    expect(AppConfig.fromJson(<String, dynamic>{}).codexSpeed, isEmpty);
    expect(AppConfig.fromJson({'codexSpeed': 'bad'}).codexSpeed, isEmpty);
    final cfg = service.config.copyWith(llms: [_profile], thinking: 'high');
    for (final (choice, tier) in [
      ('', null),
      ('standard', 'default'),
      ('fast', 'fast'),
    ]) {
      final saved = cfg.copyWith(codexSpeed: choice).toJson();
      service.update(AppConfig.fromJson(jsonDecode(jsonEncode(saved))));
      expect(service.config.codexSpeed, choice);
      expect(vm.send('继续写作'), isNull);
      await pumpEventQueue();
      final request = requests.last;
      expect(request.serviceTier, choice);
      final args = codexCliArgs(request, ['local.png']);
      expect(args, contains('model_reasoning_effort="high"'));
      expect(args.where((x) => x.startsWith('service_tier=')), [
        if (tier != null) 'service_tier="$tier"',
      ]);
      expect(args.sublist(args.length - 3), ['-', '-i', 'local.png']);
    }
    expect(
      vm.sideRequests('system', vm.messages).first.$2.serviceTier,
      isEmpty,
    );
    // 角色创作那场对话没有调速按钮,也不该跟着变快。
    final maker = StudioViewModel(
      config: service,
      maker: MakerBoard(),
      streamChat: vm.streamChat,
    );
    addTearDown(maker.dispose);
    maker.send('换个发型');
    await pumpEventQueue();
    expect(requests.last.serviceTier, isEmpty);
    await vm.askModel(_profile, 'default', const [
      {'role': 'user', 'content': '反推'},
    ]);
    expect(requests.last.serviceTier, isEmpty);
    service.update(
      service.config.copyWith(
        llms: [_profile.copyWith(model: 'first,second')],
        failover: failoverProvider,
      ),
    );
    vm.send('首选无回复时切到后备');
    await pumpEventQueue();
    expect(requests.last.model, 'second');
    expect(requests[requests.length - 2].serviceTier, 'fast');
    expect(requests.last.serviceTier, isEmpty);
    final google = _profile.copyWith(
      protocol: protocolGoogle,
      model: 'gemini',
      serviceTier: 'flex',
    );
    service.update(service.config.copyWith(llms: [google]));
    vm.send('另一个接口');
    await pumpEventQueue();
    expect(requests.last.serviceTier, 'flex');
    await service.flushed();
  });

  testWidgets('首选 Codex 时可单独设置速度,停用后收起', (t) async {
    final service = tempConfig();
    service.update(service.config.copyWith(llms: [_profile]));
    final vm = StudioViewModel(
      config: service,
      streamChat: (_) => const Stream.empty(),
    );
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(vm.dispose);
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: pennaTheme(),
        home: Scaffold(
          body: ChatPane(
            vm: vm,
            config: service,
            input: input,
            inputFocus: focus,
            onQuickAction: (_) {},
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.psychology_outlined));
    await t.pump();
    await t.pump(const Duration(milliseconds: 280));
    await t.tap(find.text('快速'));
    await t.pump();
    expect(service.config.codexSpeed, 'fast');
    expect(service.config.thinking, 'medium');
    await t.tap(find.text('较高'));
    await t.pump();
    await t.tap(find.text('标准'));
    await t.pump();
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(service.config.thinking, 'high');
    expect(service.config.codexSpeed, 'standard');
    service.update(
      service.config.copyWith(llms: [_profile.copyWith(enabled: false)]),
    );
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.psychology_outlined));
    await t.pump();
    await t.pump(const Duration(milliseconds: 280));
    expect(find.text('生成速度'), findsNothing);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
  });
}

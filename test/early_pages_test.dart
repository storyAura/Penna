import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

/// 一次写好几页时,写完一页就放一页(2026-12-10 用户要求),说完不再重复放。
void main() {
  test('写着回复时,已经写完的页先放进工作区;说完后不重复放', () async {
    final config = tempConfig();
    config.update(
      const AppConfig().putLlm(
        const LlmProfile(id: '1', name: 'A', baseUrl: 'http://x', model: 'm'),
      ),
    );
    final model = StreamController<String>();
    final vm = StudioViewModel(config: config, streamChat: (_) => model.stream);
    vm.send('写三页');

    model.add('好的。\n<draft page="1" name="狐">\n【主体】a fox\n');
    await pumpEventQueue();
    expect(vm.body, isEmpty, reason: '还没写完的一页不放');

    model.add('</draft>\n<draft page="2" name="鸦">\n【主体】a crow\n</dr');
    await pumpEventQueue();
    expect(vm.isStreaming, isTrue);
    expect(vm.pages.length, 1);
    expect(vm.pages.first.blocks.single.text, '【主体】a fox');

    model.add('aft>\n<draft page="3">\n【主体】an owl\n</draft>');
    await pumpEventQueue();
    expect(vm.pages.length, 3);
    expect(vm.pages[1].name, '鸦');

    await model.close();
    await pumpEventQueue();
    expect(vm.isStreaming, isFalse);
    expect(vm.pages.map((p) => p.blocks.map((b) => b.text).join()), [
      '【主体】a fox',
      '【主体】a crow',
      '【主体】an owl',
    ]);
    expect(vm.pages.every((p) => p.pending == null), isTrue);
  });

  test('没写 page 的成稿还是说完再放', () async {
    final config = tempConfig();
    config.update(
      const AppConfig().putLlm(
        const LlmProfile(id: '1', name: 'A', baseUrl: 'http://x', model: 'm'),
      ),
    );
    final model = StreamController<String>();
    final vm = StudioViewModel(config: config, streamChat: (_) => model.stream);
    vm.send('写一张');
    model.add('<draft>\n【主体】a fox\n</draft>');
    await pumpEventQueue();
    expect(vm.body, isEmpty);
    await model.close();
    await pumpEventQueue();
    expect(vm.body, '【主体】a fox');
  });
}

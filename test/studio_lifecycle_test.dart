import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/providers/openai_provider.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/translate_engines.dart';
import 'package:penna/ui/features/studio/side_chat.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

const _text = '【主体】a fox';

StudioViewModel _studio({
  Future<TranslateResult> Function(AppConfig, String)? translate,
  Stream<String> Function(LlmRequest)? streamChat,
  File? saveFile,
}) {
  final config = tempConfig()
    ..update(
      const AppConfig().putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://x', model: 'm'),
      ),
    );
  return StudioViewModel(
    config: config,
    blocks: const [(text: _text, pinned: false)],
    streamChat: streamChat ?? (_) => const Stream.empty(),
    translate:
        translate ??
        (_, text) async => TranslateResult(text, 'mymemory', const []),
    saveFile: saveFile,
  );
}

void _openIdenticalPage(StudioViewModel vm) {
  expect(vm.addPage(), isNull);
  vm.setText(0, _text);
}

void main() {
  test('停止后迟到的截断和用量通知不串到下一条主副聊天', () async {
    final requests = <LlmRequest>[];
    final vm = _studio(
      streamChat: (r) {
        requests.add(r);
        return StreamController<String>().stream;
      },
    );
    final side = SideChat(vm);
    addTearDown(vm.dispose);
    addTearDown(side.dispose);
    for (final secondary in [false, true]) {
      void start(String text) => secondary ? side.send(text) : vm.send(text);
      start('第一条');
      final stale = requests.last;
      secondary ? side.stop() : vm.stop();
      start('第二条');
      stale.onUsage!((input: 42, cached: 0, output: 1));
      stale.onCut!(LlmCut.length);
      final last = (secondary ? side.messages : vm.messages).last;
      expect(last.usage, isNull);
      expect(last.cut, isNull);
      requests.last.onCut!(LlmCut.blocked);
      expect(
        (secondary ? side.messages : vm.messages).last.cut,
        LlmCut.blocked,
      );
    }
  });

  test('正常迟报仍收下,切换对话或释放后不再影响工作台', () async {
    late LlmRequest sent;
    final vm = _studio(
      streamChat: (r) {
        sent = r;
        return Stream.value('好了');
      },
    );
    vm.send('问题');
    await pumpEventQueue();
    void report() => sent.onUsage!((input: 42, cached: 0, output: 1));
    report();
    expect(vm.messages.last.usage?.input, 42);
    vm.newChat();
    report();
    expect(vm.messages, isEmpty);
    vm.dispose();
    report();
  });

  test('整页翻译返回时已换页，即使正文相同也不串页', () async {
    final result = Completer<TranslateResult>();
    final vm = _studio(translate: (_, _) => result.future);
    addTearDown(vm.dispose);
    final running = vm.translateDraft();
    _openIdenticalPage(vm);
    result.complete(const TranslateResult('狐狸', 'mymemory', []));
    await running;
    expect(vm.translation, isNull);
    expect(vm.isTranslating, isFalse);
  });

  test('段落翻译返回时已换页，同名同文段落不被改写', () async {
    final result = Completer<TranslateResult>();
    final vm = _studio(translate: (_, _) => result.future);
    addTearDown(vm.dispose);
    final running = vm.translateSection(_text, 'a fox');
    _openIdenticalPage(vm);
    result.complete(const TranslateResult('狐狸', 'mymemory', []));
    await running;
    expect(vm.pages.map((p) => p.blocks.map((b) => b.text).join()), [
      _text,
      _text,
    ]);
  });

  test('润色返回时已换页，相同正文不成为另一页的待确认改动', () async {
    final reply = StreamController<String>();
    final vm = _studio(streamChat: (_) => reply.stream);
    addTearDown(vm.dispose);
    final running = vm.polish('');
    _openIdenticalPage(vm);
    reply.add('a red fox');
    await reply.close();
    await running;
    expect(vm.pages.every((p) => p.pending == null), isTrue);
    expect(vm.finalPrompt, 'a fox');
  });

  test('还原数据中靠后的字段损坏时，已有工作台保持完整', () {
    final vm = _studio();
    addTearDown(vm.dispose);
    final before = vm.toJson();
    expect(
      () => vm.restore({
        'pages': [
          {
            'series': 9,
            'blocks': [
              {'text': 'should not replace', 'pinned': false},
            ],
          },
        ],
        'translation': 42,
      }),
      throwsA(isA<TypeError>()),
    );
    expect(vm.toJson(), before);
  });

  test('生成期间关闭工作台也保存已输入消息和已返回的部分', () async {
    final dir = Directory.systemTemp.createTempSync('penna_stream_close');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/workspace.json');
    final reply = StreamController<String>();
    final vm = _studio(streamChat: (_) => reply.stream, saveFile: file);
    expect(vm.send('hello'), isNull);
    reply.add('partial reply');
    await pumpEventQueue();
    expect(vm.isStreaming, isTrue);
    vm.dispose();
    await reply.close();
    expect(file.existsSync(), isTrue);
    final loaded = _studio(saveFile: file);
    addTearDown(loaded.dispose);
    await loaded.load();
    expect(loaded.messages.map((m) => m.text), ['hello', 'partial reply']);
    expect(loaded.body, _text);
  });
}

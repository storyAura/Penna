import 'dart:convert';
import 'dart:io';

import '../../../core/harness/plugins/penna_api_server.dart';
import '../../../core/harness/plugins/plugin_host.dart';
import '../../../l10n/l10n.dart';
import '../studio/studio_view_model.dart';

/// 这次运行的插件管家;main() 里建好,测试里没有(界面上就没有插件的按钮)。
// ponytail: 全局变量,省得一路传进图片大图、侧栏、成稿卡片;要多开窗口时再挂到 AppShell 上传下去。
PluginHost? activePlugins;

/// Penna 接口的几件事(规范第 5 节)交给工作台去做。
PennaApiCall pennaApiFor(StudioViewModel vm) => (tool, args, source) async {
  switch (tool) {
    case 'comfy_generate':
      final prompt = args['prompt'];
      if (prompt is! String || prompt.trim().isEmpty) {
        throw const PennaApiError('prompt is required');
      }
      if (args['workflow'] case final String flow when flow.trim().isNotEmpty) {
        final switched = vm.comfy.switchWorkflow(flow);
        if (switched.problem != null) throw PennaApiError(switched.problem!);
      }
      final count = ((args['count'] as num?) ?? 1).toInt().clamp(1, 8);
      final results = await Future.wait([
        for (var i = 0; i < count; i++) vm.comfy.generate(prompt),
      ]);
      final images = [
        for (final r in results)
          for (final i in r.images) i.path,
      ];
      final error = results.map((r) => r.error).nonNulls.firstOrNull;
      if (images.isEmpty) throw PennaApiError(error ?? tr('出图被取消了'));
      return {
        'images': images,
        if (args['inline'] == true) ...await _inline(images),
      };
    case 'story_illustrate':
      final text = args['text'];
      if (text is! String || text.trim().isEmpty) {
        throw const PennaApiError('text is required');
      }
      final context = args['context'];
      final ask = args['ask'];
      final done = await vm.illustrateStory(
        text,
        context: context is String ? context : '',
        ask: ask is String ? ask : '',
      );
      if (done.problem != null) throw PennaApiError(done.problem!);
      return {
        'prompt': done.prompt,
        'images': done.images,
        if (args['inline'] == true) ...await _inline(done.images),
      };
    case 'draft_get':
      return {
        'series': vm.seriesName(vm.series),
        'page': vm.pageNumber(vm.pageIndex),
        'draft': vm.body,
        'prompt': vm.finalPrompt,
      };
    case 'draft_set':
      final draft = args['draft'];
      if (draft is! String) throw const PennaApiError('draft is required');
      final note = args['note'];
      final problem = vm.proposeDraft(
        draft,
        title: note is String && note.trim().isNotEmpty
            ? note.trim()
            : tr('「{0}」的改动', [source ?? tr('外部程序')]),
      );
      if (problem != null) throw PennaApiError(problem);
      return {'ok': true};
  }
  throw PennaApiError('Unknown tool: $tool');
};

/// 网页里(SillyTavern)读不了本机路径,把文件一起带回去。
Future<Map<String, Object?>> _inline(List<String> images) async => {
  'data': [for (final p in images) base64Encode(await File(p).readAsBytes())],
};

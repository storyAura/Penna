import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../../core/harness/comfyui.dart' show isVideoFile;
import 'comfy_progress_view.dart' show comfyRunLabel, laneRunLabel;
import 'comfy_runner.dart';
import 'comfy_video_tile.dart';
import 'image_viewer.dart';

String _two(int n) => '$n'.padLeft(2, '0');

/// 今天的只写钟点,别的日子带上月日。
String _when(DateTime t) {
  final now = DateTime.now();
  final clock = '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  return today ? clock : '${_two(t.month)}-${_two(t.day)} $clock';
}

/// 列表里显示的提示词:区域控制交的是多行的布局 JSON,取它的整体描述;
/// 别的把换行和连着的空白并成一个空格。
String _promptText(String prompt) {
  final text = prompt.trim();
  if (text.startsWith('{')) {
    try {
      final j = jsonDecode(text);
      final summary = j is Map ? j['summary'] : null;
      final caption = summary is Map ? summary['caption'] : null;
      if (caption is String && caption.trim().isNotEmpty) return caption.trim();
    } on FormatException {
      // 不是 JSON,照普通文字显示。
    }
  }
  return text.replaceAll(RegExp(r'\s+'), ' ');
}

String _took(Duration d) => d.inSeconds < 60
    ? tr('耗时 {0} 秒', [d.inSeconds])
    : tr('耗时 {0} 分 {1} 秒', [d.inMinutes, d.inSeconds % 60]);

/// 左侧栏里的出图队列:排着的、正在出的、出完的,新的在上;
/// 每单左边是缩略图(点开看大图),右边是时间、状态、耗时和提示词。
/// 有自己一条队列的出图插件(Nibbles 这类)出过图时,顶上分页签,每条队列一页
/// (2026-12-11 用户要求),「全部取消」「清空记录」只管这一页。
class ComfyQueuePanel extends StatefulWidget {
  const ComfyQueuePanel({super.key, required this.runner});

  final ComfyRunner runner;

  @override
  State<ComfyQueuePanel> createState() => _ComfyQueuePanelState();
}

class _ComfyQueuePanelState extends State<ComfyQueuePanel> {
  /// 选中的那条队列:空串是 ComfyUI 那条。
  String _lane = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runner,
    builder: (context, _) {
      final runner = widget.runner;
      final lanes = {'', for (final j in runner.jobs) j.lane}.toList();
      final lane = lanes.contains(_lane) ? _lane : '';
      final jobs = [
        for (final j in runner.jobs)
          if (j.lane == lane) j,
      ];
      final tabs = lanes.length < 2
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final l in lanes)
                    PennaChip(
                      label: l.isEmpty
                          ? 'ComfyUI'
                          : runner.laneName?.call(l) ?? l,
                      selected: l == lane,
                      onTap: () => setState(() => _lane = l),
                    ),
                ],
              ),
            );
      if (jobs.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?tabs,
            Expanded(child: _empty()),
          ],
        );
      }
      final finished = jobs.any(
        (j) =>
            j.state != ComfyJobState.waiting &&
            j.state != ComfyJobState.running,
      );
      final active = jobs.any(
        (j) =>
            j.state == ComfyJobState.waiting ||
            j.state == ComfyJobState.running,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?tabs,
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: jobs.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, i) =>
                  _JobTile(job: jobs[i], runner: runner),
            ),
          ),
          if (finished || active)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Row(
                children: [
                  if (active)
                    Expanded(
                      child: PennaButton(
                        label: tr('全部取消'),
                        icon: Icons.cancel_outlined,
                        borderColor: PennaColors.border,
                        onPressed: () => runner.cancelAll(lane: lane),
                      ),
                    ),
                  if (active && finished) const SizedBox(width: 6),
                  if (finished)
                    Expanded(
                      child: PennaButton(
                        label: tr('清空记录'),
                        icon: Icons.delete_sweep_outlined,
                        borderColor: PennaColors.border,
                        onPressed: () => runner.clearFinished(lane: lane),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );

  Widget _empty() => Center(
    child: Text(
      tr('还没有出过图'),
      style: TextStyle(fontSize: 12, color: PennaColors.slate400),
    ),
  );
}

class _JobTile extends StatelessWidget {
  const _JobTile({required this.job, required this.runner});

  final ComfyJob job;
  final ComfyRunner runner;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (job.state) {
      ComfyJobState.waiting => (tr('排队中'), PennaColors.slate500),
      ComfyJobState.running => (
        job.lane.isEmpty
            ? comfyRunLabel(runner)
            : laneRunLabel(runner, job.lane),
        PennaColors.primary,
      ),
      ComfyJobState.done => (tr('已完成'), PennaColors.slate500),
      ComfyJobState.failed => (tr('失败'), PennaColors.diffDelText),
      ComfyJobState.canceled => (tr('已撤掉'), PennaColors.slate400),
    };
    final took = job.took;
    final small = TextStyle(fontSize: 10.5, color: PennaColors.slate400);
    final active =
        job.state == ComfyJobState.waiting ||
        job.state == ComfyJobState.running;
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: PennaColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumb(context),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_when(job.queued), style: small),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (took != null) Text(_took(took), style: small),
                if (job.state == ComfyJobState.running && job.lane.isNotEmpty)
                  _Eta(runner: runner, lane: job.lane, style: small),
                if (job.note.isNotEmpty)
                  Text(
                    job.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(color: PennaColors.primary),
                  ),
                Tooltip(
                  message: job.error ?? _promptText(job.prompt),
                  waitDuration: const Duration(milliseconds: 500),
                  child: Text(
                    job.error ?? _promptText(job.prompt),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: job.error == null
                          ? PennaColors.slate500
                          : PennaColors.diffDelText,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Tooltip(
            message: active
                ? (job.state == ComfyJobState.running ? tr('停止') : tr('撤掉'))
                : tr('重新生成'),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              // 重新生成是同一条提示词再排一单,种子会重摇;原来是哪个出图插件出的还交给它。
              onTap: active
                  ? () => runner.cancel(job.id)
                  : () => unawaited(
                      runner.generate(
                        job.prompt,
                        size: job.size,
                        via: switch (job.settings) {
                          (id: final String id, settings: _) => id,
                          _ => job.lane,
                        },
                      ),
                    ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  active ? Icons.close : Icons.refresh,
                  size: active ? 13 : 15,
                  color: active ? PennaColors.slate500 : PennaColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 出完的是第一张图的缩略图,点开看大图;别的是一个图标占位。
  Widget _thumb(BuildContext context) {
    const size = 64.0;
    final path = job.images.firstOrNull;
    final box = BoxDecoration(
      color: PennaColors.slate100,
      borderRadius: BorderRadius.circular(5),
    );
    if (path == null) {
      return Container(
        width: size,
        height: size,
        decoration: box,
        child: Icon(
          job.state == ComfyJobState.failed
              ? Icons.error_outline
              : Icons.image_outlined,
          size: 18,
          color: PennaColors.slate400,
        ),
      );
    }
    if (isVideoFile(path)) return ComfyVideoTile(path: path, height: size);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: box,
      child: BlurVeil(
        onOpen: () => showImageViewer(
          context,
          comfyImageAttachment(path),
          album: [
            for (final j in runner.jobs)
              if (j.images.firstOrNull case final p? when !isVideoFile(p))
                comfyImageAttachment(p),
          ],
          shown: true,
        ),
        child: Image.file(
          File(path),
          cacheWidth: 160,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Icon(
            Icons.broken_image_outlined,
            size: 18,
            color: PennaColors.slate400,
          ),
        ),
      ),
    );
  }
}

/// 自己一条队列正在出的那一单大约还要多久(插件估的,隔一会儿重算一次)。不知道就不显示。
class _Eta extends StatefulWidget {
  const _Eta({required this.runner, required this.lane, required this.style});

  final ComfyRunner runner;
  final String lane;
  final TextStyle style;

  @override
  State<_Eta> createState() => _EtaState();
}

class _EtaState extends State<_Eta> {
  late final Timer _tick = Timer.periodic(
    const Duration(seconds: 15),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.runner.laneEta?.call(widget.lane);
    if (left == null) return const SizedBox.shrink();
    final minutes = (left.inSeconds / 60).ceil();
    return Text(
      minutes <= 1 ? tr('预计不到 1 分钟') : tr('预计还要约 {0} 分钟', [minutes]),
      style: widget.style.copyWith(color: PennaColors.primary),
    );
  }
}

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/harness/manga/manga.dart';
import '../../../data/services/archive_store.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_sections.dart';
import 'manga_board.dart';

/// 故事库里的一条:存档和里面的作品(只有设定、角色和故事,没有分镜)。
typedef SavedStory = ({ArchiveEntry entry, MangaProject project});

/// 存过的故事,新的在前;读不了的不列。
List<SavedStory> savedStories(ArchiveStore archive) => [
  for (final e in archive.entries)
    if (e.kind == archiveStory)
      if (readMangaEntry(e) case final p?) (entry: e, project: p),
];

/// 漫画、故事存档里的作品;读不了是 null。
MangaProject? readMangaEntry(ArchiveEntry entry) {
  try {
    return MangaProject.fromJson(jsonDecode(entry.text));
  } on FormatException {
    return null;
  }
}

/// 拿存过的故事:[mode] 是空串时打开接着改,否则写新的(见 [mangaStoryModes])。
void useStory(
  BuildContext context,
  MangaBoard board,
  SavedStory saved,
  String mode,
) {
  final project = saved.project.title.isEmpty
      ? saved.project.copyWith(title: saved.entry.title)
      : saved.project;
  final problem = mode.isEmpty
      ? board.openStory(project)
      : board.newFromStory(project, mode);
  if (problem != null) showToast(context, problem, warn: true);
}

/// 一条存过的故事:名字、开头两行、几种用法。
class StoryTile extends StatelessWidget {
  const StoryTile({
    super.key,
    required this.saved,
    required this.onUse,
    this.onDelete,
  });

  final SavedStory saved;

  /// 空串是打开接着改。
  final ValueChanged<String> onUse;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final (:entry, :project) = saved;
    final story = project.story;
    final title = entry.title.isEmpty ? project.title : entry.title;
    final text = story.parts
        .map((p) => p.text)
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    final names = [for (final c in story.cast) c.name].join('、');
    Widget button(String label, String mode) => PennaButton(
      label: label,
      background: Colors.transparent,
      foreground: PennaColors.slate500,
      onPressed: () => onUse(mode),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
      decoration: BoxDecoration(
        color: PennaColors.slate100,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title.isEmpty ? tr('没起名的故事') : title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                [
                  if (names.isNotEmpty) names,
                  tr('{0} 字', [story.wordCount]),
                ].join(' · '),
                style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
              ),
              if (onDelete != null)
                IconButton(
                  tooltip: tr('删除'),
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  color: PennaColors.slate500,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onDelete,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            text.isEmpty ? story.idea : text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: PennaColors.slate500,
            ),
          ),
          const SizedBox(height: 4),
          // 按钮自己带 10 的内边距:往左挪,字和正文对齐。
          Transform.translate(
            offset: const Offset(-10, 0),
            child: Wrap(
              children: [
                button(tr('续写'), '续写'),
                button(tr('改编'), '改编'),
                button(tr('同世界新故事'), '同世界新故事'),
                button(tr('打开'), ''),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 「故事库」窗口:全部存过的故事。
Future<void> showStoryLibrary(
  BuildContext context,
  MangaBoard board,
  ArchiveStore archive,
) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(tr('故事库'), style: const TextStyle(fontSize: 16)),
    content: SizedBox(
      width: 640,
      height: 480,
      child: ListenableBuilder(
        listenable: archive,
        builder: (_, _) {
          final saved = savedStories(archive);
          if (saved.isEmpty) {
            return Center(
              child: Text(
                tr('还没有存过的故事'),
                style: TextStyle(fontSize: 12.5, color: PennaColors.slate400),
              ),
            );
          }
          return ListView.separated(
            itemCount: saved.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) => StoryTile(
              saved: saved[i],
              onUse: (mode) {
                Navigator.pop(dialog);
                useStory(context, board, saved[i], mode);
              },
              onDelete: () async {
                if (await confirmDelete(
                  dialog,
                  tr('删除「{0}」?', [saved[i].entry.title]),
                  tr('删掉后找不回来。'),
                )) {
                  archive.remove(saved[i].entry.id);
                }
              },
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr('关闭'))),
    ],
  ),
);

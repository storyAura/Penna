part of 'manga_board.dart';

/// 「故事」里的几种动作:用户直接改、拿存过的故事写新的、打开存过的故事。
extension MangaBoardStory on MangaBoard {
  /// 用户在「故事」里改;[typing] 是改的哪一格,连着打字合成一步撤销。
  void setStory(MangaStory s, {String? typing}) =>
      _commit(project.copyWith(story: s), typing: typing);

  /// 流程里打开的那一场、分页里点开的那一页;没有就是 null(整步)。
  String? get storySpot {
    if (storyView == 3 && story.scenes.isNotEmpty) {
      final i = storyScene.clamp(0, story.scenes.length - 1);
      return tr('第 {0} 场「{1}」', [i + 1, story.scenes[i].title]);
    }
    final page = storyPage;
    if (storyView == 4 && page != null && page < project.pages.length) {
      return tr('第 {0} 页的分镜', [page + 1]);
    }
    return null;
  }

  /// 改第 [i] 页讲什么。
  void setPageNote(int i, String note) => _commit(
    project.withPage(i, project.pages[i].copyWith(note: note)),
    typing: 'note-$i',
  );

  /// 眼前这个系列什么都没写:新故事直接放进来,不另起一个。
  bool get _untouched =>
      project.title.trim().isEmpty &&
      project.story.isEmpty &&
      project.pages.length == 1 &&
      page.panels.values.every((p) => p.isBlank);

  /// 放进空着的眼前这个系列,或另起一个;放不下返回原因。
  String? _openProject(MangaProject p) {
    if (!_untouched) return addSeries(p);
    _commit(p);
    return null;
  }

  /// 拿存过的故事 [saved] 写新的([mode] 见 [mangaStoryModes]):回到开始页,等用户写想法。
  String? newFromStory(MangaProject saved, String mode) {
    final problem = _openProject(
      _blankProject().copyWith(
        setting: saved.setting,
        characters: saved.characters,
        story: storyFrom(saved.story, saved.title, mode),
      ),
    );
    if (problem != null) return problem;
    viewStoryStep(0);
    setStoryMode(true);
    return null;
  }

  /// 打开存过的故事接着改,停在大故事。
  String? openStory(MangaProject saved) {
    final problem = _openProject(saved);
    if (problem != null) return problem;
    viewStoryStep(saved.story.hasFull ? 2 : 1);
    setStoryMode(true);
    return null;
  }

  /// 存进故事库的那一份:名字、设定、角色和故事,不带分镜的各页。
  MangaProject get storyOnly {
    final s = story;
    return MangaProject.blank().copyWith(
      title: project.title,
      setting: project.setting,
      characters: project.characters,
      // 分镜不在里面:步数退到故事自己写到的地方。
      story: s.step > 3 ? s.copyWith(step: 3) : s,
    );
  }
}

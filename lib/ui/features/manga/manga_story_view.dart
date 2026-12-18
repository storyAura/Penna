import 'package:flutter/material.dart';

import '../../../core/harness/manga/manga.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'manga_board.dart';

/// 几场戏的底色(两套配色都用:淡淡铺一层,字照常色)。
const _sceneTints = [
  Color(0xFF60A5FA),
  Color(0xFF34D399),
  Color(0xFFF59E0B),
  Color(0xFFA78BFA),
  Color(0xFFF472B6),
  Color(0xFF22D3EE),
];

Color _tintOf(int i) => _sceneTints[i % _sceneTints.length];

/// 漫画分镜的「故事」模式(样稿 B「顶栏切换」):左边三步,中间是正在看的那一步,
/// 改了直接存进作品;「开始」「重写这一步」「下一步」把话发进右边的对话,Agent 写好放回来。
class MangaStoryView extends StatelessWidget {
  const MangaStoryView({
    super.key,
    required this.board,
    required this.busy,
    required this.onAsk,
  });

  final MangaBoard board;

  /// 对话正在回复(按钮先不让点)。
  final bool busy;

  /// 把话发进分镜 Agent 的对话;发不出返回原因。
  final String? Function(String request) onAsk;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: board,
    builder: (context, _) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Steps(board: board),
        Expanded(
          child: _StepBody(board: board, busy: busy, onAsk: onAsk),
        ),
      ],
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps({required this.board});

  final MangaBoard board;

  @override
  Widget build(BuildContext context) {
    final story = board.story;
    final names = [
      (tr('故事设定'), tr('主题、角色、冲突')),
      (tr('故事流程'), tr('场景与页数')),
      (tr('分页分格'), tr('每页几格、每格画什么')),
    ];
    return Container(
      width: 210,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
      decoration: BoxDecoration(
        color: PennaColors.card,
        border: Border(right: BorderSide(color: PennaColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (name, hint)) in names.indexed)
            _StepTile(
              number: i + 1,
              name: name,
              hint: hint,
              done: story.step > i + 1 || (i == 2 && story.step == 3),
              current: board.storyView == i + 1,
              onTap: story.step >= i + 1
                  ? () => board.viewStoryStep(i + 1)
                  : null,
            ),
          const Spacer(),
          Text(
            tr('篇幅'),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: PennaColors.slate500,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final n in mangaStoryLengths)
                PennaChip(
                  label: n == 0 ? tr('由 Agent 定') : tr('{0} 页', [n]),
                  selected: story.length == n,
                  onTap: () => board.setStory(story.copyWith(length: n)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.number,
    required this.name,
    required this.hint,
    required this.done,
    required this.current,
    required this.onTap,
  });

  final int number;
  final String name, hint;
  final bool done, current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final on = current
        ? PennaColors.primary
        : done
        ? PennaColors.diffAddText
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: current ? PennaColors.primaryBg : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on,
                    shape: BoxShape.circle,
                    border: on == null
                        ? Border.all(color: PennaColors.border, width: 1.5)
                        : null,
                  ),
                  child: done && !current
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : Text(
                          '$number',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: on == null
                                ? PennaColors.slate500
                                : Colors.white,
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: onTap == null ? PennaColors.slate500 : null,
                        ),
                      ),
                      Text(
                        hint,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepBody extends StatelessWidget {
  const _StepBody({
    required this.board,
    required this.busy,
    required this.onAsk,
  });

  final MangaBoard board;
  final bool busy;
  final String? Function(String request) onAsk;

  MangaStory get story => board.story;

  void _ask(BuildContext context, int step) {
    final problem = onAsk(mangaStoryRequest(story, step));
    if (problem != null) showToast(context, problem, warn: true);
  }

  // 外面(撤销、Agent)改了内容时换个 key,输入框读新的字。
  Key _key(String name) => ValueKey('story.$name@${board.revision}');

  void _set(MangaStory s, String typing) => board.setStory(s, typing: typing);

  @override
  Widget build(BuildContext context) {
    final view = board.storyView;
    final (title, sub, body) = switch (view) {
      0 => (tr('从一个想法开始'), tr('一句话或一段故事'), _start(context)),
      1 => (tr('故事设定'), '', _setting()),
      2 => (
        tr('故事流程'),
        [
          if (story.structure.isNotEmpty) story.structure,
          tr('{0} 场', [story.scenes.length]),
          tr('{0} 页', [story.pageCount]),
        ].join(' · '),
        _flow(),
      ),
      _ => (tr('分页分格'), tr('{0} 页', [board.project.pages.length]), _pages()),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  sub,
                  style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                ),
              ),
              if (busy)
                Text(
                  tr('Agent 正在写…'),
                  style: TextStyle(fontSize: 12, color: PennaColors.primary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(child: SingleChildScrollView(child: body)),
          const SizedBox(height: 10),
          _buttons(context, view),
        ],
      ),
    );
  }

  Widget _buttons(BuildContext context, int view) {
    final can = !busy;
    Widget next(String label, int step) => PennaButton(
      label: label,
      icon: Icons.arrow_forward,
      background: PennaColors.primary,
      foreground: Colors.white,
      onPressed: can ? () => _ask(context, step) : null,
    );
    return Row(
      children: [
        if (view >= 2)
          PennaButton(
            label: tr('上一步'),
            icon: Icons.arrow_back,
            borderColor: PennaColors.border,
            onPressed: () => board.viewStoryStep(view - 1),
          ),
        if (view >= 1) ...[
          const SizedBox(width: 6),
          PennaButton(
            label: tr('重写这一步'),
            icon: Icons.refresh,
            borderColor: PennaColors.border,
            onPressed: can ? () => _ask(context, view) : null,
          ),
        ],
        const Spacer(),
        switch (view) {
          0 => next(tr('开始'), 1),
          1 => next(tr('下一步:故事流程'), 2),
          2 => next(tr('下一步:分页分格'), 3),
          _ => PennaButton(
            label: tr('去分镜看'),
            icon: Icons.auto_stories_outlined,
            background: PennaColors.primary,
            foreground: Colors.white,
            onPressed: () => board.setStoryMode(false),
          ),
        },
      ],
    );
  }

  Widget _start(BuildContext context) => PennaField(
    key: _key('idea'),
    label: tr('想法'),
    value: story.idea,
    maxLines: 8,
    hint: tr('一个女孩在天台捡到一封没署名的信……'),
    onChanged: (v) => _set(story.copyWith(idea: v), 'idea'),
  );

  Widget _setting() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PennaField(
        key: _key('idea'),
        label: tr('想法'),
        value: story.idea,
        maxLines: 3,
        onChanged: (v) => _set(story.copyWith(idea: v), 'idea'),
      ),
      const SizedBox(height: 10),
      PennaField(
        key: _key('theme'),
        label: tr('主题'),
        value: story.theme,
        onChanged: (v) => _set(story.copyWith(theme: v), 'theme'),
      ),
      const SizedBox(height: 10),
      PennaField(
        key: _key('characters'),
        label: tr('角色'),
        value: story.characters,
        maxLines: 6,
        hint: tr('一行一个:名字 · 身份、性格、想要什么'),
        onChanged: (v) => _set(story.copyWith(characters: v), 'characters'),
      ),
      const SizedBox(height: 10),
      PennaField(
        key: _key('conflict'),
        label: tr('冲突'),
        value: story.conflict,
        maxLines: 3,
        onChanged: (v) => _set(story.copyWith(conflict: v), 'conflict'),
      ),
      const SizedBox(height: 10),
      PennaField(
        key: _key('ending'),
        label: tr('结局'),
        value: story.ending,
        maxLines: 3,
        onChanged: (v) => _set(story.copyWith(ending: v), 'ending'),
      ),
    ],
  );

  Widget _flow() {
    final scenes = story.scenes;
    final pages = story.pageCount.clamp(1, 60);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PennaCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  for (var p = 1; p <= pages; p++)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.only(bottom: 3),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: PennaColors.border),
                          ),
                        ),
                        child: Text(
                          pages > 20 && p % 5 != 1 ? '' : 'P$p',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: PennaColors.slate500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _Blocks(scenes: scenes, pages: pages),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PennaCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _Row(
                header: true,
                cells: [
                  const SizedBox(),
                  _head(tr('场景')),
                  _head(tr('时间地点')),
                  _head(tr('出场')),
                  _head(tr('发生什么')),
                  _head(tr('情绪')),
                  _head(tr('页')),
                ],
              ),
              for (final (i, s) in scenes.indexed) _scene(i, s),
            ],
          ),
        ),
      ],
    );
  }

  Widget _head(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: PennaColors.slate500,
    ),
  );

  Widget _scene(int i, MangaScene s) {
    void put(MangaScene next, String what) =>
        _set(story.withScene(i, next), 'scene$i.$what');
    Widget cell(String what, String value, MangaScene Function(String) f) =>
        _Cell(
          key: _key('scene$i.$what'),
          value: value,
          onChanged: (v) => put(f(v), what),
        );
    return _Row(
      cells: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _tintOf(i),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.beat.isEmpty ? '${i + 1}' : s.beat,
                style: const TextStyle(fontSize: 11.5),
              ),
            ],
          ),
        ),
        cell('title', s.title, (v) => s.copyWith(title: v)),
        cell('place', s.place, (v) => s.copyWith(place: v)),
        cell('cast', s.cast, (v) => s.copyWith(cast: v)),
        cell('events', s.events, (v) => s.copyWith(events: v)),
        cell('mood', s.mood, (v) => s.copyWith(mood: v)),
        cell('pages', s.from == s.to ? '${s.from}' : '${s.from}–${s.to}', (v) {
          final m = RegExp(r'(\d+)\D*(\d+)?').firstMatch(v);
          if (m == null) return s;
          final from = int.parse(m[1]!).clamp(1, 999);
          final to = int.tryParse(m[2] ?? '') ?? from;
          return s.copyWith(from: from, to: to < from ? from : to);
        }),
      ],
    );
  }

  Widget _pages() {
    final p = board.project;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, page) in p.pages.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PennaCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(
                children: [
                  Text(
                    'P${i + 1}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      page.note.isEmpty ? tr('(没写这一页讲什么)') : page.note,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: page.note.isEmpty ? PennaColors.slate500 : null,
                      ),
                    ),
                  ),
                  Text(
                    tr('{0} 格', [page.panels.length]),
                    style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 页码标尺下面一场一块,宽度按占的页数;高潮那场描一圈琥珀色。
class _Blocks extends StatelessWidget {
  const _Blocks({required this.scenes, required this.pages});

  final List<MangaScene> scenes;
  final int pages;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var at = 1;
    for (final (i, s) in scenes.indexed) {
      final from = s.from.clamp(at, pages + 1), to = s.to.clamp(from, pages);
      if (from > pages) break;
      if (from > at) children.add(Spacer(flex: from - at));
      children.add(
        Expanded(
          flex: to - from + 1,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: _tintOf(i).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(7),
              border: s.climax
                  ? Border.all(color: PennaColors.amber, width: 1.5)
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [s.beat, s.title].where((t) => t.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (s.note.isNotEmpty || s.climax)
                  Text(
                    [if (s.climax) tr('高潮'), s.note].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: PennaColors.slate500),
                  ),
              ],
            ),
          ),
        ),
      );
      at = to + 1;
    }
    if (at <= pages) children.add(Spacer(flex: pages - at + 1));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

/// 场景表的一行:# · 场景 · 时间地点 · 出场 · 发生什么 · 情绪 · 页。
class _Row extends StatelessWidget {
  const _Row({required this.cells, this.header = false});

  final List<Widget> cells;
  final bool header;

  static const _flex = [0, 6, 6, 4, 12, 5, 3];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      color: header ? PennaColors.slate50 : null,
      border: Border(bottom: BorderSide(color: PennaColors.border)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, c) in cells.indexed)
          i == 0
              ? SizedBox(width: 34, child: c)
              : Expanded(
                  flex: _flex[i],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: c,
                  ),
                ),
      ],
    ),
  );
}

/// 表格里能直接改的一格(没有边框,点进去就能打字)。
class _Cell extends StatefulWidget {
  const _Cell({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    minLines: 1,
    maxLines: null,
    style: const TextStyle(fontSize: 12.5, height: 1.5),
    contextMenuBuilder: pennaTextMenu,
    decoration: const InputDecoration(
      isDense: true,
      border: InputBorder.none,
      contentPadding: EdgeInsets.symmetric(vertical: 4),
    ),
    onChanged: widget.onChanged,
  );
}

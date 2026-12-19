import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/harness/manga/manga.dart';
import '../../../core/harness/manga/manga_geometry.dart';
import '../../../core/harness/manga/manga_story_guide.dart';
import '../../../data/services/archive_store.dart';
import '../../../data/services/character_store.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/scroll_strip.dart';
import '../../core/standing_art.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'manga_board.dart';
import 'manga_canvas.dart';
import 'manga_story_library.dart';

part 'manga_story_flow.dart';
part 'manga_story_full.dart';
part 'manga_story_pages.dart';
part 'manga_story_parts.dart';
part 'manga_story_setting.dart';
part 'manga_story_start.dart';

/// 几段、几场的颜色(两套配色都用:淡淡铺一层,字照常色)。
const _tints = [
  Color(0xFF60A5FA),
  Color(0xFF34D399),
  Color(0xFFF59E0B),
  Color(0xFFA78BFA),
  Color(0xFFF472B6),
  Color(0xFF22D3EE),
];

Color _tintOf(int i) => _tints[i % _tints.length];

/// 润色一段字([prompt] 是要求);失败时 error 是原因。
typedef StoryPolish = Future<({String? text, String? error})> Function(
  String text,
  String prompt,
);

/// 漫画分镜的「故事」模式(样稿 A「积木卡片」,再照样稿 B「大小格」分出主次,都是 2026-12-19
/// 用户挑的):上面一排四步和篇幅,
/// 中间是正在看的那一步,改了直接存进作品;写、补、改都是把话发进右边的对话,Agent 写好放回来。
class MangaStoryView extends StatefulWidget {
  const MangaStoryView({
    super.key,
    required this.board,
    required this.archive,
    this.characters,
    required this.busy,
    required this.onAsk,
    required this.onTalk,
    required this.onPolish,
    required this.onSave,
    required this.tools,
  });

  final MangaBoard board;

  /// 故事库(档案库的「故事」分区)。
  final ArchiveStore archive;

  /// 角色库:设定里的角色在「我的」里有图就放上。
  final CharacterStore? characters;

  /// 对话正在回复(请 Agent 的按钮先不让点)。
  final bool busy;

  /// 把话发进分镜 Agent 的对话;发不出返回原因。
  final String? Function(String request) onAsk;

  /// 去右边输入框接着说,开头先写上这一句。
  final ValueChanged<String> onTalk;
  final StoryPolish onPolish;

  /// 存进故事库。
  final VoidCallback onSave;

  /// 开始页上挑写故事的模型、开穿甲弹。
  final Widget tools;

  @override
  State<MangaStoryView> createState() => _MangaStoryViewState();
}

class _MangaStoryViewState extends State<MangaStoryView> {
  /// 流程底下的大故事展开着。
  bool _compare = false;

  /// 设定里还没加的积木全露出来。
  bool _moreBlocks = false;

  /// 正在润色的那段字。
  String? _polishing;

  MangaBoard get board => widget.board;
  MangaStory get story => board.story;

  void _look(VoidCallback change) => setState(change);

  void _set(MangaStory s, [String? typing]) =>
      board.setStory(s, typing: typing);

  void _ask(String request) {
    board.request = request;
    final problem = widget.onAsk(request);
    if (problem != null) showToast(context, problem, warn: true);
  }

  /// 让 Agent 改 [what]:不弹窗,到右边输入框里接着说(2026-12-19 用户要求)。
  void _change(String what) => widget.onTalk(tr('改{0}:', [what]));

  /// 润色 [text],好了交给 [put];等的时候换了系列、改了这段字就不放。
  Future<void> _polish(
    String text,
    String prompt,
    String Function() now,
    ValueChanged<String> put,
  ) async {
    final series = board.seriesIndex;
    setState(() => _polishing = text);
    final r = await widget.onPolish(text, prompt);
    if (!mounted) return;
    setState(() => _polishing = null);
    if (r.error case final e?) return showToast(context, e, warn: true);
    if (board.seriesIndex != series || now() != text) {
      return showToast(context, tr('这段字改过了,润色没放上'), warn: true);
    }
    put(r.text!);
    showToast(context, tr('润色好了,可以撤销'));
  }

  Widget _polishButton(
    String text,
    String prompt,
    String Function() now,
    ValueChanged<String> put,
  ) => _quiet(
    _polishing == text ? tr('正在润色') : tr('润色'),
    Icons.auto_awesome_outlined,
    text.trim().isEmpty || _polishing != null
        ? null
        : () => _polish(text, prompt, now, put),
    strong: true,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([board, widget.archive, widget.characters]),
    builder: (context, _) {
      final view = board.storyView;
      if (view == 0) return _start();
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _steps(view),
            const SizedBox(height: 8),
            Expanded(
              child: switch (view) {
                1 => _setting(),
                2 => _full(),
                3 => _flow(),
                _ => _pages(),
              },
            ),
            const SizedBox(height: 10),
            _footer(view),
          ],
        ),
      );
    },
  );

  // ── 上面一排:四步和篇幅 ──

  Widget _steps(int view) => SizedBox(
    height: 34,
    child: ScrollStrip(
      spaceBetween: true,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            for (var n = 1; n <= 4; n++)
              _StepTile(
                number: n,
                name: mangaStepName(n),
                done: story.done(n),
                current: view == n,
                // 前一步有东西了就能去下一步自己写。
                onTap: n == 1 || story.done(n) || story.done(n - 1)
                    ? () => board.viewStoryStep(n)
                    : null,
              ),
          ],
        ),
        if (view <= 2)
          _length()
        else
          Text(
            [
              if (view == 3) ...[
                tr('{0} 场', [story.scenes.length]),
                tr('{0} 页', [story.pageCount]),
              ] else ...[
                tr('{0} 页', [board.project.pages.length]),
                tr('{0} 格', [
                  board.project.pages.fold<int>(
                    0,
                    (sum, p) => sum + p.panels.length,
                  ),
                ]),
              ],
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
      ],
    ),
  );

  /// 篇幅:减、加一页,点中间的数挑现成的。
  Widget _length() {
    final n = story.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('篇幅'),
          style: TextStyle(fontSize: 12, color: PennaColors.slate500),
        ),
        _smallIcon(
          Icons.remove,
          tr('少一页'),
          n > 1 ? () => _set(story.copyWith(length: n - 1)) : null,
        ),
        PopupMenuButton<int>(
          popUpAnimationStyle: Motion.menu(context),
          tooltip: tr('篇幅'),
          position: PopupMenuPosition.under,
          onSelected: (v) => _set(story.copyWith(length: v)),
          itemBuilder: (_) => [
            for (final v in mangaStoryLengths)
              CheckedPopupMenuItem(
                value: v,
                checked: v == n,
                height: 34,
                child: Text(
                  _lengthName(v),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _lengthName(n),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        _smallIcon(
          Icons.add,
          tr('多一页'),
          n < 99 ? () => _set(story.copyWith(length: n + 1)) : null,
        ),
      ],
    );
  }

  String _lengthName(int n) => n == 0 ? tr('由 Agent 定') : tr('{0} 页', [n]);

  // ── 下面一排按钮 ──

  Widget _footer(int view) {
    final can = !widget.busy, next = view + 1;
    final blanks = story.blanks, written = story.done(view);
    // 流程是照旧的大故事排的:翻过去看没有用,重排一遍。
    final redo = view == 2 && story.flowOld && story.canWrite(3);
    return Row(
      children: [
        Expanded(
          child: ScrollStrip(
            gap: 2,
            children: [
              _quiet(
                tr('上一步'),
                Icons.arrow_back,
                () => board.viewStoryStep(view - 1),
              ),
              if (view == 1 && written && blanks.isNotEmpty)
                _quiet(
                  tr('补上空着的 {0} 块', [blanks.length]),
                  Icons.playlist_add,
                  can ? () => _ask(mangaBlocksRequest(blanks)) : null,
                ),
              _quiet(
                written ? tr('重写这一步') : tr('让 Agent 写'),
                written ? Icons.refresh : Icons.auto_awesome_outlined,
                can && story.canWrite(view)
                    ? () => _ask(mangaStoryRequest(story, view, again: written))
                    : null,
              ),
              if (written)
                _quiet(
                  tr('让 Agent 改…'),
                  Icons.edit_outlined,
                  () => _change(tr('「{0}」', [mangaStepName(view)])),
                  strong: true,
                ),
            ],
          ),
        ),
        if (widget.busy)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              tr('Agent 正在写…'),
              style: TextStyle(fontSize: 12, color: PennaColors.primary),
            ),
          ),
        const SizedBox(width: 6),
        if (view == 4)
          _GoButton(
            label: tr('去分镜看'),
            onPressed: () => board.setStoryMode(false),
          )
        else
          // 下一步已经写过就只是翻过去,不把用户改好的盖掉;要重写在那一步里点。
          _GoButton(
            label: redo
                ? tr('照改过的大故事重排')
                : tr('下一步:{0}', [mangaStepName(next)]),
            onPressed: redo
                ? can
                      ? () => _ask(mangaStoryRequest(story, 3, again: true))
                      : null
                : story.done(next)
                ? () => board.viewStoryStep(next)
                : can && story.canWrite(next)
                ? () => _ask(mangaStoryRequest(story, next))
                : null,
          ),
      ],
    );
  }
}

/// 一步的名字:眼前那步字最大,写好的带勾,别的是灰的小字。
class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.number,
    required this.name,
    required this.done,
    required this.current,
    required this.onTap,
  });

  final int number;
  final String name;
  final bool done, current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (done && !current) ...[
            Icon(Icons.check, size: 13, color: PennaColors.accent),
            const SizedBox(width: 3),
          ],
          Text(
            done || current ? name : '$number $name',
            style: TextStyle(
              fontSize: current ? 18 : 12.5,
              height: 1.3,
              fontWeight: current ? FontWeight.w700 : FontWeight.w600,
              color: current ? PennaColors.text : PennaColors.slate500,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 小标题(卡片上的、表单里的)。
Widget _label(String text) => Text(
  text,
  style: TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    color: PennaColors.slate500,
  ),
);

Widget _smallIcon(IconData icon, String tip, VoidCallback? onPressed) =>
    IconButton(
      tooltip: tip,
      iconSize: 15,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      color: PennaColors.slate500,
      icon: Icon(icon),
      onPressed: onPressed,
    );

/// 跟着字长高的输入框;[boxed] 为假时没有边框(直接写在卡片上)。
/// 外面换了字(撤销、Agent)时跟着换,自己打的不动光标。
class _Field extends StatefulWidget {
  const _Field({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.boxed = true,
    this.minLines = 1,
    this.style,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final bool boxed;
  final int minLines;
  final TextStyle? style;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_Field old) {
    super.didUpdateWidget(old);
    if (widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = widget.boxed
        ? OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(color: PennaColors.border),
          )
        : InputBorder.none;
    return TextField(
      controller: _text,
      minLines: widget.minLines,
      maxLines: null,
      style: const TextStyle(fontSize: 12.5, height: 1.6).merge(widget.style),
      contextMenuBuilder: pennaTextMenu,
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        hintStyle: TextStyle(color: PennaColors.slate400),
        filled: widget.boxed,
        fillColor: PennaColors.card,
        border: border,
        enabledBorder: border,
        contentPadding: widget.boxed
            ? const EdgeInsets.symmetric(horizontal: 9, vertical: 7)
            : const EdgeInsets.symmetric(vertical: 2),
      ),
      onChanged: widget.onChanged,
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/harness/manga/manga.dart';
import '../../../core/harness/manga/manga_geometry.dart';
import '../../../core/harness/manga/manga_story_guide.dart';
import '../../../data/services/archive_store.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/scroll_strip.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'manga_board.dart';
import 'manga_canvas.dart';
import 'manga_story_library.dart';

part 'manga_story_flow.dart';
part 'manga_story_full.dart';
part 'manga_story_pages.dart';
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

/// 漫画分镜的「故事」模式(样稿 A「积木卡片」,2026-12-19 用户挑的):上面一排四步和篇幅,
/// 中间是正在看的那一步,改了直接存进作品;写、补、改都是把话发进右边的对话,Agent 写好放回来。
class MangaStoryView extends StatefulWidget {
  const MangaStoryView({
    super.key,
    required this.board,
    required this.archive,
    required this.busy,
    required this.onAsk,
    required this.onPolish,
    required this.onSave,
    required this.modelPicker,
  });

  final MangaBoard board;

  /// 故事库(档案库的「故事」分区)。
  final ArchiveStore archive;

  /// 对话正在回复(请 Agent 的按钮先不让点)。
  final bool busy;

  /// 把话发进分镜 Agent 的对话;发不出返回原因。
  final String? Function(String request) onAsk;
  final StoryPolish onPolish;

  /// 存进故事库。
  final VoidCallback onSave;

  /// 开始页上挑写故事的模型。
  final Widget modelPicker;

  @override
  State<MangaStoryView> createState() => _MangaStoryViewState();
}

class _MangaStoryViewState extends State<MangaStoryView> {
  /// 流程里展开的那一场、分页里点开的那一页。
  int _scene = 0;
  int? _page;

  /// 流程左边对照着大故事。
  bool _compare = true;

  /// 正在润色的那段字。
  String? _polishing;

  MangaBoard get board => widget.board;
  MangaStory get story => board.story;

  void _look(VoidCallback change) => setState(change);

  void _set(MangaStory s, [String? typing]) =>
      board.setStory(s, typing: typing);

  void _ask(String request) {
    final problem = widget.onAsk(request);
    if (problem != null) showToast(context, problem, warn: true);
  }

  /// 问用户想怎么改 [what],发进对话。
  Future<void> _change(String what) async {
    final how = await askName(
      context,
      tr('让 Agent 改{0}', [what]),
      '',
      label: tr('想怎么改'),
      hint: tr('比如:节奏快一点,让配角先开口'),
      maxLines: 4,
    );
    if (how == null || how.trim().isEmpty || !mounted) return;
    _ask(mangaChangeRequest(what, how));
  }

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
  ) => PennaButton(
    label: _polishing == text ? tr('正在润色') : tr('润色'),
    icon: Icons.auto_awesome_outlined,
    foreground: PennaColors.primary,
    borderColor: PennaColors.primaryBorder,
    onPressed: text.trim().isEmpty || _polishing != null
        ? null
        : () => _polish(text, prompt, now, put),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([board, widget.archive]),
    builder: (context, _) {
      final view = board.storyView;
      if (view == 0) return _start();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _steps(view),
            const SizedBox(height: 10),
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

  Widget _steps(int view) => PennaCard(
    radius: 11,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: SizedBox(
      height: 32,
      child: ScrollStrip(
        spaceBetween: true,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var n = 1; n <= 4; n++) ...[
                if (n > 1)
                  Container(
                    width: 24,
                    height: 1.5,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    color: PennaColors.border,
                  ),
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
          child: Text(
            _lengthName(n),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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
    Widget plain(String label, IconData icon, VoidCallback? onPressed) =>
        PennaButton(
          label: label,
          icon: icon,
          borderColor: PennaColors.border,
          onPressed: onPressed,
        );
    Widget solid(String label, VoidCallback? onPressed) => PennaButton(
      label: label,
      icon: Icons.arrow_forward,
      background: PennaColors.primary,
      foreground: Colors.white,
      onPressed: onPressed,
    );
    return ScrollStrip(
      spaceBetween: true,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            plain(
              tr('上一步'),
              Icons.arrow_back,
              () => board.viewStoryStep(view - 1),
            ),
            if (view == 1 && written && blanks.isNotEmpty)
              plain(
                tr('补上空着的 {0} 块', [blanks.length]),
                Icons.playlist_add,
                can ? () => _ask(mangaBlocksRequest(blanks)) : null,
              ),
            plain(
              written ? tr('重写这一步') : tr('让 Agent 写'),
              written ? Icons.refresh : Icons.auto_awesome_outlined,
              can && story.canWrite(view)
                  ? () => _ask(mangaStoryRequest(story, view, again: written))
                  : null,
            ),
            if (written)
              plain(
                tr('让 Agent 改…'),
                Icons.edit_outlined,
                can ? () => _change(tr('「{0}」', [mangaStepName(view)])) : null,
              ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            if (widget.busy)
              Text(
                tr('Agent 正在写…'),
                style: TextStyle(fontSize: 12, color: PennaColors.primary),
              ),
            if (view == 4)
              solid(tr('去分镜看'), () => board.setStoryMode(false))
            else
              // 下一步已经写过就只是翻过去,不把用户改好的盖掉;要重写在那一步里点。
              solid(
                tr('下一步:{0}', [mangaStepName(next)]),
                story.done(next)
                    ? () => board.viewStoryStep(next)
                    : can && story.canWrite(next)
                    ? () => _ask(mangaStoryRequest(story, next))
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}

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
  Widget build(BuildContext context) {
    final on = current
        ? PennaColors.primary
        : done
        ? PennaColors.accent
        : null;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on,
                shape: BoxShape.circle,
                border: on == null
                    ? Border.all(color: PennaColors.border, width: 1.5)
                    : null,
              ),
              child: done && !current
                  ? const Icon(Icons.check, size: 13, color: Colors.white)
                  : Text(
                      '$number',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        color: on == null ? PennaColors.slate500 : Colors.white,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            Text(
              name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: current
                    ? PennaColors.primary
                    : done
                    ? PennaColors.text
                    : PennaColors.slate500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 小标题(卡片上的、表单里的)。
Widget _label(String text) => Text(
  text,
  style: TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    color: PennaColors.slate500,
  ),
);

/// 表单里的一项:小标题和下面的部件。
Widget _labeled(String name, Widget child) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [_label(name), const SizedBox(height: 4), child],
);

Widget _smallIcon(IconData icon, String tip, VoidCallback? onPressed) =>
    IconButton(
      tooltip: tip,
      iconSize: 15,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      padding: EdgeInsets.zero,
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

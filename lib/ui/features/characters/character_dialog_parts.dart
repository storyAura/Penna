part of 'characters_page.dart';

/// AI 改了的一项:原来的、几个新写法;[outfits] 是「其他服装」那一项换上的几套。
typedef _Change = ({
  String key,
  String old,
  List<String> options,
  List<_Outfit>? outfits,
});

/// 窗口左边:封面、几张设定图、看图填表、试出一张。
class _ShotsColumn extends StatelessWidget {
  const _ShotsColumn(this.s);

  final _CharacterDialogState s;

  Widget _image(String path, {double? cache}) {
    final image = Image.file(
      File(path),
      fit: BoxFit.contain,
      cacheWidth: cache?.round(),
      errorBuilder: (_, _, _) =>
          Icon(Icons.broken_image_outlined, color: PennaColors.slate400),
    );
    return s._drawn.contains(path) ? BlurVeil(child: image) : image;
  }

  Attachment _saved(String path) => Attachment.saved(
    name: File(path).uri.pathSegments.last,
    file: path,
    mime: imageMimes[path.split('.').last.toLowerCase()] ?? 'image/png',
  );

  Widget _cover(BuildContext context) {
    final shots = s._shots;
    final box = AnimatedContainer(
      duration: Motion.of(context, Motion.snap),
      height: 280,
      decoration: BoxDecoration(
        color: s._over ? PennaColors.primaryBg : PennaColors.slate50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: s._over ? PennaColors.primary : PennaColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: shots.isEmpty
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.person_outline,
                  size: 40,
                  color: PennaColors.slate400,
                ),
                const SizedBox(height: 8),
                Text(
                  tr('拖入图片,或点击选择'),
                  style: TextStyle(fontSize: 12, color: PennaColors.slate500),
                ),
              ],
            )
          : _image(shots.first.path, cache: 600),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: shots.isEmpty
          ? s._pick
          : () => showImageViewer(
              context,
              _saved(shots.first.path),
              album: [for (final p in shots) _saved(p.path)],
            ),
      child: box,
    );
  }

  Widget _thumb(int i) => Tooltip(
    message: i == 0 ? tr('封面') : tr('设为封面'),
    child: InkWell(
      onTap: i == 0 ? null : () => s._cover(i),
      borderRadius: BorderRadius.circular(6),
      child: Stack(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: PennaColors.slate50,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: i == 0 ? PennaColors.primary : PennaColors.border,
                width: i == 0 ? 1.5 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: _image(s._shots[i].path, cache: 96),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: InkWell(
              onTap: () => s._drop(i),
              child: Container(
                padding: const EdgeInsets.all(1),
                decoration: BoxDecoration(
                  color: PennaColors.card.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Icon(Icons.close, size: 12, color: PennaColors.slate500),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = s.widget;
    final hasLooks =
        s._f['traits']!.trim().isNotEmpty || s._f['custom']!.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cover(context),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < s._shots.length; i++) _thumb(i),
            Tooltip(
              message: tr('添加图片'),
              child: InkWell(
                onTap: s._pick,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: PennaColors.border),
                  ),
                  child: Icon(Icons.add, size: 18, color: PennaColors.slate400),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (w.assist != null)
          OutlinedButton.icon(
            onPressed: s._shots.isEmpty || s._busy != null ? null : s._look,
            icon: const Icon(Icons.image_search_outlined, size: 16),
            label: Text(tr('看图填表')),
          ),
        if (w.draw != null) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: !hasLooks || s._drawing.contains(-1) ? null : s._draw,
            icon: s._drawing.contains(-1)
                ? const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.brush_outlined, size: 16),
            label: Text(s._drawing.contains(-1) ? tr('正在出图') : tr('试出一张')),
          ),
        ],
      ],
    );
  }
}

/// 窗口右上:和 AI 聊着改(聊过的几轮在上面),右边挑特征和服装写成 Tag 还是 NL。
class _AssistBar extends StatelessWidget {
  const _AssistBar(this.s);

  final _CharacterDialogState s;

  Widget _bubble(String text, {required bool mine}) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: mine ? PennaColors.primaryBg : PennaColors.slate50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: mine ? PennaColors.primaryBorder : PennaColors.border,
        ),
      ),
      child: SelectableText(
        text,
        contextMenuBuilder: pennaTextMenu,
        style: TextStyle(fontSize: 12.5, color: PennaColors.slate700),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final busy = s._busy;
    final talk = s._talk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (talk.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            // 倒着排:最新的一轮贴着输入框,往上翻看前面的。
            child: ListView(
              reverse: true,
              shrinkWrap: true,
              children: [
                for (final t in talk.reversed) ...[
                  _bubble(t.reply, mine: false),
                  _bubble(t.ask, mine: true),
                ],
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: s._ask,
                contextMenuBuilder: pennaTextMenu,
                enabled: busy == null,
                onSubmitted: (_) => s._write(),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: s._talk.isEmpty
                      ? tr('一句话设定,或说要怎么改')
                      : tr('接着说要怎么改'),
                  prefixIcon: Icon(
                    Icons.auto_awesome_outlined,
                    size: 16,
                    color: PennaColors.primary,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: tr('特征和服装的写法'),
              child: Row(
                children: [
                  PennaChip(
                    label: 'Tag',
                    selected: !s._nl,
                    onTap: () => s._setNl(false),
                  ),
                  const SizedBox(width: 4),
                  PennaChip(
                    label: 'NL',
                    selected: s._nl,
                    onTap: () => s._setNl(true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: busy == null ? s._write : null,
              child: Text(tr('AI 帮写')),
            ),
          ],
        ),
        if (busy != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const SizedBox.square(
                dimension: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text(
                busy,
                style: TextStyle(fontSize: 12, color: PennaColors.slate500),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// AI 改了已经写好的几项时:每项列出原来的和新写的,挑一个再换上。
class _ReviewPanel extends StatelessWidget {
  const _ReviewPanel(this.s);

  final _CharacterDialogState s;

  Widget _choice(
    BuildContext context, {
    required String text,
    required bool picked,
    required VoidCallback onTap,
    String? tag,
    bool old = false,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(6),
    child: AnimatedContainer(
      duration: Motion.of(context, Motion.snap),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: picked ? PennaColors.primaryBg : PennaColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: picked ? PennaColors.primary : PennaColors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            picked ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 16,
            color: picked ? PennaColors.primary : PennaColors.slate400,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tag != null)
                  Text(
                    tag,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: PennaColors.slate500,
                    ),
                  ),
                Text(
                  text.isEmpty ? '—' : text,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: old ? PennaColors.slate500 : PennaColors.slate700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final changes = s._review!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PennaColors.slate50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PennaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('AI 改了 {0} 项', [changes.length]),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          for (final c in changes) ...[
            const SizedBox(height: 10),
            Text(
              _fieldLabel(c.key),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: PennaColors.slate500,
              ),
            ),
            if (c.old.trim().isNotEmpty)
              _choice(
                context,
                text: c.old,
                old: true,
                tag: tr('保留原来的'),
                picked: s._picks[c.key] == -1,
                onTap: () => s._choose(c.key, -1),
              ),
            for (final (i, o) in c.options.indexed)
              _choice(
                context,
                text: o,
                tag: c.options.length > 1 ? tr('第 {0} 版', [i + 1]) : null,
                picked: (s._picks[c.key] ?? 0) == i,
                onTap: () => s._choose(c.key, i),
              ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => s._settle(take: false),
                child: Text(tr('都不要')),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => s._settle(take: true),
                child: Text(tr('换上选中的')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

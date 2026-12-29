part of 'characters_page.dart';

/// AI 帮写:带哪几张图去问、聊着改、看图填表、收下交回来的改动。
extension _Assist on _CharacterDialogState {
  /// 随话带给 AI 看的图:用户点过的照他点的,没点过的带封面和这次新加的
  /// (试出来的不带),最多 [maxAttachments] 张。
  List<CharacterShot> get _refs => [
    for (final (i, s) in _shots.indexed)
      if (_refPick[s] ??
          (i == 0 || s.fresh != null && !_drawn.contains(s.path)))
        s,
  ].take(maxAttachments).toList();

  void _toggleRef(CharacterShot s) {
    final refs = _refs;
    final on = refs.contains(s), full = refs.length >= maxAttachments;
    if (!on && full) {
      return showToast(
        context,
        tr('最多 {0} 张参考图', [maxAttachments]),
        warn: true,
      );
    }
    _redraw(() {
      // 满了的时候没排上的记成不带,免得关掉一张、又自己亮起另一张。
      if (full) {
        _refPick.addAll({
          for (final x in _shots)
            if (!refs.contains(x)) x: false,
        });
      }
      _refPick[s] = !on;
    });
  }

  /// 左边第 [i] 张图 [s] 交给 AI 的样子:大图先压好记着,聊几轮不用每轮重压。读不了是 null。
  Future<Attachment?> _artOf(int i, CharacterShot s) async {
    final ext = s.fresh?.ext ?? s.path.split('.').last.toLowerCase();
    try {
      final art = _arts[s] ??= await compressImage(
        Attachment.image(
          name: '',
          mime: imageMimes[ext] ?? 'image/png',
          bytes: Uint8List.fromList(
            s.fresh?.bytes ?? await File(s.path).readAsBytes(),
          ),
        ),
      );
      // 名字是写给模型看的,不翻译。
      return Attachment.image(
        name: i == 0 ? '封面' : '设定图 ${i + 1}',
        mime: art.mime!,
        bytes: art.bytes!,
        compressed: art.compressed,
      );
    } on FileSystemException {
      return null;
    }
  }

  String _why(Object e) => e is LlmException ? e.message : '${e.runtimeType}';

  /// 照输入框里的话(和附上的图、文件)写或改。
  Future<void> _write() async {
    final ask = _ask.text.trim();
    final files = attachments;
    if (ask.isEmpty && files.isEmpty || _busy != null) return;
    final refs = [for (final s in _refs) (_shots.indexOf(s), s)];
    var whole = const <int>[];
    _ask.clear();
    _redraw(() {
      _busy = tr('AI 正在写');
      _pending = (ask: ask, files: files);
      attachments = const [];
    });
    try {
      final shots = <Attachment>[
        for (final (i, s) in refs) ?await _artOf(i, s),
      ];
      final patch = await widget.assist!(
        characterToJson(_entry),
        ask,
        shots: shots,
        files: files,
        nl: _nl,
        history: List.of(_talk),
      );
      if (!mounted) return;
      final changed = _apply(patch, quiet: true);
      // 用户自己说到拆不拆的,照他的。
      if (!RegExp('拆|整段').hasMatch(ask)) whole = _fresh(changed);
      final reply = [
        if (patch.blind) tr('这个模型看不了图,没带参考图'),
        if (patch.note.isNotEmpty)
          patch.note
        else if (changed.isEmpty)
          tr('AI 没有改动')
        else
          tr('改了:{0}', [changed.map(_fieldLabel).join('、')]),
      ].join('\n');
      _redraw(() {
        _talk.add((ask: ask, reply: reply, files: files));
        // 看不了图:把参考图都关掉,下一句不用再白问一次。
        if (patch.blind) _refPick.addAll({for (final s in _shots) s: false});
      });
    } on Object catch (e) {
      if (!mounted) return;
      // 没写成:话和附件放回输入框;等的时候又写了的接在后面。
      final text = [
        ask,
        _ask.text.trim(),
      ].where((s) => s.isNotEmpty).join('\n');
      _ask.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      attachments = List.unmodifiable(
        [...files, ...attachments].take(maxAttachments),
      );
      showToast(context, tr('没写成:{0}', [_why(e)]), warn: true);
    } finally {
      if (mounted) {
        _redraw(() {
          _busy = null;
          _pending = null;
        });
      }
    }
    if (mounted) await _split(whole);
  }

  /// [changed](见 [_apply])里刚直接填上、AI 却写成一整段的那几套服装。
  List<int> _fresh(List<String> changed) {
    bool filled(String key) => changed.contains(key) && !_waiting(key);
    return [
      if (filled('clothing')) _firstOutfit,
      if (filled('outfits'))
        for (final o in _outfits) o.key,
    ].where((k) => isWholeOutfit(_outfitOf(k).prompt)).toList();
  }

  /// 「看图填表」:封面交给模型填特征和默认服装,同时照 CHA 角色卡写「用户自定义」。
  Future<void> _look() async {
    if (_shots.isEmpty || _busy != null) return;
    final name = _f['name']!.trim();
    _redraw(() => _busy = tr('正在看图'));
    final art = await _artOf(0, _shots.first);
    if (!mounted) return;
    if (art == null) {
      _redraw(() => _busy = null);
      return showToast(context, tr('读不了这张图'), warn: true);
    }
    String? why;
    // 封面算用户附的:没有图就没得填,模型看不了时要报出来,不能去掉再问。
    final patch = widget
        .assist!(characterToJson(_entry), lookAsk, files: [art], nl: _nl)
        .then<CharacterPatch?>(
          (p) => p,
          onError: (Object e) {
            why = _why(e);
            return null;
          },
        );
    final describe = widget.describe;
    final customs = describe == null
        ? null
        : describeArtVersions(
            describe,
            art.bytes!,
            art.mime!,
            name.isEmpty ? 'The character' : name,
            _f['ip']!.trim(),
            widget.versions.clamp(1, characterCardVariants),
          );
    final got = await patch;
    final texts = await customs;
    if (!mounted) return;
    _redraw(() => _busy = null);
    if (got == null && (texts?.texts.isEmpty ?? true)) {
      return showToast(
        context,
        tr('没写成:{0}', [why ?? texts?.why ?? '']),
        warn: true,
      );
    }
    final changed = _apply(
      got ??
          (
            fields: const {},
            outfits: null,
            original: null,
            note: '',
            blind: false,
          ),
      customs: texts?.texts ?? const [],
    );
    await _split(_fresh(changed));
  }

  /// 收下 AI 交回的改动:空着的直接填,已经写了的放进对比里让用户挑;
  /// [customs] 是看图写的几版「用户自定义」。交回动了哪几项;[quiet] 时没改动也不提示。
  List<String> _apply(
    CharacterPatch patch, {
    List<String> customs = const [],
    bool quiet = false,
  }) {
    final changes = <_Change>[];
    final filled = <String>[];
    void offer(String key, List<String> options) {
      final old = _f[key]!;
      final fresh = [
        for (final o in options.toSet())
          if (o.trim().isNotEmpty && o.trim() != old.trim()) o.trim(),
      ];
      if (fresh.isEmpty) return;
      if (old.trim().isEmpty && fresh.length == 1) {
        _f[key] = fresh.single;
        filled.add(key);
      } else {
        changes.add((key: key, old: old, options: fresh, outfits: null));
      }
    }

    for (final MapEntry(:key, :value) in patch.fields.entries) {
      if (key == 'custom' && customs.isNotEmpty) continue;
      offer(key, [value]);
    }
    if (customs.isNotEmpty) offer('custom', customs);
    if (patch.outfits case final list? when list.isNotEmpty) {
      final next = [
        for (final o in list) (key: _nextKey++, name: o.name, prompt: o.prompt),
      ];
      if (_outfits.every((o) => o.name.isEmpty && o.prompt.isEmpty)) {
        _outfits = next;
        filled.add('outfits');
      } else {
        changes.add((
          key: 'outfits',
          old: _outfitText(_outfits),
          options: [_outfitText(next)],
          outfits: next,
        ));
      }
    }
    _redraw(() {
      if (patch.original == true) _original = true;
      _picks.clear();
      _review = changes.isEmpty ? null : changes;
    });
    if (changes.isNotEmpty) _toReview();
    if (changes.isEmpty && filled.isEmpty && !quiet) {
      showToast(context, tr('AI 没有改动'));
    }
    return [...filled, for (final c in changes) c.key];
  }

  /// 要挑的列在表单最上面,滚下去了就回到那里。
  void _toReview() {
    if (!_form.hasClients) return;
    final d = Motion.of(context, Motion.base);
    d == Duration.zero
        ? _form.jumpTo(0)
        : _form.animateTo(0, duration: d, curve: Motion.swift);
  }

  String _outfitText(List<_Outfit> outfits) => [
    for (final o in outfits)
      o.name.isEmpty ? o.prompt : '${o.name}: ${o.prompt}',
  ].join('\n');

  /// 照挑的换上;-1 是保留原来的。
  void _settle({required bool take}) => _redraw(() {
    for (final c in take ? _review ?? const <_Change>[] : const <_Change>[]) {
      final i = _picks[c.key] ?? 0;
      if (i < 0) continue;
      if (c.outfits case final o?) {
        _outfits = o;
      } else {
        _f[c.key] = c.options[i];
      }
    }
    _review = null;
  });
}

/// 窗口右边整栏(2026-12-26 用户在截图上圈的位置):和 AI 聊着改。
/// 顶上挑特征和服装写成 Tag 还是 NL,中间是聊过的几轮,底下是带给它看的图和输入框。
class _AssistPane extends StatelessWidget {
  const _AssistPane(this.s);

  final _CharacterDialogState s;

  Widget _bubble({required bool mine, required Widget child}) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: EdgeInsets.only(
        bottom: 10,
        left: mine ? 28 : 0,
        right: mine ? 0 : 28,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? PennaColors.primaryBg : PennaColors.slate50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: mine ? PennaColors.primaryBorder : PennaColors.border,
        ),
      ),
      child: child,
    ),
  );

  static TextStyle get _style =>
      TextStyle(fontSize: 13, height: 1.5, color: PennaColors.slate700);

  /// 用户说的一句:附上的图和文件在话上面。
  Widget _said(String ask, List<Attachment> files) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      if (files.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(left: 28, bottom: ask.isEmpty ? 10 : 6),
          child: AttachmentStrip(attachments: files),
        ),
      if (ask.isNotEmpty)
        _bubble(
          mine: true,
          child: SelectableText(
            ask,
            contextMenuBuilder: pennaTextMenu,
            style: _style,
          ),
        ),
    ],
  );

  Widget _busyRow(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        const SizedBox.square(
          dimension: 12,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Text(text, style: TextStyle(fontSize: 12, color: PennaColors.slate500)),
      ],
    ),
  );

  Widget _messages() {
    final busy = s._busy ?? (s._packing ? tr('正在压缩') : null);
    final pending = s._pending;
    if (busy == null && s._talk.isEmpty) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            size: 32,
            color: PennaColors.slate400,
          ),
          const SizedBox(height: 8),
          Text(
            tr('可以拖入图片和文件'),
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
        ],
      );
    }
    // 倒着排:最新的贴着输入框,往上翻看前面的;还没占满时从顶上排起。
    return Align(
      alignment: Alignment.topCenter,
      child: ListView(
        reverse: true,
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        children: [
          if (busy != null) _busyRow(busy),
          if (pending != null) _said(pending.ask, pending.files),
          for (final t in s._talk.reversed) ...[
            _bubble(mine: false, child: RichProse(t.reply, style: _style)),
            _said(t.ask, t.files),
          ],
        ],
      ),
    );
  }

  /// 左边的图排成一排:亮着的随话带给 AI,点一下换。
  Widget _references(BuildContext context) {
    final on = s._refs;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(
            tr('参考图'),
            style: TextStyle(fontSize: 12, color: PennaColors.slate500),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ScrollStrip(
              children: [
                for (final shot in s._shots)
                  Tooltip(
                    message: on.contains(shot) ? tr('点一下不带') : tr('点一下带上'),
                    child: InkWell(
                      onTap: () => s._toggleRef(shot),
                      borderRadius: BorderRadius.circular(8),
                      child: AnimatedOpacity(
                        duration: Motion.of(context, Motion.snap),
                        opacity: on.contains(shot) ? 1 : 0.35,
                        child: Container(
                          width: 40,
                          height: 44,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: PennaColors.slate50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: on.contains(shot)
                                  ? PennaColors.primary
                                  : PennaColors.border,
                            ),
                          ),
                          // 糊着的图点一下是带不带,不是看清。
                          child: IgnorePointer(
                            child: s._shotImage(shot.path, cache: 96),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _composer() => ComposerFrame(
    focus: s._askFocus,
    dragging: s._overChat,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        s.attachmentChips(),
        Focus(
          onKeyEvent: (_, e) => s.sendOnEnter(e, s._ask, s._write),
          child: TextField(
            controller: s._ask,
            focusNode: s._askFocus,
            minLines: 2,
            maxLines: 6,
            style: const TextStyle(fontSize: 13, height: 1.5),
            contextMenuBuilder: (context, state) =>
                pennaTextMenu(context, state, onPaste: s.pasteAttachments),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: s._talk.isEmpty ? tr('一句话设定,或说要怎么改') : tr('接着说要怎么改'),
              hintStyle: TextStyle(color: PennaColors.slate400),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Transform.translate(
              offset: const Offset(-6, 0),
              child: IconButton(
                tooltip: tr('添加图片或文本文件'),
                onPressed: s.pickAttachments,
                color: PennaColors.slate500,
                icon: const Icon(Icons.attach_file, size: 17),
                style: composerButton,
              ),
            ),
            const Spacer(),
            Bouncy(
              child: IconButton.filled(
                tooltip: tr('发送'),
                onPressed: s._busy == null ? s._write : null,
                icon: const Icon(Icons.arrow_upward, size: 16),
                style: composerButton,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 12, 10),
        child: Row(
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 16,
              color: PennaColors.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tr('AI 帮写'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Tooltip(
              message: tr('特征和服装的写法'),
              child: SegmentSwitch(
                items: const [(false, 'Tag'), (true, 'NL')],
                selected: s._nl,
                onChanged: s._setNl,
                dense: true,
              ),
            ),
          ],
        ),
      ),
      Divider(height: 1, color: PennaColors.border),
      Expanded(child: _messages()),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (s._shots.isNotEmpty) _references(context),
            _composer(),
          ],
        ),
      ),
    ],
  );
}

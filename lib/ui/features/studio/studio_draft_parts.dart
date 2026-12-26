part of 'studio_view_model.dart';

/// 这一轮只给 Agent 看成稿的目录和几段原文(见 [StudioDraftParts]):[ask] 是用户那句话,
/// [text] 是接在它后面的原文,[seen] 是它这一轮看过原文的段(第几页 → 标注),
/// [waiting] 是哪几页照等着确认的那一版给([StudioDraftParts._waitingFor])。
typedef DraftFocus = ({
  ChatMessage ask,
  String text,
  Map<int, Set<String>> seen,
  Set<int> waiting,
});

/// 工作台成稿的局部修改(2026-12-27 用户要求,同区域控制的 [StudioLayoutParts]):用户这句话像是
/// 只改一处、又认得出是哪几段时,系统提示里的成稿只列目录,那几段的原文接在他那条消息后面,
/// 别的由 Agent 写 `<read-parts>` 来读;认不出来的照旧给全文。没看过原文就改的段不放进成稿,
/// 把原文交给它重写。主聊天、副聊天共用。
extension StudioDraftParts on StudioViewModel {
  /// 本系列第 [n] 页的成稿,带标注;眼前这页带译文,别的页不带。没有这一页返回 null。
  /// [waiting] 里的页照等着确认的改动采纳之后的样子给。
  String? _draftAt(int n, [Set<int> waiting = const {}]) {
    final at = _pageAt(n);
    if (at == null) return null;
    final draft = waiting.contains(n)
        ? _proposed(at, labels: true)
        : _joined(
            labels: true,
            blocks: at == _page ? _blocks : _pages[at].blocks,
          );
    return at == _page ? draft : stripGlossLines(draft);
  }

  /// 哪几页等着确认的改动是上文 [sent] 里的回复写的:用户看着那一版接着说「再短一点」,
  /// 旧回复里的成稿又省掉了,得照改好的样子给。重新回复、改了话再发时,那条回复已经不在上文里,
  /// 照没改的给。
  Set<int> _waitingFor(Iterable<ChatMessage> sent) {
    final wrote = {
      for (final m in sent)
        if (!m.fromUser)
          for (final d in splitDrafts(m.text).drafts) ...d.text.split('\n'),
    };
    return {
      for (var n = 1; n <= seriesLength; n++)
        if (_draftAt(n, {n})!
            .split('\n')
            .toSet()
            .difference(_draftAt(n)!.split('\n').toSet())
            .any((l) => l.trim().isNotEmpty && wrote.contains(l)))
          n,
    };
  }

  /// 本系列第 [n] 页在 `_pages` 里的下标。
  int? _pageAt(int n) {
    final mine = [
      for (final (i, p) in _pages.indexed)
        if (p.series == series) i,
    ];
    return n < 1 || n > mine.length ? null : mine[n - 1];
  }

  /// 用户这次要改什么:这句是在答 Agent 上一条问的(`<options>`)时,连同他前面说的一起看,
  /// 不然点了「连画面一起改」,原来说的「裙子换成红的」就丢了。
  static String askedIn(List<ChatMessage> sent) {
    final said = <String>[];
    for (final m in sent.reversed) {
      if (m.tool || m.reviewer != null) continue;
      if (m.fromUser) {
        said.add(m.text);
      } else if (said.isNotEmpty &&
          (!m.text.contains('<options') || m.text.contains('<draft'))) {
        break;
      }
    }
    return said.reversed.join('\n');
  }

  /// 回复 [sent] 最后那句话时,只给 Agent 看哪几段;null 是照旧给全文。
  DraftFocus? draftFocus(List<ChatMessage> sent) {
    final at = sent.lastIndexWhere((m) => m.fromUser && !m.tool);
    if (at < 0 || layoutOnly || benchOnly) return null;
    final ask = sent[at];
    if (ask.skillIds.isNotEmpty ||
        StudioImageCheck.answersReview(sent) ||
        _answeredBrief(sent) != null ||
        // 这一轮里它又去读整个系列、加载了技能:要做的不是改一处。
        sent.skip(at).any((m) => !m.fromUser && _wholeWork.hasMatch(m.text))) {
      return null;
    }
    // 选中了一段来讨论的,那段的原文已经在他那条消息里。
    final quoted = draftLabels(ask.quote ?? '').toSet();
    final said = askedIn(sent);
    if (quoted.isEmpty && !wantsLocalEdit(said)) return null;

    final here = pageNumber(_page);
    final pages = quoted.isEmpty
        ? pagesSaid(said, seriesLength, here: here) ?? {here}
        : {here};
    final waiting = _waitingFor(sent.take(at));
    final parts = {
      for (final n in {here, ...pages})
        if (_draftAt(n, waiting) case final draft? when _hasParts(draft))
          n: n == here && quoted.isNotEmpty
              ? quoted
              : draftPartsSaid(said, draft),
    };
    if (!pages.any((n) => parts[n]?.isNotEmpty ?? false)) return null;

    final blocks = <String>[];
    var left = _seriesReadBudget;
    for (final MapEntry(key: n, value: labels) in parts.entries) {
      // 眼前这页有哪几段看目录;选中的那段已经在他那条消息里。
      if (n == here && (labels.isEmpty || quoted.isNotEmpty)) continue;
      final draft = _draftAt(n, waiting)!;
      final block = labels.isEmpty ? '' : describeDraftParts(n, draft, labels);
      left -= block.length;
      blocks.add(
        [
          if (n != here) '第 $n 页有这几段:${draftLabels(draft).join('、')}',
          if (block.isEmpty || left < 0) '第 $n 页的原文没有附上,要改先读。' else block,
        ].join('\n'),
      );
    }
    final text = blocks.isEmpty
        ? ''
        : '【程序附上:这句话说到的几段,成稿里现在的原文】照它们改;别的段没有附上。\n'
              '${blocks.join('\n\n')}';
    final seen = <int, Set<String>>{
      // 眼前这页没分几段时给的还是全文。
      here: parts.containsKey(here)
          ? {...quoted}
          : draftLabels(_draftAt(here, waiting)!).toSet(),
    };
    for (final shown in [
      text,
      for (final m in sent.skip(at))
        if (m.tool) m.text,
    ]) {
      draftPartsIn(shown).forEach((n, l) => (seen[n] ??= {}).addAll(l));
    }
    return (ask: ask, text: text, seen: seen, waiting: waiting);
  }

  /// 分了三段以上才值得只给几段。
  static bool _hasParts(String draft) => draftLabels(draft).length > 2;

  /// 记在回复上的一句:这句话说到的是哪几段。它自己多读的另有「读了成稿」一行,不混在一起。
  static String? noteOf(DraftFocus? focus) => focus == null
      ? null
      : tr('局部修改 · {0}', [
          {
            ...draftLabels(focus.ask.quote ?? ''),
            for (final labels in draftPartsIn(focus.text).values) ...labels,
          }.join(tr('、')),
        ]);

  /// 系统提示里眼前这页的成稿:改一处时只列目录。
  String _draftView(DraftFocus? focus) {
    if (focus == null) return _joined(labels: true);
    final draft = _draftAt(pageNumber(_page), focus.waiting)!;
    if (!_hasParts(draft)) return draft;
    final pinned = {
      for (final b in _blocks)
        if (_isSection(b)) ...draftLabels(b.text),
    };
    return '(只列目录:有哪几段、各写了多长)\n${draftOutline(draft, pinned: pinned)}';
  }

  /// 怎么读、什么时候多读、什么时候先问。
  String _draftPartsRule(DraftFocus? focus) {
    if (focus == null) return '';
    const read =
        '先读:这条回复只写 <$readPartsTag>场景, 光影</$readPartsTag>'
        '(照目录里的标注写,逗号隔开;别的页写 <$readPartsTag page="页码">,'
        '好几页写 page="2-5" 或 page="全部"),程序把原文交给你再接着写。';
    if (focus.ask.quote != null) {
      return '【局部修改】用户这次只说他选中的那一段,成稿的别的段只给你目录;'
          '要参考别的段、别的页,$read';
    }
    return '【局部修改】用户这次只改一处,成稿只给你目录:\n'
        '- 他说到的几段,连同概括整张图的那段(如【画面】),原文已经由程序接在他那条消息后面'
        '(<draft-parts>);概括的那段里也提到要改的东西时一起改。没附上、又要照着原文改的,$read\n'
        '- <draft> 里只写动过的段,标注照目录写,不带 replace;'
        '一段里只改用户说的那部分,别的句子照原文抄回来。\n'
        '- 要改的这段和前后相邻的一两段有联系时(写的是同一样东西、同一个动作,改了这边那边就对不上),'
        '把有联系的那一两段也读来,看要不要跟着改;没有联系的不读。\n'
        '- 除了用户说到的,还得改别的段才说得通时,'
        '${config.config.autoApprove ? '一起改掉,正文里说清动了哪几段。' : '先用 <options> 问一句(「只改这一处」「连某某一起改」),'
                  '这条回复不写 <draft>;他说过要一起改的就不用问。'}\n'
        '- 要整篇重写、换写法、照着这页另写一张时,才读 <$readPartsTag>全部</$readPartsTag>。\n'
        '- 上文里〔程序注:…〕是程序替你省略的记号,不要照抄:要改成稿就写出 <draft>。';
  }

  /// 回复里写了 `<read-parts>`,或者没看过原文就改了哪几段:把原文交还给它,[note] 记在那一步上。
  /// 两样都没有返回 null。
  ({String text, String note})? _readDraftParts(
    String prose,
    DraftFocus? focus,
  ) {
    final names = <String>{};
    final waiting = focus?.waiting ?? const <int>{};
    var left = _seriesReadBudget;
    String give(int n, Set<String> labels) {
      final block = describeDraftParts(n, _draftAt(n, waiting)!, labels);
      left -= block.length;
      return left < 0 ? '第 $n 页:太长没有附上,分几次读。' : block;
    }

    final asked = [
      for (final m in _readPartsBlock.allMatches(prose))
        if (m[2]!.trim().isNotEmpty)
          ...() {
            names.add(m[2]!.trim());
            final page = RegExp('page\\s*=\\s*["\']?([^"\'>]+)')
                .firstMatch(m[1] ?? '')?[1];
            final pages = page == null
                ? {pageNumber(_page)}
                : pageNumbers(page, seriesLength);
            if (pages == null) {
              return ['没有第 $page 页:这个系列一共 $seriesLength 页。'];
            }
            return [
              for (final n in pages)
                ...() {
                  final draft = _draftAt(n, waiting)!;
                  final all = draftLabels(draft);
                  if (all.isEmpty) return ['第 $n 页没有分段,全文是:\n$draft'];
                  final (:labels, :unknown) = draftPartsAsked(m[2]!, draft);
                  return [
                    if (labels.isNotEmpty) give(n, labels),
                    if (unknown.isNotEmpty)
                      '第 $n 页没有找到:${unknown.join('、')}。它有这几段:${all.join('、')}。',
                  ];
                }(),
            ];
          }(),
    ];
    final blind = _blindParts(prose, focus);
    names.addAll(blind.values.expand((l) => l));
    if (names.isEmpty) return null;
    return (
      text: [
        if (asked.isNotEmpty) '【成稿的原文】现在写的是:\n${asked.join('\n\n')}',
        if (blind.isNotEmpty)
          '【程序核对:这条回复没有放进成稿】下面这几段你没看过原文就改写了,放上去会盖掉用户原来的内容。'
              '原文在这里:没要你改的句子照原样抄回来,本来就不用改的段不写。'
              '把这条回复重写一遍,没问题的几份也照写;要是另画一张,写 page="新"。\n'
              '${[for (final MapEntry(:key, :value) in blind.entries) give(key, value)].join('\n\n')}',
      ].join('\n\n'),
      note: tr('读了成稿 · {0}', [names.join(tr('、'))]),
    );
  }

  /// 回复里的成稿改到了哪几段它没看过原文的(第几页 → 标注)。
  /// 复制了页的不查:后面写的页码是复制出来的那几页的,内容刚从原来的页搬过去。
  Map<int, Set<String>> _blindParts(String reply, DraftFocus? focus) {
    final drafts = splitDrafts(reply).drafts;
    if (focus == null || drafts.any((d) => d.copy)) return const {};
    final out = <int, Set<String>>{};
    for (final d in drafts) {
      if (_blindIn(d, focus) case final b?) {
        (out[b.page] ??= {}).addAll(b.labels);
      }
    }
    return out;
  }

  /// 成稿 [d] 放上去会盖掉哪几段它没看过原文的内容。新开的页、留空要删的段不算;
  /// 带 replace 的会换掉整页,没写到的段也算。
  ({int page, Set<String> labels})? _blindIn(AgentDraft d, DraftFocus? focus) {
    if (focus == null || !d.writes || !d.complete) return null;
    final n = d.page == null ? pageNumber(_page) : int.tryParse(d.page!);
    final draft = n == null ? null : _draftAt(n, focus.waiting);
    if (draft == null) return null;
    final written = {
      for (final s in d.sections)
        if (s.text.trim().isNotEmpty) s.label,
    };
    final labels = {
      for (final s in sectionSpans(draft))
        if (s.label.isNotEmpty &&
            draft.substring(s.textStart, s.end).trim().isNotEmpty &&
            (d.replace || written.contains(s.label)))
          s.label,
    }.difference(focus.seen[n] ?? const {});
    return labels.isEmpty ? null : (page: n!, labels: labels);
  }
}

/// 这一轮里 Agent 要读整个系列、要加载技能。
final _wholeWork = RegExp('<(?:$readSeriesTag|$loadSkillTag)\\b');

part of 'studio_view_model.dart';

/// 局部修改(2026-12-26 用户要求:改一处时 Agent 不直接拿到全部段落,按类型只拿对应的那几段,
/// 前后相邻的有联系时再多拿,要动别的先问)。系统提示里只有画板的目录(`LayoutBoard.prompt`);
/// 用户这句话说到的几部分由程序附上原文,别的 Agent 自己写 `<read-parts>` 来读(走工具循环)。
extension StudioLayoutParts on StudioViewModel {
  /// 怎么读、什么时候多读、什么时候先问。画板空着时没有可改的,不提。
  String get _partsPrompt {
    if (layout == null || layout!.layout.isEmpty) return '';
    return '【局部修改】改哪一处就只看那一处:\n'
        '- 用户这句话说到的几部分,原文已经由程序接在他那条消息后面(<board-parts>)。'
        '没附上、又要照着原文改的,先读:这条回复只写 <$readPartsTag>满月, 整体描述</$readPartsTag>'
        '(块的名字或序号、整体描述、画风、「某某的角色卡」,逗号隔开;同系列别的页写 <$readPartsTag page="页码">),'
        '程序把原文交给你再接着改。只换位置、大小、前后的,照目录改,不用读原文。\n'
        '- 要改的这块和前后相邻的一两块有联系时(挨着、挡着、递着同一样东西、在同一格里、写的是同一件事),'
        '把有联系的那一两块也读来,看要不要跟着改;没有联系的不读。\n'
        '- 整体描述里说到它的那几句也附着:这次的改动让它们对不上时,一起用 replace 换掉。\n'
        '- 除了用户说到的,还得改别的块才说得通时,'
        '${config.config.autoApprove ? '一起改掉,正文里说清动了哪几块。' : '先用 <options> 问一句(「只改这一处」「连某某一起改」),'
                  '这条回复不写 <edit-layout>;他说过要一起改、或只是整体描述里那一句,就不用问。'}\n'
        '- 要整份重写描述、换画法,才读 <$readPartsTag>全部</$readPartsTag>。';
  }

  /// [sent] 里用户最后这句话说到的几部分的原文,接在那条消息后面(不存);没说到是空串。
  /// 选中了一块来讨论的,那块的原文已经在引用里。「交给 Agent」是照画板重写全部描述,全都要。
  String _saidParts(List<ChatMessage> sent) {
    final board = layout;
    if (!layoutOnly || board == null || board.layout.isEmpty) return '';
    final l = board.layout;
    final said = StudioDraftParts.askedIn(sent);
    final text = describeLayoutParts(
      l,
      layoutKeepFor(said) == LayoutKeep.describe
          ? allLayoutParts(l)
          : layoutPartsSaid(said, l),
      ratio: board.byRatio,
    );
    return text.isEmpty
        ? ''
        : '【程序附上:这句话说到的几部分,画板上现在的原文】replace 的 find 照这里抄;别的部分没有附上。\n$text';
  }

  /// 本系列第 [page] 页的布局(眼前那页是画板上的);没有这一页返回 null。
  Layout? _layoutAt(String? page) {
    final board = layout!;
    final n = int.tryParse(page ?? '');
    if (n == null) return board.layout;
    final mine = [
      for (final (i, p) in _pages.indexed)
        if (p.series == series) i,
    ];
    if (n < 1 || n > mine.length) return null;
    if (mine[n - 1] == _page) return board.layout;
    final d = board.defaultSize;
    return StudioLayoutPages._layoutOf(
      _pages[mine[n - 1]].blocks.map((b) => b.text).join(),
      Layout(width: d.width, height: d.height),
    );
  }

  /// `<read-parts>` 里点了名、眼前这页却没有的角色卡:本系列别的页的、角色库里的。
  Map<String, String> _otherCards(String query, Layout l) => {
    for (final name in layoutPartsAsked(query, l).unknown)
      if (name.replaceFirst(RegExp(r'的?角色卡$'), '').trim() case final who
          when who.isNotEmpty)
        if (_seriesCast[who] case final card?)
          who: card
        else if (_libraryCard(who) case final c?)
          who: castDefaultOf(entryOf(c)),
  };

  /// 回复里写了 `<read-parts>`:那几部分的原文交还给模型,[note] 记在那一步上。没写返回 null。
  /// 角色卡不在布局里、角色库里有的,照角色库的给。工作台那边读的是成稿([focus] 见 [StudioDraftParts])。
  ({String text, String note})? _readParts(String prose, DraftFocus? focus) {
    if (!layoutOnly) return benchOnly ? null : _readDraftParts(prose, focus);
    final board = layout;
    if (board == null) return null;
    final texts = <String>[], names = <String>[];
    for (final m in _readPartsBlock.allMatches(prose)) {
      if (m[2]!.trim().isEmpty) continue;
      final page = RegExp(r'page\s*=\s*"(\d+)"').firstMatch(m[1] ?? '')?[1];
      final on = page == null ? '' : '第 $page 页';
      final l = _layoutAt(page);
      if (l == null) {
        texts.add('这个系列没有$on。');
        continue;
      }
      final all = l.copyWith(cast: {...l.cast, ..._otherCards(m[2]!, l)});
      final asked = layoutPartsAsked(m[2]!, all);
      _seenCards.addAll(asked.parts.cast);
      names.add(m[2]!.trim());
      texts.add(
        [
          '【布局的原文】$on画板上现在写的是:',
          if (page != null) layoutOutline(l, ratio: board.byRatio),
          describeLayoutParts(all, asked.parts, ratio: board.byRatio),
          if (asked.unknown.isNotEmpty)
            '没有找到:${asked.unknown.join('、')}(照【布局画板】目录里的名字或序号写)。',
        ].where((s) => s.isNotEmpty).join('\n'),
      );
    }
    return texts.isEmpty
        ? null
        : (
            text: texts.join('\n\n'),
            note: tr('读了布局 · {0}', [names.join(tr('、'))]),
          );
  }

  /// 自己以前写的第 [i] 条回复发回去的样子:里面的布局、透视、灯光不重发,画板可能已被用户改过。
  /// 后面紧跟着工具结果的是查资料的那条,里面的布局没放上画板。旧存档里的回复还夹着思考,也拆掉。
  /// [brief] 是工作台只给目录的那一轮:以前写的成稿也省掉。
  String _resent(List<ChatMessage> sent, int i, {bool brief = false}) {
    final text = forgetLighting(
      forgetPerspectives(
        forgetLayers(
          forgetLayouts(
            splitThinking(sent[i].text).rest,
            placed:
                i + 1 >= sent.length ||
                !sent[i + 1].tool ||
                sent[i + 1].reviewer != null,
          ),
        ),
      ),
    );
    return brief ? forgetDrafts(text) : text;
  }

  /// 从第几条起,消息里读过的原文还算数:最后一句用户的话、或最后一次交布局之后。
  /// 更早的可能已经改过,重发时省掉([forgetParts])。
  static int freshPartsFrom(List<ChatMessage> sent) =>
      sent.lastIndexWhere((m) => m.fromUser ? !m.tool : hasLayoutIn(m.text));
}

final _readPartsBlock = RegExp(
  '<$readPartsTag(\\s[^>]*)?>([\\s\\S]*?)</$readPartsTag>',
);

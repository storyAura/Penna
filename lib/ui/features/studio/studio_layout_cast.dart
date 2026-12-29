part of 'studio_view_model.dart';

/// 区域控制的角色卡(2026-12-26 用户要求:分性别、年龄、特征、服装几件,Agent 只写变量、
/// 看不到内容,换角色只换卡)。怎么拆、怎么换成内容见 `layout_cast_parts.dart`。
extension StudioLayoutCast on StudioViewModel {
  /// 「我的」里名字就是 [name] 的角色,没有再看别名(照当变量用的样子比,见 [castNameOf])。
  CharacterCard? _libraryCard(String name) {
    final want = castNameOf(name).toLowerCase();
    if (want.isEmpty) return null;
    bool same(String n) => castNameOf(n).toLowerCase() == want;
    final all = characters?.cards ?? const <CharacterCard>[];
    return all.where((c) => same(c.name)).firstOrNull ??
        all.where((c) => CharacterStore.aliasesOf(c).any(same)).firstOrNull;
  }

  /// 查到的角色是用户自己存的:给区域控制的 Agent 只列有哪几件;别处、内置的角色返回 null。
  String? _partsOf(CharacterHit hit) {
    if (!layoutOnly || hit.prompt.isEmpty) return null;
    final card = _libraryCard(hit.name);
    return card == null ? null : castListing(castDefaultOf(entryOf(card)));
  }

  /// 查到的角色写成给模型看的一段。
  String _describePeople(Map<String, List<CharacterHit>> people) =>
      formatCharacterResults(
        people,
        formOf: characterDict?.parentOf,
        partsOf: _partsOf,
      );

  /// 布局刚放上,把角色卡补齐:[had] 是原来就有卡的;描述里用到、人物块写着、这次新写了卡的名字,
  /// 角色库「我的」里有就用角色库的。Agent 看不到那张卡的内容,自己写的长相不算数;
  /// 看过原文的、或只写了几件服装的(换装),照它写的。已有的卡没写长相的也照角色库补上。
  void _fillCards(Set<String> had) {
    final board = layout!;
    final l = board.layout;
    final names = {
      ...castUnknown(l),
      for (final b in l.boxes)
        if (b.label == 'character' && !b.skipped && castOf(l, b) == null)
          castKeyOf(b.name),
      ...l.cast.keys.where(
        (k) => !had.contains(k) || k != sharedCard && !castHasLooks(l.cast[k]!),
      ),
    };
    final add = <String, String>{};
    for (final name in names) {
      final card = _libraryCard(name);
      if (card == null) continue;
      final text = castDefaultOf(entryOf(card));
      // 角色库里只写了特征的:标出来,Agent 配的衣服才留得住(没标记的是整张换)。
      final bare = !text.contains('【') && card.custom.trim().isEmpty;
      final mine = {name: bare ? '【特征】$text' : text};
      final wrote = {name: ?l.cast[name]};
      final trust =
          _seenCards.contains(name) || !castHasLooks(wrote[name] ?? '');
      add.addAll(trust ? mergeCast(mine, wrote) : mergeCast(wrote, mine));
    }
    if (add.isNotEmpty) board.setCast({...l.cast, ...add});
  }

  /// 眼前这页的角色卡从 [was] 改成了 [now]:同系列别的页上还是原来那张的跟着换,
  /// 一个角色在每一页才一样。
  void _shareCast(Map<String, String> was, Map<String, String> now) {
    final changed = {
      for (final MapEntry(:key, :value) in was.entries)
        if (now[key] case final fresh? when fresh != value) key: fresh,
    };
    if (changed.isEmpty) return;
    _editOtherPages(
      (l) =>
          l.cast.entries.any(
            (e) => changed.containsKey(e.key) && e.value == was[e.key],
          )
          ? l.copyWith(
              cast: {
                for (final e in l.cast.entries)
                  e.key: e.value == was[e.key]
                      ? changed[e.key] ?? e.value
                      : e.value,
              },
            )
          : null,
    );
  }

  /// 同系列除了眼前这页的每一页都交给 [edit] 改;返回 null 的那页不动。
  void _editOtherPages(Layout? Function(Layout l) edit) {
    final next = [..._pages];
    var any = false;
    for (final (i, p) in _pages.indexed) {
      if (i == _page || p.series != series) continue;
      final text = p.blocks.map((b) => b.text).join();
      if (text.trim().isEmpty) continue;
      final made = edit(StudioLayoutPages._layoutOf(text, const Layout()));
      if (made == null) continue;
      any = true;
      next[i] = (
        series: p.series,
        name: p.name,
        blocks: List.unmodifiable([
          (text: jsonEncode(made.toJson()), pinned: false),
        ]),
        pending: p.pending,
        queued: p.queued,
      );
    }
    if (any) _pages = List.unmodifiable(next);
  }

  /// 换角色(2026-12-26 用户要求「到时换角色,只要在角色卡那改一下」):本系列每一页的 [from]
  /// 都换成 [to] 的 [card],描述里的变量、人物块的名字跟着换,描述一个字不重写。
  void swapCharacter(String from, String to, String card) {
    // 先换眼前这页:操作记录在它变之前拍下整个系列的样子,回滚时一起回去。
    layout!.swapCharacter(from, to, card);
    _editOtherPages(
      (l) => l.cast.containsKey(from) ? swapCast(l, from, to, card) : null,
    );
    _changed();
  }

  /// 去掉几张角色卡(2026-12-27 用户要求能删):本系列每一页一起去掉,不然下次放布局时
  /// 又从别的页带回来。
  void dropCharacters(Set<String> names) {
    layout!.dropCharacters(names);
    _editOtherPages(
      (l) => l.cast.keys.any(names.contains) ? dropCast(l, names) : null,
    );
    _changed();
  }

  /// 本系列的角色卡怎么写:定了的只列每张卡有哪几件,没定就让 Agent 写进 summary.cast。
  String _castPrompt(Map<String, String> cast) {
    final shared = switch (_libraryCard(sharedCard)) {
      final c? when !cast.containsKey(sharedCard) => castListing(
        castDefaultOf(entryOf(c)),
      ),
      _ => '',
    };
    final free = shared.isEmpty
        ? ''
        : '\n角色库里还有「$sharedCard」,谁都能穿;用户要换成这几套里的才用,描述里直接写变量,不用写进 "cast":$shared';
    final cards = [
      for (final e in cast.entries)
        '- ${e.key}${e.key == sharedCard ? '(谁都能穿)' : ''}:${castListing(e.value)}',
    ];
    return cast.keys.every((k) => k == sharedCard)
        ? '【本系列角色卡】还没定。这次的布局里有人物时,在 summary 里加一个 "cast",'
              '每个出场的角色一张卡:$_castShape\n'
              '- 用户自己存在角色库里的角色不用写卡,程序照角色库放进来,你照查到的部件写变量。\n'
              '- 几个角色的发色、发型、帽子、衣服颜色要写得分得开,相近的地方写明区别。'
              '$free\n$_castVarRule'
        : '【本系列角色卡】已定。你看得到每张卡有哪几件,看不到内容,程序交出去时才换成内容:\n'
              '${cards.join('\n')}$free\n'
              '- 换装就换成那一套的变量。卡里没有的衣服,在 summary 的 "cast" 里给他加一套,服装号往后排,'
              '只写新加的:{"凛": {"服装3(泳装)": {"全身": "navy one-piece swimsuit"}}}。\n'
              '- 用户要改卡里写的东西(发色、哪件衣服的颜色)时,先用 <$readPartsTag>凛的角色卡</$readPartsTag> 读到原文,'
              '再在 "cast" 里只写改了的那几件,没写到的照旧。\n'
              '- 新角色出场时在 "cast" 里加他的卡:$_castShape\n'
              '$_castVarRule';
  }

  /// 一张卡怎么写。
  static const _castShape =
      '{"凛": {"性别": "a slender girl", "年龄": "young adult", '
      '"特征": "short black bob, bright green eyes, a small silver hairpin", '
      '"服装1(通勤装)": {"上": "navy blazer over a white shirt, red ribbon tie", '
      '"下": "grey pleated skirt, black tights"}}}。'
      '名字用中文短名(维尔汀、凛),内容全用英文。性别写他是谁(作品里的角色写英文名加作品名),'
      '年龄写看上去多大、什么体型;特征只写长在身上、每格都不变的:发色发型、瞳色、标志物,不写表情和动作;'
      '每套服装都拆成上、中、下(连身的只写"全身"),写清主色和款式。'
      '作品里的角色先查角色库,照查到的写。';

  /// 描述里提到角色一律写变量(2026-12-23、12-26 用户要求)。
  static const _castVarRule =
      '【角色变量】有角色卡的角色,长相和衣服在描述里一律写变量,不写内容。只写卡里有的部件:\n'
      '- {凛~特征} 是性别、年龄加特征;{凛~服装1} 是一整套,{凛~服装1~上} 是其中一件;'
      '「通用」的衣服写 {通用~服装1~全身}。\n'
      '- 人物块的 caption 先写 {名字~特征}(漫画页前面先写 "In panel 2, "),接动作、表情、视线,再写这一格看得见的衣服:'
      '"{凛~特征} leaning on the railing, wearing {凛~服装1~上}, wind in her hair"。'
      '半身像不写下身,只露脸的不写衣服。\n'
      '- 人物块的 name 写成「名字·格号」(凛·3),一个人物块只放一个角色,几个人同在一格就各画一块。\n'
      '- 只是说到这个人时(整体描述、别的块里)写 {{凛}},两层花括号,程序换成简短的称呼:'
      '"In the foreground, {{维尔汀}} stands at the center, looking back at {{凛}}"。'
      '出场的角色程序会在整体描述末尾列一遍,不用你写。\n'
      '- 不要把外貌服装自己又写一遍(a fox-eared swordsman、the girl in the black hat),也不直接写名字:'
      '用户换角色时只换角色卡,描述不用动。画板上已有的描述里还写着外貌的,这次改到时顺手换成变量。';
}

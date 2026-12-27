import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../core/harness/characters/character_assist.dart';
import '../../../core/harness/characters/character_card_prompt.dart';
import '../../../core/harness/draft_block.dart' show isTagStyle;
import '../../../core/harness/providers/llm_http.dart' show LlmException;
import '../../../core/harness/characters/character_dict.dart';
import '../../../data/services/character_pack.dart';
import '../../../data/services/character_store.dart';
import '../../../data/services/config_service.dart';
import '../../core/gallery.dart';
import '../../core/native_drop.dart';
import '../../core/scroll_strip.dart';
import '../../core/section_box.dart';
import '../../core/smooth_scroll.dart';
import '../../core/standing_art.dart';
import '../../core/blur_veil.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_sections.dart';
import '../studio/attachment_input.dart';
import '../studio/attachment_view.dart';
import '../studio/image_viewer.dart';
import '../studio/markdown_text.dart';
import 'official_art_dialog.dart';
import 'outfit_fields.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';

part 'character_cards.dart';
part 'character_dialog.dart';
part 'character_dialog_assist.dart';
part 'character_dialog_outfits.dart';
part 'character_dialog_parts.dart';

/// 内置角色一次最多列出几个。
const _maxBuiltin = 30;

/// 先摆出来的系列有几个(角色最多的那些)。
const _maxSeries = 80;

/// 搜索时最多列出几个名字对得上的系列。
const _maxSeriesHits = 10;

/// 系列的格子至少这么宽,窗口窄了就少排几列;格子之间隔这么远。
const _seriesTileWidth = 220.0;
const _seriesGap = 10.0;

/// 「我的」大缩略图的格子至少这么宽。
const _mineTileWidth = 180.0;

/// 角色库的几页:一起查的全部、用户自己存的、内置的、收藏的内置系列和角色。
enum _Tab { all, mine, builtin, favorites }

/// 角色库:用户自己存的角色(名字、图、提示词)、内置的 Danbooru 角色、收藏,各占一页;
/// 「全部」把自己存的和内置的放在一起查。
class CharactersPage extends StatefulWidget {
  const CharactersPage({
    super.key,
    required this.store,
    required this.dict,
    this.config,
    this.describe,
    this.assist,
    this.draw,
  });

  final CharacterStore store;

  /// 设置:「找官方立绘」开着时卡片上才有那个按钮;测试里不给。
  final ConfigService? config;

  /// 选好立绘后转成描述用的(眼前对话的模型);不给就不能转。
  final DescribeArt? describe;

  /// 添加角色窗口里的 AI 帮写、试出一张;不给就没有那两样(测试里)。
  final AssistCharacter? assist;
  final DrawCharacter? draw;

  /// 内置的角色;没有就只有用户自己的那部分(测试用)。
  final CharacterDict? dict;

  @override
  State<CharactersPage> createState() => _CharactersPageState();
}

class _CharactersPageState extends State<CharactersPage> {
  var _query = '';

  /// 搜索框:点了搜出来的系列要把它清空。
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  var _tab = _Tab.all;

  /// 打开一个系列看它名下的角色;从搜索结果、收藏点进来的,先把搜索清掉、切到内置。
  void _openSeries(String name) {
    _search.clear();
    setState(() {
      _query = '';
      _series = name;
      _tab = _Tab.builtin;
    });
  }

  void _reportSave(bool saved) {
    if (!saved) showToast(context, tr('保存失败'), warn: true);
  }

  Widget _builtinCard(CharacterHit hit) => _BuiltinCard(
    hit: hit,
    formOf: widget.dict?.parentOf(hit.name),
    onSave: () => _edit(from: hit),
    favorite: widget.store.isFavoriteCharacter(hit.name),
    onFavorite: () => _reportSave(widget.store.toggleCharacter(hit.name)),
    custom:
        widget.store.cards
            .where((c) => c.tag == hit.name)
            .firstOrNull
            ?.custom ??
        '',
    onFindArt: _artOn ? () => _findArt(hit: hit) : null,
  );

  /// 收藏页:收藏的系列在上,角色在下,新收藏的在前。
  Widget _favorites(CharacterDict dict) {
    final store = widget.store;
    final series = [
      for (final s in store.favoriteSeries) (name: s, count: dict.countOf(s)),
    ];
    final hits = [for (final n in store.favoriteCharacters) ?dict.byName(n)];
    if (series.isEmpty && hits.isEmpty) {
      return _Empty(tr('还没有收藏 · 在内置里点星标'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (series.isNotEmpty) ...[
          _Heading(tr('系列'), tr('{0} 个', [series.length])),
          const SizedBox(height: 8),
          _seriesGrid(series),
          const SizedBox(height: 18),
        ],
        if (hits.isNotEmpty) ...[
          _Heading(tr('角色'), tr('{0} 个', [hits.length])),
          for (final hit in hits) ...[
            const SizedBox(height: 8),
            _builtinCard(hit),
          ],
        ],
      ],
    );
  }

  /// 正在看哪个系列里的内置角色;null 是在看各个系列。
  String? _series;

  /// 「我的」按大缩略图(看图)还是列表看。
  var _grid = false;

  /// 换封面:[path] 是拖上来的图,没给就让用户选一张。原样存,同添加角色。
  Future<void> _setImage(CharacterCard card, [String? path]) async {
    path ??= (await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('图片'), extensions: imageMimes.keys.toList()),
      ],
    ))?.path;
    if (path == null || !mounted) return;
    final image = await readCharacterImage(context, path);
    if (image == null || !mounted) return;
    final saved = widget.store.put(
      id: card.id,
      name: card.name,
      prompt: card.prompt,
      image: image,
    );
    if (saved == null) showToast(context, tr('预览图没存上'), warn: true);
  }

  /// 实验性功能「找官方立绘」开着。
  bool get _artOn => widget.config?.config.officialArt ?? false;

  Future<void> _findArt({CharacterCard? card, CharacterHit? hit}) async {
    final config = widget.config;
    if (config == null) return;
    await findOfficialArt(
      context,
      store: widget.store,
      config: config,
      describe: widget.describe,
      card: card,
      hit: hit,
    );
  }

  Widget _mine(CharacterCard card) {
    final actions = (
      onEdit: () => _edit(card: card),
      onDelete: () => _delete(card),
      onUpload: () => _setImage(card),
      onRemoveImage: card.image.isEmpty
          ? null
          : () {
              if (!widget.store.removeImage(card.id)) {
                showToast(context, tr('保存失败'), warn: true);
              }
            },
      onFindArt: _artOn ? () => _findArt(card: card) : null,
    );
    return GalleryItem(
      key: ValueKey(card.id),
      id: card.id,
      onMove: (dragged) => _reportSave(widget.store.move(dragged, card.id)),
      onImage: (path) => _setImage(card, path),
      child: _grid
          ? _MineTile(card: card, actions: actions)
          : _MineCard(card: card, actions: actions),
    );
  }

  /// 大缩略图:一样大的格子排成几列。
  Widget _mineGrid(List<CharacterCard> cards) => LayoutBuilder(
    builder: (context, box) {
      final columns = (box.maxWidth / _mineTileWidth).floor().clamp(2, 8);
      final width = ((box.maxWidth - _seriesGap * (columns - 1)) / columns)
          .floorToDouble();
      return Wrap(
        spacing: _seriesGap,
        runSpacing: _seriesGap,
        children: [
          for (final c in cards) SizedBox(width: width, child: _mine(c)),
        ],
      );
    },
  );

  /// 添加、修改一个角色;[from] 是照内置的存一份,[name] 是新加的那张先叫什么。
  Future<void> _edit({
    CharacterCard? card,
    CharacterHit? from,
    String name = '',
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CharacterDialog(
        store: widget.store,
        id: card?.id,
        entry: card != null
            ? entryOf(card)
            : (
                name: from?.name ?? name,
                ip: from?.series ?? '',
                alias: from?.alias ?? '',
                intro: '',
                prompt: from == null ? '' : _traits(from),
                clothing: from?.outfit ?? '',
                clothingName: '',
                outfits: const [],
                custom: '',
                tag: '',
                persona: noPersona,
              ),
        shots: card == null ? const [] : shotsOf(card),
        assist: widget.assist,
        describe: widget.describe,
        draw: widget.draw,
        versions: widget.config?.config.artVersions ?? 1,
        nl: widget.config?.config.characterNl ?? false,
        compress: widget.config?.config.compressImages ?? true,
        onNl: (v) {
          final c = widget.config;
          c?.update(c.config.copyWith(characterNl: v));
        },
      ),
    );
    if (saved == true && mounted) showToast(context, tr('已存进角色库'));
  }

  /// 导入搬家包(带图)或标准 JSON 的角色文件(导出的、Agent 整理的):同名的改那一个。
  Future<void> _import() async {
    final picked = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('角色'), extensions: const ['zip', 'json']),
      ],
    );
    if (picked == null || !mounted) return;
    try {
      final (:names, :total) = await importCharacterFile(
        widget.store,
        picked.path,
      );
      if (!mounted) return;
      if (total == 0) {
        return showToast(context, tr('没有能导入的角色'), warn: true);
      }
      final count = tr('已导入 {0} 个角色', [names.length]);
      final partial = names.length < total;
      showToast(
        context,
        partial ? '$count · ${tr('保存失败')}' : count,
        warn: partial,
      );
    } on FormatException {
      if (mounted) showToast(context, tr('不是角色文件'), warn: true);
    } on FileSystemException catch (e) {
      if (mounted) {
        showToast(context, tr('读不了这个文件:{0}', [e.message]), warn: true);
      }
    }
  }

  /// 导出「我的」全部角色:[pack] 是连图一起的搬家包(zip),不然只有文字(JSON)。
  Future<void> _export({required bool pack}) async {
    final ext = pack ? 'zip' : 'json';
    final at = await getSaveLocation(
      suggestedName: 'penna-characters.$ext',
      acceptedTypeGroups: [
        XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
      ],
    );
    if (at == null) return;
    // 保存窗口里把扩展名删了的补上:导入靠它认是哪一种。
    final path = at.path.toLowerCase().endsWith('.$ext')
        ? at.path
        : '${at.path}.$ext';
    try {
      final count = widget.store.cards.length;
      if (pack) {
        await writeCharacterPack(widget.store.cards, path);
      } else {
        await File(path).writeAsString(widget.store.exportJson(), flush: true);
      }
      if (mounted) showToast(context, tr('已导出 {0} 个角色', [count]));
    } on FileSystemException catch (e) {
      if (mounted) {
        showToast(context, tr('导出失败:{0}', [e.message]), warn: true);
      }
    }
  }

  /// 「导出」按钮底下弹出两种选法。
  Future<void> _exportMenu(BuildContext anchor) async {
    final box = anchor.findRenderObject()! as RenderBox;
    final over = Overlay.of(anchor).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(
      Offset(0, box.size.height + 4),
      ancestor: over,
    );
    PopupMenuItem<bool> item(bool pack, String title, String note) =>
        PopupMenuItem(
          value: pack,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 13)),
              Text(
                note,
                style: TextStyle(fontSize: 11, color: PennaColors.slate500),
              ),
            ],
          ),
        );
    final pack = await showMenu<bool>(
      context: anchor,
      popUpAnimationStyle: Motion.menu(context),
      position: RelativeRect.fromRect(
        at & Size(box.size.width, 0),
        Offset.zero & over.size,
      ),
      items: [
        item(true, tr('搬家包(带图)'), tr('换电脑用 · ZIP')),
        item(false, tr('只要文字'), 'JSON'),
      ],
    );
    if (pack != null && mounted) await _export(pack: pack);
  }

  Future<void> _delete(CharacterCard card) async {
    final confirmed = await confirmDelete(
      context,
      tr('删除角色「{0}」?', [card.name]),
      tr('删掉后找不回来。'),
    );
    if (confirmed && mounted) _reportSave(widget.store.remove(card.id));
  }

  /// 一格一个系列,格子一样大,排成整齐的几列(宽的时候 5 列)。
  Widget _seriesGrid(Iterable<({String name, int count})> series) =>
      LayoutBuilder(
        builder: (context, box) {
          final columns = (box.maxWidth / _seriesTileWidth).floor().clamp(2, 5);
          final width = (box.maxWidth - _seriesGap * (columns - 1)) / columns;
          return Wrap(
            spacing: _seriesGap,
            runSpacing: _seriesGap,
            children: [
              for (final s in series)
                SizedBox(
                  // 留一点余量:算出来的小数宽度加起来不能超过一行。
                  width: width.floorToDouble(),
                  child: _SeriesTile(
                    name: s.name,
                    count: s.count,
                    onTap: () => _openSeries(s.name),
                    favorite: widget.store.isFavoriteSeries(s.name),
                    onFavorite: () =>
                        _reportSave(widget.store.toggleSeries(s.name)),
                  ),
                ),
            ],
          );
        },
      );

  /// 「内置」那一块:在查就是结果(名字对得上的系列在前,再是角色);没在查时先列
  /// 各个系列(角色多的在前),点一个系列看它名下的角色(图多的在前)。
  Widget _builtin(CharacterDict dict, String q, List<CharacterHit> found) {
    final series = _series;
    final hits = q.isNotEmpty
        ? found
        : series == null
        ? const <CharacterHit>[]
        : dict.inSeries(series);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (q.isNotEmpty) ...[
          if (dict.searchSeries(q, limit: _maxSeriesHits) case final hits
              when hits.isNotEmpty) ...[
            _Heading(tr('系列'), tr('{0} 个', [hits.length])),
            const SizedBox(height: 8),
            _seriesGrid(hits),
            const SizedBox(height: 14),
          ],
          _Heading(tr('内置'), tr('{0} 个', [found.length])),
        ] else if (series == null) ...[
          _Heading(tr('内置'), tr('{0} 个系列', [dict.series.length])),
          const SizedBox(height: 8),
          _seriesGrid(dict.series.take(_maxSeries)),
        ] else
          Row(
            children: [
              PennaButton(
                label: tr('全部系列'),
                icon: Icons.arrow_back,
                borderColor: PennaColors.border,
                onPressed: () => setState(() => _series = null),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Heading(series, tr('前 {0} 个 · 图多的在前', [hits.length])),
              ),
              _star(
                widget.store.isFavoriteSeries(series),
                () => _reportSave(widget.store.toggleSeries(series)),
              ),
            ],
          ),
        if (q.isNotEmpty && hits.isEmpty) _Empty(tr('没有找到')),
        for (final hit in hits) ...[
          const SizedBox(height: 8),
          _builtinCard(hit),
        ],
      ],
    );
  }

  /// 内置那一页的三种样子:查名字的结果、各个系列、某个系列里的角色。
  /// 换的时候旧的淡出、新的滑进来,高度跟着顺过去。
  Widget _builtinAnimated(CharacterDict dict, String q) => AnimatedSize(
    duration: Motion.sheet,
    curve: Motion.swift,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: Motion.sheet,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.03, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(q.isNotEmpty ? tr('查') : _series ?? tr('系列')),
        child: _builtin(
          dict,
          q,
          // 查到的角色后面跟着它变身、换装后的其他形态(名字对不上,单靠名字查不到)。
          q.isEmpty
              ? const []
              : dict
                    .withForms(dict.search(q, limit: _maxBuiltin), perHit: 8)
                    .take(_maxBuiltin * 2)
                    .toList(),
        ),
      ),
    ),
  );

  /// 「通用」那张卡,没建过是 null。
  CharacterCard? get _sharedCard =>
      widget.store.cards.where((c) => c.name == sharedCard).firstOrNull;

  /// 「我的」那一页:「通用」一直在最上面,下面是列表或大缩略图,拖着排顺序。
  List<Widget> _minePage(List<CharacterCard> mine, String q) => [
    if (sharedCard.contains(q) || q.contains(sharedCard)) ...[
      Padding(
        // 和下面的卡片对齐:它们四周留着 2 像素画拖动时的框。
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: _SharedRow(
          card: _sharedCard,
          onEdit: () => _edit(card: _sharedCard, name: sharedCard),
        ),
      ),
      const SizedBox(height: 8),
    ],
    if (mine.isEmpty)
      _Empty(q.isEmpty ? tr('还没有角色 · 点「添加角色」,或让 Agent 存') : tr('没有找到'))
    else if (_grid)
      _mineGrid(mine)
    else
      for (final card in mine) ...[_mine(card), const SizedBox(height: 8)],
  ];

  /// 「全部」那一页:自己存的在上,内置的在下。收藏的都在内置里,不再单列。
  List<Widget> _allPage(
    List<CharacterCard> mine,
    CharacterDict dict,
    String q,
  ) => [
    if (mine.isNotEmpty) ...[
      _Heading(tr('我的'), tr('{0} 个', [mine.length])),
      const SizedBox(height: 8),
      ..._minePage(mine, q),
      const SizedBox(height: 14),
    ],
    _builtinAnimated(dict, q),
  ];

  Widget _searchBox() => PennaCard(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: TextField(
      contextMenuBuilder: pennaTextMenu,
      controller: _search,
      onChanged: (v) => setState(() => _query = v),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        icon: Icon(Icons.search, size: 17, color: PennaColors.slate400),
        hintText: _tab == _Tab.mine || widget.dict == null
            ? tr('按名字找')
            : tr('按名字或系列找:初音未来、甘雨、genshin impact'),
        hintStyle: TextStyle(fontSize: 12.5, color: PennaColors.slate400),
        border: InputBorder.none,
        isDense: true,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, ?widget.config]),
      builder: (context, _) {
        final store = widget.store;
        final dict = widget.dict;
        // 没有内置数据(测试)时只有「我的」。
        final tab = dict == null ? _Tab.mine : _tab;
        final q = _query.trim();
        // 「通用」不是一个角色:单独一行,不算个数。
        List<CharacterCard> people(List<CharacterCard> cards) => [
          for (final c in cards)
            if (c.name != sharedCard) c,
        ];
        final mine = people(q.isEmpty ? store.cards : store.find(q));
        final own = people(store.cards).length;
        final count = switch (tab) {
          _Tab.all => own + dict!.length,
          _Tab.mine => own,
          _Tab.builtin => dict!.length,
          _Tab.favorites =>
            store.favoriteSeries.length + store.favoriteCharacters.length,
        };
        return ColoredBox(
          color: PennaColors.editorBg,
          child: Column(
            children: [
              PennaBar(
                color: PennaColors.card,
                children: [
                  Icon(
                    Icons.face_retouching_natural_outlined,
                    size: 15,
                    color: PennaColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('角色库'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 24),
                  if (dict != null)
                    for (final (t, label) in [
                      (_Tab.all, tr('全部')),
                      (_Tab.mine, tr('我的')),
                      (_Tab.builtin, tr('内置')),
                      (_Tab.favorites, tr('收藏')),
                    ]) ...[
                      PennaChip(
                        label: label,
                        selected: tab == t,
                        onTap: () => setState(() => _tab = t),
                      ),
                      const SizedBox(width: 6),
                    ],
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      tr('{0} 个', [count]),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: PennaColors.slate500,
                      ),
                    ),
                  ),
                  if (tab == _Tab.mine || tab == _Tab.all) ...[
                    PennaButton(
                      label: tr('导入'),
                      icon: Icons.file_download_outlined,
                      tooltip: tr('导入搬家包或 JSON'),
                      onPressed: _import,
                    ),
                    const SizedBox(width: 6),
                    Builder(
                      builder: (context) => PennaButton(
                        label: tr('导出'),
                        icon: Icons.file_upload_outlined,
                        tooltip: tr('导出「我的」'),
                        onPressed: store.cards.isEmpty
                            ? null
                            : () => _exportMenu(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ViewSwitch(
                      grid: _grid,
                      onChanged: (g) => setState(() => _grid = g),
                    ),
                    const SizedBox(width: 8),
                    PennaButton(
                      label: tr('添加角色'),
                      icon: Icons.add,
                      background: PennaColors.primary,
                      foreground: Colors.white,
                      onPressed: () => _edit(),
                    ),
                  ],
                ],
              ),
              Expanded(
                child: SmoothScroller(
                  builder: (controller) => ListView(
                    controller: controller,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (tab != _Tab.favorites) ...[
                        _searchBox(),
                        const SizedBox(height: 14),
                      ],
                      ...switch (tab) {
                        _Tab.all => _allPage(mine, dict!, q),
                        _Tab.mine => _minePage(mine, q),
                        _Tab.builtin => [_builtinAnimated(dict!, q)],
                        _Tab.favorites => [_favorites(dict!)],
                      },
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 内置角色的整条提示词:触发词、外貌、服装。
String _fullPrompt(CharacterHit c) =>
    [_traits(c), c.outfit].where((s) => s.isNotEmpty).join(', ');

/// 内置角色存成自己的角色时的特征:触发词、外貌(服装另放「默认服装」)。
String _traits(CharacterHit c) =>
    [characterTrigger(c), c.looks].where((s) => s.isNotEmpty).join(', ');

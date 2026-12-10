part of 'characters_page.dart';

/// 一个系列占的那一格:名字,和它名下有几个角色。
class _SeriesTile extends StatelessWidget {
  const _SeriesTile({
    required this.name,
    required this.count,
    required this.onTap,
    required this.favorite,
    required this.onFavorite,
  });

  final String name;
  final int count;
  final VoidCallback onTap;
  final bool favorite;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    return Bouncy(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: PennaCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: SizedBox(
              height: 62,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _star(favorite, onFavorite),
                      ],
                    ),
                  ),
                  Text(
                    tr('{0} 个角色', [count]),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: PennaColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.note);

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      const SizedBox(width: 8),
      Text(note, style: TextStyle(fontSize: 11, color: PennaColors.slate500)),
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Center(
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: PennaColors.slate400),
      ),
    ),
  );
}

/// 角色的图;没有、或读不了时是一个占位的小人。
/// 右键角色的图弹「查看大图」(2026-12-10 用户要求)。没有图时不管。
Widget _viewable(BuildContext context, String path, Widget child) =>
    GestureDetector(
      onSecondaryTapUp: path.isEmpty
          ? null
          : (d) async {
              final look = tr('查看大图');
              final picked = await popMenu(context, d.globalPosition, [look]);
              if (picked != look || !context.mounted) return;
              await showImageViewer(
                context,
                Attachment.saved(
                  name: File(path).uri.pathSegments.last,
                  file: path,
                  mime:
                      imageMimes[path.split('.').last.toLowerCase()] ??
                      'image/webp',
                ),
                shown: true,
              );
            },
      child: child,
    );

class _Portrait extends StatelessWidget {
  const _Portrait({required this.path, this.size = 76});

  final String path;
  final double size;

  /// 高;不给就是正方形。列表里给竖的(立绘是全身的,方形只剩上半截)。

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(
      color: PennaColors.slate100,
      child: Icon(Icons.person_outline, color: PennaColors.slate400),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: path.isEmpty
            ? blank
            : Image.file(
                File(path),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                // 只按缩略图的大小解码,大图不占内存。
                cacheWidth: (size * 2).round(),
                errorBuilder: (_, _, _) => blank,
              ),
      ),
    );
  }
}

/// 「我的」里一个角色上的几个操作。
typedef _MineActions = ({
  VoidCallback onEdit,
  VoidCallback onDelete,
  VoidCallback onUpload,
  VoidCallback? onRemoveImage,

  /// 找官方立绘(实验性功能开着才有)。
  VoidCallback? onFindArt,
});

/// 「用户自定义」那几行:照立绘转的描述(2026-12-10 用户要求)。
Widget _customLine(String text) => Padding(
  padding: const EdgeInsets.only(top: 4),
  child: Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '${tr('用户自定义')} ',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: PennaColors.primary,
          ),
        ),
        TextSpan(text: text, style: monoStyle.copyWith(fontSize: 11.5)),
      ],
    ),
    maxLines: 4,
    overflow: TextOverflow.ellipsis,
  ),
);

/// 收藏的星标:收藏着是实心的。
Widget _star(bool on, VoidCallback onPressed) => SizedBox.square(
  dimension: 22,
  child: IconButton(
    tooltip: on ? tr('取消收藏') : tr('收藏'),
    iconSize: 16,
    padding: EdgeInsets.zero,
    color: on ? PennaColors.amber : PennaColors.slate400,
    icon: Icon(on ? Icons.star_rounded : Icons.star_outline_rounded),
    onPressed: onPressed,
  ),
);

/// 一个只有图标的小按钮。
Widget _iconButton(IconData icon, String tip, VoidCallback onPressed) =>
    IconButton(
      tooltip: tip,
      iconSize: 15,
      visualDensity: VisualDensity.compact,
      color: PennaColors.slate500,
      icon: Icon(icon),
      onPressed: onPressed,
    );

/// 大缩略图里的一个角色:上面是图,下面是名字和几个小按钮。
class _MineTile extends StatelessWidget {
  const _MineTile({required this.card, required this.actions});

  final CharacterCard card;
  final _MineActions actions;

  @override
  Widget build(BuildContext context) {
    return PennaCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => _viewable(
              context,
              card.image,
              PreviewImage(
                path: card.image,
                width: box.maxWidth,
                height: box.maxWidth * 4 / 3,
                blank: ColoredBox(
                  color: PennaColors.slate100,
                  child: Icon(
                    Icons.person_outline,
                    size: 40,
                    color: PennaColors.slate400,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            card.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _iconButton(
                Icons.add_photo_alternate_outlined,
                tr('上传图片'),
                actions.onUpload,
              ),
              if (actions.onFindArt case final find?)
                _iconButton(Icons.image_search_outlined, tr('找官方立绘'), find),
              if (actions.onRemoveImage case final remove?)
                _iconButton(Icons.hide_image_outlined, tr('删除图片'), remove),
              _iconButton(
                Icons.content_copy,
                tr('复制'),
                () => copyWithToast(context, fullPromptOf(card), tr('已复制')),
              ),
              _iconButton(Icons.edit_outlined, tr('修改'), actions.onEdit),
              _iconButton(Icons.delete_outline, tr('删除'), actions.onDelete),
            ],
          ),
        ],
      ),
    );
  }
}

class _MineCard extends StatelessWidget {
  const _MineCard({required this.card, required this.actions});

  final CharacterCard card;
  final _MineActions actions;

  @override
  Widget build(BuildContext context) {
    return PennaCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
      // 左边一栏放图,高度跟着右边的字走,至少 [_artMinHeight](2026-12-11 用户从三张样稿里挑的)。
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _artWidth,
            child: _viewable(context, card.image, _StandingArt(card.image)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: _artWidth + 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _artMinHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: card.name,
                            children: [
                              if (card.ip.isNotEmpty)
                                TextSpan(
                                  text: '  ${card.ip}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: PennaColors.primary,
                                  ),
                                ),
                              if (card.alias.isNotEmpty)
                                TextSpan(
                                  text: '  ${card.alias}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w400,
                                    color: PennaColors.slate400,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _iconButton(
                        Icons.add_photo_alternate_outlined,
                        tr('上传图片'),
                        actions.onUpload,
                      ),
                      if (actions.onFindArt case final find?)
                        _iconButton(
                          Icons.image_search_outlined,
                          tr('找官方立绘'),
                          find,
                        ),
                      if (actions.onRemoveImage case final remove?)
                        _iconButton(
                          Icons.hide_image_outlined,
                          tr('删除图片'),
                          remove,
                        ),
                      PennaButton(
                        label: tr('复制'),
                        icon: Icons.content_copy,
                        onPressed: () => copyWithToast(
                          context,
                          fullPromptOf(card),
                          tr('已复制'),
                        ),
                      ),
                      PennaButton(
                        label: tr('修改'),
                        icon: Icons.edit_outlined,
                        onPressed: actions.onEdit,
                      ),
                      IconButton(
                        tooltip: tr('删除'),
                        iconSize: 15,
                        visualDensity: VisualDensity.compact,
                        color: PennaColors.slate400,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: actions.onDelete,
                      ),
                    ],
                  ),
                  if (card.intro.isNotEmpty)
                    Text(
                      card.intro,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: PennaColors.slate500,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    fullPromptOf(card),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle.copyWith(fontSize: 11.5),
                  ),
                  if (card.outfits.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        tr('服装:{0}', [
                          card.outfits
                              .map((o) => o.name.isEmpty ? tr('未命名') : o.name)
                              .join(tr('、')),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: PennaColors.slate500,
                        ),
                      ),
                    ),
                  if (card.custom.isNotEmpty) _customLine(card.custom),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _artWidth = 108.0;
const _artMinHeight = 150.0;

/// 立绘四周透明的那圈(按 0 到 1 算的范围);整张不透明、读不了时是整张。
/// 每张图只算一次,换图时路径就换了。
final _trims = <String, Future<Rect>>{};

const _whole = Rect.fromLTWH(0, 0, 1, 1);

Future<Rect> _trimOf(String path) async {
  const whole = _whole;
  try {
    // 缩到 160 宽再找,够准,大图也快。
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
      targetWidth: 160,
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final w = image.width, h = image.height;
    final data = await image.toByteData();
    image.dispose();
    if (data == null) return whole;
    var (l, t, r, b) = (w, h, -1, -1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (data.getUint8((y * w + x) * 4 + 3) < 8) continue;
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    }
    if (r < 0) return whole;
    return Rect.fromLTRB(l / w, t / h, (r + 1) / w, (b + 1) / h);
  } on Object {
    return whole;
  }
}

/// 列表里的角色图:去掉立绘四周的透明边,整个人站在一块浅底上,脚落在底边。
class _StandingArt extends StatelessWidget {
  const _StandingArt(this.path);

  final String path;

  @override
  Widget build(BuildContext context) {
    final blank = Icon(Icons.person_outline, color: PennaColors.slate400);
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: ColoredBox(
        color: PennaColors.slate100,
        child: path.isEmpty
            ? Center(child: blank)
            : FutureBuilder(
                future: _trims.putIfAbsent(path, () => _trimOf(path)),
                builder: (context, snap) {
                  final r = snap.data;
                  if (r == null) return const SizedBox.expand();
                  final image = Image.file(
                    File(path),
                    // 只按这一栏的大小解码,原图很大也不占内存。
                    cacheWidth: (_artWidth * 3 / r.width).round(),
                    errorBuilder: (_, _, _) => Center(child: blank),
                  );
                  // 拿 Align 的宽高比例把透明边裁出去,再整个缩进这一栏。
                  double at(double start, double size) =>
                      size >= 1 ? 0 : start * 2 / (1 - size) - 1;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
                    child: FittedBox(
                      // 整张不透明的(白底这种)没有脚可落,放正中。
                      alignment: r == _whole
                          ? Alignment.center
                          : Alignment.bottomCenter,
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment(
                            at(r.left, r.width),
                            at(r.top, r.height),
                          ),
                          widthFactor: r.width,
                          heightFactor: r.height,
                          child: image,
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _BuiltinCard extends StatelessWidget {
  const _BuiltinCard({
    required this.hit,
    required this.onSave,
    required this.favorite,
    required this.onFavorite,
    this.formOf,
    this.custom = '',
    this.onFindArt,
  });

  final CharacterHit hit;

  /// 「我的」里挂着这个角色的那条的「用户自定义」;没有是空串。
  final String custom;

  /// 找官方立绘(实验性功能开着才有)。
  final VoidCallback? onFindArt;

  /// 它是哪个角色变身、换装后的样子;不是形态时是 null。
  final String? formOf;
  final bool favorite;
  final VoidCallback onFavorite;

  /// 存一份到「我的」,之后可以自己改。
  final VoidCallback onSave;

  Widget _line(String label, String text) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: PennaColors.slate500,
            ),
          ),
          TextSpan(text: text, style: monoStyle.copyWith(fontSize: 11.5)),
        ],
      ),
    ),
  );

  /// 名字和一排按钮;放不下时按钮只留图标,名字进悬停提示。
  Widget _header(BuildContext context, double width) {
    final trigger = characterTrigger(hit);
    final buttons = [
      (
        label: tr('复制'),
        icon: Icons.content_copy,
        tip: tr('触发词、外貌和服装'),
        text: _fullPrompt(hit),
        toast: tr('已复制'),
      ),
      if (hit.looks.isNotEmpty && hit.outfit.isNotEmpty)
        (
          label: tr('只要外貌'),
          icon: Icons.face_outlined,
          tip: tr('不带服装的词'),
          text: '$trigger, ${hit.looks}',
          toast: tr('已复制(不带服装)'),
        ),
      // 给别的角色换上这一身:不带触发词,否则画出来的是这个角色。
      if (hit.outfit.isNotEmpty)
        (
          label: tr('只要服装'),
          icon: Icons.checkroom_outlined,
          tip: tr('不带触发词和外貌的词'),
          text: hit.outfit,
          toast: tr('已复制(只有服装)'),
        ),
    ];
    final save = tr('存到我的'), find = tr('找立绘');
    // 名字至少留 120,星标 26。
    final compact =
        width <
        146 +
            pennaButtonsWidth(context, [
              ...buttons.map((b) => b.label),
              if (onFindArt != null) find,
              save,
            ]);
    return Row(
      children: [
        Expanded(
          child: Text(
            trigger,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        _star(favorite, onFavorite),
        const SizedBox(width: 4),
        for (final b in buttons)
          PennaButton(
            label: compact ? '' : b.label,
            icon: b.icon,
            tooltip: compact ? '${b.label} · ${b.tip}' : b.tip,
            onPressed: () => copyWithToast(context, b.text, b.toast),
          ),
        if (onFindArt != null)
          PennaButton(
            label: compact ? '' : find,
            icon: Icons.image_search_outlined,
            tooltip: tr('找官方立绘'),
            onPressed: onFindArt,
          ),
        PennaButton(
          label: compact ? '' : save,
          icon: Icons.bookmark_add_outlined,
          tooltip: compact ? save : null,
          onPressed: onSave,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PennaCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => _header(context, box.maxWidth),
          ),
          if (formOf != null)
            Text(
              tr('{0} 的形态', [formOf]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: PennaColors.primary),
            ),
          if (hit.alias.isNotEmpty)
            Text(
              hit.alias,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: PennaColors.slate500),
            ),
          if (hit.looks.isNotEmpty) _line(tr('外貌'), hit.looks),
          if (hit.outfit.isNotEmpty) _line(tr('服装'), hit.outfit),
          if (custom.isNotEmpty) _customLine(custom),
        ],
      ),
    );
  }
}

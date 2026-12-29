part of 'characters_page.dart';

/// 「试出一张」:提示词 → 出的图的路径;没出成时 [error] 是原因。
typedef DrawCharacter = Future<({List<String> paths, String? error})> Function(
  String prompt,
);

/// 窗口里的文字项(键同 [characterToJson] 的小写)叫什么。
String _fieldLabel(String key) => switch (key) {
  'name' => tr('名字'),
  'ip' => tr('作品'),
  'alias' => tr('别名'),
  'intro' => tr('简介'),
  'gender' => tr('性别'),
  'age' => tr('年龄'),
  'traits' => tr('特征'),
  'clothing' => tr('服装 {0}', [1]),
  'clothing-name' => tr('服装名'),
  'custom' => tr('用户自定义'),
  'personality' => tr('性格'),
  'catchphrase' => tr('口癖'),
  'palette' => tr('配色'),
  _ => tr('其他服装'),
};

/// 读一张要存进角色库的图:原样存,超过 15 MB 先问要不要压缩(同找立绘)。
/// 不是图、太大、读不了时提示一句,返回 null。
Future<CharacterImage?> readCharacterImage(
  BuildContext context,
  String path, {
  VoidCallback? onCompress,
}) async {
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  String? problem;
  Uint8List? bytes;
  if (!imageMimes.containsKey(ext)) {
    problem = tr('只能放图片(png、jpg、webp、gif)');
  } else {
    try {
      final file = File(path);
      if (await file.length() > maxCharacterImageBytes) {
        problem = tr('图片太大(上限 {0} MB)', [maxCharacterImageBytes >> 20]);
      } else {
        bytes = await file.readAsBytes();
      }
    } on FileSystemException {
      problem = tr('读不了这张图');
    }
  }
  if (!context.mounted) return null;
  if (bytes == null) {
    showToast(context, problem!, warn: true);
    return null;
  }
  return sizedArt(context, (bytes: bytes, ext: ext), onCompress: onCompress);
}

/// 一套服装;[key] 让删掉中间一套时下面的输入框不串位。
typedef _Outfit = ({int key, String name, String prompt});

/// 添加或修改一个角色(2026-12-11 用户要求改成能创作的样子,给以后的角色创作工作台打底):
/// 左边是封面和几张设定图(看图填表、试出一张),中间是各项,右边整栏是 AI 帮写。
class _CharacterDialog extends StatefulWidget {
  const _CharacterDialog({
    required this.store,
    required this.entry,
    this.id,
    this.shots = const [],
    this.assist,
    this.describe,
    this.draw,
    this.versions = 1,
    this.nl = false,
    this.onNl,
    this.compress = true,
  });

  final CharacterStore store;

  /// 打开时的内容。
  final CharacterEntry entry;
  final String? id;

  /// 现在的封面和设定图(文件路径),封面在前。
  final List<String> shots;

  /// AI 帮写、看图写描述、试出一张;不给就没有那个按钮(测试里)。
  final AssistCharacter? assist;
  final DescribeArt? describe;
  final DrawCharacter? draw;

  /// 看图时「用户自定义」写几版(`AppConfig.artVersions`)。
  final int versions;

  /// AI 写特征和服装用句子(否则写标签);[onNl] 把换了的记进设置。
  final bool nl;
  final ValueChanged<bool>? onNl;

  /// 附给 AI 的大图先压缩(`AppConfig.compressImages`)。
  final bool compress;

  @override
  State<_CharacterDialog> createState() => _CharacterDialogState();
}

class _CharacterDialogState extends State<_CharacterDialog>
    with AttachmentInput<_CharacterDialog> {
  late final _f = {
    'name': widget.entry.name,
    'ip': widget.entry.ip,
    'alias': widget.entry.alias,
    'intro': widget.entry.intro,
    'traits': widget.entry.prompt,
    'clothing': widget.entry.clothing,
    'clothing-name': widget.entry.clothingName,
    'custom': widget.entry.custom,
    'gender': widget.entry.persona.gender,
    'age': widget.entry.persona.age,
    'personality': widget.entry.persona.personality,
    'catchphrase': widget.entry.persona.catchphrase,
    'palette': widget.entry.persona.palette,
  };
  late var _original = widget.entry.persona.original;

  late var _outfits = <_Outfit>[
    for (final (i, o) in widget.entry.outfits.indexed)
      (key: i, name: o.name, prompt: o.prompt),
  ];
  late var _nextKey = widget.entry.outfits.length;

  /// 封面和设定图,封面在前。
  late var _shots = <CharacterShot>[
    for (final p in widget.shots) (path: p, fresh: null),
  ];

  /// 试出来的图(罩 [BlurVeil])。
  final _drawn = <String>{};

  /// 正拖着文件悬在窗口上(放进设定图)、悬在右边那栏上(附给 AI)。
  var _over = false, _overChat = false;
  var _saving = false, _failed = false;

  /// 正在试出图的:-1 是默认服装,别的是那套服装的 key。
  final _drawing = <int>{};

  /// AI 正在拆的那几套服装,编号同 [_drawing]。
  final _splitting = <int>{};

  /// AI 正在做什么;没在做是 null。
  String? _busy;

  /// 正在压缩刚放进来的大图。和 [_busy] 分开记:AI 写着时也能放图。
  var _packing = false;

  /// AI 改了的、等用户挑的几项;没有是 null。
  List<_Change>? _review;

  /// 每项挑了第几个(-1 是保留原来的)。
  final _picks = <String, int>{};
  final _ask = TextEditingController();
  final _askFocus = FocusNode();

  /// 说了、还没等到回话的那句。
  ({String ask, List<Attachment> files})? _pending;

  /// 带给 AI 看的图里用户点过的:带还是不带(没点过的见 [_Assist._refs])。
  final _refPick = <CharacterShot, bool>{};

  /// 压好的图,见 [_Assist._artOf]。
  final _arts = <CharacterShot, Attachment>{};

  /// 表单滚到哪。
  final _form = SmoothScrollController();

  /// AI 写特征和服装用句子还是标签。
  late var _nl = widget.nl;

  /// 这个窗口里和 AI 聊过的几轮(2026-12-17 用户要求能慢慢改),关窗就没了。
  final _talk = <AssistTurn>[];

  @override
  bool get compressAttachments => widget.compress;
  @override
  FocusNode get inputFocus => _askFocus;

  /// 给零件文件里的扩展用(它们不能直接调 setState)。
  void _redraw(VoidCallback change) => setState(change);

  /// 打开时的样子,和 [_now] 比出有没有没存的。
  late final List<Object?> _opened;

  @override
  void initState() {
    super.initState();
    _opened = _now;
  }

  List<Object?> get _now => [
    ..._f.values,
    _original,
    for (final o in _outfits) ...[o.name, o.prompt],
    for (final s in _shots) s.path,
  ];

  /// 有还没存的改动,或 AI 改了还没挑的。
  bool get _dirty => _review != null || !listEquals(_now, _opened);

  /// 能存了没有:名字和特征都写了(「通用」只有衣服)。
  bool get _ready =>
      _f['name']!.trim().isNotEmpty &&
      (_shared || _f['traits']!.trim().isNotEmpty);

  void _setNl(bool v) {
    setState(() => _nl = v);
    widget.onNl?.call(v);
  }

  @override
  void dispose() {
    _ask.dispose();
    _askFocus.dispose();
    _form.dispose();
    super.dispose();
  }

  void _set(String key, String v) => setState(() => _f[key] = v);

  Widget _field(
    String key, {
    String? hint,
    int maxLines = 1,
    bool badge = false,
  }) => PennaField(
    label: _fieldLabel(key),
    hint: hint,
    maxLines: maxLines,
    value: _f[key]!,
    badge: badge ? _styleBadge(_f[key]!) : null,
    onChanged: (v) => _set(key, v),
  );

  /// 写的是标签(不是句子)。
  static bool _isTags(String text) =>
      !RegExp(r'[.!?。](\s|$)').hasMatch(text.trim()) &&
      isTagStyle(text.trim(), minParts: 1);

  /// 服装写的是标签还是句子(2026-12-11 用户要求标出来);空着不标。
  static Widget? _styleBadge(String text) {
    if (text.trim().isEmpty) return null;
    final tags = _isTags(text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: tags ? PennaColors.primaryBg : PennaColors.storyBg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        tags ? 'Tag' : 'NL',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: tags ? PennaColors.primary : PennaColors.story,
        ),
      ),
    );
  }

  /// 试出图的按钮(默认服装是 -1,别的是那套服装的 key)。
  Widget _drawButton(int key, {required bool ready}) => IconButton(
    tooltip: tr('试出一张'),
    iconSize: 16,
    color: PennaColors.primary,
    icon: _drawing.contains(key)
        ? const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.brush_outlined),
    onPressed: !ready || _drawing.contains(key)
        ? null
        : () =>
              _draw(key < 0 ? null : _outfits.firstWhere((o) => o.key == key)),
  );

  /// 加了部件还没写字的那几件不算。
  static String _tidy(String outfit) =>
      joinOutfit(outfitParts(outfit).where((p) => p.text.isNotEmpty));

  /// 「通用」这张卡(2026-12-26 用户要求):只有大家都能穿的几套衣服。
  bool get _shared => widget.entry.name == sharedCard;

  /// 窗口里眼前的内容。
  CharacterEntry get _entry => (
    name: _f['name']!,
    ip: _f['ip']!,
    alias: _f['alias']!,
    intro: _f['intro']!,
    prompt: _f['traits']!,
    clothing: _tidy(_f['clothing']!),
    clothingName: _f['clothing-name']!,
    outfits: [
      for (final o in _outfits) (name: o.name, prompt: _tidy(o.prompt)),
    ],
    custom: _f['custom']!,
    tag: widget.entry.tag,
    persona: (
      gender: _f['gender']!,
      age: _f['age']!,
      original: _original,
      personality: _f['personality']!,
      catchphrase: _f['catchphrase']!,
      palette: _f['palette']!,
    ),
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final e = _entry;
    final card = widget.store.put(
      id: widget.id,
      name: e.name,
      ip: e.ip,
      alias: e.alias,
      intro: e.intro,
      prompt: e.prompt,
      clothing: e.clothing,
      clothingName: e.clothingName,
      custom: e.custom,
      outfits: e.outfits,
      persona: e.persona,
      shots: _shots,
    );
    if (card != null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _failed = true;
    });
  }

  /// 点窗口外面、按 Esc 离开,而有没存的改动时先问一句(2026-12-28 用户反馈:
  /// 点到边缘就关了,写的全没了)。
  Future<void> _leave() async {
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('要保存吗?'), style: const TextStyle(fontSize: 16)),
        content: Text(
          !_ready
              ? tr('名字或特征还空着,现在存不了。')
              : _review != null
              ? tr('AI 改的几项还没换上。')
              : tr('这个角色的改动还没保存。'),
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('继续修改')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('不保存')),
          ),
          FilledButton(
            onPressed: _ready ? () => Navigator.pop(context, true) : null,
            child: Text(tr('保存')),
          ),
        ],
      ),
    );
    if (save == null || !mounted) return;
    if (save) return _save();
    Navigator.pop(context);
  }

  /// 加几张图(拖进来、选的):原样存,超过 15 MB 先问要不要压缩(同找立绘)。
  Future<void> _addFiles(Iterable<String> paths) async {
    for (final path in paths) {
      final image = await readCharacterImage(
        context,
        path,
        onCompress: () => setState(() => _packing = true),
      );
      if (!mounted) return;
      setState(() {
        _packing = false;
        if (image != null) _shots = [..._shots, (path: path, fresh: image)];
      });
    }
  }

  Future<void> _pick() async {
    final picked = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('图片'), extensions: imageMimes.keys.toList()),
      ],
    );
    if (picked.isNotEmpty && mounted) {
      await _addFiles(picked.map((f) => f.path));
    }
  }

  void _cover(int i) => setState(() {
    _shots = [
      _shots[i],
      for (final (j, x) in _shots.indexed)
        if (j != i) x,
    ];
  });

  void _drop(int i) => setState(() {
    _shots = [
      for (final (j, x) in _shots.indexed)
        if (j != i) x,
    ];
  });

  /// 一张设定图;试出来的罩 [BlurVeil]。
  Widget _shotImage(String path, {required int cache}) {
    final image = Image.file(
      File(path),
      fit: BoxFit.contain,
      cacheWidth: cache,
      errorBuilder: (_, _, _) =>
          Icon(Icons.broken_image_outlined, color: PennaColors.slate400),
    );
    return _drawn.contains(path) ? BlurVeil(child: image) : image;
  }

  void _choose(String key, int i) => setState(() => _picks[key] = i);

  /// 「试出一张」:有「用户自定义」用它,没有用特征加默认服装;给了 [outfit] 就是
  /// 特征加那套服装(2026-12-11 用户要求每套服装都能单独试)。出的图接在设定图后面。
  Future<void> _draw([_Outfit? outfit]) async {
    final key = outfit?.key ?? -1;
    final custom = _f['custom']!.trim();
    final look = outfit == null && custom.isNotEmpty
        ? custom
        : [
            looksOf(_f['gender']!, _f['age']!, _f['traits']!),
            flatOutfit(outfit?.prompt ?? _f['clothing']!),
          ].where((s) => s.isNotEmpty).join(', ');
    // 设定图要看得清全身:站着、全身、白底。
    final prompt = '$look, full body, standing, white background';
    setState(() => _drawing.add(key));
    final made = await widget.draw!(prompt);
    final shots = <CharacterShot>[];
    for (final path in made.paths) {
      try {
        final ext = path.split('.').last.toLowerCase();
        shots.add((
          path: path,
          fresh: (bytes: await File(path).readAsBytes(), ext: ext),
        ));
      } on FileSystemException {
        // 读不了的就不加。
      }
    }
    if (!mounted) return;
    setState(() {
      _drawing.remove(key);
      _drawn.addAll(shots.map((s) => s.path));
      _shots = [..._shots, ...shots];
    });
    if (made.error case final e?) {
      showToast(context, tr('出图没成:{0}', [e]), warn: true);
    }
  }

  /// 设定那几格:标了原创或已经写了才显示。
  bool get _showPersona =>
      _original ||
      ['personality', 'catchphrase', 'palette'].any((k) => _f[k]!.isNotEmpty);

  Widget _fields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: _shared
        ? _outfitFields
        : [
            _field('name'),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: _field('ip', hint: tr('原创、genshin impact…'))),
                const SizedBox(width: 8),
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Checkbox(
                        value: _original,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onChanged: (v) =>
                            setState(() => _original = v ?? false),
                      ),
                      Text(tr('原创'), style: const TextStyle(fontSize: 12.5)),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _field('alias', hint: tr('多个用逗号隔开')),
            const SizedBox(height: 8),
            _field('intro', hint: tr('身份、经历'), maxLines: 3),
            if (_showPersona) ...[
              const SizedBox(height: 8),
              _field('personality', maxLines: 3),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _field('catchphrase')),
                  const SizedBox(width: 8),
                  Expanded(child: _field('palette', hint: tr('银、藏青、金'))),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('gender', hint: '1girl')),
                const SizedBox(width: 8),
                Expanded(child: _field('age', hint: 'young adult')),
              ],
            ),
            const SizedBox(height: 8),
            _field('traits', hint: tr('发型、眼睛、体型'), maxLines: 8, badge: true),
            ..._outfitFields,
            const SizedBox(height: 8),
            _field('custom', hint: tr('写提示词时优先于特征和服装 1'), maxLines: 8),
          ],
  );

  /// 左边和中间:图片、表单,底下是取消和保存。[narrow] 时图叠在表单上面一起滚。
  Widget _main({required bool narrow}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _shared
              ? tr('通用服装')
              : widget.id == null
              ? tr('添加角色')
              : tr('修改角色'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!narrow && !_shared) ...[
                SizedBox(
                  width: 220,
                  child: SingleChildScrollView(child: _ShotsColumn(this)),
                ),
                const SizedBox(width: 20),
              ],
              Expanded(
                child: SingleChildScrollView(
                  controller: _form,
                  // 右边让出滚动条的位置。
                  padding: const EdgeInsets.only(right: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_review != null) ...[
                        _ReviewPanel(this),
                        const SizedBox(height: 12),
                      ],
                      if (narrow && !_shared) ...[
                        _ShotsColumn(this),
                        const SizedBox(height: 16),
                      ],
                      _fields(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (_failed)
              Flexible(
                child: Text(
                  tr('保存失败'),
                  style: TextStyle(color: PennaColors.diffDelText),
                ),
              ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('取消')),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _ready && !_saving ? _save : null,
              child: Text(tr('保存')),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const inset = 24.0;
    final chat = widget.assist != null;
    final screen = MediaQuery.sizeOf(context);
    final width = min(screen.width - inset * 2, chat ? 1280.0 : 1000.0);
    final side = chat ? (width * 0.3).clamp(280.0, 360.0) : 0.0;
    final dialog = PennaDropTarget(
      onHover: (over) => setState(() => _over = over),
      onDrop: (d) => _addFiles(d.files.map((f) => f.path)),
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(inset),
        contentPadding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        content: SizedBox(
          width: width,
          height: min(screen.height - inset * 2, 960),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 10, 14),
                  child: _main(narrow: width - side < 640),
                ),
              ),
              if (chat) ...[
                VerticalDivider(width: 1, color: PennaColors.border),
                SizedBox(
                  width: side,
                  child: PennaDropTarget(
                    onHover: (over) => setState(() => _overChat = over),
                    onDrop: (d) => attachFiles(d.files.map((f) => f.path)),
                    // 空白处也算这一栏,拖到哪都收得到。
                    child: ColoredBox(
                      color: PennaColors.card,
                      child: _AssistPane(this),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_saving) _leave();
      },
      child: IgnorePointer(
        ignoring: _saving,
        child: ExcludeFocus(excluding: _saving, child: dialog),
      ),
    );
  }
}

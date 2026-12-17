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
  'traits' => tr('特征'),
  'clothing' => tr('默认服装'),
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
/// 左边是封面和几张设定图(看图填表、试出一张),右边是 AI 帮写和各项。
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

  @override
  State<_CharacterDialog> createState() => _CharacterDialogState();
}

class _CharacterDialogState extends State<_CharacterDialog> {
  late final _f = {
    'name': widget.entry.name,
    'ip': widget.entry.ip,
    'alias': widget.entry.alias,
    'intro': widget.entry.intro,
    'traits': widget.entry.prompt,
    'clothing': widget.entry.clothing,
    'custom': widget.entry.custom,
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

  /// 正拖着文件悬在窗口上。
  var _over = false;
  var _saving = false, _failed = false;

  /// 正在试出图的:-1 是默认服装,别的是那套服装的 key。
  final _drawing = <int>{};

  /// AI 正在做什么;没在做是 null。
  String? _busy;

  /// AI 改了的、等用户挑的几项;没有是 null。
  List<_Change>? _review;

  /// 每项挑了第几个(-1 是保留原来的)。
  final _picks = <String, int>{};
  final _ask = TextEditingController();

  /// AI 写特征和服装用句子还是标签。
  late var _nl = widget.nl;

  /// 这个窗口里和 AI 聊过的几轮(2026-12-17 用户要求能慢慢改),关窗就没了。
  final _talk = <AssistTurn>[];

  void _setNl(bool v) {
    setState(() => _nl = v);
    widget.onNl?.call(v);
  }

  @override
  void dispose() {
    _ask.dispose();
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

  /// 服装写的是标签还是句子(2026-12-11 用户要求标出来);空着不标。
  static Widget? _styleBadge(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final tags =
        !RegExp(r'[.!?。](\s|$)').hasMatch(t) && isTagStyle(t, minParts: 1);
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

  /// 窗口里眼前的内容。
  CharacterEntry get _entry => (
    name: _f['name']!,
    ip: _f['ip']!,
    alias: _f['alias']!,
    intro: _f['intro']!,
    prompt: _f['traits']!,
    clothing: _f['clothing']!,
    outfits: [for (final o in _outfits) (name: o.name, prompt: o.prompt)],
    custom: _f['custom']!,
    tag: widget.entry.tag,
    persona: (
      original: _original,
      personality: _f['personality']!,
      catchphrase: _f['catchphrase']!,
      palette: _f['palette']!,
    ),
  );

  void _addOutfit() => setState(() {
    _outfits = [..._outfits, (key: _nextKey++, name: '', prompt: '')];
  });

  void _editOutfit(int key, {String? name, String? prompt}) => setState(() {
    _outfits = [
      for (final o in _outfits)
        o.key == key
            ? (key: key, name: name ?? o.name, prompt: prompt ?? o.prompt)
            : o,
    ];
  });

  void _removeOutfit(int key) => setState(() {
    _outfits = _outfits.where((o) => o.key != key).toList();
  });

  /// 一套服装:名字那行右边是删除。
  Widget _outfit(_Outfit o) => Column(
    key: ValueKey(o.key),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: PennaField(
              label: tr('服装名'),
              hint: tr('校服、泳装…'),
              value: o.name,
              onChanged: (v) => _editOutfit(o.key, name: v),
            ),
          ),
          if (widget.draw != null)
            _drawButton(o.key, ready: o.prompt.trim().isNotEmpty),
          IconButton(
            tooltip: tr('删除'),
            iconSize: 16,
            color: PennaColors.slate400,
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _removeOutfit(o.key),
          ),
        ],
      ),
      const SizedBox(height: 8),
      PennaField(
        label: tr('服装提示词'),
        badge: _styleBadge(o.prompt),
        maxLines: 6,
        value: o.prompt,
        onChanged: (v) => _editOutfit(o.key, prompt: v),
      ),
    ],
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

  /// 加几张图(拖进来、选的):原样存,超过 15 MB 先问要不要压缩(同找立绘)。
  Future<void> _addFiles(Iterable<String> paths) async {
    for (final path in paths) {
      final image = await readCharacterImage(
        context,
        path,
        onCompress: () => setState(() => _busy = tr('正在压缩')),
      );
      if (!mounted) return;
      setState(() {
        _busy = null;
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

  void _choose(String key, int i) => setState(() => _picks[key] = i);

  /// 「试出一张」:有「用户自定义」用它,没有用特征加默认服装;给了 [outfit] 就是
  /// 特征加那套服装(2026-12-11 用户要求每套服装都能单独试)。出的图接在设定图后面。
  Future<void> _draw([_Outfit? outfit]) async {
    final key = outfit?.key ?? -1;
    final custom = _f['custom']!.trim();
    final look = outfit == null && custom.isNotEmpty
        ? custom
        : [
            _f['traits']!.trim(),
            (outfit?.prompt ?? _f['clothing']!).trim(),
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

  String _why(Object e) => e is LlmException ? e.message : '${e.runtimeType}';

  /// 「AI 帮写」:照输入框里的一句话写或改。
  Future<void> _write() async {
    final ask = _ask.text.trim();
    if (ask.isEmpty || _busy != null) return;
    setState(() => _busy = tr('AI 正在写'));
    try {
      final patch = await widget.assist!(
        characterToJson(_entry),
        ask,
        nl: _nl,
        history: List.of(_talk),
      );
      if (!mounted) return;
      _ask.clear();
      final changed = _apply(patch, quiet: true);
      final reply = patch.note.isNotEmpty
          ? patch.note
          : changed.isEmpty
          ? tr('AI 没有改动')
          : tr('改了:{0}', [changed.map(_fieldLabel).join('、')]);
      setState(() => _talk.add((ask: ask, reply: reply)));
    } on Object catch (e) {
      if (!mounted) return;
      showToast(context, tr('没写成:{0}', [_why(e)]), warn: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// 「看图填表」:封面交给模型填特征和默认服装,同时照 CHA 角色卡写「用户自定义」。
  Future<void> _look() async {
    if (_shots.isEmpty || _busy != null) return;
    final shot = _shots.first;
    final Uint8List bytes;
    try {
      bytes = Uint8List.fromList(
        shot.fresh?.bytes ?? await File(shot.path).readAsBytes(),
      );
    } on FileSystemException {
      if (mounted) showToast(context, tr('读不了这张图'), warn: true);
      return;
    }
    if (!mounted) return;
    final ext = shot.fresh?.ext ?? shot.path.split('.').last.toLowerCase();
    final mime = imageMimes[ext] ?? 'image/png';
    final name = _f['name']!.trim();
    setState(() => _busy = tr('正在看图'));
    String? why;
    final patch = widget
        .assist!(
          characterToJson(_entry),
          lookAsk,
          image: bytes,
          mime: mime,
          nl: _nl,
        )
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
            bytes,
            mime,
            name.isEmpty ? 'The character' : name,
            _f['ip']!.trim(),
            widget.versions.clamp(1, characterCardVariants),
          );
    final got = await patch;
    final texts = await customs;
    if (!mounted) return;
    setState(() => _busy = null);
    if (got == null && (texts?.texts.isEmpty ?? true)) {
      return showToast(
        context,
        tr('没写成:{0}', [why ?? texts?.why ?? '']),
        warn: true,
      );
    }
    _apply(
      got ?? (fields: const {}, outfits: null, original: null, note: ''),
      customs: texts?.texts ?? const [],
    );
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
    setState(() {
      if (patch.original == true) _original = true;
      _picks.clear();
      _review = changes.isEmpty ? null : changes;
    });
    if (changes.isEmpty && filled.isEmpty && !quiet) {
      showToast(context, tr('AI 没有改动'));
    }
    return [...filled, for (final c in changes) c.key];
  }

  static String _outfitText(List<_Outfit> outfits) => [
    for (final o in outfits)
      o.name.isEmpty ? o.prompt : '${o.name}: ${o.prompt}',
  ].join('\n');

  /// 照挑的换上;-1 是保留原来的。
  void _settle({required bool take}) => setState(() {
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

  /// 设定那几格:标了原创或已经写了才显示。
  bool get _showPersona =>
      _original ||
      ['personality', 'catchphrase', 'palette'].any((k) => _f[k]!.isNotEmpty);

  Widget _fields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_review != null) ...[_ReviewPanel(this), const SizedBox(height: 12)],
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
                  onChanged: (v) => setState(() => _original = v ?? false),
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
      _field('traits', hint: tr('发型、眼睛、体型'), maxLines: 8, badge: true),
      const SizedBox(height: 8),
      _field('clothing', maxLines: 6, badge: true),
      const SizedBox(height: 8),
      _field('custom', hint: tr('写提示词时优先于特征和默认服装'), maxLines: 8),
      for (final o in _outfits) _outfit(o),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _addOutfit,
          icon: const Icon(Icons.add, size: 16),
          label: Text(tr('新增服装')),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final ready =
        _f['name']!.trim().isNotEmpty && _f['traits']!.trim().isNotEmpty;
    final screen = MediaQuery.sizeOf(context);
    final height = (screen.height * 0.85).clamp(420.0, 860.0);
    final width = (screen.width * 0.8).clamp(820.0, 1080.0);
    final dialog = PennaDropTarget(
      onHover: (over) => setState(() => _over = over),
      onDrop: (d) => _addFiles(d.files.map((f) => f.path)),
      child: AlertDialog(
        title: Text(
          widget.id == null ? tr('添加角色') : tr('修改角色'),
          style: const TextStyle(fontSize: 16),
        ),
        content: SizedBox(
          width: width,
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 220,
                child: SingleChildScrollView(child: _ShotsColumn(this)),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.assist != null) ...[
                      _AssistBar(this),
                      const SizedBox(height: 12),
                    ],
                    Expanded(child: SingleChildScrollView(child: _fields())),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (_failed)
            Text(tr('保存失败'), style: TextStyle(color: PennaColors.diffDelText)),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: ready && !_saving ? _save : null,
            child: Text(tr('保存')),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_saving,
      child: IgnorePointer(
        ignoring: _saving,
        child: ExcludeFocus(excluding: _saving, child: dialog),
      ),
    );
  }
}

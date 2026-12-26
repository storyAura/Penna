import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

// 统计页的数(2026-12-26 用户要求):每天出了几张图、各接口用了多少 token、用了 Penna 多久。
// 只记数,不记提示词和图。

/// 用掉的 token:输入(其中命中缓存的 [cached])、输出。
typedef TokenCount = ({int input, int cached, int output});

const noTokens = (input: 0, cached: 0, output: 0);

TokenCount _plus(TokenCount a, TokenCount b) => (
  input: a.input + b.input,
  cached: a.cached + b.cached,
  output: a.output + b.output,
);

/// 一天(或加起来的几天)的用量。
@immutable
class DayUsage {
  const DayUsage({
    this.hours = const [],
    this.seconds = 0,
    this.tokens = const {},
  });

  /// 一天 24 格,每小时出了几张图;没出过是空的。
  final List<int> hours;

  /// 用了 Penna 多久。
  final int seconds;

  /// 接口名 → 用掉的 token。
  final Map<String, TokenCount> tokens;

  int get images => hours.fold(0, (a, b) => a + b);

  /// 几个接口加起来。
  TokenCount get tokenSum => tokens.values.fold(noTokens, _plus);
  int get tokenTotal => tokenSum.input + tokenSum.output;

  DayUsage operator +(DayUsage o) => DayUsage(
    hours: hours.isEmpty
        ? o.hours
        : o.hours.isEmpty
        ? hours
        : List.unmodifiable([
            for (var i = 0; i < 24; i++) hours[i] + o.hours[i],
          ]),
    seconds: seconds + o.seconds,
    tokens: Map.unmodifiable({
      ...tokens,
      for (final e in o.tokens.entries)
        e.key: _plus(tokens[e.key] ?? noTokens, e.value),
    }),
  );
}

/// 每天的用量。存在「文档\Penna\usage.json」,记一笔就存一次。
class UsageStore extends ChangeNotifier {
  File? _file;
  Map<String, DayUsage> _days = const {};

  /// 还没有存过:以前的图和对话要补一遍([addPast])。
  bool _isNew = false;
  bool get isNew => _isNew;

  static String _key(DateTime t) =>
      '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';

  DayUsage on(DateTime day) => _days[_key(day)] ?? const DayUsage();

  /// 全部日子加起来。
  DayUsage get total => _days.values.fold(const DayUsage(), (a, b) => a + b);

  /// 有记录的每一天。
  Iterable<DayUsage> get days => _days.values;

  /// 接上存档:读回以前记的。读不了的留个底再从空的开始。
  void attach(File file) {
    _file = file;
    if (!file.existsSync()) {
      _isNew = true;
      return;
    }
    try {
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _days = Map.unmodifiable({
        for (final e in (j['days'] as Map<String, dynamic>).entries)
          e.key: _dayOf(e.value as Map<String, dynamic>),
      });
      notifyListeners();
    } on Object {
      _isNew = true;
      try {
        file.renameSync(
          '${file.path}.bad-${DateTime.now().millisecondsSinceEpoch}',
        );
      } on FileSystemException {
        // 留底失败也不拦着程序启动。
      }
    }
  }

  static DayUsage _dayOf(Map<String, dynamic> j) {
    final hours = (j['images'] as List? ?? const []).cast<int>();
    return DayUsage(
      hours: hours.length == 24 ? List.unmodifiable(hours) : const [],
      seconds: j['seconds'] as int? ?? 0,
      tokens: Map.unmodifiable({
        for (final e in (j['tokens'] as Map? ?? const {}).entries)
          e.key as String: (
            input: e.value[0] as int,
            cached: e.value[1] as int,
            output: e.value[2] as int,
          ),
      }),
    );
  }

  static DayUsage _images(DateTime at, int n) => DayUsage(
    hours: List.unmodifiable([
      for (var h = 0; h < 24; h++) h == at.hour ? n : 0,
    ]),
  );

  /// 第一次用时把以前的补进来:每张图的时刻、每条回复的用量。
  void addPast(
    Iterable<DateTime> images,
    Iterable<({DateTime time, String api, TokenCount count})> tokens,
  ) => _add([
    for (final t in images) (t, _images(t, 1)),
    for (final t in tokens) (t.time, DayUsage(tokens: {t.api: t.count})),
  ]);

  void addImages(int n, [DateTime? at]) {
    final t = at ?? DateTime.now();
    if (n > 0) _add([(t, _images(t, n))]);
  }

  void addTokens(String api, TokenCount count, [DateTime? at]) => _add([
    (at ?? DateTime.now(), DayUsage(tokens: {api: count})),
  ]);

  /// 停手这么久以内都算在用(看回复、等出图)。
  static const _idle = Duration(minutes: 5);
  DateTime? _touched;
  Duration _unsaved = Duration.zero;

  /// 动了一下鼠标或键盘:离上一下不到 [_idle] 的这段算使用时间,攒满一分钟记一笔。
  void touch([DateTime? at]) {
    final now = at ?? DateTime.now();
    final gap = now.difference(_touched ?? now);
    _touched = now;
    if (gap.isNegative || gap > _idle) return;
    _unsaved += gap;
    if (_unsaved.inMinutes >= 1) flush(now);
  }

  /// 把攒着的使用时间记下来(关窗前也叫一次)。
  void flush([DateTime? at]) {
    final seconds = _unsaved.inSeconds;
    if (seconds == 0) return;
    _unsaved = Duration.zero;
    _add([(at ?? DateTime.now(), DayUsage(seconds: seconds))]);
  }

  void _add(Iterable<(DateTime, DayUsage)> more) {
    final days = {..._days};
    for (final (at, usage) in more) {
      final key = _key(at);
      days[key] = (days[key] ?? const DayUsage()) + usage;
    }
    _days = Map.unmodifiable(days);
    _isNew = false;
    notifyListeners();
    _save();
  }

  void _save() {
    final file = _file;
    if (file == null) return;
    try {
      file.parent.createSync(recursive: true);
      // 先写临时文件再改名:写到一半断电也不会留下半个文件。
      final temp = File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            'days': {
              for (final e in _days.entries)
                e.key: {
                  if (e.value.hours.isNotEmpty) 'images': e.value.hours,
                  if (e.value.seconds > 0) 'seconds': e.value.seconds,
                  if (e.value.tokens.isNotEmpty)
                    'tokens': {
                      for (final t in e.value.tokens.entries)
                        t.key: [t.value.input, t.value.cached, t.value.output],
                    },
                },
            },
          }),
          flush: true,
        );
      temp.renameSync(file.path);
    } on FileSystemException catch (e) {
      debugPrint('存用量失败:${e.message}');
    }
  }
}

/// 全局一份:出图、模型调用、动鼠标时往里记。测试里没接文件,只在内存里。
final usageStats = UsageStore();

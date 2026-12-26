import 'draft_block.dart';

// 一条回复一次写好几页时的进度:打算写几页、大约还要多久(2026-12-26 用户要求有进度条、
// 能看到什么时候写完)。

/// 「20p」「二十页」这样的页数;「第 5 页」是页码,不算。
final _pageCount = RegExp(
  r'(?<![\d.])(?<!第\s*)(\d{1,3}|[一二两三四五六七八九十]{1,3})\s*'
  r'(?:页|頁|ページ|p(?![a-z0-9])|pages?(?![a-z]))',
  caseSensitive: false,
);

/// 「1-20 页」「第 1 到 20 页」这样的一段页码。
final _pageSpan = RegExp(
  r'(\d{1,3})\s*(?:[-–—~～]|到|至)\s*(\d{1,3})\s*(?:页|頁|ページ|p(?![a-z0-9]))',
  caseSensitive: false,
);

/// 用户要几张图时也常说「20 张」「20 条」;「两张床」这种不算。
final _shotCount = RegExp(
  r'(?<![\d.])(?<!第\s*)(\d{1,3}|[一二两三四五六七八九十]{1,3})\s*(?:张|張|枚|幅|条|條)(?![床桌椅脸臉纸紙嘴沙长長毯腿裙])',
);

/// 数字或汉字写的数(到九十九):「12」「十二」都是 12;认不出是 0 或负数。
int wordNumber(String s) {
  final n = int.tryParse(s);
  if (n != null) return n;
  int one(String c) => c == '两' ? 2 : '零一二三四五六七八九'.indexOf(c);
  final ten = s.indexOf('十');
  if (ten < 0) return s.length == 1 ? one(s) : 0;
  return (ten == 0 ? 1 : one(s[0])) * 10 +
      (ten + 1 < s.length ? one(s[ten + 1]) : 0);
}

int? _pagesIn(String text, {bool shots = false}) {
  if (_pageSpan.firstMatch(text) case final m?) {
    final n = int.parse(m[2]!) - int.parse(m[1]!) + 1;
    if (n > 1) return n;
  }
  for (final r in [_pageCount, if (shots) _shotCount]) {
    for (final m in r.allMatches(text)) {
      if (wordNumber(m[1]!) case final n when n > 1) return n;
    }
  }
  return null;
}

/// 这条回复一共打算写几页:Agent 在标签上写的 `total="20"` 最准;没写就看它开头说写几页([prose]),
/// 再看用户要几页([ask])。看不出来、或已经写得比它多了,是 null。
int? plannedPages(
  List<AgentDraft> drafts, {
  String ask = '',
  String prose = '',
}) {
  final said = [
    ?drafts.map((d) => d.total).nonNulls.firstOrNull,
    ?_pagesIn(prose),
    ?_pagesIn(ask, shots: true),
  ];
  return said.where((n) => n > 1 && n >= drafts.length).firstOrNull;
}

/// 一页一页写的快慢,用来估还要多久。
class WritePace {
  DateTime? _from, _last;
  int _done = 0;

  /// 看到写完了 [done] 页(正在写的那页不算)。[since] 是这条回复开始的时候:
  /// 半路才看到(换了页回来)就从它算起。
  void see(int done, DateTime now, {required DateTime since}) {
    _from ??= done == 0 ? now : since;
    if (done > _done) {
      _done = done;
      _last = now;
    }
  }

  /// 写到 [total] 页大约还要多久:照前面几页平均每页多久算。一页都还没写完时是 null。
  // ponytail: 按页数平均,不看每页长短;中途换了模型(失败轮换)时要过几页才准。
  Duration? left(int total, DateTime now) {
    final from = _from, last = _last;
    if (from == null || last == null || total <= _done) return null;
    final rest = last.difference(from) * ((total - _done) / _done);
    // 正在写的这页比平均慢时也不会倒数到零。
    final counted = rest - now.difference(last);
    final least = rest * 0.1;
    return counted > least ? counted : least;
  }
}

part of 'maker_doll.dart';

/// 一个姿势(`assets/maker/poses.json`,2026-12-24 用户给的关节坐标,`tool/make_maker_art.py`
/// 换算成格):头挪多少、转几度;肩线和胯挪多少;左右手的肩、肘、手在哪;左右腿的胯、膝、
/// 脚踝比站直时挪多少。[reach] 是手画在哪:0 身子前面,1 头前面,2 身子后面,3 只有手在后面。
typedef DollPose = ({
  Offset head,
  double turn,
  List<Offset> body,
  List<List<Offset>> arms,
  List<int> reach,
  List<List<Offset>> legs,
});

Map<String, DollPose> parseDollPoses(String json) {
  double n(Object? v) => (v as num).toDouble();
  Offset at(Object? v) => Offset(n((v as List)[0]), n(v[1]));
  List<Offset> line(Object? v) => [for (final p in v as List) at(p)];
  return {
    for (final MapEntry(:key, :value) in (jsonDecode(json) as Map).entries)
      '$key': (
        head: at((value as Map)['head']),
        turn: n((value['head'] as List)[2]) * math.pi / 180,
        body: line(value['body']),
        arms: [for (final a in value['arms'] as List) line(a)],
        reach: (value['reach'] as List).cast<int>(),
        legs: [for (final l in value['legs'] as List) line(l)],
      ),
  };
}

/// 每种视线把五官往哪边挪(满格是 1)。
const _gazes = {
  '望向右侧': Offset(1, 0),
  '望向左侧': Offset(-1, 0),
  '仰望': Offset(0, -1),
  '俯视': Offset(0, 1),
  '背影回眸': Offset(-1.8, 0.2),
};

/// 平举着的手臂在 [_armY] 这条线上;肘、腕、手心离正中多远。袖子中间一截都一样,
/// 肘两边各取一段,手臂才不会太长。
const _armY = 42.7, _elbow = 16.0, _wrist = 22.4, _palm = 26.9;

/// 站直的一条腿:离正中多远,胯、膝、脚踝的高度。
const _legX = 3.85, _hipY = 54.5, _kneeY = 60.6, _ankleY = 66.2;

/// 把 [a] 到 [b] 的一截转到 [to] 到 [end]:只在这个方向上拉长、缩短,粗细不变。
Matrix4 _bone(Offset a, Offset b, Offset to, Offset end) {
  final was = b - a, now = end - to;
  return Matrix4.translationValues(to.dx, to.dy, 0)
    ..rotateZ(now.direction)
    ..scaleByDouble(math.max(now.distance, 0.6) / was.distance, 1, 1, 1)
    ..rotateZ(-was.direction)
    ..translateByDouble(-a.dx, -a.dy, 0, 1);
}

Path _rect(double l, double t, double r, double b) =>
    Path()..addRect(Rect.fromLTRB(l, t, r, b));

Matrix4 _shift(Offset by) => Matrix4.translationValues(by.dx, by.dy, 0);

extension _DollPosing on Doll {
  Offset get _look => _gazes[_gaze] ?? Offset.zero;

  /// 照姿势和视线把每一块转到该在的地方;穿的什么都跟着走。
  void _strike(DollPose? pose) {
    if (pose == null && _look == Offset.zero) return;
    final flat = [...pieces];
    pieces.clear();
    final head = pose == null
        ? Matrix4.identity()
        : (Matrix4.translationValues(pose.head.dx, pose.head.dy + 24, 0)
            ..rotateZ(pose.turn)
            ..translateByDouble(0, -24, 0, 1));
    // 转头:五官往那边挪,头发不动。
    final face = head * _shift(Offset(_look.dx * 1.7, _look.dy * 1.2));
    final body = pose == null
        ? Matrix4.identity()
        : _bone(
            const Offset(0, 38),
            const Offset(0, 54),
            const Offset(0, 38) + pose.body[0],
            const Offset(0, 54) + pose.body[1],
          );
    final covered = _of('outer.kind').any((o) => o.arms);
    final steps =
        pose?.legs.expand((l) => l).any((o) => o.distance > 0.2) ?? false;
    for (final p in flat) {
      final a = p.art;
      switch (p.part) {
        case 'hair' || 'hat':
          pieces.add(p._moved(head));
        case 'eyes' || 'face':
          final fixed = p.layer == 60 || a?.dim == 'face.ear';
          pieces.add(p._moved(fixed ? head : face));
        case _ when pose == null:
          pieces.add(p);
        case 'scene':
          pieces.add(p);
        case 'hold':
          pieces.add(_held(p, pose));
        case 'gloves' || 'inner' || 'dress' || 'outer':
          final sleeves = p.part == 'outer'
              ? a!.arms || a.box.width > 44
              : p.part == 'gloves' ||
                    !covered ||
                    p.part == whole ||
                    p.path != null;
          final legs = steps && (a?.legs ?? false);
          if (p.part == 'gloves' &&
              a != null &&
              (a.near == null || p.fit != makerFit0)) {
            _worn(p, pose);
          } else if (!sleeves) {
            // 披风、肩甲盖在垂下来的手臂上面。
            final over = p.part == 'outer' && a!.box.width > 30;
            pieces.add(
              p._moved(
                body,
                only: legs ? _waist : null,
                layer: over ? 57.7 : null,
              ),
            );
          } else {
            _sleeves(p, pose, body, legs: legs);
          }
          if (legs) _legs(p, pose);
        case 'legs' || 'shoes' when steps:
          _legs(p, pose);
        case 'bottom' when steps && a != null && a.legs:
          pieces.add(p._moved(body, only: _waist));
          _legs(p, pose);
        default:
          pieces.add(p._moved(body));
      }
    }
  }

  /// 裤子分成两条腿以前的那一截。
  static final _waist = _rect(-60, 0, 60, 56);

  /// 手臂画在第几层:先上臂、再小臂、再手([step]),右手压着左手。
  static num _armLayer(DollPiece p, DollPose pose, int i, int step) {
    final base = switch (pose.reach[i]) {
      1 => 96,
      2 => 27,
      3 when step == 3 => 27,
      _ => 57,
    };
    return base + i * 0.32 + step * 0.08 + p.layer / 1000;
  }

  /// 手掌转到哪:照小臂的方向,不拉长。
  static Matrix4 _hand(DollPose pose, int i) {
    final s = i == 0 ? -1.0 : 1.0;
    final [_, elbow, hand] = pose.arms[i];
    final way = hand - elbow;
    return _bone(
      Offset(s * (_palm - 1), _armY),
      Offset(s * _palm, _armY),
      hand - way / way.distance,
      hand,
    );
  }

  /// 只戴在一只手上的(手表、戒指),或自己挪过的手套:整件跟着那只手。
  void _worn(DollPiece p, DollPose pose) {
    for (final (i, half) in [
      _rect(-60, -80, 0, 90),
      _rect(0, -80, 60, 90),
    ].indexed) {
      final at = MatrixUtils.transformRect(p.stamps.first.move, p.box).center;
      if (p.art!.near == null && (at.dx < 0) != (i == 0)) continue;
      pieces.add(
        p._moved(
          _hand(pose, i),
          only: p.art!.near == null ? null : half,
          layer: _armLayer(p, pose, i, 3),
        ),
      );
    }
  }

  /// 有袖子的(连光着的手臂、手套):身子留在原处,两只手臂各裁成上臂、小臂、手三段,
  /// 接缝处裁成圆的,转起来才接得住;宽袖垂下的那片不转,挂在小臂底下。
  void _sleeves(
    DollPiece p,
    DollPose pose,
    Matrix4 body, {
    required bool legs,
  }) {
    final outer = p.part == 'outer', loose = p.art?.loose;
    final cut = outer ? 11.0 : 9.6;
    final round = p.path != null
        ? 3.1
        : outer
        ? 4.4
        : 3.7;
    final low = loose == null ? 49.5 : 47.4;
    if (p.part != 'gloves') {
      final off = Path();
      for (final s in [-1.0, 1.0]) {
        off.addRect(Rect.fromPoints(Offset(s * cut, 34), Offset(s * 60, low)));
        if (loose != null) {
          off.addRect(
            Rect.fromPoints(
              Offset(s * _drop(loose), low - 1),
              Offset(s * 60, loose + 0.4),
            ),
          );
        }
      }
      final trunk = Path.combine(
        PathOperation.difference,
        _rect(-70, -20, 70, 100),
        off,
      );
      pieces.add(
        p._moved(
          body,
          only: legs
              ? Path.combine(PathOperation.intersect, trunk, _waist)
              : trunk,
        ),
      );
    }
    for (final (i, s) in [-1.0, 1.0].indexed) {
      if (s < 0 ? p.box.left > -cut : p.box.right < cut) continue;
      final [shoulder, elbow, hand] = pose.arms[i];
      final way = hand - elbow;
      final wrist =
          hand - way / way.distance * math.min(4.5, way.distance - 0.6);
      // 离正中 [from] 到 [to] 的一截,转到 [a] 到 [b];两头的圆不跟着拉长。
      void part(double from, double to, Offset a, Offset b, int step) {
        final k = math.max((b - a).distance, 0.6) / (to - from);
        final only = Path()
          ..addRect(Rect.fromPoints(Offset(s * from, 34), Offset(s * to, low)));
        for (final x in [from, to]) {
          only.addOval(
            Rect.fromCenter(
              center: Offset(s * x, _armY),
              width: round * 2 / k,
              height: round * 2,
            ),
          );
        }
        pieces.add(
          p._moved(
            _bone(Offset(s * from, _armY), Offset(s * to, _armY), a, b),
            only: only,
            layer: _armLayer(p, pose, i, step),
          ),
        );
      }

      // 手臂比袖子短时截掉一段,不压扁(压扁了边会糊)。
      final from = cut + 1;
      final upper = (elbow - shoulder).distance,
          fore = (wrist - elbow).distance;
      part(from, math.min(_elbow, from + upper), shoulder, elbow, 0);
      part(math.max(_elbow + 0.4, _wrist - fore), _wrist, elbow, wrist, 2);
      pieces.add(
        p._moved(
          _hand(pose, i),
          only: Path()
            ..addRect(
              Rect.fromPoints(
                Offset(s * _wrist, 32),
                Offset(s * 40, loose == null ? 54 : low),
              ),
            ),
          layer: _armLayer(p, pose, i, 3),
        ),
      );
      if (loose != null) _drape(p, pose, i, (elbow + wrist) / 2, loose, low);
    }
  }

  /// 宽袖垂下的一片从离正中多远算起:短的底下还有裙摆,让开一点。
  static double _drop(double loose) => loose > 56 ? 9.8 : 12.6;

  /// 宽袖垂下的一片,挂在小臂正中 [at] 底下:手臂垂着时窄一点,拖不到地上。
  void _drape(
    DollPiece p,
    DollPose pose,
    int i,
    Offset at,
    double loose,
    double low,
  ) {
    final s = i == 0 ? -1.0 : 1.0;
    final way = pose.arms[i][2] - pose.arms[i][1];
    final wide = math.max(0.55, (way.dx / way.distance).abs());
    final long = math.min(1.0, (70 - at.dy) / (loose - _armY));
    pieces.add(
      p._moved(
        Matrix4.translationValues(at.dx, at.dy, 0)
          ..scaleByDouble(wide, long, 1, 1)
          ..translateByDouble(-s * 18.4, -_armY, 0, 1),
        only: Path()
          ..addRect(
            Rect.fromPoints(
              Offset(s * _drop(loose), _armY),
              Offset(s * 24.8, loose + 0.6),
            ),
          ),
        layer: _armLayer(p, pose, i, 1),
      ),
    );
  }

  /// 手里的东西跟着手走,不跟着转,也不插进地里;那只手要插兜、扶帽子就换另一只手拿。
  static DollPiece _held(DollPiece p, DollPose pose) {
    final had = p.fit.flip ? 0 : 1;
    final busy = pose.reach[had].isOdd && pose.reach[1 - had] == 0;
    final i = busy ? 1 - had : had;
    final by = pose.arms[i][2] - Offset((had == 0 ? -1 : 1) * _palm, _armY);
    final dy = math.min(by.dy, math.max(0.0, 71.5 - p.box.bottom));
    return p._moved(
      _shift(Offset(by.dx, dy)),
      layer: switch (pose.reach[i]) {
        1 => 97,
        2 => 27.9,
        _ => 57.8,
      },
    );
  }

  /// 裤子、袜子、鞋和腿:分左右,大腿、小腿各转各的,鞋只挪不转(长靴跟着小腿)。
  void _legs(DollPiece p, DollPose pose) {
    for (final (i, s) in [-1.0, 1.0].indexed) {
      if (s < 0 ? p.box.left > -0.2 : p.box.right < 0.2) continue;
      final [hip, knee, ankle] = pose.legs[i];
      Offset at(double y) => Offset(s * _legX, y);
      final shin = _bone(
        at(_kneeY),
        at(_ankleY),
        at(_kneeY) + knee,
        at(_ankleY) + ankle,
      );
      Path half(double top, double bottom) =>
          _rect(s < 0 ? -30 : -0.02, top, s < 0 ? 0.02 : 30, bottom);
      if (p.part == 'shoes') {
        pieces.add(
          p._moved(p.box.top < 62 ? shin : _shift(ankle), only: half(0, 90)),
        );
        continue;
      }
      // 两截都是圆头的,弯起来膝盖才没有尖角。
      final wide = s < 0 ? -p.box.left : p.box.right;
      final r = math.min(wide / 2, 3.6);
      Path tube(double top, double bottom) => Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromPoints(Offset(s * -0.02, top), Offset(s * wide, bottom)),
            Radius.circular(r),
          ),
        );
      pieces
        ..add(
          p._moved(
            _bone(at(_hipY), at(_kneeY), at(_hipY) + hip, at(_kneeY) + knee),
            only: tube(_hipY - 2, _kneeY + r),
          ),
        )
        ..add(p._moved(shin, only: tube(_kneeY - r, 90)));
    }
  }
}

// A pipe from one open joint to another, laid by itself: flanges where they're needed, a reducer when the bores
// differ, straight pipe and standard elbows, square to the walls, above the floor and round the equipment.
import 'dart:collection';
import 'dart:math' as math;

import 'assembly.dart';
import 'iso.dart';
import 'parts.dart';

const tooClose = 'No room for the elbows here. Move the two parts further apart.';

const _axes = [V3(1, 0, 0), V3(-1, 0, 0), V3(0, 1, 0), V3(0, -1, 0), V3(0, 0, 1), V3(0, 0, -1)];
int _axis(V3 v) => _axes.indexWhere((a) => (a - v).length < 1e-3);
double _k(V3 v, int k) => k == 0 ? v.x : (k == 1 ? v.y : v.z);

typedef _Piece = ({String part, String size, V3 at, V3 x, V3 y, String enter, String leave});

/// What it takes to get from [from] to [to], or null with no way through.
({List<_Piece> pieces, double cost})? _plan(Assembly a, End from, End to, {required bool avoid}) {
  final pa = a.parts[from.uid]!, pb = a.parts[to.uid]!;
  final qa = pa.port(from.port), qb = pb.port(to.port);
  final da = pa.worldFacing(qa), db = pb.worldFacing(qb);
  if (_axis(da) < 0 || _axis(db) < 0) return null;
  var s = pa.worldPos(qa), e = pb.worldPos(qb);
  final head = <_Piece>[], tail = <_Piece>[];
  if (qa.type == PortType.flangeFace) {
    final l = flangeLen(qa.size);
    head.add((part: 'flange-pair', size: qa.size, at: s + da * (l / 2), x: da * -1, y: _across(da), enter: 'face', leave: 'neck'));
    s = s + da * l;
  }
  if (qa.size != qb.size) {
    final down = dnAll.indexOf(qa.size) > dnAll.indexOf(qb.size);
    final size = down ? '${qa.size}>${qb.size}' : '${qb.size}>${qa.size}';
    if (!partById('pipe-reducer').sizes.contains(size)) return null;
    head.add((part: 'pipe-reducer', size: size, at: s + da * 9, x: down ? da : da * -1, y: _across(da), enter: down ? 'big' : 'small', leave: down ? 'small' : 'big'));
    s = s + da * 18;
  }
  final dn = qb.size;
  if (qb.type == PortType.flangeFace) {
    final l = flangeLen(dn);
    tail.add((part: 'flange-pair', size: dn, at: e + db * (l / 2), x: db * -1, y: _across(db), enter: 'neck', leave: 'face'));
    e = e + db * l;
  }

  final way = _way(a, s, _axis(da), e, _axis(db * -1), elbowA(dn), od(dn) / 2, from.uid, to.uid, avoid);
  if (way == null) return null;
  final run = _along(way.$1, dn, da);
  return (pieces: [...head, ...run, ...tail], cost: way.$2);
}

V3 _across(V3 d) => d.y.abs() > 0.5 ? const V3(1, 0, 0) : const V3(0, 1, 0);

/// Straight pipe and elbows along [pts], whose sides are square to the table.
List<_Piece> _along(List<V3> pts, String dn, V3 da) {
  final r = elbowA(dn), run = <_Piece>[];
  for (var i = 0; i + 1 < pts.length; i++) {
    final d = pts[i + 1] - pts[i], dir = d.length < 1e-6 ? da : d.unit;
    final x = _axes[_axis(dir)];
    final t0 = i == 0 ? 0.0 : r, len = d.length - t0 - (i + 2 == pts.length ? 0.0 : r);
    if (len > 0.05) {
      final n = (len / 600).ceil(); // pipe comes in 6 m lengths
      for (var k = 0; k < n; k++) {
        run.add((part: 'pipe-straight', size: '$dn@${len / n}', at: pts[i] + x * (t0 + (k + 0.5) * len / n), x: x, y: _across(x), enter: 'a', leave: 'b'));
      }
    }
    if (i + 2 < pts.length) {
      run.add((part: 'pipe-elbow-90', size: dn, at: pts[i + 1], x: x, y: _axes[_axis((pts[i + 2] - pts[i + 1]).unit)], enter: 'a', leave: 'b'));
    }
  }
  return run;
}

/// Shortest square route: corners on a grid of useful coordinates, each elbow costing as much as 45 cm of pipe.
(List<V3>, double)? _way(Assembly a, V3 s, int ds, V3 e, int de, double r, double half, String from, String to, bool avoid) {
  final boxes = <(String, V3, V3)>[for (final p in a.parts.values) if (avoid) (p.uid, p.worldBox.$1, p.worldBox.$2)];
  final floor = a.parts.values.map((p) => p.worldBox.$1.y).reduce(math.min);
  final low = math.min(floor + half + 2, math.min(s.y, e.y));
  final m = half + 1;
  bool blocked(V3 p, V3 q, {bool first = false, bool last = false}) {
    final lo = V3(math.min(p.x, q.x) - m, math.min(p.y, q.y) - m, math.min(p.z, q.z) - m), hi = V3(math.max(p.x, q.x) + m, math.max(p.y, q.y) + m, math.max(p.z, q.z) + m);
    for (final (uid, bl, bh) in boxes) {
      if ((first && uid == from) || (last && uid == to)) continue;
      if (lo.x < bh.x && hi.x > bl.x && lo.y < bh.y && hi.y > bl.y && lo.z < bh.z && hi.z > bl.z) return true;
    }
    return false;
  }

  final grid = [
    for (var k = 0; k < 3; k++)
      () {
        final sk = _k(s, k), ek = _k(e, k), out = _k(_axes[ds], k), back = -_k(_axes[de], k);
        final v = <double>[sk, ek, (sk + ek) / 2, for (final g in [2 * r + 5, -2 * r - 5]) ...[sk + g, ek + g]];
        if (out != 0) v.addAll([sk + out * r, sk + out * (r + 30)]);
        if (back != 0) v.addAll([ek + back * r, ek + back * (r + 30)]);
        for (final uid in {from, to}) {
          final (lo, hi) = a.parts[uid]!.worldBox;
          v.addAll([_k(lo, k) - m - 6, _k(hi, k) + m + 6]);
        }
        v.sort();
        final u = <double>[];
        for (final x in v) {
          if (k == 1 && x < low - 1e-6) continue;
          // The two ends' own coordinates are exact; anything within a hair of one is that one.
          if (u.isEmpty || x - u.last > 0.01) u.add((x - sk).abs() < 0.01 ? sk : (x - ek).abs() < 0.01 ? ek : x);
        }
        return u;
      }()
  ];
  V3 at(List<int> i) => V3(grid[0][i[0]], grid[1][i[1]], grid[2][i[2]]);
  final nx = grid[0].length, ny = grid[1].length;
  int key(List<int> i, int d) => (((i[2] * ny + i[1]) * nx + i[0]) * 6 + d) * 2;
  List<int> index(V3 p) => [for (var k = 0; k < 3; k++) grid[k].indexWhere((x) => (x - _k(p, k)).abs() < 1e-6)];
  final si = index(s), ei = index(e);
  if (si.contains(-1) || ei.contains(-1)) return null;
  final best = <int, double>{}, came = <int, int>{}, node = <int, (List<int>, int)>{};
  final open = SplayTreeSet<(double, int)>((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2));
  double guess(V3 p) => (p.x - e.x).abs() + (p.y - e.y).abs() + (p.z - e.z).abs();
  final start = key(si, ds) + 1, goal = key(ei, de);
  best[start] = 0;
  node[start] = (si, ds);
  open.add((guess(s), start));
  while (open.isNotEmpty) {
    final top = open.first;
    open.remove(top);
    final u = top.$2, g = best[u]!;
    final (i, d) = node[u]!;
    if (top.$1 > g + guess(at(i)) + 1e-6) continue; // a better way here was found since
    if (u == goal) {
      final pts = <V3>[at(i)];
      for (var c = u; came[c] != null;) {
        c = came[c]!;
        pts.add(at(node[c]!.$1));
      }
      return (pts.reversed.toList(), g);
    }
    final first = u == start;
    for (var d2 = 0; d2 < 6; d2++) {
      if (first ? d2 != ds : d2 ~/ 2 == d ~/ 2) continue;
      final k = d2 ~/ 2, up = d2.isEven;
      for (var n = i[k] + (first ? 0 : (up ? 1 : -1)); n >= 0 && n < grid[k].length; n += up ? 1 : -1) {
        final len = (grid[k][n] - grid[k][i[k]]).abs();
        final j = [...i]..[k] = n;
        final ends = d2 == de && j[0] == ei[0] && j[1] == ei[1] && j[2] == ei[2];
        if (len + 1e-6 < (first ? 0 : r) + (ends ? 0 : r)) continue;
        if (blocked(at(i), at(j), first: first, last: ends)) break; // and everything further along is behind it too
        final v = key(j, d2), c = g + len + (ends ? 0 : 45);
        if (c >= (best[v] ?? double.infinity) - 1e-9) continue;
        best[v] = c;
        came[v] = u;
        node[v] = (j, d2);
        open.add((c + guess(at(j)), v));
      }
    }
  }
  return null;
}

extension Routing on Assembly {
  /// The open pipe joints of a part.
  List<End> openPipes(String uid) => [for (final p in this.parts[uid]!.ports) if (p.type.family == Family.pipework && isFree(End(uid, p.id))) End(uid, p.id)];

  /// Lay a pipe between two open joints. Returns why not, or null when it's done.
  String? connect(End from, End to, {String? id, String? mat, String? sch}) {
    if (from.uid == to.uid || !isFree(from) || !isFree(to)) return reasonTaken;
    final plan = _plan(this, from, to, avoid: true) ?? _plan(this, from, to, avoid: false);
    if (plan == null) {
      final a = this.parts[from.uid]!.port(from.port).size, b = this.parts[to.uid]!.port(to.port).size;
      final (lo, hi) = dnAll.indexOf(a) < dnAll.indexOf(b) ? (a, b) : (b, a);
      return a != b && !partById('pipe-reducer').sizes.contains('$hi>$lo') ? 'No single reducer goes from $hi to $lo. Change one of the sizes.' : tooClose;
    }
    final run = id ?? 'r${newUid()}';
    var last = from;
    for (final q in plan.pieces) {
      final p = add(q.part, q.at, size: q.size)..run = run;
      p.face(q.x, q.y);
      if (q.part == 'pipe-straight') p..mat = mat..sch = sch;
      joins.add(Join(last, End(p.uid, q.enter)));
      last = End(p.uid, q.leave);
    }
    joins.add(Join(last, to));
    runs[run] = (from, to);
    return null;
  }

  /// A pipe drawn by hand: laid along its line, joined up. Returns its first piece.
  Placed? layAlong(List<V3> pts, String dn) {
    Placed? first, last;
    String? leave;
    for (final q in _along(pts, dn, (pts[1] - pts[0]).unit)) {
      final p = add(q.part, q.at, size: q.size)..face(q.x, q.y);
      if (last != null) joins.add(Join(End(last.uid, leave!), End(p.uid, q.enter)));
      first ??= p;
      last = p;
      leave = q.leave;
    }
    return first;
  }

  /// The easiest pair of open joints between two parts (or null).
  (End, End)? bestPair(String from, String to, {End? start}) {
    (End, End)? best;
    var cost = double.infinity;
    for (final avoid in [true, false]) {
      for (final x in start == null ? openPipes(from) : [start]) {
        for (final y in openPipes(to)) {
          final p = _plan(this, x, y, avoid: avoid);
          if (p != null && p.cost < cost) {
            cost = p.cost;
            best = (x, y);
          }
        }
      }
      if (best != null) return best;
    }
    return null;
  }

  /// Take up the pipes laid to anything that moves with [uid] (they are laid again by [relay]).
  List<LiftedRun> lift(String uid) {
    if (this.parts[uid]!.run != null) return []; // he took hold of the pipe itself: it all moves
    final body = rigid(uid);
    final out = <LiftedRun>[];
    for (final MapEntry(key: id, value: (x, y)) in runs.entries.toList()) {
      if (body.contains(x.uid) == body.contains(y.uid)) continue;
      final pipe = this.parts.values.where((p) => p.run == id && p.partId == 'pipe-straight').firstOrNull;
      out.add((id: id, from: x, to: y, mat: pipe?.mat, sch: pipe?.sch));
      final gone = {for (final p in this.parts.values) if (p.run == id) p.uid};
      joins.removeWhere((j) => gone.contains(j.a.uid) || gone.contains(j.b.uid));
      this.parts.removeWhere((k, _) => gone.contains(k));
      runs.remove(id);
    }
    return out;
  }

  /// Lay lifted pipes again. Returns why one couldn't be, or null.
  String? relay(List<LiftedRun> runs) {
    for (final r in runs) {
      final why = connect(r.from, r.to, id: r.id, mat: r.mat, sch: r.sch);
      if (why != null) return why;
    }
    return null;
  }
}

typedef LiftedRun = ({String id, End from, End to, String? mat, String? sch});

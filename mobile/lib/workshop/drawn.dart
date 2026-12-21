// What he draws himself: a shape pulled up into a solid, walls, beams, holes and pipe joints. The whole shape lives
// in the part's size text (as a pipe's length does), so undo, autosave and copies need nothing extra.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color, Offset, Rect;

import 'assembly.dart';
import 'iso.dart';
import 'parts.dart';

const drawnColours = <String, Color>{
  'steel': Color(0xFF9AA3AD), 'grey': Color(0xFF6B7178), 'concrete': Color(0xFFC9C2B4), 'white': Color(0xFFE8E8E4),
  'blue': Color(0xFF2F5D8C), 'green': Color(0xFF3C7A4E), 'yellow': Color(0xFFE8B21E), 'orange': Color(0xFFE07B24),
  'red': Color(0xFFB8322A), 'brick': Color(0xFF8E4630), 'wood': Color(0xFFA9713F), 'black': Color(0xFF2B2E33),
};

/// A flanged pipe joint on a drawn shape: where, which way out (part space), and its bore.
typedef Nozzle = ({V3 at, V3 dir, String dn});

class Drawn {
  Drawn(this.out, this.h, {this.colour = 'steel', this.top = 1, this.holes = const [], this.nozzles = const [], this.en = 'Drawn shape', this.ar = 'شكل مرسوم'});
  final List<Offset> out; // the outline as (x, z), cm
  final double h; // how far it is pulled up, along its own y
  final String colour, en, ar;
  final double top; // the top's size against the base: 1 straight, 0 a point
  final List<List<Offset>> holes; // cut right through
  final List<Nozzle> nozzles;

  static final _read = <String, Drawn>{};
  static Drawn of(String size) {
    if (_read.length > 300) _read.clear(); // pulling a side makes a new one every centimetre
    return _read[size] ??= Drawn._parse(jsonDecode(size) as Map<String, dynamic>);
  }

  factory Drawn._parse(Map<String, dynamic> j) {
    double n(Object? v) => (v as num).toDouble();
    List<Offset> loop(Object? l) => [for (final p in l as List) Offset(n((p as List)[0]), n(p[1]))];
    V3 v(Object? l) => V3(n((l as List)[0]), n(l[1]), n(l[2]));
    return Drawn(loop(j['p']), n(j['h']),
        colour: j['c'] as String? ?? 'steel',
        top: n(j['t'] ?? 1),
        holes: [for (final l in j['o'] as List? ?? const []) loop(l)],
        nozzles: [for (final z in (j['n'] as List? ?? const []).cast<Map>()) (at: v(z['at']), dir: v(z['dir']), dn: z['dn'] as String)],
        en: j['en'] as String? ?? 'Drawn shape',
        ar: j['ar'] as String? ?? 'شكل مرسوم');
  }

  String get size {
    double r(double v) => (v * 100).round() / 100;
    List<List<double>> loop(List<Offset> l) => [for (final p in l) [r(p.dx), r(p.dy)]];
    return jsonEncode({
      'p': loop(out), 'h': r(h), 'c': colour, if (top != 1) 't': r(top), if (holes.isNotEmpty) 'o': [for (final l in holes) loop(l)],
      if (nozzles.isNotEmpty) 'n': [for (final z in nozzles) {'at': [r(z.at.x), r(z.at.y), r(z.at.z)], 'dir': [z.dir.x, z.dir.y, z.dir.z], 'dn': z.dn}],
      'en': en, 'ar': ar,
    });
  }

  Drawn change({List<Offset>? out, double? h, String? colour, double? top, List<List<Offset>>? holes, List<Nozzle>? nozzles}) =>
      Drawn(out ?? this.out, h ?? this.h, colour: colour ?? this.colour, top: top ?? this.top, holes: holes ?? this.holes, nozzles: nozzles ?? this.nozzles, en: en, ar: ar);

  late final Rect box = boxOf(out);

  /// The same shape with one side moved: [side] 0 = the top, 1 = +x, 2 = -x, 3 = +z, 4 = -z. The far side stays put.
  /// Null when it would get too thin or cut through a hole.
  Drawn? stretch(int side, double by) {
    if (side == 0) {
      final to = h + by;
      if (to < 1 || to > 3000) return null;
      return change(h: to, nozzles: [for (final z in nozzles) z.dir.y > 0.5 ? (at: z.at + V3(0, by, 0), dir: z.dir, dn: z.dn) : (at: V3(z.at.x, z.at.y * to / h, z.at.z), dir: z.dir, dn: z.dn)]);
    }
    final wide = side < 3, plus = side.isOdd;
    final len = wide ? box.width : box.height, to = len + by;
    if (to < 1 || to > 6000) return null;
    final fixed = wide ? (plus ? box.left : box.right) : (plus ? box.top : box.bottom);
    Offset move(Offset p) => wide ? Offset(fixed + (p.dx - fixed) * to / len, p.dy) : Offset(p.dx, fixed + (p.dy - fixed) * to / len);
    final next = [for (final p in out) move(p)];
    if (holes.any((l) => !within(l, next))) return null;
    return change(out: next, nozzles: [
      for (final z in nozzles)
        () {
          final q = move(Offset(z.at.x, z.at.z));
          return (at: V3(q.dx, z.at.y, q.dy), dir: z.dir, dn: z.dn);
        }()
    ]);
  }

  /// With this hole cut, or null when it isn't wholly inside or runs into another.
  Drawn? cut(List<Offset> hole) => !within(hole, out) || holes.any((l) => boxOf(l).overlaps(boxOf(hole))) ? null : change(holes: [...holes, hole]);

  Mesh mesh() {
    final c = drawnColours[colour] ?? drawnColours['steel']!;
    final mid = box.center, faces = <Face>[];
    V3 at(Offset p, bool up) => up ? V3(mid.dx + (p.dx - mid.dx) * top, h, mid.dy + (p.dy - mid.dy) * top) : V3(p.dx, 0, p.dy);
    final loops = [_wound(out, true), for (final l in holes) _wound(l, false)];
    for (final l in loops) {
      final n = l.length;
      final flat = [for (var i = 0; i < n; i++) () {
        final d = l[(i + 1) % n] - l[i];
        final reach = ((l[i] + l[(i + 1) % n]) / 2 - mid);
        final o = V3(d.dy, 0, -d.dx).unit; // out of the solid
        return V3(o.x, (1 - top) * (o.x * reach.dx + o.z * reach.dy) / h, o.z).unit;
      }()];
      bool soft(int i, int j) => flat[i].dot(flat[j]) > 0.86; // under ~30°: a curve drawn as short sides
      for (var i = 0; i < n; i++) {
        final j = (i + 1) % n, before = (i + n - 1) % n;
        final na = soft(before, i) ? (flat[before] + flat[i]).unit : flat[i], nb = soft(i, j) ? (flat[i] + flat[j]).unit : flat[i];
        final round = soft(before, i) || soft(i, j), tip = top < 0.01;
        faces.add(Face([at(l[i], false), at(l[j], false), at(l[j], true), if (!tip) at(l[i], true)], c, normal: flat[i], normals: round ? [na, nb, nb, if (!tip) na] : null, edge: !round));
      }
    }
    for (final up in [if (top >= 0.01) true, false]) {
      final flat = triangles(loops), n = V3(0, up ? 1 : -1, 0);
      for (final (tri, _) in flat) {
        faces.add(Face([for (final p in tri) at(p, up)], c, normal: n, edge: false));
      }
      // The outline goes on last, on hair-thin slivers: a neighbour drawn later would cover bits of it.
      for (final (tri, rim) in flat) {
        final mid = (tri[0] + tri[1] + tri[2]) / 3;
        for (final (a, b) in rim) {
          final in_ = (a + b) / 2, d = mid - in_;
          if (d.distance > 1e-6) faces.add(Face([at(a, up), at(b, up), at(in_ + d / d.distance * 0.002, up)], c, normal: n, edge: false, lines: [(at(a, up), at(b, up))]));
        }
      }
    }
    for (final z in nozzles) {
      final r = od(z.dn) / 2;
      faces.addAll(cylinder(z.at - z.dir * 3, z.at + z.dir * 10, r + 0.5, galvanised, caps: false));
      faces.addAll(cylinder(z.at + z.dir * 10, z.at + z.dir * 12, flangeOd(z.dn) / 2, galvanised, sides: 20));
    }
    return Mesh(faces);
  }

  List<Port> get ports => [for (final (i, z) in nozzles.indexed) Port('n${i + 1}', PortType.flangeFace, z.dn, z.at + z.dir * 12, z.dir)];

  /// For the picture's description.
  String get words {
    final cuts = [for (final l in holes) '${boxOf(l).width.round()} × ${boxOf(l).height.round()} cm'];
    final shape = top == 1 ? '' : top == 0 ? ', rising to a point' : ', narrower at the top';
    return '$colour$shape${cuts.isEmpty ? '' : ', cut right through by ${cuts.length == 1 ? 'an opening' : '${cuts.length} openings'} (${cuts.join(', ')})'}';
  }

  String get label => '${cm(box.width)} × ${cm(box.height)} × ${cm(h)}';
}

final drawnPart = PartDef(
  id: 'drawn', en: 'Drawn shape', ar: 'شكل مرسوم', family: Family.structure,
  sizes: [Drawn(const [Offset(-25, -25), Offset(25, -25), Offset(25, 25), Offset(-25, 25)], 50).size],
  label: (s) => Drawn.of(s).label,
  build: (s) => Drawn.of(s).mesh(),
  ports: (s) => Drawn.of(s).ports,
);

// ---------- flat geometry ----------
Rect boxOf(List<Offset> l) => l.skip(1).fold(Rect.fromPoints(l.first, l.first), (r, p) => r.expandToInclude(Rect.fromPoints(p, p)));

double areaOf(List<Offset> l) {
  var a = 0.0;
  for (var i = 0; i < l.length; i++) {
    final p = l[i], q = l[(i + 1) % l.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a / 2;
}

List<Offset> _wound(List<Offset> l, bool positive) => (areaOf(l) > 0) == positive ? l : l.reversed.toList();
double _x(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

bool holds(List<Offset> loop, Offset p) {
  var inside = false;
  for (var i = 0, j = loop.length - 1; i < loop.length; j = i++) {
    final a = loop[i], b = loop[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) inside = !inside;
  }
  return inside;
}

bool _cross(Offset a, Offset b, Offset c, Offset d) =>
    (_x(b - a, c - a) > 0) != (_x(b - a, d - a) > 0) && (_x(d - c, a - c) > 0) != (_x(d - c, b - c) > 0);

/// Whether [l] lies wholly inside [outer].
bool within(List<Offset> l, List<Offset> outer) {
  if (l.any((p) => !holds(outer, p))) return false;
  for (var i = 0; i < l.length; i++) {
    for (var j = 0; j < outer.length; j++) {
      if (_cross(l[i], l[(i + 1) % l.length], outer[j], outer[(j + 1) % outer.length])) return false;
    }
  }
  return true;
}

/// Does the outline run over itself? (Then it isn't a shape that can be pulled up.)
bool tangled(List<Offset> l) {
  for (var i = 0; i < l.length; i++) {
    for (var j = i + 2; j < l.length; j++) {
      if (i == 0 && j == l.length - 1) continue;
      if (_cross(l[i], l[i + 1], l[j], l[(j + 1) % l.length])) return true;
    }
  }
  return false;
}

/// A face with holes as triangles, each with the parts of the real outline it carries. The holes are first joined to
/// the outside by a cut, then corners are clipped off one by one.
// ponytail: O(n³) ear clipping, fine for the ~100 corners a drawing has.
List<(List<Offset>, List<(Offset, Offset)>)> triangles(List<List<Offset>> loops) {
  final rim = <(Offset, Offset)>{for (final l in loops) for (var i = 0; i < l.length; i++) (l[i], l[(i + 1) % l.length])};
  var ring = [...loops.first];
  final holes = [...loops.skip(1)]..sort((a, b) => boxOf(b).right.compareTo(boxOf(a).right));
  for (final (k, hole) in holes.indexed) {
    final walls = [ring, ...holes.skip(k)];
    (int, int)? best;
    var far = double.infinity;
    for (var i = 0; i < ring.length; i++) {
      for (var j = 0; j < hole.length; j++) {
        final a = ring[i], b = hole[j], d = (a - b).distance;
        if (d >= far) continue;
        final clear = !walls.any((w) {
          for (var m = 0; m < w.length; m++) {
            final p = w[m], q = w[(m + 1) % w.length];
            if (p == a || p == b || q == a || q == b) continue;
            if (_cross(a, b, p, q)) return true;
          }
          return false;
        });
        if (clear) {
          far = d;
          best = (i, j);
        }
      }
    }
    if (best == null) continue;
    final (i, j) = best;
    ring = [...ring.take(i + 1), ...hole.skip(j), ...hole.take(j + 1), ...ring.skip(i)];
  }
  final out = <(List<Offset>, List<(Offset, Offset)>)>[];
  final idx = [...ring];
  bool ear(int i, {bool strict = true}) {
    final n = idx.length, a = idx[(i + n - 1) % n], b = idx[i], c = idx[(i + 1) % n];
    if (_x(b - a, c - b) <= 1e-9) return false;
    if (!strict) return true;
    for (final p in idx) {
      if (p == a || p == b || p == c) continue;
      if (_x(b - a, p - a) >= -1e-9 && _x(c - b, p - b) >= -1e-9 && _x(a - c, p - c) >= -1e-9) return false;
    }
    return true;
  }

  while (idx.length > 2) {
    final n = idx.length;
    var i = 0;
    while (i < n && !ear(i)) {
      i++;
    }
    if (i == n) {
      // Nothing clean left: a flat corner goes, or the least bad one.
      i = List.generate(n, (k) => k).indexWhere((k) => _x(idx[k] - idx[(k + n - 1) % n], idx[(k + 1) % n] - idx[k]).abs() <= 1e-9);
      if (i >= 0) {
        idx.removeAt(i);
        continue;
      }
      i = math.max(0, List.generate(n, (k) => k).indexWhere((k) => ear(k, strict: false)));
    }
    final a = idx[(i + n - 1) % n], b = idx[i], c = idx[(i + 1) % n];
    out.add(([a, b, c], [for (final e in [(a, b), (b, c), (c, a)]) if (rim.contains(e)) e]));
    idx.removeAt(i);
  }
  return out;
}

// ---------- reading his hand ----------

/// The corners of a hand-drawn line: only those further than [eps] from the straight way.
List<Offset> corners(List<Offset> l, double eps) {
  if (l.length < 3) return l;
  final a = l.first, b = l.last, ab = b - a;
  var far = 0.0, at = 0;
  for (var i = 1; i < l.length - 1; i++) {
    final d = ab.distance < 1e-6 ? (l[i] - a).distance : (_x(ab, l[i] - a)).abs() / ab.distance;
    if (d > far) {
      far = d;
      at = i;
    }
  }
  if (far < eps) return [a, b];
  return [...corners(l.sublist(0, at + 1), eps), ...corners(l.sublist(at), eps).skip(1)];
}

double lengthOf(List<Offset> l) => [for (var i = 1; i < l.length; i++) (l[i] - l[i - 1]).distance].fold(0.0, (a, b) => a + b);

/// Did he come back round to where he began?
bool closes(List<Offset> l) => l.length > 5 && (l.first - l.last).distance < math.max(8, lengthOf(l) * 0.16);

double _tidy(double v, double step) => (v / step).round() * step;

/// Sides that are nearly square to the table become square; sizes become round numbers.
List<Offset> _square(List<Offset> l, double step, {required bool loop}) {
  final p = [...l], n = p.length;
  for (var i = 0; i < (loop ? n : n - 1); i++) {
    final j = (i + 1) % n, d = p[j] - p[i];
    if (d.dy.abs() < d.dx.abs() * 0.25) {
      final y = (p[i].dy + p[j].dy) / 2;
      p[i] = Offset(p[i].dx, y);
      p[j] = Offset(p[j].dx, y);
    } else if (d.dx.abs() < d.dy.abs() * 0.25) {
      final x = (p[i].dx + p[j].dx) / 2;
      p[i] = Offset(x, p[i].dy);
      p[j] = Offset(x, p[j].dy);
    }
  }
  return [for (final q in p) Offset(_tidy(q.dx, step), _tidy(q.dy, step))];
}

List<Offset> oval(Rect r, [int n = 40]) => [for (var i = 0; i < n; i++) r.center + Offset(math.cos(2 * math.pi * i / n) * r.width / 2, math.sin(2 * math.pi * i / n) * r.height / 2)];

/// A closed stroke as a clean outline: a circle or oval, or straight sides. Null: too small or scribbled over itself.
List<Offset>? readShape(List<Offset> stroke) {
  if (stroke.length < 4) return null;
  final r = boxOf(stroke), big = r.longestSide;
  if (r.shortestSide < 4) return null;
  final step = big > 40 ? 5.0 : 1.0;
  final fill = areaOf(stroke).abs() / (r.width * r.height);
  final reach = [for (final p in stroke) Offset((p.dx - r.center.dx) / r.width * 2, (p.dy - r.center.dy) / r.height * 2).distance];
  final mean = reach.reduce((a, b) => a + b) / reach.length;
  final off = math.sqrt(reach.fold(0.0, (s, v) => s + (v - mean) * (v - mean)) / reach.length) / mean;
  if (fill > 0.68 && fill < 0.88 && off < 0.095) {
    var w = _tidy(r.width, step), h = _tidy(r.height, step);
    if ((w - h).abs() < 0.2 * math.max(w, h)) w = h = _tidy((w + h) / 2, step); // nearly round: he meant round
    return oval(Rect.fromCenter(center: Offset(_tidy(r.center.dx, step), _tidy(r.center.dy, step)), width: math.max(w, step), height: math.max(h, step)));
  }
  // Start from the corner furthest out, so the place he began isn't taken for a corner.
  final from = List.generate(stroke.length, (i) => i).reduce((a, b) => (stroke[a] - r.center).distance >= (stroke[b] - r.center).distance ? a : b);
  final loop = [...stroke.skip(from), ...stroke.take(from), stroke[from]];
  final c = corners(loop, math.max(1.5, big * 0.06))..removeLast();
  for (var i = 0; i < c.length && c.length > 3;) {
    final n = c.length, a = c[(i + n - 1) % n], b = c[i], d = c[(i + 1) % n];
    final bend = math.atan2(_x(b - a, d - b), (b - a).dx * (d - b).dx + (b - a).dy * (d - b).dy).abs();
    if (bend < 0.38 || (d - b).distance < big * 0.07) {
      c.removeAt(i);
      i = math.max(0, i - 1);
    } else {
      i++;
    }
  }
  if (c.length < 3) return null;
  final sq = _square(c, step, loop: true), tidy = <Offset>[];
  for (final p in sq) {
    if (tidy.isEmpty || p != tidy.last) tidy.add(p);
  }
  if (tidy.length > 1 && tidy.first == tidy.last) tidy.removeLast();
  return tidy.length < 3 || areaOf(tidy).abs() < 4 || tangled(tidy) ? null : tidy;
}

/// An open stroke as straight pieces square to the table (a wall, a pipe run, a beam). [loop]: it closes into a room.
({List<Offset> pts, bool loop})? readLine(List<Offset> stroke, {double shortest = 20}) {
  if (closes(stroke)) {
    final s = readShape(stroke);
    if (s == null) return null;
    final l = s.length > 12 ? [boxOf(s).topLeft, boxOf(s).topRight, boxOf(s).bottomRight, boxOf(s).bottomLeft] : s;
    final sq = _steps([...l, l.first]);
    return sq.length < 5 ? null : (pts: sq, loop: sq.first == sq.last);
  }
  final sq = _steps(corners(stroke, math.max(4, boxOf(stroke).longestSide * 0.07)), shortest: shortest);
  return sq.length < 2 ? null : (pts: sq, loop: false);
}

/// Every piece along one direction of the table; pieces that carry straight on become one.
List<Offset> _steps(List<Offset> l, {double shortest = 20}) {
  final out = [Offset(_tidy(l.first.dx, 5), _tidy(l.first.dy, 5))];
  for (final p in l.skip(1)) {
    final a = out.last, d = p - a;
    final to = d.dx.abs() >= d.dy.abs() ? Offset(_tidy(p.dx, 5), a.dy) : Offset(a.dx, _tidy(p.dy, 5));
    if ((to - a).distance < shortest) continue;
    final on = out.length > 1 && _x(a - out[out.length - 2], to - a).abs() < 1e-6;
    if (on) {
      out[out.length - 1] = to;
    } else {
      out.add(to);
    }
  }
  return out;
}

// ---------- onto the table ----------
extension Drawing on Assembly {
  /// A clean outline drawn at height [y], centred on itself.
  Placed addShape(List<Offset> outline, double y, {double h = 40}) {
    final c = boxOf(outline).center, round = outline.length == 40;
    return add('drawn', V3(c.dx, y, c.dy), size: Drawn([for (final p in outline) p - c], h, en: round ? 'Drawn cylinder' : 'Drawn block', ar: round ? 'أسطوانة مرسومة' : 'مجسم مرسوم').size);
  }

  /// Walls along a line: each one a slab standing up, so a door or window is a hole cut through it.
  List<Placed> addWalls(List<Offset> pts, double y, {bool loop = false, double high = 240, double thick = 15}) {
    final set = pts.length > 2 ? 'g${newUid()}' : null, out = <Placed>[];
    for (var i = 0; i + 1 < pts.length; i++) {
      final d = pts[i + 1] - pts[i], dir = V3(d.dx, 0, d.dy).unit, n = dir.cross(const V3(0, 1, 0));
      // At a corner the wall along x runs past and the one along z stops short, so they meet without overlapping.
      double end(int k) => !loop && (k == 0 || k == pts.length - 1) ? 0 : (dir.x.abs() > 0.5 ? thick / 2 : -thick / 2);
      final a = end(i), b = end(i + 1), len = d.distance + a + b;
      if (len < 2) continue;
      final mid = V3(pts[i].dx, y, pts[i].dy) + dir * (len / 2 - a);
      out.add(add('drawn', mid - n * (thick / 2) + V3(0, high / 2, 0),
          size: Drawn([Offset(-len / 2, -high / 2), Offset(len / 2, -high / 2), Offset(len / 2, high / 2), Offset(-len / 2, high / 2)], thick, colour: 'white', en: 'Wall', ar: 'جدار').size)
        ..face(n.cross(const V3(0, 1, 0)), n)
        ..set = set);
    }
    return out;
  }

  /// A pitched roof over the walls drawn with [uid], its ridge along the longer way. It joins their set.
  Placed? addRoof(String uid) {
    final set = this.parts[uid]!.set, walls = [for (final p in this.parts.values) if (p.set == set && set != null || p.uid == uid) p.worldBox];
    final lo = walls.map((b) => b.$1).reduce((a, b) => V3(math.min(a.x, b.x), 0, math.min(a.z, b.z))), hi = walls.map((b) => b.$2).reduce((a, b) => V3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z)));
    const over = 25.0; // eaves
    final alongX = hi.x - lo.x >= hi.z - lo.z, dir = alongX ? const V3(1, 0, 0) : const V3(0, 0, 1);
    final span = (alongX ? hi.z - lo.z : hi.x - lo.x) / 2 + over, len = (alongX ? hi.x - lo.x : hi.z - lo.z) + 2 * over;
    return add('drawn', V3((lo.x + hi.x) / 2, hi.y, (lo.z + hi.z) / 2) - dir * (len / 2), size: Drawn([Offset(-span, 0), Offset(span, 0), Offset(0, span * 0.6)], len, colour: 'brick', en: 'Roof', ar: 'سقف').size)
      ..face(dir.cross(const V3(0, 1, 0)), dir)
      ..set = set;
  }

  /// HEB200 beams along a line.
  List<Placed> addBeams(List<Offset> pts, double y) {
    const s = [Offset(-10, -10), Offset(10, -10), Offset(10, -8.5), Offset(0.5, -8.5), Offset(0.5, 8.5), Offset(10, 8.5), Offset(10, 10), Offset(-10, 10), Offset(-10, 8.5), Offset(-0.5, 8.5), Offset(-0.5, -8.5), Offset(-10, -8.5)];
    final set = pts.length > 2 ? 'g${newUid()}' : null;
    return [
      for (var i = 0; i + 1 < pts.length; i++)
        () {
          final d = pts[i + 1] - pts[i], dir = V3(d.dx, 0, d.dy).unit;
          final back = i == 0 ? 0.0 : 10.0, on = i + 2 == pts.length ? 0.0 : -10.0; // corners meet flush
          return add('drawn', V3(pts[i].dx, y + 10, pts[i].dy) + dir * back, size: Drawn(s, math.max(5, d.distance - back + on), colour: 'blue', en: 'Steel beam', ar: 'جسر حديد').size)
            ..face(dir.cross(const V3(0, 1, 0)), dir)
            ..set = set;
        }()
    ];
  }
}

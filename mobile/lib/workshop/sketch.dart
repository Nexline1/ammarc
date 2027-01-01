// A model read by Claude from his sketch, photo or words (shared/types.ts Model3D), built on the table from the same
// shapes he draws himself. Claude's numbers are never trusted: each piece is checked, and a bad one is left out.
import 'dart:math' as math;

import 'package:flutter/painting.dart' show Offset, Rect;

import 'assembly.dart';
import 'drawn.dart';
import 'iso.dart';
import 'parts.dart';
import 'routing.dart';

double _n(Object? v) => (v as num).toDouble();
V3 _v(Object? l, double k) => V3(_n((l as List)[0]), _n(l[1]), _n(l[2])) * k;
const _y = V3(0, 1, 0);

extension Sketched on Assembly {
  /// Builds [j] around [at], every size times [k]. Returns the pieces, which move as one.
  List<Placed> build3D(Map<String, dynamic> j, {double k = 1, V3 at = V3.zero}) {
    final made = <Placed>[];
    void each(String list, void Function(Map<String, dynamic>) make) {
      for (final m in (j[list] as List? ?? const []).cast<Map<String, dynamic>>()) {
        try {
          make(m);
        } catch (_) {
          // One piece that makes no sense doesn't cost him the rest.
        }
      }
    }

    final walls = (j['walls'] as List? ?? const []).cast<Map<String, dynamic>>();
    each('walls', (w) => made.addAll(_wall(w, walls, k)));
    if (j['roof'] == 'gable' && made.isNotEmpty) {
      for (final w in made) {
        w.set = 'roofing'; // over all of them
      }
      made.add(addRoof(made.first.uid, over: 25 * k)!);
    }
    each('blocks', (b) => made.add(_block(b, k)));
    each('pipes', (p) {
      final before = this.parts.length, pts = [for (final q in p['points'] as List) _v(q, k)], sq = [pts.first];
      for (final q in pts.skip(1)) {
        // Along one axis at a time, and long enough for the elbows at both ends.
        final d = q - sq.last, m = [d.x.abs(), d.y.abs(), d.z.abs()].reduce(math.max);
        final to = sq.last + V3(d.x.abs() == m ? d.x : 0, d.x.abs() != m && d.y.abs() == m ? d.y : 0, d.x.abs() != m && d.y.abs() != m ? d.z : 0);
        if (m < elbowA(p['dn'] as String) * 2 + 1) continue;
        if (sq.length > 1 && (sq.last - sq[sq.length - 2]).unit.dot((to - sq.last).unit).abs() > 0.5) {
          sq[sq.length - 1] = to;
        } else {
          sq.add(to);
        }
      }
      if (sq.length > 1) layAlong(sq, p['dn'] as String);
      made.addAll(this.parts.values.skip(before));
    });
    each('parts', (p) {
      final id = p['id'] as String;
      if (!partsById.containsKey(id)) return;
      final q = add(id, _v(p['at'], k), turns: (p['turns'] as num? ?? 0).toInt() % 4);
      q.pos = q.pos + V3(0, _v(p['at'], k).y - q.worldBox.$1.y, 0);
      made.add(q);
    });
    if (made.isEmpty) return made;
    // On the floor, not through it.
    final low = made.map((p) => p.worldBox.$1.y).reduce(math.min), set = made.length > 1 ? 'g${newUid()}' : null;
    for (final p in made) {
      p.pos = p.pos + at + V3(0, low < 0 ? -low : 0, 0);
      p.set = set;
    }
    return made;
  }

  List<Placed> _wall(Map<String, dynamic> w, List<Map<String, dynamic>> all, double k) {
    Offset end(Object? l) => Offset(_n((l as List)[0]), _n(l[1])) * k;
    bool alongX(Map<String, dynamic> m) => (end(m['to']) - end(m['from'])).dx.abs() >= (end(m['to']) - end(m['from'])).dy.abs();
    final x = alongX(w), a = end(w['from']), to = end(w['to']), b = x ? Offset(to.dx, a.dy) : Offset(a.dx, to.dy);
    final thick = _n(w['thick']) * k, high = _n(w['high']) * k, dir = (b - a) / (b - a).distance;
    // Where a wall the other way meets this end: one runs past the corner, the other stops short of it.
    double corner(Offset p) => all.any((o) => !identical(o, w) && alongX(o) != x && [end(o['from']), end(o['to'])].any((q) => (q - p).distance < thick)) ? (x ? thick / 2 : -thick / 2) : 0;
    final ea = corner(a), eb = corner(b), out = addWalls([a - dir * ea, b + dir * eb], 0, high: high, thick: thick);
    if (out.isEmpty) return out;
    final p = out.single, along = V3(dir.dx, 0, dir.dy).dot(p.out(const V3(1, 0, 0))), up = p.out(const V3(0, 0, 1)).y;
    var d = Drawn.of(p.size).change(colour: w['colour'] as String?);
    final len = d.box.width;
    for (final o in (w['openings'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final ow = math.min(_n(o['w']) * k, len - 4), sill = math.max(1.0, _n(o['sill']) * k), oh = math.min(_n(o['h']) * k, high - sill - 2);
      if (ow < 2 || oh < 2) continue;
      final cx = (_n(o['along']) * k + ea).clamp(ow / 2 + 1, len - ow / 2 - 1) - len / 2, cz = sill + oh / 2 - high / 2;
      final r = Rect.fromCenter(center: Offset(cx * along, cz * up), width: ow, height: oh);
      d = d.cut([r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) ?? d;
    }
    p.size = d.size;
    return out;
  }

  Placed _block(Map<String, dynamic> b, double k) {
    final at = _v(b['at'], k), w = _n(b['w']) * k, h = _n(b['h']) * k, d = _n(b['d']) * k;
    if (w < 0.05 || h < 0.05 || d < 0.05) throw const FormatException('no size');
    final lying = b['lying'] as String? ?? 'no', along = lying == 'x' ? w : lying == 'z' ? d : h;
    // The outline's own box: seen from above it is centred; seen from the end it stands on its lowest point.
    final face = lying == 'no' ? Rect.fromCenter(center: Offset.zero, width: w, height: d) : Rect.fromLTWH(lying == 'x' ? -d / 2 : -w / 2, 0, lying == 'x' ? d : w, h);
    var out = switch (b['base']) {
      'round' => oval(face),
      'outline' => [for (final p in b['outline'] as List) Offset(_n((p as List)[0]), _n(p[1])) * k],
      _ => [face.topLeft, face.topRight, face.bottomRight, face.bottomLeft],
    };
    if (out.length > 2 && out.first == out.last) out = out.sublist(0, out.length - 1);
    if (out.length < 3 || tangled(out) || areaOf(out).abs() < 0.2) throw const FormatException('not an outline');
    if (b['base'] == 'outline') {
      // The overall sizes are the truth; a corner list that drifts from them is fitted to them.
      final r = boxOf(out);
      out = [for (final p in out) Offset(face.left + (p.dx - r.left) / r.width * face.width, face.top + (p.dy - r.top) / r.height * face.height)];
    }
    var s = Drawn(out, along,
        colour: drawnColours.containsKey(b['colour']) ? b['colour'] as String : 'steel',
        top: lying != 'no' ? 1 : switch (b['top']) { 'narrower' => 0.5, 'point' => 0, _ => 1 },
        en: b['en'] as String? ?? 'Shape', ar: b['ar'] as String? ?? 'شكل');
    for (final q in (b['holes'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final r = Rect.fromCenter(center: Offset(_n((q['at'] as List)[0]), _n((q['at'] as List)[1])) * k, width: _n(q['w']) * k, height: _n(q['h']) * k);
      s = s.cut(q['round'] == true ? oval(r, 24) : [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) ?? s;
    }
    // Lying along z it is pulled away from him, so "across" stays left to right as he sees it.
    final dir = lying == 'x' ? const V3(1, 0, 0) : const V3(0, 0, -1);
    final p = add('drawn', lying == 'no' ? at : at - dir * (along / 2), size: s.size);
    if (lying != 'no') p.face(dir.cross(_y), dir);
    return p;
  }

  /// Everything on the table as one mesh (for a preview picture).
  Mesh get whole => Mesh([for (final p in this.parts.values) for (final f in p.def.build(p.size).faces) f.map((v) => p.out(v)).map2((v) => v + p.pos)]);

  (V3, V3) get bounds {
    final b = [for (final p in this.parts.values) p.worldBox];
    return (b.map((x) => x.$1).reduce((a, c) => V3(math.min(a.x, c.x), math.min(a.y, c.y), math.min(a.z, c.z))), b.map((x) => x.$2).reduce((a, c) => V3(math.max(a.x, c.x), math.max(a.y, c.y), math.max(a.z, c.z))));
  }
}

extension on Face {
  /// Moved, not turned: directions stay as they are.
  Face map2(V3 Function(V3) f) => Face([for (final p in pts) f(p)], color, normal: normal, normals: normals, opacity: opacity, edge: edge, twoSided: twoSided, lines: [for (final (a, b) in lines) (f(a), f(b))]);
}

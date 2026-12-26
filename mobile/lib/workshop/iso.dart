// A tiny 3D pipeline on Flutter Canvas, no packages: parts are lists of flat faces in centimetres, turned to
// one of five views, projected isometrically, ordered back to front exactly (a BSP tree per part, separating
// planes between parts) and shaded per corner as steel, paint or matte, in one GPU batch per part. The same geometry later drives snapping, turning, the exploded view and the PNG for the photo.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../brand.dart' show darkMode;
import 'package:flutter/painting.dart';
import 'surface.dart';

/// A point or direction in part space (cm). x = along the length, y = up, z = towards the viewer.
class V3 {
  const V3(this.x, this.y, this.z);
  final double x, y, z;
  static const zero = V3(0, 0, 0);
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
  V3 get unit {
    final l = length;
    return l == 0 ? this : this * (1 / l);
  }

  /// Turn about the vertical axis by quarter turns. Integer steps stay exact, so ports meet exactly.
  V3 turn(int quarters) => switch (quarters % 4) {
        0 => this,
        1 => V3(-z, y, x),
        2 => V3(-x, y, -z),
        _ => V3(z, y, -x),
      };

  /// Stand it on another side: which of its own axes points up (0 y, 1 x, 2 -x, 3 -y, 4 z, 5 -z).
  V3 tip(int up) => switch (up) {
        1 => V3(-y, x, z),
        2 => V3(y, -x, z),
        3 => V3(x, -y, -z),
        4 => V3(x, z, -y),
        5 => V3(x, -z, y),
        _ => this,
      };

  @override
  String toString() => '(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}, ${z.toStringAsFixed(1)})';
}

/// One flat polygon of a part.
class Face {
  Face(this.pts, this.color, {V3? normal, this.normals, this.opacity = 1, this.edge = true, this.twoSided = false, this.lines = const []})
      : normal = normal ?? (pts[1] - pts[0]).cross(pts[2] - pts[0]).unit;
  final List<V3> pts;
  final Color color;
  final V3 normal; // points out of the solid
  final List<V3>? normals; // one per corner, for round things: the light runs smoothly over the facets
  final double opacity;
  final bool edge; // draw the darker 1 px edge (off for the facets of round things, so they don't look wired)
  final bool twoSided; // thin plates: never culled
  final List<(V3, V3)> lines; // details drawn on the face (grating bars, door outline), in a darker tone

  /// The same face turned or mirrored by [f] ([flip]: a mirror, which reverses the corner order).
  Face map(V3 Function(V3) f, {bool flip = false}) {
    List<V3> all(List<V3> l) => [for (final p in flip ? l.reversed : l) f(p)];
    return Face(all(pts), color, normal: f(normal), normals: normals == null ? null : all(normals!), opacity: opacity, edge: edge, twoSided: twoSided, lines: [for (final (a, b) in lines) (f(a), f(b))]);
  }
}

enum IsoView { frontRight, backRight, backLeft, frontLeft, top }

extension ViewInfo on IsoView {
  IsoView get next => IsoView.values[(index + 1) % IsoView.values.length];
  String get label => const ['Front right', 'Back right', 'Back left', 'Front left', 'Top'][index];
  String get labelAr => const ['أمامي يمين', 'خلفي يمين', 'خلفي يسار', 'أمامي يسار', 'من فوق'][index];
}

/// Projects part space to the screen for one view: a quarter turn about y, then the isometric
/// camera (45° yaw, 35.26° pitch, which draws the floor axes at 30°). Top looks straight down.
class Camera {
  Camera(IsoView view) : this._(view, (view == IsoView.top ? 0 : view.index) * math.pi / 2 + (view == IsoView.top ? 0 : math.pi / 4), view == IsoView.top ? math.pi / 2 : math.atan(1 / math.sqrt2));
  /// Any angle, for turning smoothly between the views (yaw about y, pitch down from level).
  Camera.angles(double yaw, double pitch) : this._(IsoView.frontRight, yaw, pitch);
  // The four trig values are worked out once: project() runs for every corner of every face, every frame.
  Camera._(this.view, this.yaw, this.pitch)
      : _c = math.cos(yaw),
        _s = math.sin(yaw),
        _cp = math.cos(pitch),
        _sp = math.sin(pitch);
  final IsoView view;
  final double yaw, pitch;
  final double _c, _s, _cp, _sp;
  static final isoPitch = math.atan(1 / math.sqrt2);
  static double yawOf(IsoView v) => v == IsoView.top ? 0 : v.index * math.pi / 2 + math.pi / 4;

  /// Camera space → part space for a point on the horizontal plane at height [y], from a screen point
  /// (in cm, before scaling; screen y grows downwards). Used to put a finger on the floor.
  V3 unproject(Offset q, double y) {
    final c = _c, s = _s, cp = _cp, sp = _sp;
    final cx = q.dx, cy = -q.dy;
    // Near level the floor is edge-on and a finger's width would be metres of it: hold back there.
    final u = (y * cp - cy) / (sp.abs() < 0.3 ? (sp < 0 ? -0.3 : 0.3) : sp); // = x·s + z·c
    return V3(cx * c + u * s, y, -cx * s + u * c);
  }

  /// Part space → camera space: x right, y up, z towards the viewer.
  V3 toCam(V3 p) {
    final x = p.x * _c - p.z * _s, z = p.x * _s + p.z * _c;
    return V3(x, p.y * _cp - z * _sp, p.y * _sp + z * _cp);
  }

  Offset project(V3 p) {
    final q = toCam(p);
    return Offset(q.x, -q.y); // screen y grows downwards
  }

  double depth(V3 p) => toCam(p).z; // larger = nearer the viewer
  double get upView => _sp; // how much the viewer looks down

  /// The light as this camera sees it. It turns with him but stays up in the sky when he tilts, so from
  /// underneath things are lit from above, not from under the floor.
  late final V3 sun = () {
    final c = math.cos(pitch - isoPitch), s = math.sin(pitch - isoPitch);
    return V3(light.x, light.y * c - light.z * s, light.y * s + light.z * c);
  }();
  late final V3 half = (sun + const V3(0, 0, 1)).unit;

  /// The light sits up and to the front-left of the viewer, so tops are light, left-facing sides mid,
  /// right-facing sides dark, in every view.
  static final light = const V3(-0.45, 0.82, 0.36).unit;
}

/// The reference look: warm engineering paper and dark ink outlines.
const paper = Color(0xFFF4EEDF), paperGrid = Color(0xFFE6DCC6), outlineInk = Color(0xFF16191D);

/// Lighter or darker version of a colour (HSL lightness), for the three tones and the edge.
// Remembered: every face asks for its tone every frame, and the same few (colour, band) pairs come back.
final _tones = <(int, int), Color>{};
Color tone(Color c, double delta) => _tones[(c.toARGB32(), (delta * 1000).round())] ??= () {
      final h = HSLColor.fromColor(c);
      return h.withLightness((h.lightness + delta).clamp(0.0, 0.93)).toColor(); // never burns out to paper white
    }();

/// How a surface answers the light. Read from its colour, so every part (and his own) gets the right one.
enum Finish { metal, paint, matte }

final _finishes = <int, Finish>{};
Finish finishOf(Color c) => _finishes[c.toARGB32()] ??= () {
      final h = HSLColor.fromColor(c);
      if (h.lightness < 0.33 && h.saturation < 0.2) return Finish.matte; // rubber, carbon, the inside of a duct
      if (h.saturation < 0.2) return c.r > c.b ? Finish.matte : Finish.metal; // warm grey is concrete, cool grey is steel
      if (h.hue > 23 && h.hue < 47 && h.saturation < 0.66) return Finish.metal; // copper, brass
      return Finish.paint;
    }();

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// What polished steel mirrors, by how far up the reflection looks: a lit floor, a dark horizon, a bright sky.
/// That dark-then-bright band along a pipe is what makes it read as metal.
double _room(double up) => 0.72 - 0.36 * _smooth(-0.5, -0.02, up) + 0.50 * _smooth(0.0, 0.42, up) + 0.16 * _smooth(0.5, 1.0, up);

/// The colour of a corner: base [c], normal [n] (part space), [ground] = 1 touching the floor .. 0 well above it.
int _lit(Color c, Finish finish, V3 n, Camera cam, double ground, double opacity) {
  final q = cam.toCam(n);
  final sun = math.max(0.0, q.dot(cam.sun));
  final sky = 0.5 + 0.5 * n.y;
  final fill = 0.20 * math.max(0.0, q.z) - 0.11 * q.x; // a soft light from beside the viewer, so shaded sides keep their colour
  final gleam = math.max(0.0, q.dot(cam.half));
  double lit, spec;
  switch (finish) {
    case Finish.metal:
      final up = 2 * q.z * n.y - cam.upView; // height of the mirrored view ray
      lit = 0.24 + 0.08 * sky + 0.22 * sun + 0.50 * _room(up) + fill;
      spec = gleam < 0.8 ? 0 : 0.30 * math.pow(gleam, 36);
    case Finish.paint:
      lit = 0.46 + 0.14 * sky + 0.42 * sun + fill;
      spec = (gleam < 0.8 ? 0 : 0.34 * math.pow(gleam, 48)) + 0.05 * math.pow(1 - q.z.clamp(0.0, 1.0), 3);
    case Finish.matte:
      lit = 0.50 + 0.16 * sky + 0.30 * sun + fill;
      spec = 0.03 * math.pow(gleam, 8);
  }
  lit *= 1 - 0.22 * ground * (1 - math.max(0.0, n.y)); // the floor takes light away close to it
  int ch(double v, double tint) => ((v * lit * tint + spec) * 255).round().clamp(0, 255);
  // Cool light from above, a little warmth back from the floor.
  return (opacity * 255).round() << 24 | ch(c.r, 1.02 - 0.03 * sky) << 16 | ch(c.g, 1) << 8 | ch(c.b, 0.98 + 0.05 * sky);
}

/// A piece of a face in the drawing order. [edges]: which sides are the face's own (not a cut).
class _Poly {
  _Poly(this.f, this.p, this.n, this.edges, this.plane);
  final Face f;
  final V3 plane; // the face's true plane, from its corners (a hand-set normal may only be near it)
  final List<V3> p, n;
  final List<bool> edges;

  /// The part of a line drawn on the face that lies on this piece.
  (V3, V3)? clip(V3 a, V3 b) {
    if (identical(p, f.pts)) return (a, b);
    final mid = p.reduce((x, y) => x + y) * (1 / p.length);
    var t0 = 0.0, t1 = 1.0;
    for (var i = 0; i < p.length; i++) {
      var m = f.normal.cross(p[(i + 1) % p.length] - p[i]);
      if (m.dot(mid - p[i]) < 0) m = m * -1;
      final da = m.dot(a - p[i]), db = m.dot(b - p[i]);
      if (da < 0 && db < 0) return null;
      if (da < 0) t0 = math.max(t0, da / (da - db));
      if (db < 0) t1 = math.min(t1, da / (da - db));
    }
    return t0 < t1 ? (a + (b - a) * t0, a + (b - a) * t1) : null;
  }
}

/// A BSP tree over a part's faces: from any viewpoint, walking it gives an exact far-to-near order. Sorting faces
/// by their centres gets long or crossing ones wrong (a motor fin in front of the motor it goes round).
class _Bsp {
  _Bsp(this.normal, this.on, this.back, this.front, {this.sort = false});
  final V3 normal;
  final List<_Poly> on;
  final _Bsp? back, front;
  final bool sort; // over budget: this leaf falls back to sorting by depth

  static _Bsp? build(List<Face> faces) {
    var budget = faces.length * 5 + 600; // pieces we accept before giving up on exactness
    _Bsp? go(List<_Poly> ps) {
      if (ps.isEmpty) return null;
      if (budget < 0) return _Bsp(V3.zero, ps, null, null, sort: true);
      const eps = 2e-3;
      // The cheapest of a few candidate planes: fewest cuts, then the best balance.
      var best = 0, bestScore = double.infinity;
      final tries = math.min(ps.length, 9);
      for (var t = 0; t < tries; t++) {
        final k = t * ps.length ~/ tries, n = ps[k].plane, w = n.dot(ps[k].p[0]);
        var cuts = 0, side = 0;
        for (final q in ps) {
          var lo = double.infinity, hi = double.negativeInfinity;
          for (final v in q.p) {
            final d = n.dot(v) - w;
            if (d < lo) lo = d;
            if (d > hi) hi = d;
          }
          if (lo < -eps && hi > eps) {
            cuts++;
          } else {
            side += hi > eps ? 1 : (lo < -eps ? -1 : 0);
          }
        }
        final score = cuts * 8.0 + side.abs();
        if (score < bestScore) {
          bestScore = score;
          best = k;
        }
      }
      final n = ps[best].plane, w = n.dot(ps[best].p[0]);
      final on = <_Poly>[], back = <_Poly>[], front = <_Poly>[];
      for (final (i, q) in ps.indexed) {
        final d = [for (final v in q.p) n.dot(v) - w];
        final hi = d.reduce(math.max), lo = d.reduce(math.min);
        if (i == best || (hi <= eps && lo >= -eps)) {
          on.add(q);
        } else if (lo >= -eps) {
          front.add(q);
        } else if (hi <= eps) {
          back.add(q);
        } else {
          budget--;
          for (final (keep, into) in [(1, front), (-1, back)]) {
            final p = <V3>[], nn = <V3>[], e = <bool>[];
            for (var i = 0; i < q.p.length; i++) {
              final j = (i + 1) % q.p.length, a = d[i] * keep, b = d[j] * keep;
              if (a >= 0) {
                p.add(q.p[i]);
                nn.add(q.n[i]);
                e.add(q.edges[i]);
              }
              if ((a > 0 && b < 0) || (a < 0 && b > 0)) {
                final t = a / (a - b);
                p.add(q.p[i] + (q.p[j] - q.p[i]) * t);
                nn.add((q.n[i] + (q.n[j] - q.n[i]) * t).unit);
                e.add(a < 0 && q.edges[i]); // leaving: the next side is the cut itself
              }
            }
            if (p.length > 2) into.add(_Poly(q.f, p, nn, e, q.plane));
          }
        }
      }
      return _Bsp(n, on, go(back), go(front));
    }

    return go([for (final f in faces) _Poly(f, f.pts, f.normals ?? List.filled(f.pts.length, f.normal), List.filled(f.pts.length, f.edge), _planeOf(f))]);
  }

  double sum(double Function(_Poly) of, {double rough = 0}) =>
      on.fold(sort ? rough : 0.0, (s, q) => s + of(q)) + (back?.sum(of, rough: rough) ?? 0) + (front?.sum(of, rough: rough) ?? 0);

  static V3 _planeOf(Face f) {
    var n = V3.zero;
    for (var i = 0; i < f.pts.length; i++) {
      n = n + f.pts[i].cross(f.pts[(i + 1) % f.pts.length]);
    }
    return n.length < 1e-9 ? f.normal : n.unit;
  }

  void walk(Camera cam, void Function(_Poly) draw) {
    if (sort) {
      double depth(_Poly q) => q.p.fold(0.0, (s, v) => s + cam.depth(v)) / q.p.length;
      final d = [for (final q in on) (depth(q), q)]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (_, q) in d) {
        draw(q);
      }
      return;
    }
    final facing = cam.toCam(normal).z > 0;
    (facing ? back : front)?.walk(cam, draw);
    on.forEach(draw);
    (facing ? front : back)?.walk(cam, draw);
  }
}

/// Far-to-near order for whole parts, from their [boxes] (world, cm). Two parts apart along an axis, or joined
/// ([joints]: (i, j) → the direction from i to j), have a plane between them, and the one behind it goes first.
List<int> drawOrder(List<(V3, V3)> boxes, Camera cam, {Map<(int, int), V3> joints = const {}}) {
  final n = boxes.length;
  final ax = cam.depth(const V3(1, 0, 0)), ay = cam.depth(const V3(0, 1, 0)), az = cam.depth(const V3(0, 0, 1));
  final mid = [for (final (lo, hi) in boxes) cam.depth((lo + hi) * 0.5)];
  final screen = [
    for (final (lo, hi) in boxes)
      () {
        var r = Rect.fromPoints(cam.project(lo), cam.project(hi));
        for (final p in [V3(lo.x, lo.y, hi.z), V3(lo.x, hi.y, lo.z), V3(hi.x, lo.y, lo.z), V3(lo.x, hi.y, hi.z), V3(hi.x, lo.y, hi.z), V3(hi.x, hi.y, lo.z)]) {
          final o = cam.project(p);
          r = r.expandToInclude(Rect.fromPoints(o, o));
        }
        return r;
      }()
  ];
  // < 0: i goes first. 0: they never cover each other.
  double cmp(int i, int j) {
    if (!screen[i].overlaps(screen[j])) return 0;
    final via = joints[(i, j)] ?? (joints[(j, i)] == null ? null : joints[(j, i)]! * -1);
    if (via != null && cam.depth(via).abs() > 1e-6) return -cam.depth(via);
    final (al, ah) = boxes[i];
    final (bl, bh) = boxes[j];
    const e = 0.3;
    for (final (lo1, hi1, lo2, hi2, k) in [(al.x, ah.x, bl.x, bh.x, ax), (al.y, ah.y, bl.y, bh.y, ay), (al.z, ah.z, bl.z, bh.z, az)]) {
      if (k.abs() < 1e-6) continue;
      if (hi1 <= lo2 + e) return -k;
      if (hi2 <= lo1 + e) return k;
    }
    return mid[i] - mid[j];
  }

  final before = List.generate(n, (_) => <int>[]), waits = List.filled(n, 0);
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final c = cmp(i, j);
      if (c == 0) continue;
      final (a, b) = c < 0 ? (i, j) : (j, i);
      before[a].add(b);
      waits[b]++;
    }
  }
  final left = {for (var i = 0; i < n; i++) i}, out = <int>[];
  while (left.isNotEmpty) {
    final free = left.where((i) => waits[i] == 0);
    final k = (free.isEmpty ? left : free).reduce((a, b) => mid[a] <= mid[b] ? a : b); // a ring of overlaps: farthest first
    left.remove(k);
    out.add(k);
    for (final b in before[k]) {
      waits[b]--;
    }
  }
  return out;
}

/// A part, ready to draw: its faces, and (optionally) a shadow footprint on the floor.
class Mesh {
  Mesh(this.faces, {Skin? skin}) : _skin = skin;
  final List<Face> faces;
  final Skin? _skin;
  late final Skin skin = _skin ?? (grainy(faces) ? Skin.concrete : Skin.clean); // the texture over its colours

  late final (V3, V3) bounds = _bounds(); // faces never change after building: work it out once
  (V3, V3) _bounds() {
    var lo = const V3(double.infinity, double.infinity, double.infinity), hi = const V3(-double.infinity, -double.infinity, -double.infinity);
    for (final f in faces) {
      for (final p in f.pts) {
        lo = V3(math.min(lo.x, p.x), math.min(lo.y, p.y), math.min(lo.z, p.z));
        hi = V3(math.max(hi.x, p.x), math.max(hi.y, p.y), math.max(hi.z, p.z));
      }
    }
    return (lo, hi);
  }

  /// Screen-space bounds in one view (cm, before scaling), to fit the part in a frame.
  Rect projectedBounds(Camera cam) {
    var r = Rect.zero;
    var first = true;
    for (final f in faces) {
      for (final p in f.pts) {
        final o = cam.project(p);
        r = first ? Rect.fromPoints(o, o) : r.expandToInclude(Rect.fromPoints(o, o));
        first = false;
      }
    }
    // Leave room for the floor shadow.
    final (lo, hi) = bounds;
    for (final p in [V3(lo.x, lo.y, lo.z), V3(hi.x, lo.y, lo.z), V3(lo.x, lo.y, hi.z), V3(hi.x, lo.y, hi.z)]) {
      final o = cam.project(p);
      r = r.expandToInclude(Rect.fromPoints(o, o));
    }
    return r;
  }

  // Recorded drawings by (yaw, pitch, scale, drop, night): dragging or panning a part only moves it.
  final _pics = <(double, double, double, double, bool), ui.Picture>{};

  /// Same as [paint], from a recording kept per view: replayed at [origin].
  /// Without its shadow: the stage lays all the shadows down first, or a near part's would fall on the ones behind.
  void paintCached(Canvas canvas, Camera cam, {required Offset origin, required double scale, double drop = 0}) {
    // Recorded at the nearest zoom step (x1.25 apart) and stretched the rest of the way: a pinch reuses a few
    // recordings instead of redrawing every part on every frame (that was the zoom lag on his phone).
    final step = math.pow(1.25, (math.log(scale) / math.log(1.25)).round()).toDouble();
    final key = (cam.yaw, cam.pitch, step, drop, darkMode);
    var pic = _pics[key];
    if (pic == null) {
      if (_pics.length > 12) {
        for (final p in _pics.values) {
          p.dispose();
        }
        _pics.clear();
      }
      final rec = ui.PictureRecorder();
      paint(Canvas(rec), cam, scale: step, drop: drop, shadow: false);
      pic = _pics[key] = rec.endRecording();
    }
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    if (scale != step) canvas.scale(scale / step);
    canvas.drawPicture(pic);
    canvas.restore();
  }

  late final _Bsp? _tree = _Bsp.build(faces);

  /// For the tests: the surface left after the ordering cut the faces up, and whether it stayed exact.
  double orderedArea(double Function(List<V3>) area) => _tree?.sum((q) => area(q.p)) ?? 0;
  bool get exact => (_tree?.sum((_) => 0, rough: 1) ?? 0) == 0;

  // Shadows by (light direction, drop), as small soft images lying on the floor.
  final _shadows = <(int, double), (ui.Image, Rect)>{};

  /// The part's own outline thrown on the floor by the light, plus a darker patch right under it. [drop]: how far
  /// below the part's lowest point the floor is (cm). Baked once and laid flat, so moving and zooming cost nothing.
  void paintShadow(Canvas canvas, Camera cam, {required Offset origin, required double scale, double drop = 0, double opacity = 1}) {
    final step = (cam.yaw / (math.pi / 12)).round(); // the light turns with the viewer, in 15° steps
    final floor = bounds.$1.y - drop;
    var baked = _shadows[(step, drop)];
    if (baked == null) {
      final yaw = step * math.pi / 12, c = math.cos(yaw), si = math.sin(yaw), cp = math.cos(Camera.isoPitch), sp = math.sin(Camera.isoPitch);
      const l = V3(-0.45, 0.82, 0.36);
      final u = -l.y * sp + l.z * cp, up = l.y * cp + l.z * sp;
      final sun = V3(l.x * c + u * si, up, -l.x * si + u * c);
      Path flat(double kx, double kz) {
        final path = Path();
        for (final f in faces) {
          final pts = [for (final p in f.pts) Offset(p.x - kx * (p.y - floor), p.z - kz * (p.y - floor))];
          var area = 0.0;
          for (var i = 0; i < pts.length; i++) {
            final a = pts[i], b = pts[(i + 1) % pts.length];
            area += a.dx * b.dy - a.dy * b.dx;
          }
          if (area.abs() < 1e-3) continue;
          path.addPolygon(area > 0 ? pts : pts.reversed.toList(), true); // all wound the same way: they add up, never cancel
        }
        return path;
      }

      final cast = flat(sun.x / sun.y, sun.z / sun.y), under = flat(0, 0);
      final (lo, hi) = bounds;
      final soft = 1.6 + math.min((hi - lo).length * 0.012, 7.0) + drop * 0.05;
      final r = cast.getBounds().expandToInclude(under.getBounds()).inflate(soft * 4);
      final k = math.min(2.5, 260 / r.longestSide);
      final rec = ui.PictureRecorder();
      final cv = Canvas(rec)..scale(k)..translate(-r.left, -r.top);
      final far = (1 - drop / 260).clamp(0.35, 1.0);
      cv.drawPath(cast, Paint()..color = Color.fromRGBO(0, 0, 0, 0.62 * far)..maskFilter = MaskFilter.blur(BlurStyle.normal, soft));
      cv.drawPath(under, Paint()..color = Color.fromRGBO(0, 0, 0, 0.60 * far)..maskFilter = MaskFilter.blur(BlurStyle.normal, soft * 1.5));
      final pic = rec.endRecording();
      if (_shadows.length > 14) {
        for (final (im, _) in _shadows.values) {
          im.dispose();
        }
        _shadows.clear();
      }
      baked = _shadows[(step, drop)] = (pic.toImageSync(math.max(1, (r.width * k).ceil()), math.max(1, (r.height * k).ceil())), Rect.fromLTWH(r.left, r.top, (r.width * k).ceil() / k, (r.height * k).ceil() / k));
      pic.dispose();
    }
    final o = origin + cam.project(V3(0, floor, 0)) * scale, x = cam.project(const V3(1, 0, 0)) * scale, z = cam.project(const V3(0, 0, 1)) * scale;
    canvas.save();
    canvas.transform(Float64List.fromList([x.dx, x.dy, 0, 0, z.dx, z.dy, 0, 0, 0, 0, 1, 0, o.dx, o.dy, 0, 1]));
    final (im, r) = baked;
    canvas.drawImageRect(im, Offset.zero & Size(im.width.toDouble(), im.height.toDouble()), r, Paint()..color = Color.fromRGBO(0, 0, 0, opacity)..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  static double get shadowOpacity => darkMode ? 0.95 : 0.52;

  /// Draws the part: its shadow, a fine dark outline, then every visible piece far to near in one batch, lit per
  /// corner, with a light catching the upper edges and a darker line on the others.
  void paint(Canvas canvas, Camera cam, {Offset origin = Offset.zero, double scale = 1, bool shadow = true, bool outline = true, double outlineWidth = 1.1, double drop = 0}) {
    Offset s(V3 p) => origin + cam.project(p) * scale;
    if (shadow) paintShadow(canvas, cam, origin: origin, scale: scale, drop: drop, opacity: shadowOpacity);

    bool seen(Face f) => f.twoSided || cam.toCam(f.normal).z > 1e-6;

    // Stroked once as a whole; the fills hide its inner half, so only the silhouette keeps a line. It also
    // softens the batch's hard pixel edges.
    if (outline) {
      final all = Path();
      for (final f in faces) {
        if (f.opacity >= 1 && seen(f)) all.addPolygon([for (final p in f.pts) s(p)], true);
      }
      canvas.drawPath(all, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = outlineWidth * 2
        ..strokeJoin = StrokeJoin.round
        ..color = outlineInk.withValues(alpha: 0.85));
    }

    final low = bounds.$1.y - drop;
    final xy = <double>[], uv = <double>[], rgb = <int>[];
    var ink = Offset.zero; // where lines take their texture from
    void tri(Offset a, int ca, Offset b, int cb, Offset c, int cc, [Offset? ua, Offset? ub, Offset? uc]) {
      xy..add(a.dx)..add(a.dy)..add(b.dx)..add(b.dy)..add(c.dx)..add(c.dy);
      rgb..add(ca)..add(cb)..add(cc);
      for (final u in [ua ?? ink, ub ?? ink, uc ?? ink]) {
        uv..add(u.dx)..add(u.dy);
      }
    }

    // A line as a ribbon that fades to nothing on both sides: smooth, and it stays in the one batch.
    void line(Offset a, Offset b, double w, int c) {
      final d = b - a, l = d.distance;
      if (l < 0.3) return;
      final n = Offset(-d.dy, d.dx) * (w / l), clear = c & 0x00FFFFFF;
      for (final m in [n, -n]) {
        tri(a, c, b, c, b + m, clear);
        tri(a, c, b + m, clear, a + m, clear);
      }
    }

    _tree?.walk(cam, (q) {
      final f = q.f;
      if (!seen(f)) return;
      final away = f.twoSided && cam.toCam(f.normal).z < 0;
      final finish = finishOf(f.color);
      final pts = [for (final p in q.p) s(p)], tex = [for (final p in q.p) skinUv(p, f.normal, skin)];
      ink = tex[0];
      final cols = [for (var i = 0; i < pts.length; i++) _lit(f.color, finish, away ? q.n[i] * -1 : q.n[i], cam, q.p[i].y - low > 80 ? 0 : math.exp((low - q.p[i].y) / 16), f.opacity)];
      // Grown by a third of a pixel, so no pinholes show where a cut meets a neighbour's side.
      var area = 0.0;
      final out = <Offset>[];
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], d = pts[(i + 1) % pts.length] - a, l = d.distance;
        area += a.dx * d.dy - a.dy * d.dx;
        out.add(l < 1e-6 ? Offset.zero : Offset(d.dy, -d.dx) / l);
      }
      final grow = area > 0 ? 0.35 : -0.35, own = [...pts];
      for (var i = 0; i < pts.length; i++) {
        pts[i] += (out[i] + out[(i + pts.length - 1) % pts.length]) * grow;
      }
      for (var i = 1; i + 1 < pts.length; i++) {
        tri(pts[0], cols[0], pts[i], cols[i], pts[i + 1], cols[i + 1], tex[0], tex[i], tex[i + 1]);
      }
      final flat = cols[0];
      int shift(double k, double alpha) {
        int ch(int at) => (((flat >> at) & 255) * k + (k > 1 ? 16 : 0)).round().clamp(0, 255);
        return (alpha * 255).round() << 24 | ch(16) << 16 | ch(8) << 8 | ch(0);
      }

      if (f.edge) {
        final c = f.normal.y > 0.5 ? shift(1.08, f.opacity < 1 ? 0.4 : 0.8) : shift(0.72, f.opacity < 1 ? 0.35 : 0.65);
        for (var i = 0; i < pts.length; i++) {
          if (q.edges[i]) line(own[i], own[(i + 1) % own.length], 1.0, c);
        }
      }
      if (f.lines.isNotEmpty) {
        final c = shift(0.62, 0.9), w = (1.4 * scale * 10).clamp(0.6, 1.6);
        for (final (a, b) in f.lines) {
          final cut = q.clip(a, b);
          if (cut != null) line(s(cut.$1), s(cut.$2), w, c);
        }
      }
    });
    if (xy.isEmpty) return;
    final v = ui.Vertices.raw(VertexMode.triangles, Float32List.fromList(xy), textureCoordinates: Float32List.fromList(uv), colors: Int32List.fromList(rgb));
    canvas.drawVertices(v, BlendMode.modulate, Paint()..shader = skinShader(skin));
    v.dispose();
  }
}

/// Round things are built from at least this many facets (few enough sides is a real hexagon: a bolt, a nut).
int fineSides(int sides, [double r = 0]) => sides < 10 ? sides : math.max(sides, r > 25 ? 44 : 28);

// ---------- primitives (all sizes in cm) ----------

/// An axis-aligned box from its centre and full size.
List<Face> box(V3 c, V3 size, Color color, {bool edge = true, double opacity = 1, List<(V3, V3)> topLines = const []}) {
  final hx = size.x / 2, hy = size.y / 2, hz = size.z / 2;
  V3 p(double sx, double sy, double sz) => V3(c.x + sx * hx, c.y + sy * hy, c.z + sz * hz);
  final f = <Face>[
    Face([p(-1, 1, -1), p(-1, 1, 1), p(1, 1, 1), p(1, 1, -1)], color, normal: const V3(0, 1, 0), edge: edge, opacity: opacity, lines: topLines), // top
    Face([p(-1, -1, -1), p(1, -1, -1), p(1, -1, 1), p(-1, -1, 1)], color, normal: const V3(0, -1, 0), edge: edge, opacity: opacity), // bottom
    Face([p(-1, -1, 1), p(1, -1, 1), p(1, 1, 1), p(-1, 1, 1)], color, normal: const V3(0, 0, 1), edge: edge, opacity: opacity), // front
    Face([p(1, -1, -1), p(-1, -1, -1), p(-1, 1, -1), p(1, 1, -1)], color, normal: const V3(0, 0, -1), edge: edge, opacity: opacity), // back
    Face([p(1, -1, 1), p(1, -1, -1), p(1, 1, -1), p(1, 1, 1)], color, normal: const V3(1, 0, 0), edge: edge, opacity: opacity), // right
    Face([p(-1, -1, -1), p(-1, -1, 1), p(-1, 1, 1), p(-1, 1, -1)], color, normal: const V3(-1, 0, 0), edge: edge, opacity: opacity), // left
  ];
  return f;
}

/// Two unit vectors at right angles to [axis], for building round things around it.
(V3, V3) _basis(V3 axis) {
  final a = axis.unit;
  final helper = a.y.abs() < 0.9 ? const V3(0, 1, 0) : const V3(1, 0, 0);
  final u = a.cross(helper).unit;
  return (u, a.cross(u).unit);
}

/// A cylinder (pipe, rod, disc) from end [a] to end [b].
List<Face> cylinder(V3 a, V3 b, double r, Color color, {int sides = 14, bool caps = true, Color? capColor}) {
  final axis = b - a;
  final (u, v) = _basis(axis);
  final n = fineSides(sides, r), round = n >= 10;
  final out = [for (var i = 0; i <= n; i++) u * math.cos(2 * math.pi * i / n) + v * math.sin(2 * math.pi * i / n)];
  return [
    for (var i = 0; i < n; i++)
      Face([a + out[i] * r, a + out[i + 1] * r, b + out[i + 1] * r, b + out[i] * r], color,
          normal: (out[i] + out[i + 1]).unit, normals: round ? [out[i], out[i + 1], out[i + 1], out[i]] : null, edge: false),
    if (caps) ...[disc(a, axis * -1, r, capColor ?? color, sides: sides), disc(b, axis, r, capColor ?? color, sides: sides)],
  ];
}

/// A turned shape (cone, dome, dished head): [profile] is (distance along [axis], radius), lit as one smooth curve.
List<Face> lathe(V3 from, V3 axis, List<(double, double)> profile, Color color, {int sides = 28}) {
  final w = axis.unit;
  final (u, v) = _basis(w);
  final out = [for (var i = 0; i <= sides; i++) u * math.cos(2 * math.pi * i / sides) + v * math.sin(2 * math.pi * i / sides)];
  V3 slope(int k, int i) => (out[i] * (profile[k + 1].$1 - profile[k].$1) - w * (profile[k + 1].$2 - profile[k].$2)).unit;
  V3 n(int k, int i) => k == 0 ? slope(0, i) : k == profile.length - 1 ? slope(k - 1, i) : (slope(k - 1, i) + slope(k, i)).unit;
  V3 at(int k, int i) => from + w * profile[k].$1 + out[i] * profile[k].$2;
  return [
    for (var k = 0; k + 1 < profile.length; k++)
      for (var i = 0; i < sides; i++)
        () {
          final tip = profile[k + 1].$2 == 0; // closes to a point
          return Face([at(k, i), at(k, i + 1), at(k + 1, i + 1), if (!tip) at(k + 1, i)], color,
              normal: (slope(k, i) + slope(k, i + 1)).unit, normals: [n(k, i), n(k, i + 1), n(k + 1, i + 1), if (!tip) n(k + 1, i)], edge: false);
        }(),
  ];
}

/// A dished end on radius [r], [h] deep.
List<Face> dome(V3 from, V3 axis, double r, double h, Color color, {int sides = 28}) =>
    lathe(from, axis, [for (var k = 0; k <= 6; k++) (h * math.sin(k * math.pi / 12), k == 6 ? 0.0 : r * math.cos(k * math.pi / 12))], color, sides: sides);

/// A flat round end at [c] facing [dir].
Face disc(V3 c, V3 dir, double r, Color color, {int sides = 14}) {
  final (u, v) = _basis(dir);
  final n = fineSides(sides, r);
  return Face([for (var i = 0; i < n; i++) c + u * (r * math.cos(2 * math.pi * i / n)) + v * (r * math.sin(2 * math.pi * i / n))], color, normal: dir.unit);
}

/// A tube ring (handwheel, hook eye): a full torus of centre radius [big] and tube radius [small], in the
/// plane at right angles to [axis].
List<Face> ring(V3 c, V3 axis, double big, double small, Color color, {int segs = 16, int sides = 6, double from = 0, double to = 2 * math.pi}) {
  final (u, v) = _basis(axis);
  return _torus(c, u, v, axis.unit, big, small, color, from, to, segs * 3 ~/ 2, math.max(sides, 9));
}

/// A bent pipe: a quarter (or any part) of a torus whose centre line runs from [from] to [to] radians
/// around [centre], in the plane spanned by [u] (angle 0) and [v] (angle 90°).
List<Face> bend(V3 centre, V3 u, V3 v, double big, double r, Color color, {double from = 0, double to = math.pi / 2, int segs = 8, int sides = 14}) =>
    _torus(centre, u, v, u.cross(v).unit, big, r, color, from, to, segs * 3 ~/ 2, fineSides(sides, r));

List<Face> _torus(V3 c, V3 u, V3 v, V3 w, double big, double r, Color color, double from, double to, int segs, int sides) {
  V3 normal(double t, double s) => (u * math.cos(t) + v * math.sin(t)) * math.cos(s) + w * math.sin(s);
  V3 at(double t, double s) => c + (u * math.cos(t) + v * math.sin(t)) * big + normal(t, s) * r;
  return [
    for (var i = 0; i < segs; i++)
      for (var j = 0; j < sides; j++)
        () {
          final t0 = from + (to - from) * i / segs, t1 = from + (to - from) * (i + 1) / segs;
          final s0 = 2 * math.pi * j / sides, s1 = 2 * math.pi * (j + 1) / sides;
          return Face([at(t0, s0), at(t1, s0), at(t1, s1), at(t0, s1)], color,
              normal: normal((t0 + t1) / 2, (s0 + s1) / 2).unit, normals: [normal(t0, s0), normal(t1, s0), normal(t1, s1), normal(t0, s1)], edge: false);
        }(),
  ];
}

/// A square-section bend (duct elbow): side [w] (cm), centre radius [big], same plane rules as [bend].
List<Face> squareBend(V3 centre, V3 u, V3 v, double big, double w, Color color, {double from = 0, double to = math.pi / 2, int segs = 6}) {
  final n = u.cross(v).unit;
  final h = w / 2;
  V3 at(double t, double dr, double dn) => centre + (u * math.cos(t) + v * math.sin(t)) * (big + dr) + n * dn;
  final faces = <Face>[];
  for (var i = 0; i < segs; i++) {
    final t0 = from + (to - from) * i / segs, t1 = from + (to - from) * (i + 1) / segs, tm = (t0 + t1) / 2;
    final radial = (u * math.cos(tm) + v * math.sin(tm)).unit;
    faces
      ..add(Face([at(t0, h, -h), at(t1, h, -h), at(t1, h, h), at(t0, h, h)], color, normal: radial, edge: false)) // outer
      ..add(Face([at(t0, -h, h), at(t1, -h, h), at(t1, -h, -h), at(t0, -h, -h)], color, normal: radial * -1, edge: false)) // inner
      ..add(Face([at(t0, -h, h), at(t0, h, h), at(t1, h, h), at(t1, -h, h)], color, normal: n, edge: false)) // one side
      ..add(Face([at(t1, -h, -h), at(t1, h, -h), at(t0, h, -h), at(t0, -h, -h)], color, normal: n * -1, edge: false)); // other side
  }
  return faces;
}

/// A flat quad (a dark duct opening, a door outline plate), two-sided.
Face quad(List<V3> pts, Color color, {double opacity = 1, bool edge = true, List<(V3, V3)> lines = const []}) =>
    Face(pts, color, opacity: opacity, edge: edge, twoSided: true, lines: lines);

/// Renders a mesh to an image (transparent background), e.g. for thumbnails and the photo later.
Future<ui.Image> renderMesh(Mesh m, IsoView view, {double pxPerCm = 2, double pad = 12}) {
  final cam = Camera(view);
  final b = m.projectedBounds(cam);
  final w = (b.width * pxPerCm + pad * 2).ceil(), h = (b.height * pxPerCm + pad * 2).ceil();
  final rec = ui.PictureRecorder();
  m.paint(Canvas(rec), cam, origin: Offset(pad - b.left * pxPerCm, pad - b.top * pxPerCm), scale: pxPerCm);
  return rec.endRecording().toImage(w, h);
}

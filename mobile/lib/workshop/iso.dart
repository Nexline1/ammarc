// A tiny 3D pipeline on Flutter Canvas, no packages: parts are lists of flat faces in centimetres, turned to
// one of five views, projected isometrically, sorted back to front (per part, then per face) and shaded from
// one light. The same geometry later drives snapping, turning, the exploded view and the PNG for the photo.
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../brand.dart' show darkMode;
import 'package:flutter/painting.dart';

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

  @override
  String toString() => '(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}, ${z.toStringAsFixed(1)})';
}

/// One flat polygon of a part.
class Face {
  Face(this.pts, this.color, {V3? normal, this.opacity = 1, this.edge = true, this.twoSided = false, this.lines = const []})
      : normal = normal ?? (pts[1] - pts[0]).cross(pts[2] - pts[0]).unit;
  final List<V3> pts;
  final Color color;
  final V3 normal; // points out of the solid
  final double opacity;
  final bool edge; // draw the darker 1 px edge (off for the facets of round things, so they don't look wired)
  final bool twoSided; // thin plates: never culled
  final List<(V3, V3)> lines; // details drawn on the face (grating bars, door outline), in a darker tone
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
    final u = (y * cp - cy) / sp; // = x·s + z·c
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

/// Brightness bands: flat faces land on top/front/side tones; round faces get a few clean bands, not gradients.
double shadeOf(V3 camNormal) {
  final d = camNormal.dot(Camera.light); // −1..1
  final t = ((d + 1) / 2).clamp(0.0, 1.0); // 0 dark .. 1 light
  // Smooth light from dark to lit, plus a tight specular kick near the light, so round steel reads as metal.
  // Rounded to 0.01 so [tone] can remember every colour it makes.
  final spec = t > 0.86 ? (t - 0.86) / 0.14 * 0.12 : 0.0;
  return ((-0.24 + t * 0.39 + spec) * 100).round() / 100;
}

/// A part, ready to draw: its faces, and (optionally) a shadow footprint on the floor.
class Mesh {
  Mesh(this.faces);
  final List<Face> faces;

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

  /// Draws the part: contact shadow, then visible faces back to front, each in its band of its material,
  /// with a seam stroke (so neighbouring facets never show hairline cracks) and the darker edge.
  // Recorded drawings by (yaw, pitch, scale, drop, night): dragging or panning a part only moves it.
  final _pics = <(double, double, double, double, bool), ui.Picture>{};

  /// Same as [paint], from a recording kept per view: replayed at [origin].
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
      paint(Canvas(rec), cam, scale: step, drop: drop);
      pic = _pics[key] = rec.endRecording();
    }
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    if (scale != step) canvas.scale(scale / step);
    canvas.drawPicture(pic);
    canvas.restore();
  }

  /// [drop]: how far below the part's lowest point the floor is (cm), so a raised part shadows the floor.
  void paint(Canvas canvas, Camera cam, {Offset origin = Offset.zero, double scale = 1, bool shadow = true, bool outline = true, double outlineWidth = 2, double drop = 0}) {
    Offset s(V3 p) => origin + cam.project(p) * scale;

    if (shadow) {
      final (lo, hi) = bounds;
      final y = lo.y - drop;
      final lift = (drop / 120).clamp(0.0, 1.0); // higher up: a wider, fainter shadow
      final pad = math.max(hi.x - lo.x, hi.z - lo.z) * (0.06 + 0.2 * lift);
      final foot = [V3(lo.x - pad, y, lo.z - pad), V3(hi.x + pad, y, lo.z - pad), V3(hi.x + pad, y, hi.z + pad), V3(lo.x - pad, y, hi.z + pad)];
      final footPath = Path()..addPolygon([for (final p in foot) s(p)], true);
      // Two layers, like a real object on a floor: a soft ambient shadow in the part's own shape (three
      // widening outlines, faint each: a big blur is slow on phones) and a tight contact shadow that
      // fades as the part rises.
      final ambient = Color(darkMode ? 0x59000000 : 0x243A2A14); // neutral at night: a warm shadow glows on dark paper
      final soft = Paint()..color = ambient.withValues(alpha: ambient.a * 0.2);
      final spread = 1 + math.min(math.max(hi.x - lo.x, hi.z - lo.z) * 0.012, 3.0);
      for (var k = 7; k >= 1; k--) {
        final e = pad + spread * k;
        canvas.drawPath(Path()..addPolygon([for (final p in [V3(lo.x - e, y, lo.z - e), V3(hi.x + e, y, lo.z - e), V3(hi.x + e, y, hi.z + e), V3(lo.x - e, y, hi.z + e)]) s(p)], true), soft);
      }
      if (lift < 1) {
        canvas.drawPath(footPath, Paint()
          ..color = Color(darkMode ? 0x66000000 : 0x263A2A14).withValues(alpha: (darkMode ? 0.4 : 0.15) * (1 - lift))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
      }
    }

    final visible = <(double, Face, V3)>[];
    for (final f in faces) {
      final n = cam.toCam(f.normal);
      if (!f.twoSided && n.z < -1e-6) continue; // facing away
      var d = 0.0;
      for (final p in f.pts) {
        d += cam.depth(p);
      }
      visible.add((d / f.pts.length, f, n.z < 0 ? n * -1 : n));
    }
    visible.sort((a, b) => a.$1.compareTo(b.$1)); // far first

    // Bold outline (the reference look): every visible face stroked thick in ink first; the fills drawn
    // over it hide the inner half, so only the part's outer silhouette keeps a ~2 px line.
    if (outline) {
      final ol = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = outlineWidth * 2
        ..strokeJoin = StrokeJoin.round
        ..color = outlineInk;
      for (final (_, f, _) in visible) {
        if (f.opacity < 1) continue;
        canvas.drawPath(Path()..addPolygon([for (final p in f.pts) s(p)], true), ol);
      }
    }

    final fill = Paint()..isAntiAlias = true;
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeJoin = StrokeJoin.round;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..strokeJoin = StrokeJoin.round;
    for (final (_, f, n) in visible) {
      final c = tone(f.color, shadeOf(n));
      final path = Path()..addPolygon([for (final p in f.pts) s(p)], true);
      canvas.drawPath(path, fill..color = c.withValues(alpha: f.opacity));
      if (f.opacity >= 1) canvas.drawPath(path, seam..color = c);
      // Inner edges stay quiet (a shade darker than the face), so parts read as solid objects, not line drawings.
      if (f.edge) canvas.drawPath(path, edge..color = tone(c, -0.12).withValues(alpha: f.opacity < 1 ? 0.4 : 0.85));
      if (f.lines.isNotEmpty) {
        final lp = Paint()
          ..color = tone(f.color, shadeOf(n) - 0.18)
          ..strokeWidth = math.max(0.6, 1.4 * scale * 10).clamp(0.6, 1.6)
          ..strokeCap = StrokeCap.round;
        for (final (a, b) in f.lines) {
          canvas.drawLine(s(a), s(b), lp);
        }
      }
    }
  }
}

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
  V3 rim(V3 c, int i) {
    final t = 2 * math.pi * i / sides;
    return c + u * (r * math.cos(t)) + v * (r * math.sin(t));
  }

  final faces = <Face>[];
  for (var i = 0; i < sides; i++) {
    final n = (u * math.cos(2 * math.pi * (i + 0.5) / sides) + v * math.sin(2 * math.pi * (i + 0.5) / sides)).unit;
    faces.add(Face([rim(a, i), rim(a, i + 1), rim(b, i + 1), rim(b, i)], color, normal: n, edge: false));
  }
  if (caps) {
    final dir = axis.unit;
    faces.add(Face([for (var i = sides; i > 0; i--) rim(a, i)], capColor ?? color, normal: dir * -1));
    faces.add(Face([for (var i = 0; i < sides; i++) rim(b, i)], capColor ?? color, normal: dir));
  }
  return faces;
}

/// A tube ring (handwheel, hook eye): a full torus of centre radius [big] and tube radius [small], in the
/// plane at right angles to [axis].
List<Face> ring(V3 c, V3 axis, double big, double small, Color color, {int segs = 16, int sides = 6, double from = 0, double to = 2 * math.pi}) {
  final (u, v) = _basis(axis);
  final w = axis.unit;
  V3 at(double t, double s) {
    final radial = (u * math.cos(t) + v * math.sin(t));
    return c + radial * (big + small * math.cos(s)) + w * (small * math.sin(s));
  }

  final faces = <Face>[];
  for (var i = 0; i < segs; i++) {
    final t0 = from + (to - from) * i / segs, t1 = from + (to - from) * (i + 1) / segs;
    for (var j = 0; j < sides; j++) {
      final s0 = 2 * math.pi * j / sides, s1 = 2 * math.pi * (j + 1) / sides;
      final tm = (t0 + t1) / 2, sm = (s0 + s1) / 2;
      final n = ((u * math.cos(tm) + v * math.sin(tm)) * math.cos(sm) + w * math.sin(sm)).unit;
      faces.add(Face([at(t0, s0), at(t1, s0), at(t1, s1), at(t0, s1)], color, normal: n, edge: false));
    }
  }
  return faces;
}

/// A bent pipe: a quarter (or any part) of a torus whose centre line runs from [from] to [to] radians
/// around [centre], in the plane spanned by [u] (angle 0) and [v] (angle 90°).
List<Face> bend(V3 centre, V3 u, V3 v, double big, double r, Color color, {double from = 0, double to = math.pi / 2, int segs = 8, int sides = 14}) {
  final w = u.cross(v).unit;
  V3 at(double t, double s) {
    final radial = u * math.cos(t) + v * math.sin(t);
    return centre + radial * (big + r * math.cos(s)) + w * (r * math.sin(s));
  }

  final faces = <Face>[];
  for (var i = 0; i < segs; i++) {
    final t0 = from + (to - from) * i / segs, t1 = from + (to - from) * (i + 1) / segs;
    for (var j = 0; j < sides; j++) {
      final s0 = 2 * math.pi * j / sides, s1 = 2 * math.pi * (j + 1) / sides;
      final tm = (t0 + t1) / 2, sm = (s0 + s1) / 2;
      final n = ((u * math.cos(tm) + v * math.sin(tm)) * math.cos(sm) + w * math.sin(sm)).unit;
      faces.add(Face([at(t0, s0), at(t1, s0), at(t1, s1), at(t0, s1)], color, normal: n, edge: false));
    }
  }
  return faces;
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

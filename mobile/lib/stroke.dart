// A finger's path as a clean line: smoothed while it is drawn, and, when he holds still at the end, tidied into the
// shape he meant (a straight line, circle, box or corners), like a phone's notes app.
import 'dart:math' as math;
import 'dart:ui';

/// The pencil's colours, and its widths as a share of the picture's short side. No red: red marks point at things.
const inks = <(String, Color)>[
  ('black', Color(0xFF16191D)),
  ('grey', Color(0xFF8A9099)),
  ('blue', Color(0xFF2F6FED)),
  ('green', Color(0xFF2E9E5B)),
  ('orange', Color(0xFFE8743A)),
  ('white', Color(0xFFFFFFFF)),
];
const inkShare = [0.004, 0.008, 0.018];

/// A smooth curve through the middle of every pair of points: no corners between touches.
Path strokePath(List<Offset> p) {
  final path = Path()..moveTo(p[0].dx, p[0].dy);
  if (p.length == 1) return path..lineTo(p[0].dx + 0.1, p[0].dy);
  for (var i = 1; i < p.length - 1; i++) {
    final m = (p[i] + p[i + 1]) / 2;
    path.quadraticBezierTo(p[i].dx, p[i].dy, m.dx, m.dy);
  }
  return path..lineTo(p.last.dx, p.last.dy);
}

/// Takes the shake out of a finished line. The ends stay where he put them.
List<Offset> steady(List<Offset> p) {
  for (var pass = 0; pass < 2 && p.length > 2; pass++) {
    p = [p.first, for (var i = 1; i < p.length - 1; i++) (p[i - 1] + p[i] * 2 + p[i + 1]) / 4, p.last];
  }
  return p;
}

double pathLength(List<Offset> p) {
  var l = 0.0;
  for (var i = 1; i < p.length; i++) {
    l += (p[i] - p[i - 1]).distance;
  }
  return l;
}

/// The fewest points that keep the line within [eps] of what he drew (Ramer–Douglas–Peucker).
List<Offset> fewest(List<Offset> p, double eps) {
  if (p.length < 3) return p;
  final a = p.first, ab = p.last - a, len = ab.distance;
  var far = 0.0, at = 0;
  for (var i = 1; i < p.length - 1; i++) {
    final v = p[i] - a, d = len < 1e-6 ? v.distance : (v.dx * ab.dy - v.dy * ab.dx).abs() / len;
    if (d > far) (far, at) = (d, i);
  }
  if (far <= eps) return [p.first, p.last];
  return [...fewest(p.sublist(0, at + 1), eps)..removeLast(), ...fewest(p.sublist(at), eps)];
}

/// Corner points as a line dense enough that [strokePath] keeps the corners sharp.
List<Offset> _along(List<Offset> corners, double size) {
  final step = size / 60, out = <Offset>[corners.first];
  for (var i = 1; i < corners.length; i++) {
    final d = corners[i] - corners[i - 1], n = math.max(1, (d.distance / step).ceil());
    for (var k = 1; k <= n; k++) {
      out.add(corners[i - 1] + d * (k / n));
    }
  }
  return out;
}

/// The end of a nearly level or upright line, set exactly level or upright.
Offset straightEnd(Offset a, Offset b) {
  final d = b - a, lean = math.tan(5 * math.pi / 180);
  if (d.dy.abs() < d.dx.abs() * lean) return Offset(b.dx, a.dy);
  if (d.dx.abs() < d.dy.abs() * lean) return Offset(a.dx, b.dy);
  return b;
}

/// The shape he meant, or null when it is freehand. [line] is true for one straight line (it still follows his finger).
({List<Offset> pts, bool line})? tidy(List<Offset> p) {
  if (p.length < 5) return null;
  final len = pathLength(p), gap = (p.last - p.first).distance;
  if (len < 1e-3) return null;
  if (gap / len > 0.93) return (pts: [p.first, straightEnd(p.first, p.last)], line: true);
  var box = Rect.fromPoints(p.first, p.first);
  for (final q in p) {
    box = box.expandToInclude(Rect.fromPoints(q, q));
  }
  final size = box.size.longestSide;
  if (gap < len * 0.18) {
    var area = 0.0, off = 0.0;
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      area += a.dx * b.dy - b.dx * a.dy;
      final e = (a - box.center);
      off += (math.sqrt(math.pow(e.dx * 2 / box.width, 2) + math.pow(e.dy * 2 / box.height, 2)) - 1).abs();
    }
    final fill = area.abs() / 2 / (box.width * box.height);
    if (fill > 0.88) {
      return (pts: _along([box.topLeft, box.topRight, box.bottomRight, box.bottomLeft, box.topLeft], size), line: false);
    }
    if (off / p.length < 0.11) {
      // Nearly as wide as tall: he meant a circle.
      final round = box.size.shortestSide / size > 0.82, r = (box.width + box.height) / 4;
      final rx = round ? r : box.width / 2, ry = round ? r : box.height / 2;
      return (pts: [for (var i = 0; i <= 72; i++) box.center + Offset(rx * math.cos(i * math.pi / 36), ry * math.sin(i * math.pi / 36))], line: false);
    }
    // Start the search for corners at the point furthest from the middle, which is one of them.
    var at = 0;
    for (var i = 0; i < p.length; i++) {
      if ((p[i] - box.center).distance > (p[at] - box.center).distance) at = i;
    }
    final turned = [...p.sublist(at), ...p.sublist(0, at + 1)], c = fewest(turned, size * 0.07);
    return c.length >= 4 && c.length <= 7 ? (pts: _along(c, size), line: false) : null;
  }
  final c = fewest(p, size * 0.06);
  if (c.length > 5) return null;
  return (pts: _along([c.first, for (var i = 1; i < c.length; i++) c[i]], size), line: false);
}

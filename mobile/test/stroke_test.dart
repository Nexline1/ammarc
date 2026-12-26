// Hold still at the end of a line and it becomes the shape he meant; a freehand line is left alone.
import 'dart:math' as math;
import 'dart:ui';

import 'package:ammarc/stroke.dart';
import 'package:flutter_test/flutter_test.dart';

final _r = math.Random(4);
Offset _shaky(Offset p, [double by = 5]) => p + Offset(_r.nextDouble() - 0.5, _r.nextDouble() - 0.5) * by;
List<Offset> _walk(List<Offset> c, {int n = 25}) => [
      for (var i = 1; i < c.length; i++)
        for (var k = 0; k < n; k++) _shaky(Offset.lerp(c[i - 1], c[i], k / n)!),
      _shaky(c.last),
    ];

void main() {
  test('a shaky, nearly level line becomes one level line', () {
    final t = tidy(_walk(const [Offset(10, 100), Offset(400, 112)]))!;
    expect(t.line, isTrue);
    expect(t.pts, hasLength(2));
    expect(t.pts.first.dy, t.pts.last.dy);
  });

  test('a rough circle becomes a true circle, a flat one an oval', () {
    for (final (rx, ry) in [(100.0, 92.0), (160.0, 80.0)]) {
      final t = tidy([for (var i = 0; i < 60; i++) _shaky(Offset(300 + rx * math.cos(i * math.pi / 30), 300 + ry * math.sin(i * math.pi / 30)), 9)])!;
      final w = t.pts.map((p) => p.dx).reduce(math.max) - t.pts.map((p) => p.dx).reduce(math.min);
      final h = t.pts.map((p) => p.dy).reduce(math.max) - t.pts.map((p) => p.dy).reduce(math.min);
      expect(w / h, rx > 120 ? greaterThan(1.7) : closeTo(1, 0.02));
      expect((t.pts.first - t.pts.last).distance, lessThan(0.01), reason: 'closed');
    }
  });

  test('a rough box gets four square corners, a triangle three, and a bent pipe its two legs', () {
    final box = tidy(_walk(const [Offset(100, 100), Offset(300, 108), Offset(296, 220), Offset(98, 214), Offset(100, 104)]))!;
    expect(fewest(box.pts, 3), hasLength(5));
    expect(box.pts.map((p) => p.dx).toSet().contains(box.pts.first.dx), isTrue);
    expect(fewest(tidy(_walk(const [Offset(200, 100), Offset(320, 300), Offset(80, 300), Offset(200, 104)]))!.pts, 6), hasLength(4));
    expect(fewest(tidy(_walk(const [Offset(100, 100), Offset(100, 300), Offset(300, 300)]))!.pts, 6), hasLength(3));
  });

  test('a scribble stays as he drew it', () {
    expect(tidy([for (var i = 0; i < 200; i++) Offset(i * 2.0, 100 + 60 * math.sin(i / 6))]), isNull);
  });

  test('steadying keeps the ends and removes the shake', () {
    final p = _walk(const [Offset(0, 0), Offset(300, 0)], n: 60), s = steady(p);
    expect(s.first, p.first);
    expect(s.last, p.last);
    expect(pathLength(s), lessThan(pathLength(p)));
  });
}

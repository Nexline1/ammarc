// Step 6: the assembly's words for the photo, and the perspective fit maths.
import 'dart:ui';

import 'package:ammarc/raster.dart';
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:flutter_test/flutter_test.dart';

Offset _apply(List<double> m, double u, double v) {
  final w = m[3] * u + m[7] * v + m[15];
  return Offset((m[0] * u + m[4] * v + m[12]) / w, (m[1] * u + m[5] * v + m[13]) / w);
}

void main() {
  test('Build 2 is described part by part, join by join, with its overall size', () {
    final a = Assembly();
    final p1 = a.add('pipe-straight', V3.zero), f1 = a.add('flange-pair', const V3(0, 0, 100));
    final valve = a.add('gate-valve', const V3(0, 0, 200));
    a.join(End(f1.uid, 'neck'), End(p1.uid, 'b'));
    a.join(End(valve.uid, 'a'), End(f1.uid, 'face'));
    final d = a.describe();
    expect(d, contains('straight pipe: DN100'));
    expect(d, contains('galvanised steel pipe'));
    expect(d, contains('flange set pipe end to straight pipe pipe end, welded'));
    expect(d, contains('gate valve flange face to flange set flange face, bolted'));
    expect(d, contains('Overall:'));
  });

  test('square-to-quad lands every corner where he dragged it', () {
    const q = [Offset(10, 20), Offset(110, 5), Offset(130, 90), Offset(0, 100)];
    final m = squareToQuad(q);
    for (final (i, (u, v)) in [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)].indexed) {
      final p = _apply(m, u, v);
      expect(p.dx, closeTo(q[i].dx, 1e-6));
      expect(p.dy, closeTo(q[i].dy, 1e-6));
    }
  });

  test('exploding slides each joined part out along its joint, further down a chain', () {
    final a = Assembly();
    final p1 = a.add('pipe-straight', V3.zero), f1 = a.add('flange-pair', const V3(0, 0, 100)), valve = a.add('gate-valve', const V3(0, 0, 200));
    a.join(End(f1.uid, 'neck'), End(p1.uid, 'b'));
    a.join(End(valve.uid, 'a'), End(f1.uid, 'face'));
    final off = a.explodeOffsets();
    expect(off[p1.uid], V3.zero);
    final d1 = off[f1.uid]!, d2 = off[valve.uid]!;
    expect((d1.x.abs() + d1.y.abs() + d1.z.abs()), greaterThan(1));
    expect((d2.x.abs() + d2.y.abs() + d2.z.abs()), greaterThan(d1.x.abs() + d1.y.abs() + d1.z.abs()));
  });
}

// What he draws by hand: strokes read as clean shapes, solids closed on every side, walls that meet, holes, handles.
import 'dart:convert';
import 'dart:math' as math;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/drawn.dart';
import 'package:ammarc/workshop/flow.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/routing.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'routing_test.dart' show sound;

final _r = math.Random(5);

/// A shaky hand along [corners].
List<Offset> hand(List<Offset> corners, {double shake = 2, bool loop = true}) {
  final l = loop ? [...corners, corners.first] : corners;
  return [
    for (var i = 0; i + 1 < l.length; i++)
      for (var k = 0; k < 24; k++) Offset.lerp(l[i], l[i + 1], k / 24)! + Offset(_r.nextDouble() - 0.5, _r.nextDouble() - 0.5) * shake * 2,
  ];
}

double flatArea(List<V3> p) {
  var n = V3.zero;
  for (var i = 1; i + 1 < p.length; i++) {
    n = n + (p[i] - p[0]).cross(p[i + 1] - p[0]);
  }
  return n.length / 2;
}

/// Volume from the faces (divergence): right only when every side is there and faces out.
double volume(Mesh m) => m.faces.fold(0.0, (s, f) => s + f.pts.first.dot(f.normal.unit) * flatArea(f.pts)) / 3;

const door = [Offset(-45, -119), Offset(45, -119), Offset(45, 91), Offset(-45, 91)];

void main() {
  test('strokes read as what he meant', () {
    for (var i = 0; i < 60; i++) {
      final w = 60 + _r.nextInt(200).toDouble(), h = 60 + _r.nextInt(200).toDouble();
      final box = readShape(hand([Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)], shake: 2.5));
      expect(box?.length, 4, reason: 'rectangle $w x $h: $box');
      expect(boxOf(box!).width, closeTo(w, 9));
      expect(areaOf(box).abs(), closeTo(boxOf(box).width * boxOf(box).height, 1), reason: 'square corners');
      final d = 40 + _r.nextInt(200).toDouble();
      final round = readShape(hand(oval(Rect.fromLTWH(0, 0, d, d), 12), shake: d * 0.015));
      expect(round?.length, 40, reason: 'circle $d');
      expect(boxOf(round!).width, boxOf(round).height);
    }
    final ell = readShape(hand(const [Offset(0, 0), Offset(200, 0), Offset(200, 80), Offset(90, 80), Offset(90, 180), Offset(0, 180)]));
    expect(ell?.length, 6);
    expect(readShape(hand(const [Offset(0, 0), Offset(100, 0), Offset(50, 90)]))?.length, 3);
    expect(readShape(hand(const [Offset(0, 0), Offset(100, 100), Offset(100, 0), Offset(0, 100)])), isNull, reason: 'a figure of eight is not a shape');
  });

  test('solids are closed, whatever the outline and holes', () {
    final ell = Drawn(const [Offset(0, 0), Offset(200, 0), Offset(200, 80), Offset(90, 80), Offset(90, 180), Offset(0, 180)], 50);
    expect(volume(ell.mesh()), closeTo((200 * 80 + 90 * 100) * 50, 40));
    final round = Drawn(oval(const Rect.fromLTWH(-50, -50, 100, 100)), 120);
    expect(volume(round.mesh()), closeTo(areaOf(round.out).abs() * 120, 50));
    final wall = Drawn(const [Offset(-250, -120), Offset(250, -120), Offset(250, 120), Offset(-250, 120)], 15);
    final cut = wall.cut(door)!.cut(const [Offset(100, -20), Offset(220, -20), Offset(220, 80), Offset(100, 80)])!.cut(oval(const Rect.fromLTWH(-200, 0, 60, 60), 24))!;
    final holes = 90 * 210 + 120 * 100 + areaOf(cut.holes.last).abs();
    expect(volume(cut.mesh()), closeTo((500 * 240 - holes) * 15, 20));
    expect(cut.mesh().exact, isTrue);
    final cone = Drawn(round.out, 90, top: 0);
    expect(volume(cone.mesh()), closeTo(areaOf(round.out).abs() * 90 / 3, 80));
    expect(wall.cut(const [Offset(200, 0), Offset(300, 0), Offset(300, 50), Offset(200, 50)]), isNull, reason: 'runs over the edge');
    expect(cut.cut(const [Offset(0, 0), Offset(150, 0), Offset(150, 30), Offset(0, 30)]), isNull, reason: 'runs into a hole');
  });

  test('a side pulled moves only that side, and never through a hole', () {
    final wall = Drawn(const [Offset(-250, -120), Offset(250, -120), Offset(250, 120), Offset(-250, 120)], 15).cut(door)!;
    final longer = wall.stretch(1, 100)!;
    expect((longer.box.left, longer.box.right), (-250, 350));
    expect(longer.holes.single, door);
    expect(wall.stretch(1, -240), isNull);
    final again = Drawn.of(longer.size);
    expect(again.size, longer.size);
  });

  test('a room: walls meet at the corners without running into each other, and move as one', () {
    final a = Assembly();
    final r = readLine(hand(const [Offset(0, 0), Offset(400, 0), Offset(400, 300), Offset(0, 300)]))!;
    expect(r.loop, isTrue);
    final walls = a.addWalls(r.pts, 0, loop: true);
    expect(walls.length, 4);
    for (final w in walls) {
      expect(w.worldBox.$1.y, closeTo(0, 1e-6));
      expect(w.worldBox.$2.y, closeTo(240, 1e-6));
      for (final o in walls.where((o) => o != w)) {
        final (al, ah) = w.worldBox;
        final (bl, bh) = o.worldBox;
        final over = math.min(ah.x, bh.x) - math.max(al.x, bl.x) > 0.01 && math.min(ah.z, bh.z) - math.max(al.z, bl.z) > 0.01;
        expect(over, isFalse, reason: 'walls overlap');
      }
    }
    expect(a.group(walls.first.uid).length, 4);
    final roof = a.addRoof(walls.first.uid)!;
    expect(roof.worldBox.$1.y, closeTo(240, 1e-6));
    expect(roof.worldBox.$2.y, greaterThan(300));
    expect(a.group(walls.first.uid).length, 5);
    a.rotate(walls.first.uid);
    final b = Assembly()..loadJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
    expect(b.group(walls.first.uid).length, 5);
    expect(b.describe(), contains('wall 1'));
  });

  test('a pipe drawn by hand is joined up; a drawn tank takes a pipe and runs', () {
    final a = Assembly();
    final r = readLine(hand(const [Offset(0, 0), Offset(300, 0), Offset(300, 250)], loop: false), shortest: 32)!;
    expect(r.pts.length, 3);
    a.layAlong([for (final p in r.pts) V3(p.dx, 40, p.dy)], 'DN100');
    expect(a.parts.values.map((p) => p.partId), ['pipe-straight', 'pipe-elbow-90', 'pipe-straight']);
    sound(a);

    final b = Assembly();
    final tank = b.addShape(oval(const Rect.fromLTWH(-500, -60, 120, 120)), 0, h: 150);
    tank.size = Drawn.of(tank.size).change(nozzles: [(at: const V3(60, 40, 0), dir: const V3(1, 0, 0), dn: 'DN100')]).size;
    final pump = b.add('centrifugal-pump', V3.zero);
    expect(b.connect(End(tank.uid, 'n1'), End(pump.uid, 'suction')), isNull);
    final rec = b.add('air-receiver', const V3(250, 0, 260));
    expect(b.connect(End(pump.uid, 'discharge'), End(rec.uid, 'inlet')), isNull);
    sound(b);
    final sim = simulate(b);
    expect(sim.turning, contains(pump.uid));
    expect(sim.fills[tank.uid], -1);
  });

  test('beams', () {
    final a = Assembly();
    final l = a.addBeams(const [Offset(0, 0), Offset(300, 0), Offset(300, 200)], 0);
    expect(l.length, 2);
    for (final b in l) {
      expect(b.worldBox.$1.y, closeTo(0, 1e-6));
      expect(b.worldBox.$2.y, closeTo(20, 1e-6));
    }
  });
}

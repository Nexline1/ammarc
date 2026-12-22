// Pipes that lay themselves: every joint meets exactly, bores match, nothing goes through the floor or the equipment.
import 'dart:convert';
import 'dart:math' as math;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/routing.dart';
import 'package:flutter_test/flutter_test.dart';

void sound(Assembly a) {
  for (final j in a.joins) {
    final p = a.parts[j.a.uid]!, q = a.parts[j.b.uid]!, x = p.port(j.a.port), y = q.port(j.b.port);
    expect((p.worldPos(x) - q.worldPos(y)).length, lessThan(1e-6), reason: '${p.partId}.${x.id} meets ${q.partId}.${y.id}');
    expect((p.worldFacing(x) + q.worldFacing(y)).length, lessThan(1e-6), reason: '${p.partId}.${x.id} faces ${q.partId}.${y.id}');
    expect(x.size, y.size);
    expect(x.type, y.type);
  }
  for (final p in a.parts.values) {
    if (p.run != null) expect(p.worldBox.$1.y, greaterThan(-1), reason: '${p.partId} above the floor');
  }
}

void main() {
  test('every side-up and turn keeps a part square and right-handed', () {
    final p = Placed(uid: 'x', partId: 'pipe-elbow-90', size: 'DN100', pos: V3.zero);
    final seen = <String>{};
    for (p.up = 0; p.up < 6; p.up++) {
      for (p.turns = 0; p.turns < 4; p.turns++) {
        final x = p.out(const V3(1, 0, 0)), y = p.out(const V3(0, 1, 0)), z = p.out(const V3(0, 0, 1));
        expect((x.cross(y) - z).length, lessThan(1e-9), reason: 'up ${p.up} turns ${p.turns}: not mirrored');
        seen.add('$x$y');
      }
    }
    expect(seen.length, 24);
  });

  test('pump to tank: laid, saved, and laid again when the tank moves', () {
    final a = Assembly();
    final pump = a.add('centrifugal-pump', V3.zero), tank = a.add('air-receiver', const V3(250, 0, 180));
    final pair = a.bestPair(pump.uid, tank.uid)!;
    expect(a.connect(pair.$1, pair.$2), isNull);
    sound(a);
    expect(a.group(pump.uid), contains(tank.uid));
    expect(a.parts.values.where((p) => p.partId == 'flange-pair').length, 2);
    for (final p in a.parts.values.where((p) => p.partId == 'pipe-straight')) {
      for (final e in [pump, tank]) {
        final (lo, hi) = p.worldBox;
        final (bl, bh) = e.worldBox;
        expect(lo.x < bh.x && hi.x > bl.x && lo.y < bh.y && hi.y > bl.y && lo.z < bh.z && hi.z > bl.z, isFalse, reason: 'the pipe goes round the ${e.partId}');
      }
    }
    final b = Assembly()..loadJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
    sound(b);
    expect(b.runs.length, 1);
    final lifted = b.lift(tank.uid);
    expect(b.group(tank.uid), {tank.uid}, reason: 'the pump stays where it is');
    b.moveGroup(tank.uid, const V3(90, 0, -400));
    expect(b.relay(lifted), isNull);
    sound(b);
    expect(b.runs.length, 1);
  });

  test('different bores get a reducer; touching a laid pipe makes it ordinary', () {
    final a = Assembly();
    final pump = a.add('centrifugal-pump', V3.zero, size: 'DN100'), v = a.add('gate-valve', const V3(-300, 32, 90), size: 'DN50');
    final pair = a.bestPair(pump.uid, v.uid)!;
    expect(a.connect(pair.$1, pair.$2), isNull);
    sound(a);
    expect(a.parts.values.where((p) => p.partId == 'pipe-reducer').length, 1);
    a.remove(a.parts.values.firstWhere((p) => p.partId == 'pipe-straight').uid);
    expect(a.runs, isEmpty);
    expect(a.parts.values.every((p) => p.run == null), isTrue);
  });

  test('two hundred random layouts: laid soundly, or refused with a reason', () {
    final r = math.Random(4), t = Stopwatch()..start();
    var laid = 0, worst = 0;
    for (var i = 0; i < 200; i++) {
      final a = Assembly();
      final ids = ['centrifugal-pump', 'air-receiver', 'gate-valve', 'pipe-tee', 'steel-tank', 'y-strainer'];
      V3 at() => V3(r.nextInt(900) - 450.0, r.nextInt(3) * 40.0 + 20, r.nextInt(900) - 450.0);
      final p = a.add(ids[r.nextInt(6)], at(), turns: r.nextInt(4)), q = a.add(ids[r.nextInt(6)], at(), turns: r.nextInt(4));
      a.add('steel-column', at());
      if ((p.pos - q.pos).length < 330) continue;
      final t0 = t.elapsedMilliseconds;
      final pair = a.bestPair(p.uid, q.uid);
      expect(pair, isNotNull, reason: '$i ${p.partId} ${p.pos} ${p.turns} to ${q.partId} ${q.pos} ${q.turns}');
      expect(a.connect(pair!.$1, pair.$2), isNull);
      worst = math.max(worst, t.elapsedMilliseconds - t0);
      sound(a);
      laid++;
    }
    print('laid $laid, slowest $worst ms');
    expect(laid, greaterThan(100));
  });
}

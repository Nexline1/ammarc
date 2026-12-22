// "Run": the stream goes the right way, a closed valve stops it, and the reason is said.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/flow.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/routing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tank -> valve -> pump -> receiver.
(Assembly, Map<String, Placed>) _plant() {
  final a = Assembly();
  final tank = a.add('steel-tank', const V3(-600, 0, 0)), pump = a.add('centrifugal-pump', V3.zero), rec = a.add('air-receiver', const V3(300, 0, 300));
  final valve = a.add('gate-valve', V3.zero);
  expect(a.join(End(valve.uid, 'b'), End(pump.uid, 'suction')).ok, isTrue);
  expect(a.connect(End(tank.uid, 'nozzle'), End(valve.uid, 'a')), isNull);
  expect(a.connect(End(pump.uid, 'discharge'), End(rec.uid, 'inlet')), isNull);
  return (a, {'tank': tank, 'pump': pump, 'rec': rec, 'valve': valve});
}

void main() {
  test('it runs: every leg hands over to the next, from tank to receiver', () {
    final (a, p) = _plant();
    final s = simulate(a);
    expect(s.problems, isEmpty);
    expect(s.turning, {p['pump']!.uid});
    expect(s.fills, {p['tank']!.uid: -1, p['rec']!.uid: 1});
    expect(s.story!.en, 'Water goes from the steel tank to the air receiver.');
    expect(s.legs.length, a.parts.length - 2, reason: 'all but the two tanks');
    for (final l in s.legs) {
      final j = a.joins.firstWhere((j) => j.touches(End(l.uid, l.to))).other(End(l.uid, l.to));
      if (a.parts[j.uid]!.partId == 'air-receiver') continue;
      final next = s.legs.firstWhere((x) => x.uid == j.uid);
      expect(next.from, j.port, reason: 'the flow leaves one part and enters the next');
      expect(next.at, greaterThan(l.at - 0.01));
    }
  });

  test('close the valve: it stops, and says why; open it and it runs again', () {
    final (a, p) = _plant();
    p['valve']!.closed = true;
    var s = simulate(a);
    expect(s.ok, isFalse);
    expect(s.legs, isEmpty);
    expect(s.problems.single.en, 'The gate valve is closed. The pump would run dry.');
    p['valve']!.closed = false;
    s = simulate(a);
    expect(s.ok, isTrue);
  });

  test('missing and wrong things are named', () {
    final a = Assembly();
    expect(simulate(a).problems.single.en, contains('Add a pump'));
    final pump = a.add('centrifugal-pump', V3.zero);
    expect(simulate(a).problems.single.en, contains('Nothing is connected to its inlet'));
    final f1 = a.add('flange-pair', V3.zero), f2 = a.add('flange-pair', V3.zero);
    a.join(End(f1.uid, 'face'), End(pump.uid, 'suction'));
    a.join(End(f2.uid, 'face'), End(pump.uid, 'discharge'));
    expect(simulate(a).story!.en, 'Water goes from the supply line to the plant line.');
    a.remove(f2.uid);
    final check = a.add('check-valve', V3.zero);
    expect(a.join(End(check.uid, 'b'), End(pump.uid, 'discharge')).ok, isTrue);
    expect(simulate(a).problems.single.en, contains('faces the wrong way'));
  });

  test('a branch that is capped stays still while the other one flows', () {
    final a = Assembly();
    final pump = a.add('centrifugal-pump', V3.zero);
    final f1 = a.add('flange-pair', V3.zero), f2 = a.add('flange-pair', V3.zero), tee = a.add('pipe-tee', V3.zero), cap = a.add('pipe-cap', V3.zero);
    a.join(End(f1.uid, 'face'), End(pump.uid, 'suction'));
    a.join(End(f2.uid, 'face'), End(pump.uid, 'discharge'));
    a.join(End(tee.uid, 'a'), End(f2.uid, 'neck'));
    expect(a.join(End(cap.uid, 'a'), End(tee.uid, 'branch')).ok, isTrue);
    final s = simulate(a);
    expect(s.ok, isTrue);
    expect(s.legs.where((l) => l.uid == tee.uid).single.to, 'b');
  });
}

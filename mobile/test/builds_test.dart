// The guided builds check themselves from the assembly: Build 1 walked step by step, and every build complete.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/builds.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Build 1: each step turns true only once it has really been done', () {
    final a = Assembly();
    final refusals = <String>{};
    final steps = builds[0].steps;
    bool ok(int i) => steps[i].done(Progress(a, refusals));

    expect(ok(0), isFalse);
    final duct = a.add('duct-straight', V3.zero);
    expect(ok(0), isTrue);

    expect(ok(1), isFalse);
    final door = a.add('inspection-door', const V3(0, 0, 200));
    expect(ok(1), isTrue);

    // The door across an open end is refused, and that refusal is what step 3 asks him to see.
    expect(ok(2), isFalse);
    final v = a.join(End(door.uid, 'frame'), End(duct.uid, 'a'));
    expect(v.ok, isFalse);
    refusals.add(v.reason!);
    expect(ok(2), isTrue);

    expect(ok(3), isFalse);
    expect(a.join(End(door.uid, 'frame'), End(duct.uid, 'side')).ok, isTrue);
    expect(ok(3), isTrue);
  });

  test('five builds, in the plan order, each with steps and a 3-choice check', () {
    expect(builds.map((b) => b.n), [1, 2, 3, 4, 5]);
    for (final b in builds) {
      expect(b.steps, isNotEmpty);
      expect(b.check.choicesEn, hasLength(3));
      expect(b.check.choicesAr, hasLength(3));
      expect(b.check.answer, inInclusiveRange(0, 2));
    }
  });

  test('Build 2 completes with the joins from the plan', () {
    final a = Assembly();
    final p1 = a.add('pipe-straight', V3.zero), f1 = a.add('flange-pair', const V3(0, 0, 100));
    final valve = a.add('gate-valve', const V3(0, 0, 200));
    final f2 = a.add('flange-pair', const V3(0, 0, 300)), p2 = a.add('pipe-straight', const V3(0, 0, 400));
    expect(a.join(End(f1.uid, 'neck'), End(p1.uid, 'b')).ok, isTrue);
    expect(a.join(End(valve.uid, 'a'), End(f1.uid, 'face')).ok, isTrue);
    expect(a.join(End(f2.uid, 'face'), End(valve.uid, 'b')).ok, isTrue);
    expect(a.join(End(p2.uid, 'a'), End(f2.uid, 'neck')).ok, isTrue);
    final prog = Progress(a, {});
    for (final s in builds[1].steps) {
      expect(s.done(prog), isTrue, reason: s.en);
    }
  });
}

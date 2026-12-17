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

  test('builds numbered in order, each with steps and a 3-choice check', () {
    expect(builds.map((b) => b.n), [for (var i = 1; i <= builds.length; i++) i]);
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

  test('the plant jobs (builds 8-12) can each be finished with real joins', () {
    Build b(int n) => builds.firstWhere((x) => x.n == n);
    void done(Assembly a, int n) {
      for (final s in b(n).steps) {
        expect(s.done(Progress(a, {})), isTrue, reason: '${b(n).en}: ${s.en}');
      }
    }

    void j(Assembly a, Placed m, String mp, Placed t, String tp) =>
        expect(a.join(End(m.uid, mp), End(t.uid, tp)).ok, isTrue, reason: '${m.partId}.$mp → ${t.partId}.$tp: ${a.check(End(m.uid, mp), End(t.uid, tp)).reason}');

    var a = Assembly();
    final pump = a.add('centrifugal-pump', V3.zero);
    final str = a.add('y-strainer', const V3(-300, 0, 0)), cv = a.add('check-valve', const V3(0, 0, 300)), gv = a.add('gate-valve', const V3(0, 0, 500));
    j(a, str, 'b', pump, 'suction');
    j(a, cv, 'a', pump, 'discharge');
    j(a, gv, 'a', cv, 'b');
    done(a, 8);

    a = Assembly();
    final tr = a.add('concrete-trench', V3.zero), cov = a.add('hinged-cover', const V3(0, 0, 300), size: 'closer arm');
    j(a, cov, 'hinge', tr, 'edge');
    done(a, 9);

    a = Assembly();
    final p1 = a.add('anchor-plate', V3.zero), c1 = a.add('steel-column', const V3(100, 0, 0)), beam = a.add('steel-beam', const V3(0, 400, 0));
    final c2 = a.add('steel-column', const V3(500, 0, 0)), p2 = a.add('anchor-plate', const V3(700, 0, 0));
    j(a, c1, 'base', p1, 'top');
    j(a, beam, 'seat-a', c1, 'top');
    j(a, c2, 'top', beam, 'seat-b');
    j(a, p2, 'top', c2, 'base');
    expect((p2.pos - p1.pos).length, closeTo(280, 0.01)); // the two plates end up a beam's seat-span apart
    done(a, 10);

    a = Assembly();
    final pot = a.add('reduction-pot', V3.zero), dmp = a.add('duct-damper', const V3(900, 0, 0));
    final duct = a.add('duct-straight', const V3(1100, 0, 0)), bf = a.add('bag-filter', const V3(1500, 0, 0)), st = a.add('exhaust-stack', const V3(2000, 0, 0));
    j(a, dmp, 'a', pot, 'fume');
    j(a, duct, 'a', dmp, 'b');
    j(a, bf, 'inlet', duct, 'b');
    j(a, st, 'inlet', bf, 'outlet');
    done(a, 11);

    a = Assembly();
    final jib = a.add('jib-crane', V3.zero), hoist = a.add('chain-hoist', const V3(300, 100, 0)), cr = a.add('crucible', const V3(300, 0, 0));
    j(a, hoist, 'top', jib, 'eye');
    j(a, cr, 'bail', hoist, 'load');
    done(a, 12);

    // A cover's hinge only sits on a trench edge; a beam doesn't.
    a = Assembly();
    final t2 = a.add('concrete-trench', V3.zero), bm = a.add('steel-beam', const V3(0, 300, 0));
    expect(a.check(End(bm.uid, 'seat-a'), End(t2.uid, 'edge')).ok, isFalse);
  });
}

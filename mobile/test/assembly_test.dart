// The Workshop's joining rules, as written in docs/workshop-plan.md §2.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool near(V3 a, V3 b) => (a - b).length < 1e-6;

  test('compatible ports snap: a flange set welds flush onto a pipe end', () {
    final a = Assembly();
    final pipe = a.add('pipe-straight', const V3(0, 0, 0));
    final flange = a.add('flange-pair', const V3(300, 40, -80)); // somewhere off to the side
    final v = a.join(End(flange.uid, 'neck'), End(pipe.uid, 'b'));
    expect(v.ok, isTrue);
    expect(near(flange.worldPos(flange.port('neck')), pipe.worldPos(pipe.port('b'))), isTrue); // the ports meet exactly
    expect(a.joins, hasLength(1));
  });

  test('wrong sizes refuse with the plain reason, and nothing moves', () {
    final a = Assembly();
    final pipe = a.add('pipe-straight', const V3(0, 0, 0), size: 'DN150');
    final flange = a.add('flange-pair', const V3(300, 0, 0)); // DN100
    final before = flange.pos;
    final v = a.join(End(pipe.uid, 'b'), End(flange.uid, 'neck'));
    expect(v.ok, isFalse);
    expect(v.reason, startsWith("DN100 flange won't meet DN150 pipe"));
    expect(a.joins, isEmpty);
    expect(near(flange.pos, before), isTrue);
  });

  test('a joined pair moves together, and unjoin lets them part', () {
    final a = Assembly();
    final pipe = a.add('pipe-straight', const V3(0, 0, 0));
    final flange = a.add('flange-pair', const V3(400, 0, 0));
    a.join(End(flange.uid, 'neck'), End(pipe.uid, 'b'));
    final gap = flange.pos - pipe.pos;
    a.moveGroup(pipe.uid, const V3(50, 0, 30));
    expect(near(flange.pos - pipe.pos, gap), isTrue); // moved as one
    a.unjoin(a.joins.single);
    a.moveGroup(pipe.uid, const V3(-50, 0, 0));
    expect(near(flange.pos - pipe.pos, gap), isFalse); // now only the pipe moves
  });

  test('a part is turned to meet a port face-on', () {
    final a = Assembly();
    final g1 = a.add('grating-panel', const V3(0, 0, 0));
    final g2 = a.add('grating-panel', const V3(0, 0, 300));
    // g2's west edge faces −x; meeting g1's north edge (−z) needs it to face +z: a turn.
    final v = a.join(End(g2.uid, 'w'), End(g1.uid, 'n'));
    expect(v.ok, isTrue);
    expect(v.turns, isNot(0));
    expect(near(g2.worldFacing(g2.port('w')), g1.worldFacing(g1.port('n')) * -1), isTrue);
  });

  test('every refusal from the plan has its reason', () {
    final a = Assembly();
    final pipe = a.add('pipe-straight', V3.zero);
    final valve = a.add('gate-valve', const V3(0, 0, 200));
    final duct = a.add('duct-straight', const V3(0, 0, 400));
    final door = a.add('inspection-door', const V3(0, 0, 600));
    final post1 = a.add('handrail-post', const V3(200, 0, 0));
    final post2 = a.add('handrail-post', const V3(300, 0, 0));
    final hoist = a.add('chain-hoist', const V3(400, 0, 0));
    final tank = a.add('steel-tank', const V3(600, 0, 0));
    final trolley = a.add('beam-trolley', const V3(800, 0, 0));

    expect(a.check(End(pipe.uid, 'b'), End(valve.uid, 'a')).reason, reasonA); // plain pipe to a flange face
    expect(a.check(End(door.uid, 'frame'), End(duct.uid, 'a')).reason, reasonB); // door across an open end
    expect(a.check(End(pipe.uid, 'a'), End(duct.uid, 'a')).reason, reasonP); // pipe to duct
    expect(a.check(End(post1.uid, 'right'), End(post2.uid, 'left')).reason, reasonF); // post to post
    expect(a.check(End(tank.uid, 'lug1'), End(trolley.uid, 'eye')).reason, reasonK); // load straight from the trolley
    expect(a.check(End(hoist.uid, 'top'), End(trolley.uid, 'eye')).ok, isTrue); // the right way
    expect(a.check(End(door.uid, 'frame'), End(duct.uid, 'side')).ok, isTrue);
  });

  test('new parts join: a pipe off a tee branch, a blind flange closing a ball valve', () {
    final a = Assembly();
    final tee = a.add('pipe-tee', const V3(0, 0, 0));
    final pipe = a.add('pipe-straight', const V3(300, 0, 300));
    final v = a.join(End(pipe.uid, 'a'), End(tee.uid, 'branch')); // the pipe turns a quarter to meet the side branch
    expect(v.ok, isTrue);
    expect(near(pipe.worldPos(pipe.port('a')), tee.worldPos(tee.port('branch'))), isTrue);
    final valve = a.add('ball-valve', const V3(-300, 0, 0));
    final blind = a.add('blind-flange', const V3(-500, 0, 0));
    expect(a.join(End(blind.uid, 'face'), End(valve.uid, 'a')).ok, isTrue);
    expect(a.join(End(valve.uid, 'b'), End(pipe.uid, 'b')).ok, isFalse); // a valve flange won't take a plain pipe end
  });

  test('a sling hangs between the hoist and the tank; a stair hangs off a grating edge', () {
    final a = Assembly();
    final hoist = a.add('chain-hoist', const V3(0, 300, 0));
    final sling = a.add('wire-sling', const V3(200, 200, 0));
    final tank = a.add('steel-tank', const V3(-400, 0, 0));
    expect(a.join(End(sling.uid, 'top'), End(hoist.uid, 'load')).ok, isTrue);
    expect(a.join(End(tank.uid, 'lug1'), End(sling.uid, 'load')).ok, isTrue);
    final deck = a.add('grating-panel', const V3(0, 300, 600));
    final stair = a.add('stair-flight', const V3(300, 0, 600));
    expect(a.join(End(stair.uid, 'top'), End(deck.uid, 's')).ok, isTrue);
  });
}

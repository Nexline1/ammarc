// What Claude reads from a sketch, built on the table: right places and sizes, and nonsense left out.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/drawn.dart';
import 'package:ammarc/workshop/gallery.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/sketch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> block(List<num> at, num w, num h, num d, {String base = 'box', String lying = 'no', String top = 'straight', List outline = const [], List holes = const [], String colour = 'steel'}) =>
    {'en': 'B', 'ar': 'ب', 'base': base, 'outline': outline, 'at': at, 'w': w, 'h': h, 'd': d, 'lying': lying, 'top': top, 'colour': colour, 'holes': holes};
Map<String, dynamic> wall(List<num> from, List<num> to, [List openings = const []]) => {'from': from, 'to': to, 'high': 250, 'thick': 20, 'colour': 'white', 'openings': openings};

void near(V3 a, V3 b) => expect((a - b).length, lessThan(0.02), reason: '$a, wanted $b');

final house = {
  'walls': [
    wall([-200, 150], [200, 150], [{'kind': 'door', 'along': 100, 'sill': 0, 'w': 90, 'h': 210}]),
    wall([200, 150], [200, -150]), wall([200, -150], [-200, -150]), wall([-200, -150], [-200, 150]),
  ],
  'roof': 'gable', 'blocks': [block([0, 0, 200], 100, 10, 60)], 'pipes': [], 'parts': [],
};

void main() {
  test('blocks land where they were asked, whichever way they lie', () {
    for (final lying in ['no', 'x', 'z']) {
      for (final base in ['box', 'round', 'outline']) {
        final a = Assembly();
        final p = a.build3D({'blocks': [block([10, 5, -20], 80, 30, 50, base: base, lying: lying, outline: base == 'outline' ? [[0, 0], [40, 0], [0, 30]] : [])]}).single;
        near(p.worldBox.$1, const V3(-30, 5, -45));
        near(p.worldBox.$2, const V3(50, 35, 5));
      }
    }
    // A gusset lying along z: its low corner stays on the left, as in the sketch.
    final a = Assembly();
    final g = a.build3D({'blocks': [block([0, 0, 0], 40, 40, 2, base: 'outline', lying: 'z', outline: [[-20, 0], [20, 0], [-20, 40]])]}).single;
    final high = [for (final f in g.def.build(g.size).faces) for (final q in f.pts) g.pos + g.out(q)].where((q) => q.y > 39);
    expect(high.every((q) => q.x < -19), isTrue);
  });

  test('a house: corners meet, the door is where he drew it, the roof sits on top', () {
    final a = Assembly();
    final made = a.build3D(house);
    expect(made.length, 6);
    final front = made.first;
    near(front.worldBox.$1, const V3(-210, 0, 140));
    near(front.worldBox.$2, const V3(210, 250, 160));
    near(made[1].worldBox.$1, const V3(190, 0, -140));
    final hole = boxOf(Drawn.of(front.size).holes.single);
    final c = front.pos + front.out(V3(hole.center.dx, 0, hole.center.dy));
    expect(c.x, closeTo(-100, 0.1));
    expect(c.y, closeTo(106, 0.1));
    expect(made[4].en, 'Roof');
    expect(made[4].worldBox.$1.y, closeTo(250, 0.01));
    expect(a.group(front.uid).length, 6);
    final half = Assembly()..build3D(house, k: 0.5, at: const V3(1000, 0, 0));
    expect(half.bounds.$2.x - half.bounds.$1.x, closeTo((a.bounds.$2.x - a.bounds.$1.x) / 2, 1));
    expect(half.bounds.$1.y, closeTo(0, 1e-6));
  });

  test('nonsense from the model costs only its own piece', () {
    final a = Assembly();
    final made = a.build3D({
      'blocks': [block([0, 0, 0], 50, 50, 50, base: 'outline', outline: [[0, 0], [50, 50], [50, 0], [0, 50]]), block([0, -30, 0], 50, 50, 50, holes: [{'round': true, 'at': [400, 0], 'w': 5, 'h': 5}]), {'junk': 1}],
      'walls': [wall([0, 0], [0, 0])], 'roof': 'gable',
      'pipes': [{'dn': 'DN50', 'points': [[0, 50, 0], [3, 50, 0]]}, {'dn': 'DN50', 'points': [[0, 50, 0], [100, 52, 1], [100, 150, 0]]}],
      'parts': [{'id': 'no-such-part', 'at': [0, 0, 0], 'turns': 0}, {'id': 'steel-tank', 'at': [300, 0, 0], 'turns': 1}],
    });
    expect(made.where((p) => p.partId == 'drawn').length, 1);
    expect(made.where((p) => p.partId == 'pipe-elbow-90').length, 1);
    expect(made.where((p) => p.partId == 'steel-tank').length, 1);
    expect(a.bounds.$1.y, closeTo(0, 1e-6));
  });

  // A picture to look at: OUT=dir flutter test … (skipped otherwise).
  testWidgets('picture', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    await tester.runAsync(() async {
      for (final f in Directory(out).listSync().whereType<File>().where((f) => f.path.endsWith('.model.json'))) {
        final a = Assembly()..build3D(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
        final rec = ui.PictureRecorder(), size = const Size(900, 700);
        final c = Canvas(rec)..drawRect(Offset.zero & size, Paint()..color = Colors.white);
        PartPainter(a.whole, IsoView.frontRight).paint(c, size);
        final im = await rec.endRecording().toImage(900, 700);
        File(f.path.replaceAll('.model.json', '.png')).writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }
    });
  });
}

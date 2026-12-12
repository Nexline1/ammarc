import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/my_parts.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:flutter_test/flutter_test.dart';

// What Claude might send for a photo of a centrifugal pump: base frame, volute, motor, suction on the left, discharge on top.
final pump = <String, dynamic>{
  'id': 'my-pump-test', 'en': 'Feed pump', 'ar': 'مضخة التغذية', 'w': 160, 'h': 80, 'd': 60, 'hidden': false,
  'shapes': [
    {'shape': 'box', 'axis': 'y', 'at': [0, 5, 0], 'size': [160, 10, 60], 'colour': 'grey'},
    {'shape': 'cylinder', 'axis': 'z', 'at': [-45, 42, 0], 'size': [60, 34, 0], 'colour': 'blue'},
    {'shape': 'cylinder', 'axis': 'x', 'at': [35, 38, 0], 'size': [46, 80, 0], 'colour': 'green'},
    {'shape': 'box', 'axis': 'y', 'at': [999, 999, 0], 'size': [5000, 10, 10], 'colour': 'red'}, // a stray guess
  ],
  'nozzles': [
    {'side': 'left', 'across': 0.5, 'up': 0.55, 'dn': 'DN150'},
    {'side': 'front', 'across': 0.25, 'up': 0.9, 'dn': 'DN100'},
  ],
};

void main() {
  test('a photo part builds inside its own size, with a flanged connection per nozzle', () {
    final def = customPart(pump);
    final (lo, hi) = def.build(def.defaultSize).bounds;
    expect(hi.x - lo.x, lessThan(200)); // the stray 5000 cm box was clamped, nozzles stick out a little
    expect(lo.y, greaterThanOrEqualTo(0));
    final ports = def.ports(def.defaultSize);
    expect(ports.map((p) => p.size), ['DN150', 'DN100']); // each as seen in the photo
    expect(ports[0].facing.x, -1);
    expect(ports[1].facing.z, 1);
    expect(def.ports('DN50').map((p) => p.size), ['DN50', 'DN50']); // the size picker fixes a wrong guess
  });

  test('a flange set and a pipe snap onto his part', () {
    final def = customPart(pump);
    partsById[def.id] = def;
    final a = Assembly();
    final p = a.add(def.id, const V3(0, 0, 0));
    final flange = a.add('flange-pair', const V3(300, 40, 0), size: 'DN100');
    expect(a.join(End(flange.uid, 'face'), End(p.uid, 'n2')).ok, isTrue);
    final pipe = a.add('pipe-straight', const V3(300, 300, 0), size: 'DN100');
    expect(a.join(End(pipe.uid, 'a'), End(flange.uid, 'neck')).ok, isTrue);
  });

  test("a table with a part this phone doesn't know yet is kept, not dropped", () {
    final a = Assembly()..loadJson({
        'next': 3,
        'parts': [
          {'uid': 'p1', 'part': 'my-not-loaded', 'size': 'DN100', 'pos': [0, 0, 0], 'turns': 0},
          {'uid': 'p2', 'part': 'pipe-straight', 'size': 'DN100', 'pos': [200, 0, 0], 'turns': 0},
        ],
        'joins': [['p2', 'a', 'p1', 'n1']],
      });
    final back = a.toJson();
    expect((back['parts'] as List).length, 2);
    expect((back['joins'] as List).length, 1);
  });
}

// What covers what: exact order between parts, and faces that lose nothing when the ordering cuts them.
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:flutter_test/flutter_test.dart';

double _area(List<V3> p) {
  var n = V3.zero;
  for (var i = 0; i < p.length; i++) {
    n = n + p[i].cross(p[(i + 1) % p.length]);
  }
  return n.length / 2;
}

void main() {
  test('a long pipe behind a small box is drawn first from every side, whatever their centres say', () {
    // The pipe runs far past the box towards the viewer, so its centre is nearer although it lies behind.
    final pipe = (const V3(-20, 0, -500), const V3(-10, 10, 900)), box = (const V3(0, 0, -20), const V3(40, 40, 20));
    for (final v in [IsoView.frontRight, IsoView.backRight, IsoView.backLeft, IsoView.frontLeft]) {
      final cam = Camera(v);
      final boxNearer = cam.depth(const V3(1, 0, 0)) > 0; // the box is on the +x side of the pipe
      expect(drawOrder([pipe, box], cam), boxNearer ? [0, 1] : [1, 0], reason: v.label);
    }
  });

  test('every part: ordering keeps all of its surface and stays within budget', () {
    for (final p in parts) {
      final m = p.build(p.defaultSize);
      final whole = m.faces.fold(0.0, (s, f) => s + _area(f.pts));
      expect(m.orderedArea(_area), closeTo(whole, whole * 1e-3), reason: p.id);
      expect(m.exact, true, reason: '${p.id} fell back to rough ordering');
    }
  });
}

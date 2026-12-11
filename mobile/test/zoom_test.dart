// Zooming keeps the spot under the fingers (or pointer) where it is.
import 'dart:ui';

import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the point under the focal stays put at any zoom', () {
    const base = Offset(200, 300), pan = Offset(-40, 25), at = Offset(310, 120);
    for (final (s0, s1) in [(1.8, 3.6), (1.8, 0.5), (0.3, 6.0)]) {
      final p = zoomPan(at: at, base: base, pan: pan, s0: s0, s1: s1);
      final world0 = (at - base - pan) / s0, world1 = (at - base - p) / s1; // what is under [at], before and after
      expect((world0 - world1).distance, lessThan(1e-9));
    }
  });
}

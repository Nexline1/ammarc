import 'package:flutter_test/flutter_test.dart';
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart' show parts;

void main() {
  test('a tapped part joins onto the selected one when it fits', () {
    final fits = <String>[];
    for (final def in parts) {
      final a = Assembly();
      final pump = a.add('centrifugal-pump', V3(0, 0, 0));
      final p = a.add(def.id, V3(300, 0, 300));
      if (a.attach(p.uid, pump.uid) != null) fits.add(def.id);
    }
    expect(fits, containsAll(['flange-pair', 'gate-valve', 'check-valve']));
    expect(fits, isNot(contains('pipe-straight'))); // a plain pipe needs a flange set first
  });
}

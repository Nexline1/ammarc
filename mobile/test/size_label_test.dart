import 'dart:typed_data';

import 'package:ammarc/raster.dart';
import 'package:ammarc/turn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('size label from his words', () {
    expect(sizeLabel('make the opening 5 cm wider than the tube'), '+5 cm');
    expect(sizeLabel('خل الفتحة أضيق 3 سم'), '−3 cm');
    expect(sizeLabel('plate 80cm'), '80 cm');
    expect(sizeLabel('make it green'), null);
  });

  test('see-through blends the new object over the photo', () {
    final base = Uint8List.fromList([0, 0, 0, 255]), result = Uint8List.fromList([200, 200, 200, 255]);
    expect(pasteBack(base, result, Float32List.fromList([1]))[0], 200);
    expect(pasteBack(base, result, Float32List.fromList([1]), null, 0.5)[0], 100);
    expect(sizeLabel('أوسع ٥ سم'), '+5 cm');
  });
}

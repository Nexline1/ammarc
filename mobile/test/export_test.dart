import 'dart:convert';
import 'dart:typed_data';

import 'package:ammarc/export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PDF has one page per picture and a valid cross-reference table', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
    final pdf = latin1.decode(pdfOf([(jpeg: jpeg, w: 2, h: 1, pw: 960, ph: 540), (jpeg: jpeg, w: 2, h: 1, pw: 960, ph: 540)]));
    expect(pdf.startsWith('%PDF-1.4'), true);
    expect('/Type /Page '.allMatches(pdf).length, 2);
    final xref = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(pdf)!.group(1)!);
    expect(pdf.substring(xref).startsWith('xref'), true);
    // every object offset points at "N 0 obj"
    for (final m in RegExp(r'(\d{10}) 00000 n').allMatches(pdf).toList().asMap().entries) {
      expect(pdf.substring(int.parse(m.value.group(1)!)).startsWith('${m.key + 1} 0 obj'), true);
    }
  });
}

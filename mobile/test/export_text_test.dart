// An exported answer: every line lands on exactly one page, and none is cut in half.
import 'dart:convert';

import 'package:ammarc/export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('page cuts', () {
    expect(pageCuts([10, 10, 10, 10, 10], 25), [(0.0, 20.0), (20.0, 40.0), (40.0, 50.0)]);
    expect(pageCuts([10], 25), [(0.0, 10.0)]);
    expect(pageCuts([40, 10], 25), [(0.0, 40.0), (40.0, 50.0)]); // a line taller than a page still moves on
  });

  testWidgets('a long answer becomes a PDF of several pages', (tester) async {
    await tester.runAsync(() async {
      final pdf = latin1.decode(await textPdf(List.filled(120, 'Weld the flange, then test it.').join('\n'), rtl: false));
      expect(pdf.startsWith('%PDF-1.4'), true);
      expect(int.parse(RegExp(r'/Count (\d+)').firstMatch(pdf)!.group(1)!), greaterThan(1));
    });
  });
}

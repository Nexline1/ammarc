// Opening the Workshop must not build and draw every part: only the tiles on screen.
import 'package:ammarc/workshop/gallery.dart';
import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (name, size) in [('desktop', Size(1400, 900)), ('phone', Size(390, 844))]) {
    testWidgets('$name: opening draws only the parts in view', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
      // The screen is up before the pictures: they arrive one per frame, so nothing freezes.
      // (Only on the first run: pictures already drawn once show at once, as they should.)
      if (name == 'desktop') expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PartPainter).evaluate().length, lessThanOrEqualTo(2));
      await tester.pumpAndSettle();
      final drawn = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PartPainter, skipOffstage: false);
      expect(drawn.evaluate().length, inInclusiveRange(1, 45));
    });
  }
}

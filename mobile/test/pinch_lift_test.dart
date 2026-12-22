// Phone zoom, as he does it: a pinch where one finger lifts first, and the one-thumb Maps zoom.
import 'dart:convert';

import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<dynamic> _table(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
  await tester.pump(const Duration(milliseconds: 500));
  final s = tester.state(find.byType(WorkshopView)) as dynamic;
  s.now = () => tester.binding.clock.now();
  s.addPart('centrifugal-pump');
  await tester.pumpAndSettle();
  return s;
}

void main() {
  testWidgets('the finger left after a pinch pans the view; it does not jump or grab the pump', (tester) async {
    final s = await _table(tester);
    final parts = jsonEncode(s.a.toJson());
    // The second finger lands on the pump: that is where the old code started the leftover drag from.
    const a0 = Offset(150, 300), b0 = Offset(250, 232);
    final a = await tester.startGesture(a0, pointer: 1);
    final b = await tester.startGesture(b0, pointer: 2);
    for (var i = 1; i <= 6; i++) {
      await a.moveTo(a0 - Offset(8.0 * i, 0));
      await b.moveTo(b0 + Offset(8.0 * i, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(s.scale as double, greaterThan(1.8)); // the pinch zoomed
    await b.up();
    await tester.pump(const Duration(milliseconds: 16));
    final before = s.pan as Offset;
    for (var i = 1; i <= 10; i++) {
      await a.moveBy(const Offset(0, 6));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final moved = (s.pan as Offset) - before;
    await a.up();
    await tester.pump(const Duration(seconds: 1)); // the after-pan look-back timer
    await tester.pumpAndSettle();
    expect(jsonEncode(s.a.toJson()), parts, reason: 'no part moved');
    expect(moved.dx.abs(), lessThan(2));
    expect(moved.dy, inInclusiveRange(30, 60), reason: 'the finger went 60 px down; slop may take a little');
  });

  testWidgets('double-tap and hold, then slide down: zooms in about that spot', (tester) async {
    final s = await _table(tester);
    final s0 = s.scale as double;
    const at = Offset(330, 330); // empty floor
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 80));
    final g = await tester.startGesture(at);
    for (var i = 1; i <= 10; i++) {
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(s.scale as double, greaterThan(s0 * 1.5));
  });
}

// Turning the view keeps the build on the screen, however it is turned: this is what used to throw it out of sight.
import 'dart:math' as math;

import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A pump standing well away from the middle of the floor, zoomed in.
Future<dynamic> _table(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
  await tester.pump(const Duration(milliseconds: 500));
  final s = tester.state(find.byType(WorkshopView)) as dynamic;
  s.addPart('centrifugal-pump');
  await tester.pumpAndSettle();
  final p = s.a.parts.values.first;
  p.pos = p.pos + s.cam.unproject(const Offset(900, 300), 0.0);
  s.selected = null;
  s.showAll();
  await tester.pumpAndSettle();
  return s;
}

Offset _middle(dynamic s) => (s.buildOnScreen as Rect).center;

void main() {
  testWidgets('right-drag turns and tilts about the build, right round and underneath', (tester) async {
    final s = await _table(tester);
    final at = _middle(s);
    final yaw0 = s.yaw as double;
    final m = await tester.startGesture(const Offset(200, 260), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    for (var i = 0; i < 40; i++) {
      await m.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect((_middle(s) - at).distance, lessThan(60), reason: 'step $i: the build stays where it was');
    }
    expect(((s.yaw as double) - yaw0).abs(), greaterThan(math.pi));
    for (var i = 0; i < 40; i++) {
      await m.moveBy(const Offset(0, -8));
      await tester.pump(const Duration(milliseconds: 16));
      expect((_middle(s) - at).distance, lessThan(60));
    }
    expect(s.pitch as double, lessThan(-1), reason: 'looking up from below');
    await m.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('two fingers sliding up tilt the view to underneath; a pinch still zooms', (tester) async {
    final s = await _table(tester);
    final at = _middle(s), scale0 = s.scale as double;
    final a = await tester.startGesture(const Offset(120, 420), pointer: 1), b = await tester.startGesture(const Offset(260, 420), pointer: 2);
    for (var i = 0; i < 30; i++) {
      await a.moveBy(const Offset(0, -10));
      await b.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(s.pitch as double, lessThan(-0.5));
    expect(s.scale as double, closeTo(scale0, 0.01));
    expect((_middle(s) - at).distance, lessThan(60));
    await a.up();
    await b.up();
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a twist turns about the build and stays where he left it', (tester) async {
    final s = await _table(tester);
    final at = _middle(s), yaw0 = s.yaw as double;
    const c = Offset(195, 380);
    Offset on(double t) => Offset(math.cos(t), math.sin(t)) * 80;
    final a = await tester.startGesture(c + on(0), pointer: 1), b = await tester.startGesture(c - on(0), pointer: 2);
    for (var i = 1; i <= 24; i++) {
      await a.moveTo(c + on(i * 0.05));
      await b.moveTo(c - on(i * 0.05));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final turned = s.yaw as double;
    expect((turned - yaw0).abs(), greaterThan(0.7));
    expect((_middle(s) - at).distance, lessThan(80));
    await a.up();
    await b.up();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(s.yaw as double, closeTo(turned, 0.001));
  });

  testWidgets('top view and the cube keep the build in place', (tester) async {
    final s = await _table(tester);
    final at = _middle(s);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Top view'));
    await tester.pumpAndSettle();
    expect(s.isTop as bool, isTrue);
    expect((_middle(s) - at).distance, lessThan(60));
    await tester.tap(find.byTooltip('Drag to turn, tap to straighten'));
    await tester.pumpAndSettle();
    expect(s.isTop as bool, isFalse);
    expect((_middle(s) - at).distance, lessThan(60));
    await tester.drag(find.byTooltip('Drag to turn, tap to straighten'), const Offset(60, -80));
    await tester.pumpAndSettle();
    expect(s.isBelow as bool, isTrue);
    expect((_middle(s) - at).distance, lessThan(60));
  });
}

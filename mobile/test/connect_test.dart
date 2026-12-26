// Connecting by hand on the screen: the Connect button, pulling a pipe out of a joint, and pipes that follow a move.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'routing_test.dart' show sound;

Future<(dynamic, Placed, Placed)> _table(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
  await tester.pump(const Duration(milliseconds: 500));
  final s = tester.state(find.byType(WorkshopView)) as dynamic;
  final a = s.a as Assembly;
  final pump = a.add('centrifugal-pump', V3.zero), tank = a.add('air-receiver', const V3(320, 0, -160));
  s.showAll();
  await tester.pumpAndSettle();
  s.selected = pump.uid;
  s.showAll();
  await tester.pumpAndSettle();
  return (s, pump, tank);
}

Offset _on(WidgetTester tester, dynamic s, V3 world) => tester.getTopLeft(find.byKey(const ValueKey('stage'))) + (s.toScreen(world) as Offset);

void main() {
  testWidgets('Connect: press it, tap the tank, and the pipe is there; Undo takes it away', (tester) async {
    final (s, pump, tank) = await _table(tester);
    final a = s.a as Assembly;
    await tester.tapAt(_on(tester, s, pump.pos + const V3(20, 35, 0)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connect with pipe'));
    await tester.pumpAndSettle();
    await tester.tapAt(_on(tester, s, tank.pos + const V3(0, 130, 0)));
    await tester.pumpAndSettle();
    expect(a.runs.length, 1);
    expect(a.group(pump.uid), contains(tank.uid));
    sound(a);
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(a.parts.length, 2);
  });

  testWidgets('pull a pipe out of a joint, then move the tank: the pump stays and the pipe follows', (tester) async {
    final (s, pump, tank) = await _table(tester);
    final a = s.a as Assembly;
    await tester.tapAt(_on(tester, s, pump.pos + const V3(20, 35, 0)));
    await tester.pump(const Duration(milliseconds: 500));
    final from = _on(tester, s, pump.worldPos(pump.port('discharge'))), to = _on(tester, s, tank.worldPos(tank.port('inlet')));
    final g = await tester.startGesture(from);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(a.runs.values.single, (End(pump.uid, 'discharge'), End(tank.uid, 'inlet')));

    final p0 = a.parts[pump.uid]!.pos, t0 = a.parts[tank.uid]!.pos;
    final grab = _on(tester, s, t0 + const V3(0, 130, 0));
    final h = await tester.startGesture(grab);
    for (var i = 1; i <= 10; i++) {
      await h.moveTo(grab + const Offset(9, -4) * i.toDouble());
      await tester.pump(const Duration(milliseconds: 16));
    }
    await h.up();
    await tester.pumpAndSettle();
    expect((a.parts[tank.uid]!.pos - t0).length, greaterThan(20));
    expect((a.parts[pump.uid]!.pos - p0).length, 0);
    expect(a.runs.length, 1);
    sound(a);
    await tester.pump(const Duration(seconds: 7));
  });
}

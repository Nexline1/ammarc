// Run on the screen: it starts, a tap on the valve stops it, the tank fills and stops the pump.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/routing.dart';
import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('run, shut the valve, open it, fill the tank, stop', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
    await tester.pump(const Duration(milliseconds: 500));
    final s = tester.state(find.byType(WorkshopView)) as dynamic;
    s.now = () => tester.binding.clock.now();
    final a = s.a as Assembly;
    final tank = a.add('steel-tank', const V3(-420, 0, 0)), pump = a.add('centrifugal-pump', V3.zero), rec = a.add('air-receiver', const V3(250, 0, 260)), valve = a.add('gate-valve', V3.zero);
    a.join(End(valve.uid, 'b'), End(pump.uid, 'suction'));
    expect(a.connect(End(tank.uid, 'nozzle'), End(valve.uid, 'a')), isNull);
    expect(a.connect(End(pump.uid, 'discharge'), End(rec.uid, 'inlet')), isNull);
    s.showAll();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Run'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Water goes from the steel tank'), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect((s.level as Map)[rec.uid] as double, greaterThan(0.15));

    final stage = tester.getTopLeft(find.byKey(const ValueKey('stage')));
    await tester.tapAt(stage + (s.toScreen(valve.pos) as Offset));
    await tester.pump();
    expect(valve.closed || a.parts[valve.uid]!.closed, isTrue);
    expect(find.textContaining('The gate valve is closed'), findsOneWidget);
    final held = (s.level as Map)[rec.uid];
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect((s.level as Map)[rec.uid], held);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(stage + (s.toScreen(valve.pos) as Offset));
    await tester.pump();
    for (var i = 0; i < 400; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('so the pump stopped'), findsOneWidget);
    await tester.tap(find.byTooltip('Run'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Stop'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop'));
    await tester.pumpAndSettle();
    expect(s.sim, isNull);
  });
}

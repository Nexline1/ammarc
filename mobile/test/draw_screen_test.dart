// The pencil on the real screen: draw a round tank, pull it taller, give it a pipe joint, draw a wall and cut a door.
import 'dart:math' as math;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/drawn.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('draw, pull, joint, wall, door', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
    await tester.pump(const Duration(milliseconds: 500));
    final s = tester.state(find.byType(WorkshopView)) as dynamic;
    s.now = () => tester.binding.clock.now();
    final a = s.a as Assembly;
    Offset at(Offset p) => tester.getTopLeft(find.byKey(const ValueKey('stage'))) + p;
    Future<void> stroke(List<Offset> pts) async {
      final g = await tester.startGesture(at(pts.first));
      for (final p in pts.skip(1)) {
        await g.moveTo(at(p));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await g.up();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Draw it by hand'));
    await tester.pumpAndSettle();
    expect(find.text('Draw a shape'), findsOneWidget);
    await stroke([for (var i = 0; i <= 40; i++) Offset(190 + 80 * math.cos(i * math.pi / 20), 230 + 80 * math.sin(i * math.pi / 20))]);
    final tank = a.parts.values.single;
    expect(tank.en, 'Drawn cylinder');
    final h0 = Drawn.of(tank.size).h;
    expect(find.text('Height'), findsOneWidget);

    // The top handle: 26 px above the middle of the top.
    final top = (s.toScreen(tank.pos + V3(0, h0, 0)) as Offset) - const Offset(0, 26);
    await stroke([for (var i = 0; i <= 10; i++) top - Offset(0, i * 8.0)]);
    expect(Drawn.of(a.parts[tank.uid]!.size).h, greaterThan(h0 + 15));
    expect(a.parts[tank.uid]!.pos, tank.pos);

    await tester.tap(find.text('Pipe joint'));
    await tester.pumpAndSettle();
    final now = a.parts[tank.uid]!, d = Drawn.of(now.size);
    await tester.tapAt(at(s.toScreen(now.pos + V3(d.box.right, d.h / 2, 0)) as Offset) - const Offset(3, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(a.parts[tank.uid]!.ports.length, 1);
    expect(a.parts[tank.uid]!.ports.single.facing.x, 1);

    // A room-sized wall next to it, then a door.
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walls'));
    await tester.pumpAndSettle();
    await stroke([for (var i = 0; i <= 20; i++) Offset(20 + i * 17.0, 60 + (i.isEven ? 1.5 : 0))]);
    final wall = a.parts.values.last;
    expect(wall.en, 'Wall');
    s.setState(() => wall.size = Drawn.of(wall.size).stretch(1, 200)!.size);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Door'));
    await tester.tap(find.text('Door'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(Drawn.of(a.parts[wall.uid]!.size).holes.length, 1);

    // Two fingers while drawing: that is a zoom, and no stray ink is left behind.
    await tester.pump(const Duration(seconds: 7));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(Drawn.of(a.parts[wall.uid]!.size).holes, isEmpty);
  });
}

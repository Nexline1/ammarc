// The drawing page with real touches: a line starts at once, a second finger never loses it, holding still tidies it,
// and the eraser rubs out lines on his own page.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:ammarc/board.dart';
import 'package:ammarc/models.dart';
import 'package:ammarc/raster.dart';
import 'package:ammarc/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<dynamic> _page(WidgetTester tester, Tool tool) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = AppState.i;
  s.project = Project(id: 'p1', name: 'x', updatedAt: 1);
  s.tool = tool;
  s.ink = 0;
  await tester.pumpWidget(const MaterialApp(home: BoardView()));
  final b = tester.state(find.byType(BoardView)) as dynamic;
  final page = (await tester.runAsync(() async {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels((await rgba(await decode(await blankBoard('3:4')))), 1152, 1536, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }))!;
  s.project!.versions.add(Version(id: 'v1', file: 'blank.png', note: 'blank', parent: null, at: 1));
  s.project!.current = 'v1';
  b.baseFile = 'blank.png'; // already loaded: nothing to fetch in a test
  b.base = page;
  s.update();
  await tester.pump();
  return b;
}

/// There is no server in a test: let the autosave find nothing open and stop trying.
Future<void> _end(WidgetTester tester) async {
  AppState.i.project = null;
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 12));
}

List<Mark> get _marks => AppState.i.project!.scene.marks;

void main() {
  testWidgets('a line starts where he touches and is kept as he drew it', (tester) async {
    final b = await _page(tester, Tool.sketch);
    final g = await tester.startGesture(const Offset(100, 200));
    await g.moveBy(const Offset(3, 0));
    expect(b.draft, isNotNull, reason: 'no waiting for the gesture to be sure');
    for (var i = 0; i < 20; i++) {
      await g.moveBy(Offset(6, i.isEven ? 9 : -9));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    final m = _marks.single;
    expect(m.type, 'sketch');
    expect(m.color, 'black');
    final start = b.screen(Offset(m.points.first[0], m.points.first[1])) as Offset;
    expect((start - const Offset(100, 200)).distance, lessThan(1));
    await _end(tester);
  });

  testWidgets('a second finger zooms and keeps the line; a stray dot is dropped', (tester) async {
    await _page(tester, Tool.sketch);
    final a = await tester.startGesture(const Offset(80, 200), pointer: 1);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(12, 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final b = await tester.startGesture(const Offset(300, 400), pointer: 2);
    await b.moveBy(const Offset(20, 20));
    await a.moveBy(const Offset(-20, -20));
    await b.up();
    await a.up();
    await tester.pump(const Duration(seconds: 1));
    expect(_marks, hasLength(1));

    final c = await tester.startGesture(const Offset(100, 100), pointer: 3);
    final d = await tester.startGesture(const Offset(200, 300), pointer: 4);
    await c.moveBy(const Offset(-30, -30));
    await d.moveBy(const Offset(30, 30));
    await c.up();
    await d.up();
    await tester.pump(const Duration(seconds: 1));
    expect(_marks, hasLength(1), reason: 'a pinch leaves nothing behind');
    await _end(tester);
  });

  testWidgets('holding still at the end makes it straight, and it still follows his finger', (tester) async {
    await _page(tester, Tool.sketch);
    final g = await tester.startGesture(const Offset(80, 200));
    for (var i = 0; i < 30; i++) {
      await g.moveBy(Offset(7, i.isEven ? 1.5 : -1.2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(0, 90));
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    final p = _marks.single.points;
    expect(p, hasLength(2));
    expect(p.last[1] - p.first[1], greaterThan(100));
    await _end(tester);
  });

  testWidgets('a tap is a dot; the eraser rubs out what it crosses, and one undo brings it back', (tester) async {
    await _page(tester, Tool.sketch);
    await tester.tapAt(const Offset(120, 120));
    await tester.pump(const Duration(seconds: 1));
    expect(_marks.single.points, hasLength(1));
    for (final y in [200.0, 240.0]) {
      await tester.dragFrom(Offset(80, y), const Offset(200, 0));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(_marks, hasLength(3));
    AppState.i.tool = Tool.eraser;
    final g = await tester.startGesture(const Offset(180, 180));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 8));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    expect(_marks, hasLength(1), reason: 'both lines gone, the dot stays, and no "remove this" mark is left');
    AppState.i.undo();
    expect(_marks, hasLength(3));
    await _end(tester);
  });

  test('his drawing is in the picture the image model gets, his pointers are not', () async {
    final page = await decode(await blankBoard('1:1'));
    Mark at(String type, double y) => Mark(uid: type, type: type, points: [[100, y], [1400, y]], width: 20, color: type == 'sketch' ? 'black' : null);
    final px = await rgba(await compose(page, Scene(marks: [at('sketch', 400), at('pen', 900)]), marks: 'sketch'));
    int red(int y) => px[(y * 1536 + 700) * 4];
    expect(red(400), lessThan(60));
    expect(red(900), 255);
    final again = Scene.fromJson(jsonDecode(jsonEncode((Scene(marks: [at('sketch', 1)])..drawing = true).toJson())));
    expect((again.drawing, again.marks.single.color), (true, 'black'));
  });
}

// Paint and condition: the right faces change colour, they are saved, and the picture is told about them.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/drawn.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:ammarc/workshop/surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('paint covers the body and leaves the rest', () {
    final v = partById('gate-valve').build('DN100'), blue = dressed(v, 'blue', null);
    expect(v.faces.any((f) => f.color == fireRed), isTrue);
    expect(blue.faces.any((f) => f.color == fireRed), isFalse);
    expect(blue.faces.any((f) => f.color == copper), isTrue); // stem and wheel
    expect(dressed(v, null, null), same(v));
    expect(partById('concrete-plinth').build('standard').skin, Skin.concrete);
    expect(v.skin, Skin.clean);
    final wall = partById('wall-plain').build('standard');
    expect(dressed(wall, 'green', null).faces.first.color, isNot(wall.faces.first.color));
  });

  test('saved, and said in the description', () {
    final a = Assembly();
    a.add('steel-tank', V3.zero)
      ..paint = 'green'
      ..wear = 'rust';
    final b = Assembly()..loadJson(a.toJson());
    expect(b.parts.values.single.paint, 'green');
    expect(b.describe(), contains('painted green, heavily rusted'));
    expect(drawnColours.containsKey('green'), isTrue);
  });

  testWidgets('sheet', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    await tester.runAsync(() async {
      final rec = ui.PictureRecorder(), c = Canvas(rec)..drawRect(const Rect.fromLTWH(0, 0, 1600, 1200), Paint()..color = const Color(0xFFC4C0B6));
      var i = 0;
      for (final id in ['centrifugal-pump', 'gate-valve', 'steel-tank', 'wall-plain']) {
        for (final (paint, wear) in [(null, null), ('blue', null), (null, 'used'), (null, 'rust')]) {
          final m = dressed(partById(id).build(partById(id).defaultSize), paint, wear), cam = Camera(IsoView.frontRight), b = m.projectedBounds(cam);
          final k = 260 / b.longestSide;
          m.paint(c, cam, origin: Offset(200.0 + i % 4 * 400, 150.0 + i ~/ 4 * 300) - b.center * k, scale: k);
          i++;
        }
      }
      final im = await rec.endRecording().toImage(1600, 1200);
      File('$out/surface.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  });
}

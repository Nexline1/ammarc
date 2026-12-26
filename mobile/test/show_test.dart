// The files a build leaves as: counted right, closed solids facing outwards, and readable by other programs.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:ammarc/workshop/show.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('parts list puts the same part, size and spec on one line', () {
    final a = Assembly();
    a.add('straight-pipe', V3.zero);
    a.add('straight-pipe', const V3(0, 0, 90)).mat = 'Carbon steel';
    a.add('straight-pipe', const V3(0, 0, 180)).mat = 'Carbon steel';
    expect([for (final r in takeoff(a)) (r.qty, r.spec)], [(1, ''), (2, 'Carbon steel')]);
    final csv = partsCsv(a, arabic: true);
    expect(csv.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(csv.sublist(3)).split('\r\n').length, 3);
  });

  test('STL is a solid in millimetres', () {
    final a = Assembly()..add('drawn', V3.zero, size: partById('drawn').defaultSize); // a 50 cm cube
    final d = ByteData.sublistView(stl(a)), n = d.getUint32(80, Endian.little);
    expect(d.lengthInBytes, 84 + 50 * n);
    var vol = 0.0;
    for (var i = 0; i < n; i++) {
      double f(int k) => d.getFloat32(84 + i * 50 + 12 + k * 4, Endian.little);
      vol += (f(0) * (f(4) * f(8) - f(5) * f(7)) - f(1) * (f(3) * f(8) - f(5) * f(6)) + f(2) * (f(3) * f(7) - f(4) * f(6))) / 6;
    }
    expect(vol, closeTo(500.0 * 500 * 500, 500.0 * 500 * 5)); // positive: the faces look outwards
  });

  test('GLB is well formed', () {
    final a = Assembly();
    a.add('centrifugal-pump', V3.zero);
    a.add('steel-tank', const V3(200, 0, 0));
    final b = glb(a), d = ByteData.sublistView(b), len = d.getUint32(12, Endian.little);
    expect(d.getUint32(0, Endian.little), 0x46546C67);
    expect(d.getUint32(8, Endian.little), b.length);
    final j = jsonDecode(utf8.decode(b.sublist(20, 20 + len))) as Map<String, dynamic>, bin = d.getUint32(20 + len, Endian.little);
    expect(j['nodes'], hasLength(2));
    expect((j['buffers'] as List).single['byteLength'], bin);
    expect((j['bufferViews'] as List).fold<int>(0, (s, v) => s + ((v as Map)['byteLength'] as int)), bin);
    const out = String.fromEnvironment('OUT');
    if (out.isNotEmpty) File('$out/build.glb').writeAsBytesSync(b);
  });

  testWidgets('film and proposal', (tester) async {
    await tester.runAsync(() async {
      Future<ui.Image> shot(int i) {
        final r = ui.PictureRecorder();
        Canvas(r)
          ..drawColor(const Color(0xFFF4EEDF), BlendMode.src)
          ..drawCircle(Offset(10.0 + i * 5, 30), 9, Paint()..color = const Color(0xFFE8743A));
        return r.endRecording().toImage(80, 60);
      }

      final g = img.decodeGif(await film(6, shot))!;
      expect(g.numFrames, 6);
      final p = g.frames[3].getPixel(25, 30);
      expect([p.r, p.g, p.b], [closeTo(232, 16), closeTo(116, 16), closeTo(58, 16)]);
      final a = Assembly();
      a.add('centrifugal-pump', V3.zero);
      final pdf = await proposal(a, title: 'Pump', arabic: false, picture: await shot(1), apart: await shot(2));
      expect(latin1.decode(pdf), contains('/Count 3'));
    });
  });
}

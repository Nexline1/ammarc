// The big shelf: every part is sound, findable, and the new machines run.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/flow.dart';
import 'package:ammarc/workshop/gallery.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every joint sits on the part it belongs to, and faces away from it', () {
    final blocked = <String>[]; // something of its own in the way of the next flange
    for (final p in parts) {
      for (final s in p.sizes) {
        final pts = [for (final f in p.build(s).faces) ...f.pts];
        double most(double Function(V3) f) => pts.map(f).reduce((a, b) => a > b ? a : b);
        for (final q in p.ports(s)) {
          final near = pts.map((v) => (v - q.pos).length).reduce((a, b) => a < b ? a : b);
          expect(near, lessThan(q.type == PortType.section ? 170 : 110), reason: '${p.id} $s ${q.id}');
          if (q.type == PortType.flangeFace && p.words != null) {
            final past = most((v) => ((v - q.pos) - q.facing * (v - q.pos).dot(q.facing)).length < flangeOd(q.size) * 0.5 ? (v - q.pos).dot(q.facing) : -1);
            if (past > 0.5) blocked.add('${p.id} $s ${q.id}: $past');
          }
        }
      }
    }
    expect(blocked, isEmpty);
  });

  test('ids are unique, and the server knows the same ones', () {
    expect(parts.map((p) => p.id).toSet().length, parts.length);
    final ts = File('../shared/types.ts').readAsStringSync();
    final list = ts.substring(ts.indexOf('WORKSHOP_PARTS = ['), ts.indexOf('export const RecogniseRequest'));
    for (final m in RegExp("'([a-z0-9-]+)'").allMatches(list)) {
      expect(partsById.containsKey(m[1]), isTrue, reason: m[1]);
    }
  });

  test('search in both languages, with everyday words', () {
    String? first(String q) => findParts(q, parts).firstOrNull?.id;
    expect(findParts('valves', parts).length, greaterThan(7));
    expect(first('compressor'), 'air-compressor');
    expect(first('كمبريسور'), 'air-compressor');
    expect(findParts('خزان ماي', parts).map((p) => p.id), contains('vertical-tank'));
    expect(findParts('الأنبوب', parts), isNotEmpty);
    expect(findParts('e-stop', parts).single.id, 'push-button-station');
    expect(findParts('zzz', parts), isEmpty);
  });

  test('lengths of tray, conveyor and wall join; different ones do not', () {
    final a = Assembly();
    final t1 = a.add('cable-tray', V3.zero), t2 = a.add('cable-tray', const V3(600, 0, 300)), w = a.add('wall-plain', const V3(0, 0, 900));
    expect(a.attach(t2.uid, t1.uid), isNotNull);
    expect(a.attach(w.uid, t1.uid), isNull);
  });

  test('a compressor fills a receiver; an exchanger keeps its two sides apart', () {
    final a = Assembly();
    final c = a.add('air-compressor', V3.zero), v = a.add('ball-valve', const V3(400, 0, 0)), r = a.add('air-receiver', const V3(700, 0, 0));
    r.size = v.size = 'DN50';
    expect(a.attach(v.uid, c.uid), isNotNull);
    expect(a.attach(r.uid, v.uid), isNotNull);
    final sim = simulate(a);
    expect(sim.ok, isTrue, reason: '${sim.problems}');
    expect(sim.fills[r.uid], 1);
    expect(sim.air, contains(v.uid));

    final b = Assembly();
    final p = b.add('sump-pump', V3.zero), x = b.add('plate-exchanger', const V3(600, 0, 0));
    x.size = p.size = 'DN50';
    b.join(End(x.uid, 't-in'), End(p.uid, 'discharge'));
    final s = simulate(b);
    expect(s.ok, isTrue, reason: '${s.problems}');
    expect(s.legs.map((l) => '${l.from}>${l.to}'), contains('t-in>t-out'));
    expect(s.legs.any((l) => l.to.startsWith('s-')), isFalse);
  });

  // A sheet of every new part to look at: OUT=dir flutter test … (skipped otherwise).
  testWidgets('sheet', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    await tester.runAsync(() async {
      final mine = [for (final p in parts) if (p.words != null) p];
      for (var page = 0; page * 20 < mine.length; page++) {
        final rec = ui.PictureRecorder(), c = Canvas(rec)..drawRect(const Rect.fromLTWH(0, 0, 1500, 1200), Paint()..color = const Color(0xFFF4EDDC));
        for (final (i, p) in mine.skip(page * 20).take(20).indexed) {
          c.save();
          c.translate(i % 5 * 300.0, i ~/ 5 * 300.0);
          PartPainter(p.build(p.defaultSize), IsoView.frontRight, ports: p.ports(p.defaultSize)).paint(c, const Size(290, 290));
          c.restore();
        }
        final im = await rec.endRecording().toImage(1500, 1200);
        File('$out/sheet$page.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }
    });
  });
}

// The files that take a build out of the app: parts list, proposal on paper, 3D files for CAD, and a short film.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../export.dart' show jpg, pdfOf;
import 'assembly.dart';
import 'flow.dart' show Words;
import 'iso.dart';
import 'parts.dart';
import 'surface.dart';

// ---------- parts list ----------
typedef TakeoffRow = ({int qty, String en, String ar, String size, String spec});

/// What to order: the same part in the same size and spec on one line, then the bolt sets and welds the joints need.
List<TakeoffRow> takeoff(Assembly a) {
  final parts = <(String, String, String, String), int>{}, joints = <(String, String, String, String), int>{};
  for (final p in a.parts.values) {
    final spec = [if (p.mat != null) p.mat!, if (p.sch != null) p.sch!, if (p.paint != null) 'painted ${p.paint}'].join(', ');
    parts.update((p.en, p.ar, p.def.label(p.size), spec), (v) => v + 1, ifAbsent: () => 1);
  }
  for (final j in a.joins) {
    final x = a.parts[j.a.uid]!.port(j.a.port), y = a.parts[j.b.uid]!.port(j.b.port);
    final bolted = x.type == PortType.flangeFace && y.type == PortType.flangeFace;
    if (!bolted && x.type != PortType.pipeEnd && y.type != PortType.pipeEnd) continue;
    joints.update(bolted ? ('Bolt set and gasket', 'طقم براغي وقاسكيت', x.size, '') : ('Pipe weld', 'لحام بايب', x.size, ''), (v) => v + 1, ifAbsent: () => 1);
  }
  return [for (final m in [parts, joints]) for (final MapEntry(key: (en, ar, size, spec), value: q) in m.entries) (qty: q, en: en, ar: ar, size: size, spec: spec)];
}

List<List<String>> _table(Assembly a, bool arabic) => [
      arabic ? ['رقم', 'القطعة', 'المقاس', 'المواصفة', 'العدد'] : ['No.', 'Part', 'Size', 'Spec', 'Qty'],
      for (final (i, r) in takeoff(a).indexed) ['${i + 1}', arabic ? r.ar : r.en, r.size, r.spec, '${r.qty}'],
    ];

/// Opens in Excel: the mark at the start makes it read the Arabic right. A name starting like a formula is kept as text.
Uint8List partsCsv(Assembly a, {required bool arabic}) {
  String q(String s) => '"${RegExp(r'^[=+\-@]').hasMatch(s) ? "'" : ''}${s.replaceAll('"', '""')}"';
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(_table(a, arabic).map((r) => r.map(q).join(',')).join('\r\n'))]);
}

// ---------- 3D files ----------
/// A part's faces where they stand on the table, as triangles that all wind outwards, with a normal per corner.
Iterable<(Face, List<V3>, List<V3>)> _triangles(Placed p) sync* {
  for (final f in dressed(p.def.build(p.size), p.paint, p.wear).faces) {
    final w = [for (final v in f.pts) p.out(v) + p.pos], out = p.out(f.normal);
    final n = f.normals == null ? List.filled(w.length, out) : [for (final v in f.normals!) p.out(v)];
    for (var i = 1; i + 1 < w.length; i++) {
      final c = (w[i] - w[0]).cross(w[i + 1] - w[0]);
      if (c.length < 1e-6) continue;
      final o = c.dot(out) < 0 ? [0, i + 1, i] : [0, i, i + 1];
      yield (f, [for (final k in o) w[k]], [for (final k in o) n[k]]);
    }
  }
}

/// STL: millimetres, z up, the way CAD and 3D printers expect it. This format has no colours.
Uint8List stl(Assembly a) {
  final t = [for (final p in a.parts.values) for (final (_, pts, _) in _triangles(p)) pts];
  final d = ByteData(84 + 50 * t.length)..setUint32(80, t.length, Endian.little);
  var at = 84;
  for (final pts in t) {
    final n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).unit;
    for (final v in [n, for (final p in pts) p * 10]) {
      for (final x in [v.x, -v.z, v.y]) {
        d.setFloat32(at, x, Endian.little);
        at += 4;
      }
    }
    at += 2;
  }
  return d.buffer.asUint8List();
}

/// GLB: metres, y up, in colour, every part a named object. Blender, SketchUp and PowerPoint open it.
Uint8List glb(Assembly a) {
  final bin = BytesBuilder(), views = <Object>[], accessors = <Object>[], meshes = <Object>[], nodes = <Object>[], materials = <Object>[];
  final known = <(int, double), int>{};

  int accessor(List<V3> v, {bool box = false}) {
    final d = Float32List(v.length * 3);
    final lo = [double.infinity, double.infinity, double.infinity], hi = [-double.infinity, -double.infinity, -double.infinity];
    for (final (i, p) in v.indexed) {
      for (final (k, x) in [p.x, p.y, p.z].indexed) {
        d[i * 3 + k] = x;
        lo[k] = math.min(lo[k], d[i * 3 + k]);
        hi[k] = math.max(hi[k], d[i * 3 + k]);
      }
    }
    views.add({'buffer': 0, 'byteOffset': bin.length, 'byteLength': d.lengthInBytes, 'target': 34962});
    bin.add(d.buffer.asUint8List());
    accessors.add({'bufferView': views.length - 1, 'componentType': 5126, 'count': v.length, 'type': 'VEC3', if (box) 'min': lo, if (box) 'max': hi});
    return accessors.length - 1;
  }

  int material(Face f) => known.putIfAbsent((f.color.toARGB32(), f.opacity), () {
        double lin(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
        final c = f.color, metal = finishOf(c) == Finish.metal;
        materials.add({
          'pbrMetallicRoughness': {'baseColorFactor': [lin(c.r), lin(c.g), lin(c.b), f.opacity], 'metallicFactor': metal ? 0.6 : 0, 'roughnessFactor': metal ? 0.4 : 0.7},
          'doubleSided': true,
          if (f.opacity < 1) 'alphaMode': 'BLEND',
        });
        return materials.length - 1;
      });

  for (final p in a.parts.values) {
    final by = <int, (List<V3>, List<V3>)>{};
    for (final (f, pts, n) in _triangles(p)) {
      final g = by.putIfAbsent(material(f), () => (<V3>[], <V3>[]));
      g.$1.addAll(pts.map((v) => v * 0.01));
      g.$2.addAll(n.map((v) => v.unit));
    }
    if (by.isEmpty) continue;
    meshes.add({'primitives': [for (final MapEntry(key: m, value: g) in by.entries) {'attributes': {'POSITION': accessor(g.$1, box: true), 'NORMAL': accessor(g.$2)}, 'material': m}]});
    nodes.add({'mesh': meshes.length - 1, 'name': '${p.en} ${p.def.label(p.size)}'});
  }

  final data = bin.toBytes();
  final json = utf8.encode(jsonEncode({
    'asset': {'version': '2.0', 'generator': 'Ammarc'}, 'scene': 0, 'scenes': [{'nodes': [for (var i = 0; i < nodes.length; i++) i]}],
    'nodes': nodes, 'meshes': meshes, 'materials': materials, 'accessors': accessors, 'bufferViews': views, 'buffers': [{'byteLength': data.length}],
  }));
  final pad = (4 - json.length % 4) % 4;
  final out = BytesBuilder();
  void words(List<int> w) {
    final d = ByteData(w.length * 4);
    for (final (i, v) in w.indexed) {
      d.setUint32(i * 4, v, Endian.little);
    }
    out.add(d.buffer.asUint8List());
  }

  words([0x46546C67, 2, 28 + json.length + pad + data.length, json.length + pad, 0x4E4F534A]);
  out..add(json)..add(List.filled(pad, 0x20));
  words([data.length, 0x004E4942]);
  out.add(data);
  return out.toBytes();
}

// ---------- film ----------
/// A looping GIF: it plays by itself in WhatsApp, email and slides, with nothing to install. One palette for the
/// whole film (from two of its frames), so colours don't flicker.
// ponytail: GIF is 256 colours and has no sound; MP4 needs a different recorder on each platform. Add it if he asks.
Future<Uint8List> film(int frames, Future<ui.Image> Function(int) shot, {int delay = 8, void Function(double)? progress}) async {
  Future<img.Image> take(int i) async {
    final im = await shot(i), raw = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final out = img.Image.fromBytes(width: im.width, height: im.height, bytes: raw.buffer, numChannels: 4).convert(numChannels: 3);
    im.dispose();
    return out;
  }

  final a = await take(0), b = await take(frames ~/ 3);
  final both = img.Image(width: a.width, height: a.height * 2);
  img.compositeImage(both, a);
  img.compositeImage(both, b, dstY: a.height);
  final q = img.NeuralQuantizer(both, samplingFactor: 6);
  final near = Int16List(32768)..fillRange(0, 32768, -1); // the nearest palette colour, remembered per 15-bit colour
  final gif = img.GifEncoder(delay: delay);
  for (var i = 0; i < frames; i++) {
    final rgb = await take(i), px = rgb.getBytes();
    final to = img.Image(width: rgb.width, height: rgb.height, numChannels: 1, palette: q.palette), idx = to.getBytes();
    for (var p = 0, o = 0; o < idx.length; o++, p += 3) {
      final k = (px[p] >> 3) << 10 | (px[p + 1] >> 3) << 5 | px[p + 2] >> 3;
      if (near[k] < 0) near[k] = q.getColorIndexRgb(px[p], px[p + 1], px[p + 2]);
      idx[o] = near[k];
    }
    gif.addFrame(to, duration: delay);
    progress?.call((i + 1) / frames);
    await Future<void>.delayed(Duration.zero); // let the screen breathe
  }
  return gif.finish()!;
}

// ---------- proposal ----------
/// A4 pages to hand to a manager or contractor: the picture and the facts, the parts list, the build taken apart.
Future<Uint8List> proposal(Assembly a, {required String title, required bool arabic, required ui.Image picture, ui.Image? apart, Words? works}) async {
  const w = 1240.0, h = 1754.0, pad = 110.0, wide = w - pad * 2, ink = Color(0xFF23211D), soft = Color(0xFF6B655A);
  String t(String en, String ar) => arabic ? ar : en;
  TextPainter text(String s, double size, {FontWeight weight = FontWeight.w400, Color color = ink, double width = wide, int? lines}) => TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: 'Inter', fontFamilyFallback: const ['IBM Plex Sans Arabic', 'Noto Sans Arabic'], fontSize: size, fontWeight: weight, height: 1.4, color: color)),
        textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
        maxLines: lines,
        ellipsis: lines == null ? null : '…',
      )..layout(minWidth: width, maxWidth: width);

  final day = DateTime.now().toIso8601String().substring(0, 10), sheets = <ui.Image>[];
  Future<void> page(void Function(Canvas) draw) async {
    final r = ui.PictureRecorder(), c = Canvas(r)..drawColor(Colors.white, BlendMode.src);
    c.drawRect(Rect.fromLTWH(arabic ? w - pad - 70 : pad, 84, 70, 8), Paint()..color = const Color(0xFFC8632B));
    draw(c);
    text('Ammarc · $day · ${t('Concept, not an engineered design. Check sizes and loads before work starts.', 'فكرة، مو تصميم هندسي. تأكدوا من المقاسات والأحمال قبل الشغل.')} · ${sheets.length + 1}', 19, color: soft, lines: 1).paint(c, const Offset(pad, h - 80));
    sheets.add(await r.endRecording().toImage(w.toInt(), h.toInt()));
  }

  void show(Canvas c, ui.Image im, Rect box) {
    final k = math.min(box.width / im.width, box.height / im.height);
    final to = Rect.fromCenter(center: box.center, width: im.width * k, height: im.height * k);
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(to, const Radius.circular(20)));
    c.drawImageRect(im, Offset.zero & Size(im.width.toDouble(), im.height.toDouble()), to, Paint()..filterQuality = FilterQuality.high);
    c.restore();
  }

  final [x, y, z] = [for (final v in a.extent()) (v / 100).toStringAsFixed(2)];
  await page((c) {
    final head = text(title, 54, weight: FontWeight.w800, lines: 2)..paint(c, const Offset(pad, 116));
    final high = wide * picture.height / picture.width;
    var top = 150 + head.height;
    show(c, picture, Rect.fromLTWH(pad, top, wide, high));
    top += high + 44;
    for (final (label, value) in [
      (t('Overall size', 'المقاس الكلي'), t('$x m wide, $z m deep, $y m high', 'العرض $x م، العمق $z م، الارتفاع $y م')),
      (t('Parts', 'القطع'), '${a.parts.length}'),
      if (works != null) (t('How it works', 'كيف يشتغل'), arabic ? works.ar : works.en),
    ]) {
      final v = text(value, 27, width: wide - 280);
      text(label, 24, weight: FontWeight.w700, color: soft, width: 260).paint(c, Offset(arabic ? w - pad - 260 : pad, top + 2));
      v.paint(c, Offset(arabic ? pad : pad + 280, top));
      top += v.height + 20;
    }
  });

  const cols = [60.0, 330.0, 350.0, 200.0, 80.0];
  // Draws one line of the table at [top] and says where the next one starts; without a canvas it only measures.
  double row(Canvas? c, double top, List<String> cells, {bool head = false}) {
    var left = 0.0, tall = 0.0;
    for (final (i, s) in cells.indexed) {
      final p = text(s, head ? 21 : 23, weight: head ? FontWeight.w700 : FontWeight.w400, color: head ? soft : ink, width: cols[i] - 16);
      if (c != null) p.paint(c, Offset(arabic ? w - pad - left - cols[i] + 16 : pad + left, top + 12));
      tall = math.max(tall, p.height);
      left += cols[i];
    }
    final end = top + tall + 24;
    c?.drawLine(Offset(pad, end), Offset(w - pad, end), Paint()..color = const Color(0xFFDDD5C4)..strokeWidth = 2);
    return end;
  }

  final [names, ...table] = _table(a, arabic);
  for (var next = 0; next < table.length;) {
    await page((c) {
      text(t('Parts list', 'قائمة القطع'), 40, weight: FontWeight.w800).paint(c, const Offset(pad, 116));
      var top = row(c, 200, names, head: true);
      final first = next;
      while (next < table.length && (next == first || row(null, top, table[next]) < h - 130)) {
        top = row(c, top, table[next++]);
      }
    });
  }
  if (apart != null) {
    await page((c) {
      text(t('How it goes together', 'كيف يتركب'), 40, weight: FontWeight.w800).paint(c, const Offset(pad, 116));
      show(c, apart, const Rect.fromLTWH(pad, 210, wide, h - 360));
    });
  }
  return pdfOf([for (final s in sheets) (jpeg: await jpg(s, quality: 88), w: s.width, h: s.height, pw: 595.0, ph: 842.0)]);
}

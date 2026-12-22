// The 14 Workshop parts from docs/workshop-plan.md, built from primitives at real size (cm), in their material
// colours, each with its typed ports in part space. Pipe parts come in DN50 / DN100 / DN150.
import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'drawn.dart' show drawnPart;
import 'iso.dart';

part 'more_parts.dart';

// ---------- materials (plan §3) ----------
const galvanised = Color(0xFF9AA3AD);
const aluminium = Color(0xFFC9D0D8);
const safetyYellow = Color(0xFFF5B800);
const copper = Color(0xFFB8733D);
const rubber = Color(0xFF2B2B2B);
const fireRed = Color(0xFFAF2B1E);
const glass = Color(0xFFA9D6E5);
const ductInside = Color(0xFF4A5058);
const steelDark = Color(0xFF5B6168); // black-painted / cast steel
const structural = Color(0xFF6E7C8A); // painted structural steel
const concrete = Color(0xFFB9B3A6);
const chequer = Color(0xFF8E959C); // chequer plate
const motorBlue = Color(0xFF2F6FA8);
const pumpGrey = Color(0xFF55708A);
const receiverGreen = Color(0xFF4E7D5B);
const safetyGreen = Color(0xFF2E9E5B);
const brass = Color(0xFFC9A54A);
const refractory = Color(0xFFC86A3A);
const carbon = Color(0xFF2A2A2C);
const castIron = Color(0xFF4A4D52);
const alu = Color(0xFFD5DADF); // bright aluminium rod

// ---------- ports (plan §2) ----------
enum PortType { pipeEnd, flangeFace, ductOpening, doorFrame, deckEdge, railPost, ladderTop, beamFlange, hook, boltPlate, section }

enum Family { pipework, ductwork, platform, lifting, structure, equipment, electric, building }

extension PortTypeInfo on PortType {
  String get label => const ['pipe end', 'flange face', 'duct opening', 'door frame', 'deck edge', 'rail joint', 'ladder top', 'beam end', 'hook', 'bolted plate', 'section joint'][index];
  String get ar => const ['طرف بايب', 'وجه فلنجة', 'فتحة دكت', 'إطار باب', 'حافة منصة', 'وصلة درابزين', 'راس سلم', 'طرف جسر', 'هوك', 'بليت براغي', 'وصلة امتداد'][index];
  Family get family => switch (this) {
        PortType.pipeEnd || PortType.flangeFace => Family.pipework,
        PortType.ductOpening || PortType.doorFrame => Family.ductwork,
        PortType.deckEdge || PortType.railPost || PortType.ladderTop => Family.platform,
        PortType.beamFlange || PortType.hook => Family.lifting,
        PortType.boltPlate => Family.structure,
        PortType.section => Family.building, // lengths of the same thing: cable tray, conveyor, wall, fence
      };
}

class Port {
  const Port(this.id, this.type, this.size, this.pos, this.facing);
  final String id;
  final PortType type;
  final String size; // 'DN100', '600x600', '45x45', '100', 'post', 'Ø4.8', '45', 'HEB200', '1t'
  final V3 pos; // cm, part space
  final V3 facing; // unit axis
}

class PartDef {
  const PartDef({required this.id, required this.en, required this.ar, required this.family, required this.sizes, required this.label, required this.build, required this.ports, this.first, this.words, this.tags = ''});
  final String id, en, ar;
  final Family family;
  final List<String> sizes; // the sizes he can pick; the first is the default... see [defaultSize]
  final String Function(String size) label; // "DN100 · 200 cm"
  final Mesh Function(String size) build;
  final List<Port> Function(String size) ports;
  final String? words; // what it looks like, for the picture
  final String tags; // other names he might search for
  final String? first; // his own parts: the size seen in the photo
  String get defaultSize => first ?? (sizes.contains('DN100') ? 'DN100' : sizes.first);
}

// ---------- pipe size tables (ISO 4200 OD, ASME B16.9 elbows/tees, EN 1092-1 PN16 flanges, EN 558 s.14) ----------
// Equipment (pump, receiver, stands) comes in the three middle sizes; pipe, fittings and valves in all six.
const _dn = ['DN50', 'DN100', 'DN150'];
const dnAll = ['DN25', 'DN50', 'DN80', 'DN100', 'DN150', 'DN200'];
const _inch = {'DN25': '1"', 'DN50': '2"', 'DN80': '3"', 'DN100': '4"', 'DN150': '6"', 'DN200': '8"'};
/// "DN100 (4")": engineers here say both.
String dnLabel(String dn) => _inch[dn] == null ? dn : '$dn (${_inch[dn]})';
double od(String dn) => const {'DN25': 3.37, 'DN50': 6.03, 'DN80': 8.89, 'DN100': 11.43, 'DN150': 16.83, 'DN200': 21.91}[dn]!;
double elbowA(String dn) => const {'DN25': 3.8, 'DN50': 7.6, 'DN80': 11.4, 'DN100': 15.2, 'DN150': 22.9, 'DN200': 30.5}[dn]!;
double flangeOd(String dn) => const {'DN25': 11.5, 'DN50': 16.5, 'DN80': 20.0, 'DN100': 22.0, 'DN150': 28.5, 'DN200': 34.0}[dn]!;
double flangeLen(String dn) => const {'DN25': 7.0, 'DN50': 9.0, 'DN80': 10.0, 'DN100': 11.0, 'DN150': 12.0, 'DN200': 13.0}[dn]!;
double valveF(String dn) => const {'DN25': 14.0, 'DN50': 15.0, 'DN80': 18.0, 'DN100': 19.0, 'DN150': 21.0, 'DN200': 23.0}[dn]!;
double valveH(String dn) => const {'DN25': 25.0, 'DN50': 32.0, 'DN80': 40.0, 'DN100': 45.0, 'DN150': 58.0, 'DN200': 75.0}[dn]!;
double teeC(String dn) => const {'DN25': 3.8, 'DN50': 6.4, 'DN80': 8.6, 'DN100': 10.5, 'DN150': 14.3, 'DN200': 17.8}[dn]!; // ASME B16.9 centre to end
double wheelD(String dn) => const {'DN25': 12.0, 'DN50': 16.0, 'DN80': 22.0, 'DN100': 25.0, 'DN150': 32.0, 'DN200': 40.0}[dn]!;
int boltCount(String dn) => switch (dn) { 'DN25' || 'DN50' => 4, 'DN200' => 12, _ => 8 };

/// A straight pipe's size is "DN100@237": bore and length in cm. Older builds saved just "DN100" (200 cm).
(String, double) pipeSpec(String s) {
  final i = s.indexOf('@');
  return i < 0 ? (s, 200.0) : (s.substring(0, i), (double.tryParse(s.substring(i + 1)) ?? 200).clamp(0.05, 1200).toDouble());
}
String cm(double v) => v >= 100 ? '${(v / 100).toStringAsFixed(v % 100 == 0 ? 0 : 2)} m' : '${v.round()} cm';

const _px = V3(1, 0, 0), _nx = V3(-1, 0, 0), _py = V3(0, 1, 0), _ny = V3(0, -1, 0), _pz = V3(0, 0, 1), _nz = V3(0, 0, -1);

/// A long round member cut into short slices, so it sorts correctly against things beside it.
List<Face> tube(V3 a, V3 b, double r, Color c, {double slice = 40, bool caps = true, int sides = 14}) {
  final n = math.max(1, ((b - a).length / slice).ceil());
  return [
    for (var i = 0; i < n; i++) ...cylinder(a + (b - a) * (i / n), a + (b - a) * ((i + 1) / n), r, c, sides: sides, caps: caps && n == 1),
    if (caps && n > 1) ...[disc(a, a - b, r, c, sides: sides), disc(b, b - a, r, c, sides: sides)],
  ];
}

/// A long box member cut into slices along its longest side (ladder stringers, beams, rails).
List<Face> bar(V3 c, V3 size, Color color, {double slice = 50}) {
  final long = [size.x, size.y, size.z].reduce(math.max);
  final n = math.max(1, (long / slice).ceil());
  if (n == 1) return box(c, size, color);
  final faces = <Face>[];
  for (var i = 0; i < n; i++) {
    final t = -0.5 + (i + 0.5) / n;
    if (long == size.x) {
      faces.addAll(box(V3(c.x + t * size.x, c.y, c.z), V3(size.x / n, size.y, size.z), color));
    } else if (long == size.y) {
      faces.addAll(box(V3(c.x, c.y + t * size.y, c.z), V3(size.x, size.y / n, size.z), color));
    } else {
      faces.addAll(box(V3(c.x, c.y, c.z + t * size.z), V3(size.x, size.y, size.z / n), color));
    }
  }
  return faces;
}

/// A flange disc with its bolt heads, facing ±x, centred on the x axis at [x0]..[x1].
List<Face> flangeDisc(double x0, double x1, String dn, Color c, {bool bolts = true}) {
  final r = flangeOd(dn) / 2;
  final faces = cylinder(V3(x0, 0, 0), V3(x1, 0, 0), r, c, sides: 20);
  if (bolts) {
    final n = boltCount(dn), br = r - (dn == 'DN200' ? 3.0 : dn == 'DN150' ? 2.6 : 2.0), hx = x1 + 0.9;
    for (var i = 0; i < n; i++) {
      final t = 2 * math.pi * (i + 0.5) / n;
      faces.addAll(cylinder(V3(x1, br * math.cos(t), br * math.sin(t)), V3(hx, br * math.cos(t), br * math.sin(t)), dn == 'DN150' || dn == 'DN200' ? 1.0 : 0.8, tone(c, -0.12), sides: 6));
    }
  }
  return faces;
}

/// A slab spanned by three edge vectors from [o] (a turned plate, a slanted arm), faces pointing outwards.
List<Face> prism(V3 o, V3 a, V3 b, V3 c, Color color) {
  final centre = o + (a + b + c) * 0.5;
  final out = <Face>[];
  for (final (e1, e2, e3) in [(a, b, c), (b, c, a), (c, a, b)]) {
    for (final base in [o, o + e3]) {
      var pts = [base, base + e1, base + e1 + e2, base + e2];
      final mid = base + (e1 + e2) * 0.5;
      if ((e1.cross(e2)).dot(mid - centre) < 0) pts = pts.reversed.toList();
      out.add(Face(pts, color));
    }
  }
  return out;
}

V3 _mirrorX(V3 p) => V3(-p.x, p.y, p.z);
List<Face> _mirrorFaces(List<Face> fs) => [for (final f in fs) f.map(_mirrorX, flip: true)];

final parts = <PartDef>[
  // 1 ── straight pipe
  PartDef(
    id: 'pipe-straight', en: 'Straight pipe', ar: 'أنبوب مستقيم', family: Family.pipework, sizes: [for (final d in dnAll) '$d@200'], first: 'DN100@200',
    label: (s) => '${dnLabel(pipeSpec(s).$1)} · ${cm(pipeSpec(s).$2)}',
    build: (s) {
      final (dn, l) = pipeSpec(s);
      return Mesh(tube(V3(-l / 2, 0, 0), V3(l / 2, 0, 0), od(dn) / 2, galvanised));
    },
    ports: (s) {
      final (dn, l) = pipeSpec(s);
      return [Port('a', PortType.pipeEnd, dn, V3(-l / 2, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, V3(l / 2, 0, 0), _px)];
    },
  ),
  // 2 ── 90° elbow (long radius)
  PartDef(
    id: 'pipe-elbow-90', en: '90° pipe elbow', ar: 'كوع أنبوب ٩٠°', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · long radius',
    build: (dn) {
      final a = elbowA(dn), r = od(dn) / 2;
      return Mesh([
        ...bend(V3(-a, a, 0), _ny, _px, a, r, galvanised),
        disc(V3(-a, 0, 0), _nx, r, galvanised),
        disc(V3(0, a, 0), _py, r, galvanised),
      ]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, V3(-elbowA(dn), 0, 0), _nx), Port('b', PortType.pipeEnd, dn, V3(0, elbowA(dn), 0), _py)],
  ),
  // 3 ── weld-neck flange set (flange, gasket, studs)
  PartDef(
    id: 'flange-pair', en: 'Flange set', ar: 'طقم فلنجة', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · PN16 · Ø${flangeOd(dn).toStringAsFixed(1)}',
    build: (dn) {
      final h = flangeLen(dn) / 2, r = od(dn) / 2;
      return Mesh([
        ...cylinder(V3(-h, 0, 0), V3(h - 2.6, 0, 0), r + 0.5, galvanised), // the neck the pipe welds onto
        ...cylinder(V3(h - 4.2, 0, 0), V3(h - 2.6, 0, 0), r + 2.2, galvanised), // hub
        ...flangeDisc(h - 2.6, h - 0.3, dn, galvanised),
        ...cylinder(V3(h - 0.3, 0, 0), V3(h, 0, 0), flangeOd(dn) / 2 * 0.72, rubber, sides: 20), // gasket
      ]);
    },
    ports: (dn) => [Port('neck', PortType.pipeEnd, dn, V3(-flangeLen(dn) / 2, 0, 0), _nx), Port('face', PortType.flangeFace, dn, V3(flangeLen(dn) / 2, 0, 0), _px)],
  ),
  // 4 ── gate valve
  PartDef(
    id: 'gate-valve', en: 'Gate valve', ar: 'محبس بوابي', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · ${valveF(dn).toStringAsFixed(0)} cm face to face',
    build: (dn) {
      final f = valveF(dn) / 2, r = od(dn) / 2, hgt = valveH(dn), wr = wheelD(dn) / 2;
      final half = [...flangeDisc(f - 2.0, f, dn, fireRed, bolts: false)];
      return Mesh([
        ..._mirrorFaces(half),
        ...half,
        ...cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), r * 1.25, fireRed, sides: 16), // body
        ...box(V3(0, r * 1.6, 0), V3(f * 1.1, r * 2.2, r * 2.2), fireRed), // bonnet
        ...cylinder(V3(0, r * 2.7, 0), V3(0, hgt - 1.5, 0), 1.1, copper, sides: 8), // stem
        ...ring(V3(0, hgt, 0), _py, wr - 1.2, 1.2, copper, segs: 20, sides: 6), // handwheel
        ...box(V3(0, hgt, 0), V3(wr * 2 - 2, 1, 1.4), copper), // spokes
        ...box(V3(0, hgt, 0), V3(1.4, 1, wr * 2 - 2), copper),
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, V3(-valveF(dn) / 2, 0, 0), _nx), Port('b', PortType.flangeFace, dn, V3(valveF(dn) / 2, 0, 0), _px)],
  ),
  // 5 ── straight duct, with the cut-out for an inspection door on its front side
  PartDef(
    id: 'duct-straight', en: 'Straight duct', ar: 'دكت مستقيم', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '60 × 60 · 120 cm',
    build: (_) => Mesh([
      ...bar(const V3(0, 0, 0), const V3(114, 60, 60), aluminium, slice: 60),
      ...box(const V3(-58.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)), // end collars
      ...box(const V3(58.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      Face([const V3(-60.01, -28, 28), const V3(-60.01, -28, -28), const V3(-60.01, 28, -28), const V3(-60.01, 28, 28)], ductInside, normal: _nx), // open ends
      Face([const V3(60.01, -28, -28), const V3(60.01, -28, 28), const V3(60.01, 28, 28), const V3(60.01, 28, -28)], ductInside, normal: _px),
      Face([const V3(-22.5, -22.5, 30.02), const V3(22.5, -22.5, 30.02), const V3(22.5, 22.5, 30.02), const V3(-22.5, 22.5, 30.02)], tone(aluminium, 0.04), normal: _pz, edge: true), // door cut-out frame
    ]),
    ports: (_) => [
      const Port('a', PortType.ductOpening, '600x600', V3(-60, 0, 0), _nx),
      const Port('b', PortType.ductOpening, '600x600', V3(60, 0, 0), _px),
      const Port('side', PortType.doorFrame, '45x45', V3(0, 0, 30), _pz),
    ],
  ),
  // 6 ── duct elbow
  PartDef(
    id: 'duct-elbow', en: 'Duct elbow', ar: 'كوع دكت', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '60 × 60 · radius 60',
    build: (_) => Mesh([
      ...squareBend(const V3(-60, 60, 0), _ny, _px, 60, 60, aluminium),
      ...box(const V3(-58.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...box(const V3(0, 58.5, 0), const V3(66, 3, 66), tone(aluminium, -0.06)),
      Face([const V3(-60.01, -28, 28), const V3(-60.01, -28, -28), const V3(-60.01, 28, -28), const V3(-60.01, 28, 28)], ductInside, normal: _nx),
      Face([const V3(-28, 60.01, -28), const V3(-28, 60.01, 28), const V3(28, 60.01, 28), const V3(28, 60.01, -28)], ductInside, normal: _py),
    ]),
    ports: (_) => [const Port('a', PortType.ductOpening, '600x600', V3(-60, 0, 0), _nx), const Port('b', PortType.ductOpening, '600x600', V3(0, 60, 0), _py)],
  ),
  // 7 ── inspection door (stands upright, front facing +z)
  PartDef(
    id: 'inspection-door', en: 'Inspection door', ar: 'باب تفتيش', family: Family.ductwork, sizes: const ['45x45'],
    label: (_) => '50 × 50 frame · 45 × 45 opening',
    build: (_) => Mesh([
      ...box(const V3(0, 0, 2), const V3(50, 50, 4), galvanised), // frame
      ...box(const V3(0, 0, 4.3), const V3(44, 44, 0.6), rubber), // seal
      ...box(const V3(0, 0, 5.2), const V3(42, 42, 1.4), tone(galvanised, 0.05)), // door leaf
      ...box(const V3(0, 6, 6.1), const V3(20, 20, 0.5), glass, opacity: 0.55), // window
      ...box(const V3(15, -8, 7), const V3(3, 11, 2.2), safetyYellow), // handle
      for (final y in [-14.0, 14.0]) ...cylinder(V3(-21, y, 5.9), V3(-21, y + 6, 5.9), 1.1, tone(galvanised, -0.1), sides: 8), // hinges
    ]),
    ports: (_) => [const Port('frame', PortType.doorFrame, '45x45', V3(0, 0, 0), _nz)],
  ),
  // 8 ── grating panel (origin on its top surface)
  PartDef(
    id: 'grating-panel', en: 'Grating panel', ar: 'لوح جريتنج', family: Family.platform, sizes: const ['100'],
    label: (_) => '100 × 100 · 3 cm',
    build: (_) => Mesh([
      ...box(const V3(0, -1.5, 0), const V3(100, 3, 100), galvanised, topLines: [
        for (var i = 1; i < 34; i++) (V3(-50, 0, -50 + i * 100 / 34), V3(50, 0, -50 + i * 100 / 34)), // bearing bars every 3 cm
        for (var i = 1; i < 10; i++) (V3(-50 + i * 10, 0, -50), V3(-50 + i * 10, 0, 50)), // cross bars every 10 cm
      ]),
    ]),
    ports: (_) => [
      const Port('n', PortType.deckEdge, '100', V3(0, 0, -50), _nz),
      const Port('s', PortType.deckEdge, '100', V3(0, 0, 50), _pz),
      const Port('e', PortType.deckEdge, '100', V3(50, 0, 0), _px),
      const Port('w', PortType.deckEdge, '100', V3(-50, 0, 0), _nx),
    ],
  ),
  // 9 ── handrail section (rails and toe board; posts are separate)
  PartDef(
    id: 'handrail-section', en: 'Handrail section', ar: 'قطعة درابزين', family: Family.platform, sizes: const ['100'],
    label: (_) => '100 cm · top rail 110',
    build: (_) => Mesh([
      ...tube(const V3(-50, 110, 0), const V3(50, 110, 0), 2.4, safetyYellow, slice: 34),
      ...tube(const V3(-50, 55, 0), const V3(50, 55, 0), 1.7, safetyYellow, slice: 34),
      ...bar(const V3(0, 5, 0), const V3(100, 10, 1), safetyYellow, slice: 34),
    ]),
    ports: (_) => [const Port('a', PortType.railPost, 'Ø4.8', V3(-50, 110, 0), _nx), const Port('b', PortType.railPost, 'Ø4.8', V3(50, 110, 0), _px)],
  ),
  // 10 ── handrail post
  PartDef(
    id: 'handrail-post', en: 'Handrail post', ar: 'عمود درابزين', family: Family.platform, sizes: const ['post'],
    label: (_) => '110 cm · Ø4.8',
    build: (_) => Mesh([
      ...box(const V3(0, 0.6, 0), const V3(12, 1.2, 12), safetyYellow),
      ...tube(const V3(0, 1.2, 0), const V3(0, 112, 0), 2.4, safetyYellow, slice: 40),
    ]),
    ports: (_) => [
      const Port('base', PortType.deckEdge, 'post', V3(0, 0, 0), _ny),
      const Port('left', PortType.railPost, 'Ø4.8', V3(0, 110, 0), _nx),
      const Port('right', PortType.railPost, 'Ø4.8', V3(0, 110, 0), _px),
    ],
  ),
  // 11 ── fixed ladder (climbing face towards +z, hooks over the platform edge behind)
  PartDef(
    id: 'ladder', en: 'Fixed ladder', ar: 'سلّم ثابت', family: Family.platform, sizes: const ['45'],
    label: (_) => '300 cm · 45 wide · rungs every 28',
    build: (_) => Mesh([
      for (final x in [-22.5, 22.5]) ...bar(V3(x, 150, 0), const V3(1.4, 300, 6), safetyYellow, slice: 50),
      for (var y = 28.0; y < 300; y += 28) ...cylinder(V3(-21.8, y, 0), V3(21.8, y, 0), 1.2, safetyYellow, sides: 8),
      for (final x in [-22.5, 22.5]) ...box(V3(x, 301, -6), const V3(1.4, 2, 12), safetyYellow), // hooks over the edge
    ]),
    ports: (_) => [const Port('top', PortType.ladderTop, '45', V3(0, 300, 0), _nz)],
  ),
  // 12 ── 1 t chain hoist (origin at the top hook)
  PartDef(
    id: 'chain-hoist', en: 'Chain hoist', ar: 'رافعة سلسلة', family: Family.lifting, sizes: const ['1t'],
    label: (_) => '1 t safe working load',
    build: (_) => Mesh([
      ...ring(const V3(0, -4, 0), _pz, 3, 0.8, galvanised, segs: 12, sides: 5), // top hook eye
      ...box(const V3(0, -21.5, 0), const V3(30, 25, 18), safetyYellow), // body
      ...cylinder(const V3(15, -19, 0), const V3(18, -19, 0), 9, tone(safetyYellow, -0.1), sides: 16), // hand wheel cover
      for (final z in [-6.0, 6.0]) ...cylinder(V3(17, -28, z), V3(17, -85, z), 0.5, rubber, sides: 5, caps: false), // hand chain
      ...tube(const V3(0, -34, 0), const V3(0, -91, 0), 0.7, galvanised, slice: 20, sides: 6), // load chain
      ...ring(const V3(0, -95.5, 0), _pz, 4, 1.1, galvanised, segs: 14, sides: 5, from: -0.6 * math.pi, to: 1.1 * math.pi), // load hook
    ]),
    ports: (_) => [const Port('top', PortType.hook, '1t', V3(0, 0, 0), _py), const Port('load', PortType.hook, '1t', V3(0, -100, 0), _ny)],
  ),
  // 13 ── runway beam (HEB 200, 150 cm) with a push trolley (origin under the beam's lower flange)
  PartDef(
    id: 'beam-trolley', en: 'Runway beam + trolley', ar: 'جسر مع عربة', family: Family.lifting, sizes: const ['HEB200'],
    label: (_) => 'HEB 200 · 150 cm · 1 t trolley',
    build: (_) => Mesh([
      ...bar(const V3(0, 0.75, 0), const V3(150, 1.5, 20), galvanised, slice: 50), // lower flange
      ...bar(const V3(0, 10, 0), const V3(150, 17, 1.2), galvanised, slice: 50), // web
      ...bar(const V3(0, 19.25, 0), const V3(150, 1.5, 20), galvanised, slice: 50), // upper flange
      for (final z in [-12.0, 12.0]) ...box(V3(0, -2, z), const V3(26, 16, 1.6), safetyYellow), // side plates
      for (final x in [-8.0, 8.0]) for (final z in [-7.5, 7.5]) ...cylinder(V3(x, 4.5, z), V3(x, 4.5, z + (z < 0 ? -2.5 : 2.5)), 3.2, tone(safetyYellow, -0.15), sides: 10), // wheels on the flange
      ...box(const V3(0, -10.5, 0), const V3(14, 3, 25.6), safetyYellow), // cross bar
      ...ring(const V3(0, -17, 0), _pz, 4, 1.3, safetyYellow, segs: 14, sides: 5), // eye
    ]),
    ports: (_) => [
      const Port('a', PortType.beamFlange, 'HEB200', V3(-75, 0, 0), _nx),
      const Port('b', PortType.beamFlange, 'HEB200', V3(75, 0, 0), _px),
      const Port('eye', PortType.hook, '1t', V3(0, -25, 0), _ny),
    ],
  ),
  // 14 ── steel tank (stands in for a pot shell section)
  PartDef(
    id: 'steel-tank', en: 'Steel tank', ar: 'خزان فولاذي', family: Family.lifting, sizes: const ['tank'],
    label: (_) => '200 × 150 × 120 · DN100 nozzle',
    build: (_) => Mesh([
      ...bar(const V3(0, 60, 0), const V3(200, 120, 150), galvanised, slice: 70),
      for (final x in [-70.0, 70.0]) ...box(V3(x, 124, 0), const V3(3, 8, 14), safetyYellow), // lifting lugs
      for (final x in [-70.0, 70.0]) ...ring(V3(x, 126, 0), _px, 2.6, 0.9, safetyYellow, segs: 10, sides: 5),
      ...cylinder(const V3(100, 60, 0), const V3(110, 60, 0), od('DN100') / 2 + 0.5, galvanised, sides: 16), // nozzle
      for (final f in flangeDisc(110, 112, 'DN100', galvanised, bolts: false)) f.map((q) => q + const V3(0, 60, 0)),
      for (final y in [30.0, 90.0]) ...box(V3(0, y, 75.6), const V3(200, 3, 1.2), tone(galvanised, -0.08)), // stiffening bands
    ]),
    ports: (_) => [
      const Port('lug1', PortType.hook, '1t', V3(-70, 120, 0), _py),
      const Port('lug2', PortType.hook, '1t', V3(70, 120, 0), _py),
      const Port('nozzle', PortType.flangeFace, 'DN100', V3(112, 60, 0), _px),
    ],
  ),
  // 15 ── equal tee (the branch leaves sideways, +z)
  PartDef(
    id: 'pipe-tee', en: 'Pipe tee', ar: 'تي أنبوب', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · equal tee',
    build: (dn) {
      final c = teeC(dn), r = od(dn) / 2;
      return Mesh([
        ...cylinder(V3(-c, 0, 0), V3(c, 0, 0), r, galvanised, sides: 16),
        ...cylinder(V3(0, 0, r * 0.6), V3(0, 0, c), r, galvanised, sides: 16, caps: false),
        disc(V3(0, 0, c), _pz, r, galvanised, sides: 16),
      ]);
    },
    ports: (dn) => [
      Port('a', PortType.pipeEnd, dn, V3(-teeC(dn), 0, 0), _nx),
      Port('b', PortType.pipeEnd, dn, V3(teeC(dn), 0, 0), _px),
      Port('branch', PortType.pipeEnd, dn, V3(0, 0, teeC(dn)), _pz),
    ],
  ),
  // 16 ── ball valve (quarter-turn lever)
  PartDef(
    id: 'ball-valve', en: 'Ball valve', ar: 'محبس كروي', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · quarter-turn lever',
    build: (dn) {
      final f = valveF(dn) / 2, r = od(dn) / 2;
      final half = [...flangeDisc(f - 2.0, f, dn, galvanised, bolts: false)];
      return Mesh([
        ..._mirrorFaces(half),
        ...half,
        ...cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), r * 1.15, galvanised, sides: 16),
        ...cylinder(V3(-r * 0.9, 0, 0), V3(r * 0.9, 0, 0), r * 1.6, tone(galvanised, -0.04), sides: 18), // the ball housing
        ...cylinder(V3(0, r * 1.5, 0), V3(0, r * 2.4, 0), 1.3, copper, sides: 8), // stem
        ...box(V3(f * 0.9, r * 2.5, 0), V3(f * 2.6, 1.2, 3.2), safetyYellow), // lever, along the pipe = open
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, V3(-valveF(dn) / 2, 0, 0), _nx), Port('b', PortType.flangeFace, dn, V3(valveF(dn) / 2, 0, 0), _px)],
  ),
  // 17 ── blind flange (closes a line)
  PartDef(
    id: 'blind-flange', en: 'Blind flange', ar: 'فلنجة عمياء', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · PN16 · closes the line',
    build: (dn) => Mesh(flangeDisc(0, 2.4, dn, galvanised)),
    ports: (dn) => [Port('face', PortType.flangeFace, dn, const V3(0, 0, 0), _nx)],
  ),
  // 18 ── short pipe
  PartDef(
    id: 'pipe-short', en: 'Short pipe', ar: 'أنبوب قصير', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · 50 cm',
    build: (dn) => Mesh(tube(const V3(-25, 0, 0), const V3(25, 0, 0), od(dn) / 2, galvanised)),
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(-25, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, const V3(25, 0, 0), _px)],
  ),
  // 19 ── swing check valve (flow one way: the cap's arrow)
  PartDef(
    id: 'check-valve', en: 'Check valve', ar: 'محبس عدم رجوع', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · swing check · one way',
    build: (dn) {
      final f = valveF(dn) / 2, r = od(dn) / 2;
      final body = tone(galvanised, -0.18);
      final half = [...flangeDisc(f - 2.0, f, dn, body, bolts: false)];
      return Mesh([
        ..._mirrorFaces(half),
        ...half,
        ...cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), r * 1.3, body, sides: 16),
        ...box(V3(0, r * 1.35, 0), V3(f * 1.3, r * 0.9, r * 2.0), body), // the cover over the swinging disc
        ...box(V3(0, r * 1.85, 0), V3(f * 0.9, 0.6, 1.2), safetyYellow), // flow arrow on the cover
        ...box(V3(f * 0.45, r * 1.85, 0), V3(1.6, 0.6, 3.2), safetyYellow),
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, V3(-valveF(dn) / 2, 0, 0), _nx), Port('b', PortType.flangeFace, dn, V3(valveF(dn) / 2, 0, 0), _px)],
  ),
  // 20 ── duct tee (branch off the side, +z)
  PartDef(
    id: 'duct-tee', en: 'Duct tee', ar: 'تي دكت', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '60 × 60 · side branch',
    build: (_) => Mesh([
      ...bar(const V3(0, 0, 0), const V3(114, 60, 60), aluminium, slice: 60),
      ...box(const V3(0, 0, 44), const V3(60, 60, 28), aluminium),
      ...box(const V3(-58.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...box(const V3(58.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...box(const V3(0, 0, 58.5), const V3(66, 66, 3), tone(aluminium, -0.06)),
      Face([const V3(-60.01, -28, 28), const V3(-60.01, -28, -28), const V3(-60.01, 28, -28), const V3(-60.01, 28, 28)], ductInside, normal: _nx),
      Face([const V3(60.01, -28, -28), const V3(60.01, -28, 28), const V3(60.01, 28, 28), const V3(60.01, 28, -28)], ductInside, normal: _px),
      Face([const V3(-28, -28, 60.01), const V3(28, -28, 60.01), const V3(28, 28, 60.01), const V3(-28, 28, 60.01)], ductInside, normal: _pz),
    ]),
    ports: (_) => [
      const Port('a', PortType.ductOpening, '600x600', V3(-60, 0, 0), _nx),
      const Port('b', PortType.ductOpening, '600x600', V3(60, 0, 0), _px),
      const Port('branch', PortType.ductOpening, '600x600', V3(0, 0, 60), _pz),
    ],
  ),
  // 21 ── inline duct fan
  PartDef(
    id: 'duct-fan', en: 'Inline fan', ar: 'مروحة دكت', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '60 × 60 · 70 cm · 3 kW',
    build: (_) => Mesh([
      ...box(const V3(0, 0, 0), const V3(64, 68, 68), tone(galvanised, -0.05)), // casing
      ...box(const V3(-33.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...box(const V3(33.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...cylinder(const V3(0, 34, 0), const V3(0, 56, 0), 13, const Color(0xFF2F6FA8), sides: 18), // motor
      ...cylinder(const V3(0, 56, 0), const V3(0, 58, 0), 10, tone(galvanised, -0.2), sides: 18), // fan cowl
      ...box(const V3(0, 34.5, 22), const V3(14, 1, 10), safetyYellow), // terminal box
      Face([const V3(-35.01, -28, 28), const V3(-35.01, -28, -28), const V3(-35.01, 28, -28), const V3(-35.01, 28, 28)], ductInside, normal: _nx),
      Face([const V3(35.01, -28, -28), const V3(35.01, -28, 28), const V3(35.01, 28, 28), const V3(35.01, 28, -28)], ductInside, normal: _px),
    ]),
    ports: (_) => [const Port('a', PortType.ductOpening, '600x600', V3(-35, 0, 0), _nx), const Port('b', PortType.ductOpening, '600x600', V3(35, 0, 0), _px)],
  ),
  // 22 ── stair flight (hangs off a platform edge like the ladder; walks down towards +z)
  PartDef(
    id: 'stair-flight', en: 'Stair flight', ar: 'درج', family: Family.platform, sizes: const ['80'],
    label: (_) => '300 cm rise · 15 steps · 80 wide',
    build: (_) => Mesh([
      for (var i = 1; i <= 15; i++) ...[
        ...box(V3(0, 301.5 - 20.0 * i, 20.0 * i - 10), const V3(80, 3, 22), galvanised, topLines: [
          for (var k = 1; k < 8; k++) (V3(-40, 303.0 - 20.0 * i, 20.0 * i - 21 + k * 22 / 8), V3(40, 303.0 - 20.0 * i, 20.0 * i - 21 + k * 22 / 8)),
        ]), // grating tread
        for (final x in [-41.5, 41.5]) ...box(V3(x, 300 - 20.0 * i - 4, 20.0 * i - 10), const V3(3, 26, 22), safetyYellow), // stepped stringer
      ],
    ]),
    ports: (_) => [const Port('top', PortType.ladderTop, '80', V3(0, 300, 0), _nz)],
  ),
  // 23 ── wire rope sling with shackle (hangs between a hoist and a load)
  PartDef(
    id: 'wire-sling', en: 'Wire sling', ar: 'سلنج سلك', family: Family.lifting, sizes: const ['1t'],
    label: (_) => '1 t · 100 cm · with shackle',
    build: (_) => Mesh([
      ...ring(const V3(0, -5, 0), _pz, 4.5, 0.9, galvanised, segs: 14, sides: 5), // top eye
      for (final x in [-0.9, 0.9]) ...tube(V3(x, -9, 0), V3(x, -88, 0), 0.8, tone(galvanised, -0.1), slice: 20, sides: 6), // the rope
      ...cylinder(const V3(0, -88, 0), const V3(0, -92, 0), 2.2, tone(galvanised, -0.15), sides: 8), // ferrule
      ...ring(const V3(0, -96, 0), _px, 3.6, 1.1, fireRed, segs: 14, sides: 5, from: -0.15 * math.pi, to: 1.15 * math.pi), // shackle bow
      ...cylinder(const V3(-4.5, -96, 0), const V3(4.5, -96, 0), 0.9, galvanised, sides: 6), // pin
    ]),
    ports: (_) => [const Port('top', PortType.hook, '1t', V3(0, 0, 0), _py), const Port('load', PortType.hook, '1t', V3(0, -100, 0), _ny)],
  ),
  // 24 ── concentric reducer: joins two pipe sizes (the kit used to refuse DN100 to DN50 outright)
  PartDef(
    id: 'pipe-reducer', en: 'Reducer', ar: 'مسلوب (رديوسر)', family: Family.pipework, sizes: const ['DN50>DN25', 'DN80>DN50', 'DN100>DN50', 'DN100>DN80', 'DN150>DN100', 'DN200>DN150'],
    label: (s) => '${s.replaceAll('>', ' → ')} · concentric',
    build: (s) {
      final big = od(s.split('>')[0]) / 2, small = od(s.split('>')[1]) / 2;
      return Mesh([
        disc(const V3(-9, 0, 0), _nx, big, galvanised),
        // Straight ends with an S-curve between, like a forged reducer.
        ...lathe(const V3(-9, 0, 0), _px, [(0, big), for (var i = 0; i <= 6; i++) (3 + 2.0 * i, big + (small - big) * (0.5 - 0.5 * math.cos(math.pi * i / 6))), (18, small)], galvanised),
        disc(const V3(9, 0, 0), _px, small, galvanised),
      ]);
    },
    ports: (s) => [Port('big', PortType.pipeEnd, s.split('>')[0], const V3(-9, 0, 0), _nx), Port('small', PortType.pipeEnd, s.split('>')[1], const V3(9, 0, 0), _px)],
  ),
  // 25 ── 180° return bend (his "U pipe"): both ends face the same way, side by side
  PartDef(
    id: 'pipe-bend-180', en: 'U-bend (180°)', ar: 'كوع U (١٨٠°)', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · return bend',
    build: (dn) {
      final a = elbowA(dn), r = od(dn) / 2;
      return Mesh([...bend(const V3(0, 0, 0), _nz, _px, a, r, galvanised, from: 0, to: math.pi, segs: 14)]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, V3(0, 0, -elbowA(dn)), _nx), Port('b', PortType.pipeEnd, dn, V3(0, 0, elbowA(dn)), _nx)],
  ),
  // 26 ── pipe on a support stand: a 100 cm spool resting in a U-bolt on a steel stand bolted to the floor
  PartDef(
    id: 'pipe-support', en: 'Pipe on support stand', ar: 'أنبوب على ستاند', family: Family.pipework, sizes: _dn,
    label: (dn) => '${dnLabel(dn)} · 100 cm · axis 80 cm off the floor',
    build: (dn) {
      final r = od(dn) / 2, steel = tone(galvanised, -0.25);
      return Mesh([
        ...box(V3(0, -80 + 1, 0), const V3(30, 2, 30), steel), // base plate on the floor
        for (final x in [-11.0, 11.0]) for (final z in [-11.0, 11.0]) ...cylinder(V3(x, -78, z), V3(x, -77, z), 1.2, tone(steel, -0.15), sides: 6), // anchor bolts
        ...box(V3(0, -40 - r / 2, 0), V3(10, 76 - r, 10), steel), // post
        ...box(V3(0, -r - 1.5, 0), V3(12, 3, r * 2 + 12), steel), // saddle
        ...ring(const V3(0, 0, 0), _px, r + 0.8, 0.7, safetyYellow, from: 0, to: math.pi, segs: 10, sides: 5), // U-bolt
        ...tube(const V3(-50, 0, 0), const V3(50, 0, 0), r, galvanised),
      ]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(-50, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, const V3(50, 0, 0), _px)],
  ),
  // 27 ── braided flexible hose with flanged ends (takes up vibration at a pump or fan)
  PartDef(
    id: 'flex-hose', en: 'Flexible hose', ar: 'هوز مرن', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · 60 cm · braided stainless',
    build: (dn) {
      final r = od(dn) / 2;
      return Mesh([
        ..._mirrorFaces(flangeDisc(27, 30, dn, galvanised, bolts: false)),
        for (var i = 0; i < 9; i++) ...cylinder(V3(-27 + 6.0 * i, 0, 0), V3(-22 + 6.0 * i, 0, 0), r * 1.08, tone(aluminium, i.isEven ? 0.04 : -0.06), caps: false, sides: 14),
        ...cylinder(const V3(-27, 0, 0), const V3(27, 0, 0), r * 1.0, tone(aluminium, -0.1), sides: 14),
        ...flangeDisc(27, 30, dn, galvanised, bolts: false),
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, const V3(-30, 0, 0), _nx), Port('b', PortType.flangeFace, dn, const V3(30, 0, 0), _px)],
  ),
  // 28 ── short spool with a pressure gauge on a root valve
  PartDef(
    id: 'gauge-spool', en: 'Pressure gauge spool', ar: 'أنبوب مع ساعة ضغط', family: Family.pipework, sizes: _dn,
    label: (dn) => '${dnLabel(dn)} · 40 cm · 0–10 bar gauge',
    build: (dn) {
      final r = od(dn) / 2;
      return Mesh([
        ...tube(const V3(-20, 0, 0), const V3(20, 0, 0), r, galvanised),
        ...cylinder(V3(0, r, 0), V3(0, r + 8, 0), 1.1, galvanised, sides: 8), // tapping
        ...box(V3(0, r + 9.5, 0), const V3(4, 3, 4), fireRed), // root valve
        ...cylinder(V3(0, r + 11, 0), V3(0, r + 15, 0), 0.8, galvanised, sides: 8),
        ...cylinder(V3(0, r + 21, -1.5), V3(0, r + 21, 1.5), 6, rubber, sides: 18), // gauge case
        ...cylinder(V3(0, r + 21, 1.5), V3(0, r + 21, 1.7), 5.2, const Color(0xFFF4F1EA), sides: 18), // dial
      ]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(-20, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, const V3(20, 0, 0), _px)],
  ),
  // 29 ── wafer butterfly valve with lever (air, fume and water lines)
  PartDef(
    id: 'butterfly-valve', en: 'Butterfly valve', ar: 'محبس فراشة', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · wafer · lever',
    build: (dn) {
      final r = flangeOd(dn) / 2;
      return Mesh([
        ...cylinder(const V3(-2.5, 0, 0), const V3(2.5, 0, 0), r * 0.92, const Color(0xFF2F6FA8), sides: 20), // body
        ...box(V3(0, r * 0.92 + 3, 0), const V3(4, 6, 4), const Color(0xFF2F6FA8)), // neck
        ...box(V3(0, r * 0.92 + 7, 0), const V3(3, 2, 3), galvanised),
        ...box(V3(-r * 0.6, r * 0.92 + 8.5, 0), V3(r * 1.4, 1.6, 2.4), fireRed), // lever
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, const V3(-2.5, 0, 0), _nx), Port('b', PortType.flangeFace, dn, const V3(2.5, 0, 0), _px)],
  ),
  // ======================= more plant equipment (aluminium smelter: utilities, gas treatment, potline, structure) =======================
  // 30 ── Y-strainer: catches scale before a pump or control valve
  PartDef(
    id: 'y-strainer', en: 'Y-strainer', ar: 'مصفاة Y', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · flanged · stainless screen',
    build: (dn) {
      final f = valveF(dn) / 2, r = od(dn) / 2;
      final half = flangeDisc(f - 2.0, f, dn, steelDark, bolts: false);
      return Mesh([
        ..._mirrorFaces(half), ...half,
        ...cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), r * 1.2, steelDark, sides: 16),
        ...cylinder(V3(-r * 0.4, -r * 0.6, 0), V3(r * 1.2, -r * 2.8, 0), r * 0.8, steelDark, sides: 14), // the screen leg, angled down
        ...cylinder(V3(r * 1.2, -r * 2.8, 0), V3(r * 1.5, -r * 3.3, 0), r * 0.55, galvanised, sides: 12), // blow-down plug
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, V3(-valveF(dn) / 2, 0, 0), _nx), Port('b', PortType.flangeFace, dn, V3(valveF(dn) / 2, 0, 0), _px)],
  ),
  // 31 ── globe valve: for throttling (gate valves are only fully open or shut)
  PartDef(
    id: 'globe-valve', en: 'Globe valve', ar: 'محبس جلوب', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · flanged · for throttling',
    build: (dn) {
      final f = valveF(dn) / 2, r = od(dn) / 2, hgt = valveH(dn) * 0.85, wr = wheelD(dn) / 2;
      final half = flangeDisc(f - 2.0, f, dn, steelDark, bolts: false);
      return Mesh([
        ..._mirrorFaces(half), ...half,
        ...cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), r * 1.15, steelDark, sides: 16),
        ...cylinder(V3(0, -r * 1.2, 0), V3(0, r * 1.4, 0), r * 1.6, steelDark, sides: 18), // the round globe body
        ...cylinder(V3(0, r * 1.4, 0), V3(0, r * 2.6, 0), r * 0.9, steelDark, sides: 14), // bonnet
        ...cylinder(V3(0, r * 2.6, 0), V3(0, hgt - 1.5, 0), 1.0, copper, sides: 8),
        ...ring(V3(0, hgt, 0), _py, wr - 1.2, 1.2, copper, segs: 20, sides: 6),
        ...box(V3(0, hgt, 0), V3(wr * 2 - 2, 1, 1.4), copper),
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, V3(-valveF(dn) / 2, 0, 0), _nx), Port('b', PortType.flangeFace, dn, V3(valveF(dn) / 2, 0, 0), _px)],
  ),
  // 32 ── pipe cap: closes a pipe end (welded)
  PartDef(
    id: 'pipe-cap', en: 'Pipe cap', ar: 'غطا أنبوب', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · welded end cap',
    build: (dn) {
      final r = od(dn) / 2;
      return Mesh([
        disc(V3.zero, _nx, r, galvanised),
        ...cylinder(V3.zero, V3(r * 0.4, 0, 0), r, galvanised, caps: false),
        ...dome(V3(r * 0.4, 0, 0), _px, r, r * 0.6, galvanised),
      ]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(0, 0, 0), _nx)],
  ),
  // 33 ── bellows expansion joint: takes up heat growth between two anchors
  PartDef(
    id: 'expansion-joint', en: 'Expansion joint', ar: 'وصلة تمدد', family: Family.pipework, sizes: dnAll,
    label: (dn) => '${dnLabel(dn)} · stainless bellows · tie rods',
    build: (dn) {
      final r = od(dn) / 2, fr = flangeOd(dn) / 2;
      return Mesh([
        ..._mirrorFaces(flangeDisc(15, 18, dn, galvanised, bolts: false)),
        for (var i = 0; i < 8; i++) ...cylinder(V3(-14 + 3.5 * i, 0, 0), V3(-12.2 + 3.5 * i, 0, 0), r * (i.isEven ? 1.35 : 1.15), tone(aluminium, i.isEven ? 0.05 : -0.08), caps: true, sides: 16),
        ...cylinder(const V3(-15, 0, 0), const V3(15, 0, 0), r * 1.1, tone(aluminium, -0.12), sides: 16),
        for (final a in [0.6, 2.7, 4.8]) ...cylinder(V3(-18, (fr - 1.5) * math.cos(a), (fr - 1.5) * math.sin(a)), V3(18, (fr - 1.5) * math.cos(a), (fr - 1.5) * math.sin(a)), 0.7, steelDark, sides: 6), // tie rods
        ...flangeDisc(15, 18, dn, galvanised, bolts: false),
      ]);
    },
    ports: (dn) => [Port('a', PortType.flangeFace, dn, const V3(-18, 0, 0), _nx), Port('b', PortType.flangeFace, dn, const V3(18, 0, 0), _px)],
  ),
  // 34 ── end-suction centrifugal pump on a base frame (cooling water, process water)
  PartDef(
    id: 'centrifugal-pump', en: 'Centrifugal pump', ar: 'مضخة طاردة', family: Family.pipework, sizes: _dn,
    label: (dn) => '${dnLabel(dn)} · 15 kW · on base frame',
    build: (dn) {
      final steel = tone(galvanised, -0.25);
      return Mesh([
        ...box(const V3(10, 4, 0), const V3(150, 8, 45), steel), // base frame
        // A finned TEFC motor: ribs along the body, end shields, a domed fan cowl, the terminal box on its side.
        ...cylinder(const V3(-4, 32, 0), const V3(52, 32, 0), 17.5, motorBlue),
        for (var i = 0; i < 20; i++)
          if (i % 5 != 4) ...() {
            final t = 2 * math.pi * (i + 0.5) / 20, d = V3(0, math.cos(t), math.sin(t)), w = V3(0, -math.sin(t), math.cos(t));
            return prism(V3(-2, 32, 0) + d * 16.5 - w * 0.5, d * 4, w, const V3(52, 0, 0), motorBlue);
          }(),
        ...cylinder(const V3(-10, 32, 0), const V3(-4, 32, 0), 20, motorBlue), // drive-end shield
        ...cylinder(const V3(52, 32, 0), const V3(66, 32, 0), 20.5, tone(motorBlue, -0.05)), // fan cowl
        ...dome(const V3(66, 32, 0), _px, 20.5, 5, tone(motorBlue, -0.05)),
        ...box(const V3(18, 54, 0), const V3(20, 9, 16), tone(motorBlue, -0.08)), // terminal box
        for (final x in [4.0, 44.0]) ...box(V3(x, 11, 0), const V3(8, 8, 36), motorBlue), // feet
        ...box(const V3(-22, 32, 0), const V3(24, 26, 26), safetyYellow), // coupling guard
        ...box(const V3(-22, 15, 0), const V3(20, 14, 30), steel), // bearing pedestal
        ...cylinder(const V3(-55, 32, 0), const V3(-38, 32, 0), 24, pumpGrey, sides: 20), // volute casing
        ...cylinder(const V3(-70, 32, 0), const V3(-55, 32, 0), 11, pumpGrey, sides: 16), // suction nozzle
        ...cylinder(const V3(-47, 32, 24), const V3(-47, 32, 40), 9, pumpGrey, sides: 16), // discharge nozzle
        ...box(const V3(-47, 15, 0), const V3(26, 22, 30), pumpGrey), // casing foot
      ]);
    },
    ports: (dn) => [Port('suction', PortType.flangeFace, dn, const V3(-70, 32, 0), _nx), Port('discharge', PortType.flangeFace, dn, const V3(-47, 32, 40), _pz)],
  ),
  // 35 ── compressed-air receiver (vertical, on legs, with safety valve and drain)
  PartDef(
    id: 'air-receiver', en: 'Air receiver', ar: 'خزان هوا مضغوط', family: Family.pipework, sizes: _dn,
    label: (dn) => '${dnLabel(dn)} · 2 m³ · 10 bar',
    build: (dn) => Mesh([
      for (final a in [0.0, 2.1, 4.2]) ...box(V3(42 * math.cos(a), 15, 42 * math.sin(a)), const V3(8, 30, 8), steelDark), // legs
      ...tube(const V3(0, 30, 0), const V3(0, 230, 0), 50, receiverGreen, slice: 50, sides: 22),
      ...dome(const V3(0, 230, 0), _py, 50, 13, receiverGreen, sides: 44), // dished head
      ...cylinder(const V3(0, 242, 0), const V3(0, 256, 0), 2.5, galvanised, sides: 8),
      ...box(const V3(0, 260, 0), const V3(6, 8, 6), brass), // safety valve
      ...cylinder(const V3(0, 180, 50), const V3(0, 180, 56), 6, rubber, sides: 16), // gauge
      ...cylinder(const V3(0, 18, 0), const V3(0, 30, 0), 2, galvanised, sides: 8), // drain
      ...cylinder(const V3(-50, 70, 0), const V3(-60, 70, 0), 6, galvanised, sides: 14), // inlet stub
      ...cylinder(const V3(50, 200, 0), const V3(60, 200, 0), 6, galvanised, sides: 14), // outlet stub
    ]),
    ports: (dn) => [Port('inlet', PortType.flangeFace, dn, const V3(-60, 70, 0), _nx), Port('outlet', PortType.flangeFace, dn, const V3(60, 200, 0), _px)],
  ),
  // 36 ── fire hydrant (pillar type) on the fire-water ring main
  PartDef(
    id: 'fire-hydrant', en: 'Fire hydrant', ar: 'حنفية حريق', family: Family.pipework, sizes: const ['DN100'],
    label: (_) => 'DN100 · pillar · 2 × 65 mm outlets',
    build: (_) => Mesh([
      ...box(const V3(0, 2, 0), const V3(40, 4, 40), concrete),
      ...cylinder(const V3(-30, 20, 0), const V3(0, 20, 0), 6, fireRed, sides: 14), // inlet bend
      ...cylinder(const V3(0, 4, 0), const V3(0, 85, 0), 11, fireRed, sides: 18), // barrel
      ...cylinder(const V3(0, 85, 0), const V3(0, 95, 0), 13, fireRed, sides: 18),
      ...cylinder(const V3(0, 95, 0), const V3(0, 101, 0), 3, brass, sides: 6), // operating nut
      for (final z in [-1.0, 1.0]) ...cylinder(V3(0, 70, z * 11), V3(0, 70, z * 19), 4.5, brass, sides: 12), // outlets
    ]),
    ports: (_) => [const Port('inlet', PortType.pipeEnd, 'DN100', V3(-30, 20, 0), _nx)],
  ),
  // 37 ── emergency shower and eyewash (needed wherever bath, caustic or acid is handled)
  PartDef(
    id: 'safety-shower', en: 'Safety shower + eyewash', ar: 'دش طوارئ وغسيل عيون', family: Family.pipework, sizes: const ['DN50'],
    label: (_) => 'DN50 · 230 cm · pull rod + eyewash',
    build: (_) => Mesh([
      ...box(const V3(0, 1.5, 0), const V3(35, 3, 35), safetyGreen),
      ...cylinder(const V3(0, 3, 0), const V3(0, 230, 0), 2.6, safetyGreen, sides: 10), // riser
      ...cylinder(const V3(0, 225, 0), const V3(40, 225, 0), 2.2, safetyGreen, sides: 10), // arm
      ...cylinder(const V3(40, 222, 0), const V3(40, 216, 0), 12, safetyGreen, sides: 18), // shower head
      ...cylinder(const V3(20, 225, 0), const V3(20, 150, 0), 0.6, galvanised, sides: 6), // pull rod
      ...box(const V3(20, 148, 0), const V3(10, 3, 1.5), safetyYellow), // handle
      ...cylinder(const V3(0, 105, 0), const V3(25, 105, 0), 1.8, safetyGreen, sides: 10), // eyewash arm
      ...cylinder(const V3(30, 103, 0), const V3(30, 110, 0), 13, safetyGreen, sides: 18), // eyewash bowl
      ...cylinder(const V3(-20, 30, 0), const V3(0, 30, 0), 3.0, galvanised, sides: 10), // supply stub
    ]),
    ports: (_) => [const Port('supply', PortType.pipeEnd, 'DN50', V3(-20, 30, 0), _nx)],
  ),
  // 38 ── duct damper: a blade that sets the suction on one branch of the fume ducting
  PartDef(
    id: 'duct-damper', en: 'Duct damper', ar: 'دامبر دكت', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '60 × 60 · 40 cm · manual quadrant',
    build: (_) => Mesh([
      ...box(const V3(0, 0, 0), const V3(40, 60, 60), galvanised),
      ...box(const V3(-18.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...box(const V3(18.5, 0, 0), const V3(3, 66, 66), tone(aluminium, -0.06)),
      ...cylinder(const V3(0, 0, 30), const V3(0, 0, 38), 1.2, steelDark, sides: 8), // spindle
      ...box(const V3(0, 6, 39), const V3(18, 16, 1), safetyYellow), // quadrant plate
      ...box(const V3(4, 10, 40), const V3(2, 16, 2), fireRed), // lever
      Face([const V3(-20.01, -28, 28), const V3(-20.01, -28, -28), const V3(-20.01, 28, -28), const V3(-20.01, 28, 28)], ductInside, normal: _nx),
      Face([const V3(20.01, -28, -28), const V3(20.01, -28, 28), const V3(20.01, 28, 28), const V3(20.01, 28, -28)], ductInside, normal: _px),
    ]),
    ports: (_) => [const Port('a', PortType.ductOpening, '600x600', V3(-20, 0, 0), _nx), const Port('b', PortType.ductOpening, '600x600', V3(20, 0, 0), _px)],
  ),
  // 39 ── bag filter / dry scrubber module of a gas treatment centre: dirty pot gas in, clean gas out
  PartDef(
    id: 'bag-filter', en: 'Bag filter (scrubber)', ar: 'فلتر أكياس (سكربر)', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '3 × 2.5 × 6 m · alumina dry scrubbing',
    build: (_) => Mesh([
      for (final x in [-130.0, 130.0]) for (final z in [-100.0, 100.0]) ...box(V3(x, 90, z), const V3(16, 180, 16), steelDark), // legs
      ...box(const V3(0, 150, 0), const V3(180, 60, 140), galvanised), // hopper (squared)
      ...box(const V3(0, 110, 0), const V3(60, 20, 40), galvanised),
      ...cylinder(const V3(0, 80, 0), const V3(0, 100, 0), 14, motorBlue, sides: 14), // rotary valve
      ...box(const V3(0, 330, 0), const V3(300, 300, 250), galvanised), // housing with the bags
      for (var i = 0; i < 5; i++) ...box(V3(-120 + 60.0 * i, 330, 125.5), const V3(4, 300, 1), tone(galvanised, -0.1)), // stiffeners
      ...box(const V3(0, 495, 0), const V3(300, 30, 250), tone(galvanised, -0.08)), // clean-air plenum
      ...box(const V3(-165, 330, 0), const V3(30, 66, 66), galvanised), // inlet stub
      ...box(const V3(165, 495, 0), const V3(30, 66, 66), galvanised), // outlet stub
      ...tube(const V3(-150, 515, -125), const V3(150, 515, -125), 2.4, safetyYellow, slice: 60), // roof handrail
      ...tube(const V3(-150, 515, 125), const V3(150, 515, 125), 2.4, safetyYellow, slice: 60),
    ]),
    ports: (_) => [const Port('inlet', PortType.ductOpening, '600x600', V3(-180, 330, 0), _nx), const Port('outlet', PortType.ductOpening, '600x600', V3(180, 495, 0), _px)],
  ),
  // 40 ── exhaust stack: where the cleaned gas leaves
  PartDef(
    id: 'exhaust-stack', en: 'Exhaust stack', ar: 'مدخنة', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => 'Ø150 · 12 m · with sampling platform',
    build: (_) => Mesh([
      ...box(const V3(0, 10, 0), const V3(220, 20, 220), concrete),
      ...tube(const V3(0, 20, 0), const V3(0, 1200, 0), 75, galvanised, slice: 100, sides: 22),
      ...box(const V3(-90, 150, 0), const V3(30, 66, 66), galvanised), // inlet stub
      ...cylinder(const V3(0, 800, 0), const V3(0, 805, 0), 110, safetyYellow, sides: 22), // sampling platform
      for (var i = 0; i < 3; i++) ...cylinder(V3(0, 1100 + 30.0 * i, 0), V3(0, 1106 + 30.0 * i, 0), 77, fireRed, sides: 22), // aircraft-warning bands
    ]),
    ports: (_) => [const Port('inlet', PortType.ductOpening, '600x600', V3(-105, 150, 0), _nx)],
  ),
  // 41 ── reduction pot (electrolysis cell) with its hoods and fume take-off: the heart of the potline
  PartDef(
    id: 'reduction-pot', en: 'Reduction pot (cell)', ar: 'خلية اختزال (بوت)', family: Family.ductwork, sizes: const ['600x600'],
    label: (_) => '14 × 4 m · prebake cell · fume take-off',
    build: (_) => Mesh([
      ...box(const V3(0, 70, 0), const V3(1400, 140, 400), steelDark), // pot shell
      for (var i = 0; i < 8; i++) ...box(V3(-630 + 180.0 * i, 70, 0), const V3(14, 150, 420), tone(steelDark, -0.08)), // cradles
      for (final z in [-1.0, 1.0]) for (var i = 0; i < 7; i++) ...box(V3(-600 + 200.0 * i, 175, z * 175), const V3(190, 70, 50), aluminium), // hood covers
      ...box(const V3(0, 230, 0), const V3(1400, 40, 300), tone(aluminium, -0.05)), // superstructure deck
      for (var i = 0; i < 10; i++) ...box(V3(-585 + 130.0 * i, 290, 0), const V3(10, 80, 10), alu), // anode rods
      ...box(const V3(0, 335, 0), const V3(1300, 16, 30), copper), // anode beam
      for (final x in [-650.0, 650.0]) ...box(V3(x, 290, 0), const V3(30, 140, 60), tone(galvanised, -0.2)), // gantry posts
      ...box(const V3(0, 375, 0), const V3(1400, 20, 60), tone(galvanised, -0.2)), // gantry beam
      ...box(const V3(715, 290, 0), const V3(30, 66, 66), galvanised), // fume take-off stub
      for (var i = 0; i < 6; i++) ...cylinder(V3(-500 + 200.0 * i, 250, -150), V3(-500 + 200.0 * i, 280, -150), 8, motorBlue, sides: 10), // point feeders
    ]),
    ports: (_) => [const Port('fume', PortType.ductOpening, '600x600', V3(730, 290, 0), _px)],
  ),
  // 42 ── self-closing safety gate for a ladder opening in a handrail
  PartDef(
    id: 'safety-gate', en: 'Self-closing gate', ar: 'بوابة تتسكر بروحها', family: Family.platform, sizes: const ['100'],
    label: (_) => '100 cm · spring hinge · swings inward',
    build: (_) => Mesh([
      ...tube(const V3(-48, 108, 0), const V3(48, 108, 0), 2.4, safetyYellow, slice: 34),
      ...tube(const V3(-48, 55, 0), const V3(48, 55, 0), 1.7, safetyYellow, slice: 34),
      for (final x in [-48.0, 48.0]) ...tube(V3(x, 40, 0), V3(x, 108, 0), 2.0, safetyYellow, slice: 34),
      ...cylinder(const V3(-50, 70, 0), const V3(-50, 90, 0), 3.2, steelDark, sides: 10), // spring hinge
    ]),
    ports: (_) => [const Port('a', PortType.railPost, 'Ø4.8', V3(-50, 110, 0), _nx), const Port('b', PortType.railPost, 'Ø4.8', V3(50, 110, 0), _px)],
  ),
  // 43 ── anchor base plate, chemically anchored to the concrete
  PartDef(
    id: 'anchor-plate', en: 'Anchor base plate', ar: 'بيس بليت', family: Family.structure, sizes: const ['M16'],
    label: (_) => '40 × 40 × 2 cm · 4 × M16 anchors',
    build: (_) => Mesh([
      ...box(const V3(0, 1, 0), const V3(40, 2, 40), steelDark),
      for (final x in [-15.0, 15.0]) for (final z in [-15.0, 15.0]) ...[
        ...cylinder(V3(x, 2, z), V3(x, 5, z), 0.8, galvanised, sides: 6),
        ...cylinder(V3(x, 2, z), V3(x, 3, z), 1.6, galvanised, sides: 6),
      ],
    ]),
    ports: (_) => [const Port('top', PortType.boltPlate, 'M16', V3(0, 2, 0), _py)],
  ),
  // 44 ── steel column (HEB200)
  PartDef(
    id: 'steel-column', en: 'Steel column', ar: 'عمود حديد', family: Family.structure, sizes: const ['HEB200'],
    label: (_) => 'HEB200 · 300 cm · cap plate',
    build: (_) => Mesh([
      ...box(const V3(0, 150, -9), const V3(20, 300, 1.5), structural), // flange
      ...box(const V3(0, 150, 9), const V3(20, 300, 1.5), structural), // flange
      ...box(const V3(0, 150, 0), const V3(1, 300, 17), structural), // web
      ...box(const V3(0, 300.75, 0), const V3(24, 1.5, 24), structural), // cap plate
      ...box(const V3(0, 0.75, 0), const V3(24, 1.5, 24), structural), // base plate
    ]),
    ports: (_) => [
      const Port('base', PortType.boltPlate, 'HEB200', V3(0, 0, 0), _ny),
      const Port('top', PortType.boltPlate, 'HEB200', V3(0, 301.5, 0), _py),
      const Port('side-a', PortType.boltPlate, 'HEB200', V3(10, 200, 0), _px),
      const Port('side-b', PortType.boltPlate, 'HEB200', V3(-10, 200, 0), _nx),
      const Port('side-c', PortType.boltPlate, 'HEB200', V3(0, 200, 10), _pz),
      const Port('side-d', PortType.boltPlate, 'HEB200', V3(0, 200, -10), _nz),
    ],
  ),
  // 45 ── steel beam (HEB200), sits on columns or bolts to a column side
  PartDef(
    id: 'steel-beam', en: 'Steel beam', ar: 'جسر حديد (بيم)', family: Family.structure, sizes: const ['HEB200'],
    label: (_) => 'HEB200 · 300 cm',
    build: (_) => Mesh([
      ...bar(const V3(0, 0.75, 0), const V3(300, 1.5, 20), structural, slice: 60),
      ...bar(const V3(0, 19.25, 0), const V3(300, 1.5, 20), structural, slice: 60),
      ...bar(const V3(0, 10, 0), const V3(300, 17, 1), structural, slice: 60),
      for (final x in [-149.25, 149.25]) ...box(V3(x, 10, 0), const V3(1.5, 20, 20), structural), // end plates
    ]),
    ports: (_) => [
      const Port('seat-a', PortType.boltPlate, 'HEB200', V3(-140, 0, 0), _ny),
      const Port('seat-b', PortType.boltPlate, 'HEB200', V3(140, 0, 0), _ny),
      const Port('end-a', PortType.boltPlate, 'HEB200', V3(-150, 10, 0), _nx),
      const Port('end-b', PortType.boltPlate, 'HEB200', V3(150, 10, 0), _px),
      const Port('top', PortType.boltPlate, 'HEB200', V3(0, 20, 0), _py),
    ],
  ),
  // 46 ── angle bracket (cleat): bolts to a wall or column and carries something on top
  PartDef(
    id: 'angle-bracket', en: 'Angle bracket', ar: 'زاوية تثبيت', family: Family.structure, sizes: const ['L100'],
    label: (_) => 'L100×100×10 · 20 cm · gusset',
    build: (_) => Mesh([
      ...box(const V3(0.5, 10, 0), const V3(1, 20, 20), structural), // back leg
      ...box(const V3(10, 19.5, 0), const V3(20, 1, 20), structural), // top leg
      Face([const V3(1, 1, 0), const V3(19, 19, 0), const V3(1, 19, 0)], tone(structural, -0.08), twoSided: true), // gusset
      for (final z in [-6.0, 6.0]) ...cylinder(V3(0, 10, z), V3(-1.2, 10, z), 1.4, galvanised, sides: 6), // bolts
    ]),
    ports: (_) => [const Port('back', PortType.boltPlate, 'L100', V3(0, 10, 0), _nx), const Port('top', PortType.boltPlate, 'L100', V3(10, 20, 0), _py)],
  ),
  // 47 ── flat bar stay / brace, bolted at both ends
  PartDef(
    id: 'flat-bar', en: 'Flat bar stay', ar: 'فلات بار', family: Family.structure, sizes: const ['50x10'],
    label: (_) => '50 × 10 mm · 100 cm · bolted both ends',
    build: (_) => Mesh([
      ...bar(const V3(0, 0, 0), const V3(100, 5, 1), galvanised, slice: 34),
      for (final x in [-46.0, 46.0]) ...cylinder(V3(x, 0, 0.5), V3(x, 0, 1.8), 1.3, steelDark, sides: 6),
    ]),
    ports: (_) => [const Port('a', PortType.boltPlate, '50x10', V3(-50, 0, 0), _nx), const Port('b', PortType.boltPlate, '50x10', V3(50, 0, 0), _px)],
  ),
  // 48 ── concrete cable / service trench with steel edge angles
  PartDef(
    id: 'concrete-trench', en: 'Concrete trench', ar: 'خندق خرساني', family: Family.structure, sizes: const ['600'],
    label: (_) => '200 cm long · 60 wide · 60 deep',
    build: (_) => Mesh([
      ...bar(const V3(0, 7.5, 0), const V3(200, 15, 90), concrete, slice: 50), // floor slab
      ...bar(const V3(0, 45, -37.5), const V3(200, 60, 15), concrete, slice: 50), // wall
      ...bar(const V3(0, 45, 37.5), const V3(200, 60, 15), concrete, slice: 50), // wall
      for (final z in [-30.5, 30.5]) ...bar(V3(0, 74, z), const V3(200, 2, 3), galvanised, slice: 50), // edge angles
    ]),
    ports: (_) => [const Port('edge', PortType.boltPlate, 'trench', V3(0, 75, 37.5), _py)],
  ),
  // 49 ── hinged chequer-plate cover (his door box): closed, or held open by a stay or a door-closer arm
  PartDef(
    id: 'hinged-cover', en: 'Hinged cover', ar: 'غطا بمفصلات', family: Family.structure, sizes: const ['closed', 'stay', 'closer arm', 'flat bar'],
    label: (k) => switch (k) {
      'closed' => '200 × 75 cm chequer plate · closed',
      'stay' => 'held open by a telescopic stay',
      'closer arm' => 'held open by a door-closer arm',
      _ => 'held open by a flat bar stay',
    },
    build: (k) {
      final open = k != 'closed';
      final t = open ? 80 * math.pi / 180 : 0.0;
      final dir = V3(0, math.sin(t), -math.cos(t)), n = V3(0, math.cos(t), math.sin(t));
      final faces = <Face>[
        ...prism(const V3(-100, 0, 0), const V3(200, 0, 0), dir * 75, n * 1.2, chequer),
        for (final x in [-90.0, -30.0, 30.0, 90.0]) ...cylinder(V3(x - 8, 0, 0), V3(x + 8, 0, 0), 1.6, steelDark, sides: 8), // hinge knuckles
        ...box(V3(0, 1, 8), const V3(200, 2, 4), steelDark), // hinge leaf on the trench edge
      ];
      if (open) {
        final p = dir * 45 + const V3(80, 0, 0), b = const V3(80, 0, 22);
        faces.addAll(box(V3(80, 0.6, 22), const V3(12, 1.2, 12), steelDark)); // base plate
        if (k == 'stay') {
          final mid = b + (p - b) * 0.55;
          faces.addAll([...cylinder(b, mid, 1.6, galvanised, sides: 8), ...cylinder(mid - (p - b) * 0.05, p, 1.0, aluminium, sides: 8)]);
        } else if (k == 'closer arm') {
          final body = dir * 12 + const V3(60, 0, 0) + n * 3;
          final elbow = b + const V3(-10, 25, -6);
          faces.addAll([
            ...box(body, const V3(24, 5, 6), rubber), // closer body
            ...prism(body - const V3(1, 1, 1), elbow - body, const V3(0, 0, 2), const V3(2, 0, 0), steelDark), // arm 1
            ...prism(elbow, b - elbow, const V3(0, 0, 2), const V3(2, 0, 0), steelDark), // arm 2
          ]);
        } else {
          faces.addAll(prism(b, p - b, const V3(5, 0, 0), const V3(0, 0, 1), galvanised));
        }
      }
      return Mesh(faces);
    },
    ports: (_) => [const Port('hinge', PortType.boltPlate, 'trench', V3(0, 0, 0), _ny)],
  ),
  // 50 ── metal tapping crucible (ladle): takes liquid aluminium from the pots to the casthouse
  PartDef(
    id: 'crucible', en: 'Tapping crucible', ar: 'كروسبل (بوطقة)', family: Family.lifting, sizes: const ['1t'],
    label: (_) => '8 t metal · refractory lined · siphon',
    build: (_) => Mesh([
      ...tube(const V3(0, 0, 0), const V3(0, 140, 0), 85, steelDark, slice: 35, sides: 22),
      ...cylinder(const V3(0, 140, 0), const V3(0, 150, 0), 90, tone(steelDark, 0.08), sides: 22), // lid ring
      ...cylinder(const V3(0, 150, 0), const V3(0, 154, 0), 70, refractory, sides: 22), // lid
      ...cylinder(const V3(40, 154, 0), const V3(120, 200, 0), 6, steelDark, sides: 10), // siphon tube
      for (final z in [-1.0, 1.0]) ...cylinder(V3(0, 100, z * 85), V3(0, 100, z * 100), 8, steelDark, sides: 10), // trunnions
      ...ring(const V3(0, 100, 0), _px, 100, 4, safetyYellow, from: 0, to: math.pi, segs: 18, sides: 6), // bail
    ]),
    ports: (_) => [const Port('bail', PortType.hook, '1t', V3(0, 200, 0), _py)],
  ),
  // 51 ── anode assembly: carbon block on a steel stub yoke and aluminium rod
  PartDef(
    id: 'anode-assembly', en: 'Anode assembly', ar: 'أنود (كربون مع قضيب)', family: Family.lifting, sizes: const ['1t'],
    label: (_) => 'carbon 160 × 70 × 60 · rod 180 cm',
    build: (_) => Mesh([
      ...box(const V3(0, 30, 0), const V3(160, 60, 70), carbon),
      for (final x in [-45.0, -15.0, 15.0, 45.0]) ...cylinder(V3(x, 55, 0), V3(x, 80, 0), 8, castIron, sides: 12), // stubs
      ...box(const V3(0, 84, 0), const V3(110, 10, 14), castIron), // yoke
      ...box(const V3(0, 175, 0), const V3(12, 180, 12), alu), // rod
      ...box(const V3(0, 260, 0), const V3(22, 10, 14), alu), // hook head
    ]),
    ports: (_) => [const Port('top', PortType.hook, '1t', V3(0, 265, 0), _py)],
  ),
  // 52 ── pillar jib crane: a hoist anywhere in a 4 m circle
  PartDef(
    id: 'jib-crane', en: 'Jib crane', ar: 'كرين ذراع', family: Family.lifting, sizes: const ['1t'],
    label: (_) => '1 t · 4 m arm · 4 m under the arm',
    build: (_) => Mesh([
      ...box(const V3(0, 2, 0), const V3(80, 4, 80), concrete),
      ...tube(const V3(0, 4, 0), const V3(0, 430, 0), 15, safetyYellow, slice: 60, sides: 16),
      ...bar(const V3(200, 412, 0), const V3(400, 20, 14), safetyYellow, slice: 60), // arm
      ...prism(const V3(0, 320, 0), const V3(200, 82, 0), const V3(0, 0, 4), const V3(0, 6, 0), safetyYellow), // tie
      ...box(const V3(300, 397, 0), const V3(26, 10, 22), steelDark), // trolley
    ]),
    ports: (_) => [const Port('eye', PortType.hook, '1t', V3(300, 392, 0), _ny)],
  ),
  ..._moreParts,
];

final partsById = {for (final p in parts) p.id: p, 'drawn': drawnPart};
/// An id this phone doesn't know yet (his own part, still loading) draws as a plain grey box instead of crashing.
PartDef partById(String id) => partsById[id] ?? PartDef(
      id: id, en: 'Part', ar: 'قطعة', family: Family.pipework, sizes: const ['as built'], label: (_) => '',
      build: (_) => Mesh(box(const V3(0, 20, 0), const V3(40, 40, 40), galvanised)), ports: (_) => const []);

/// Ports drawn as rings for checking and for snapping: colour by state.
const portIdle = Color(0xFF16191D), portOk = Color(0xFF1FA85A), portBad = Color(0xFFD63B2F);

/// The parts whose name (either language) or other names contain every word he typed; names that start with it come first.
List<PartDef> findParts(String q, List<PartDef> all) {
  String plain(String s) => s.toLowerCase().replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي').replaceAll(RegExp('[\u064B-\u0652]'), '');
  final words = plain(q).trim().split(RegExp(r'\s+'));
  // "valves" finds "valve"; "الخزان" finds "خزان".
  bool has(String text, String w) => text.contains(w) || (w.length > 3 && w.endsWith('s') && text.contains(w.substring(0, w.length - 1))) || (w.length > 4 && w.startsWith('ال') && text.contains(w.substring(2)));
  final hits = [for (final p in all) if (words.every((w) => has(plain('${p.en} ${p.ar} ${p.tags} ${p.id}'), w))) p];
  int rank(PartDef p) => plain(p.en).startsWith(words.first) || plain(p.ar).startsWith(words.first) ? 0 : has(plain('${p.en} ${p.ar}'), words.first) ? 1 : 2;
  final order = {for (final (i, p) in hits.indexed) p: rank(p) * 1000 + i};
  return hits..sort((a, b) => order[a]!.compareTo(order[b]!));
}

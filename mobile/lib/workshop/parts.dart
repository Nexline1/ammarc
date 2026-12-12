// The 14 Workshop parts from docs/workshop-plan.md, built from primitives at real size (cm), in their material
// colours, each with its typed ports in part space. Pipe parts come in DN50 / DN100 / DN150.
import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'iso.dart';

// ---------- materials (plan §3) ----------
const galvanised = Color(0xFF9AA3AD);
const aluminium = Color(0xFFC9D0D8);
const safetyYellow = Color(0xFFF5B800);
const copper = Color(0xFFB8733D);
const rubber = Color(0xFF2B2B2B);
const fireRed = Color(0xFFAF2B1E);
const glass = Color(0xFFA9D6E5);
const ductInside = Color(0xFF4A5058);

// ---------- ports (plan §2) ----------
enum PortType { pipeEnd, flangeFace, ductOpening, doorFrame, deckEdge, railPost, ladderTop, beamFlange, hook }

enum Family { pipework, ductwork, platform, lifting }

extension PortTypeInfo on PortType {
  String get label => const ['pipe end', 'flange face', 'duct opening', 'door frame', 'deck edge', 'rail joint', 'ladder top', 'beam end', 'hook'][index];
  Family get family => switch (this) {
        PortType.pipeEnd || PortType.flangeFace => Family.pipework,
        PortType.ductOpening || PortType.doorFrame => Family.ductwork,
        PortType.deckEdge || PortType.railPost || PortType.ladderTop => Family.platform,
        PortType.beamFlange || PortType.hook => Family.lifting,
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
  const PartDef({required this.id, required this.en, required this.ar, required this.family, required this.sizes, required this.label, required this.build, required this.ports, this.first});
  final String id, en, ar;
  final Family family;
  final List<String> sizes; // the sizes he can pick; the first is the default... see [defaultSize]
  final String Function(String size) label; // "DN100 · 200 cm"
  final Mesh Function(String size) build;
  final List<Port> Function(String size) ports;
  final String? first; // his own parts: the size seen in the photo
  String get defaultSize => first ?? (sizes.contains('DN100') ? 'DN100' : sizes.first);
}

// ---------- pipe size tables (ISO 4200, EN 1092-1 PN16, EN 558 series 14) ----------
const _dn = ['DN50', 'DN100', 'DN150'];
double od(String dn) => const {'DN50': 6.03, 'DN100': 11.43, 'DN150': 16.83}[dn]!;
double elbowA(String dn) => const {'DN50': 7.6, 'DN100': 15.2, 'DN150': 22.9}[dn]!;
double flangeOd(String dn) => const {'DN50': 16.5, 'DN100': 22.0, 'DN150': 28.5}[dn]!;
double flangeLen(String dn) => const {'DN50': 9.0, 'DN100': 11.0, 'DN150': 12.0}[dn]!;
double valveF(String dn) => const {'DN50': 15.0, 'DN100': 19.0, 'DN150': 21.0}[dn]!;
double valveH(String dn) => const {'DN50': 32.0, 'DN100': 45.0, 'DN150': 58.0}[dn]!;
double teeC(String dn) => const {'DN50': 6.4, 'DN100': 10.5, 'DN150': 14.3}[dn]!; // ASME B16.9 centre to end
double wheelD(String dn) => const {'DN50': 16.0, 'DN100': 25.0, 'DN150': 32.0}[dn]!;
int boltCount(String dn) => dn == 'DN50' ? 4 : 8;

const _px = V3(1, 0, 0), _nx = V3(-1, 0, 0), _py = V3(0, 1, 0), _ny = V3(0, -1, 0), _pz = V3(0, 0, 1), _nz = V3(0, 0, -1);

/// A long round member cut into short slices, so it sorts correctly against things beside it.
List<Face> tube(V3 a, V3 b, double r, Color c, {double slice = 40, bool caps = true, int sides = 14}) {
  final n = math.max(1, ((b - a).length / slice).ceil());
  return [
    for (var i = 0; i < n; i++) ...cylinder(a + (b - a) * (i / n), a + (b - a) * ((i + 1) / n), r, c, sides: sides, caps: caps && n == 1),
    if (caps && n > 1) ...[...cylinder(a, a + (b - a).unit * 0.01, r, c, sides: sides).skip(sides).take(1), ...cylinder(b - (b - a).unit * 0.01, b, r, c, sides: sides).skip(sides + 1)],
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
    final n = boltCount(dn), br = r - (dn == 'DN150' ? 2.6 : 2.0), hx = x1 + 0.9;
    for (var i = 0; i < n; i++) {
      final t = 2 * math.pi * (i + 0.5) / n;
      faces.addAll(cylinder(V3(x1, br * math.cos(t), br * math.sin(t)), V3(hx, br * math.cos(t), br * math.sin(t)), dn == 'DN150' ? 1.0 : 0.8, tone(c, -0.12), sides: 6));
    }
  }
  return faces;
}

V3 _mirrorX(V3 p) => V3(-p.x, p.y, p.z);
List<Face> _mirrorFaces(List<Face> fs) => [for (final f in fs) Face([for (final p in f.pts.reversed) _mirrorX(p)], f.color, normal: _mirrorX(f.normal), opacity: f.opacity, edge: f.edge, twoSided: f.twoSided)];

final parts = <PartDef>[
  // 1 ── straight pipe
  PartDef(
    id: 'pipe-straight', en: 'Straight pipe', ar: 'أنبوب مستقيم', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · 200 cm',
    build: (dn) => Mesh(tube(const V3(-100, 0, 0), const V3(100, 0, 0), od(dn) / 2, galvanised)),
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(-100, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, const V3(100, 0, 0), _px)],
  ),
  // 2 ── 90° elbow (long radius)
  PartDef(
    id: 'pipe-elbow-90', en: '90° pipe elbow', ar: 'كوع أنبوب ٩٠°', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · long radius',
    build: (dn) {
      final a = elbowA(dn), r = od(dn) / 2;
      return Mesh([
        ...bend(V3(-a, a, 0), _ny, _px, a, r, galvanised),
        ...cylinder(V3(-a - 0.01, 0, 0), V3(-a, 0, 0), r, galvanised).skip(14),
        ...cylinder(V3(0, a, 0), V3(0, a + 0.01, 0), r, galvanised).skip(15),
      ]);
    },
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, V3(-elbowA(dn), 0, 0), _nx), Port('b', PortType.pipeEnd, dn, V3(0, elbowA(dn), 0), _py)],
  ),
  // 3 ── weld-neck flange set (flange, gasket, studs)
  PartDef(
    id: 'flange-pair', en: 'Flange set', ar: 'طقم فلنجة', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · PN16 · Ø${flangeOd(dn).toStringAsFixed(1)}',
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
    id: 'gate-valve', en: 'Gate valve', ar: 'محبس بوابي', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · ${valveF(dn).toStringAsFixed(0)} cm face to face',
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
      ...flangeDisc(110, 112, 'DN100', galvanised, bolts: false),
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
    id: 'pipe-tee', en: 'Pipe tee', ar: 'تي أنبوب', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · equal tee',
    build: (dn) {
      final c = teeC(dn), r = od(dn) / 2;
      return Mesh([
        ...cylinder(V3(-c, 0, 0), V3(c, 0, 0), r, galvanised, sides: 16),
        ...cylinder(V3(0, 0, r * 0.6), V3(0, 0, c), r, galvanised, sides: 16, caps: false),
        ...cylinder(V3(0, 0, c - 0.01), V3(0, 0, c), r, galvanised, sides: 16).skip(17),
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
    id: 'ball-valve', en: 'Ball valve', ar: 'محبس كروي', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · quarter-turn lever',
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
    id: 'blind-flange', en: 'Blind flange', ar: 'فلنجة عمياء', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · PN16 · closes the line',
    build: (dn) => Mesh(flangeDisc(0, 2.4, dn, galvanised)),
    ports: (dn) => [Port('face', PortType.flangeFace, dn, const V3(0, 0, 0), _nx)],
  ),
  // 18 ── short pipe
  PartDef(
    id: 'pipe-short', en: 'Short pipe', ar: 'أنبوب قصير', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · 50 cm',
    build: (dn) => Mesh(tube(const V3(-25, 0, 0), const V3(25, 0, 0), od(dn) / 2, galvanised)),
    ports: (dn) => [Port('a', PortType.pipeEnd, dn, const V3(-25, 0, 0), _nx), Port('b', PortType.pipeEnd, dn, const V3(25, 0, 0), _px)],
  ),
  // 19 ── swing check valve (flow one way: the cap's arrow)
  PartDef(
    id: 'check-valve', en: 'Check valve', ar: 'محبس عدم رجوع', family: Family.pipework, sizes: _dn,
    label: (dn) => '$dn · swing check · one way',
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
];

final partsById = {for (final p in parts) p.id: p};
/// An id this phone doesn't know yet (his own part, still loading) draws as a plain grey box instead of crashing.
PartDef partById(String id) => partsById[id] ?? PartDef(
      id: id, en: 'Part', ar: 'قطعة', family: Family.pipework, sizes: const ['as built'], label: (_) => '',
      build: (_) => Mesh(box(const V3(0, 20, 0), const V3(40, 40, 40), galvanised)), ports: (_) => const []);

/// Ports drawn as rings for checking and for snapping: colour by state.
const portIdle = Color(0xFF16191D), portOk = Color(0xFF1FA85A), portBad = Color(0xFFD63B2F);

// The second shelf: machines, instruments, electrical, building and site. Real sizes in cm. Floor-standing things have
// their base at y = 0; inline pipe parts have their axis at y = 0, like the first shelf.
part of 'parts.dart';

const _white = Color(0xFFE6E4DC), _cream = Color(0xFFD8D3C4), _panel = Color(0xFFC4C8CB), _cable = Color(0xFF35383D);
const _dial = Color(0xFFF4F1EA), _wood = Color(0xFFB98A55), _block = Color(0xFFC3BEB2), _orange = Color(0xFFE0701F);
const _lamp = Color(0xFFFFF3C4), _skin = Color(0xFFC68E6A), _navy = Color(0xFF2C4263), _screen = Color(0xFF22384A);

List<Face> _bx(double x, double y, double z, double w, double h, double d, Color c) => box(V3(x, y, z), V3(w, h, d), c);
List<Face> _cy(V3 a, V3 b, double r, Color c, {int sides = 14}) => cylinder(a, b, r, c, sides: sides);

/// A square-section member between any two points (a brace, a slanted leg).
List<Face> _strut(V3 a, V3 b, double w, Color c) => cylinder(a, b, w * 0.7, c, sides: 4);

/// A nozzle from [from] out to its flange face at [to].
List<Face> _nozzle(V3 from, V3 to, String dn, Color c) {
  final d = (to - from).unit;
  return [...cylinder(from, to - d * 2, od(dn) / 2, c), ...cylinder(to - d * 2, to, flangeOd(dn) / 2, c, sides: 20)];
}

/// Two flanges and a round body along x: what every inline valve and meter starts from.
List<Face> _inlineBody(String dn, double h, Color c, {double fat = 1.25}) {
  final half = flangeDisc(h - 2, h, dn, c, bolts: false);
  return [..._mirrorFaces(half), ...half, ...cylinder(V3(-h + 2, 0, 0), V3(h - 2, 0, 0), od(dn) / 2 * fat, c, sides: 16)];
}

List<Port> _ab(PortType t, String size, double h) => [Port('a', t, size, V3(-h, 0, 0), _nx), Port('b', t, size, V3(h, 0, 0), _px)];
List<Port> _sections(String size, double h, [double y = 0]) =>
    [Port('a', PortType.section, size, V3(-h, y, 0), _nx), Port('b', PortType.section, size, V3(h, y, 0), _px)];

/// An electric motor lying along x from [x0], [l] long: finned body, fan cowl, terminal box, feet.
List<Face> _motor(double x0, double l, double y, double r, Color c, {double z = 0}) => [
      ..._cy(V3(x0, y, z), V3(x0 + l * 0.8, y, z), r, c, sides: 20),
      ..._cy(V3(x0 + l * 0.8, y, z), V3(x0 + l, y, z), r * 0.94, tone(c, -0.15), sides: 20),
      for (var i = 1; i < 5; i++) ...ring(V3(x0 + l * 0.8 * i / 5, y, z), _px, r, r * 0.05, tone(c, -0.1), segs: 18),
      ..._bx(x0 + l * 0.35, y + r + 2, z, l * 0.25, 5, r * 0.8, tone(c, 0.05)),
      for (final s in [-1.0, 1.0]) ..._bx(x0 + l * 0.4, y - r + 1, z + s * r * 0.75, l * 0.5, r * 0.5, 3, c),
    ];

List<Face> _legs(double x, double z, double h, double w, Color c) => [for (final sx in [-1.0, 1.0]) for (final sz in [-1.0, 1.0]) ..._bx(sx * x, h / 2, sz * z, w, h, w, c)];

/// A masonry wall 300 long, 280 high, 20 thick, with an opening [w] × [h] starting [sill] up (none when w = 0).
List<Face> _wall({double w = 0, double h = 0, double sill = 0}) => w == 0
    ? _bx(0, 140, 0, 300, 280, 20, _block)
    : [
        for (final s in [-1.0, 1.0]) ..._bx(s * (150 + w / 2) / 2, 140, 0, 150 - w / 2, 280, 20, _block),
        ..._bx(0, (280 + sill + h) / 2, 0, w, 280 - sill - h, 20, _block),
        if (sill > 0) ..._bx(0, sill / 2, 0, w, sill, 20, _block),
      ];

PartDef _part(String id, String en, String ar, Family family, String label, List<Face> Function(String) build,
        {List<String> sizes = const ['standard'], List<Port> Function(String)? ports, required String words, String tags = ''}) =>
    PartDef(
        id: id, en: en, ar: ar, family: family, sizes: sizes, words: words, tags: tags,
        label: (s) => dnAll.contains(s) ? '${dnLabel(s)} · $label' : label,
        build: (s) => Mesh(build(s)), ports: ports ?? (_) => const []);

final _moreParts = <PartDef>[
  // ── pipework: valves, instruments, supports ──
  _part('control-valve', 'Control valve', 'محبس تحكم', Family.pipework, 'diaphragm actuator · positioner', sizes: dnAll, (dn) {
    final f = valveF(dn) / 2 + 2, r = od(dn) / 2;
    return [
      ..._inlineBody(dn, f, steelDark, fat: 1.35),
      ..._cy(V3(0, r, 0), V3(0, r * 2.2, 0), r * 0.9, steelDark),
      for (final z in [-3.5, 3.5]) ..._cy(V3(0, r * 2.2, z), V3(0, r * 2.2 + 20, z), 0.9, galvanised, sides: 8), // yoke
      ..._cy(V3(0, r * 2.2, 0), V3(0, r * 2.2 + 20, 0), 0.7, alu, sides: 8),
      ...lathe(V3(0, r * 2.2 + 20, 0), _py, [(0, 5), (4, r + 9), (6, r + 9), (10, 5), (10, 0)], motorBlue), // diaphragm
      ..._bx(0, r * 2.2 + 11, 7, 8, 9, 5, _panel),
    ];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, valveF(dn) / 2 + 2), words: 'cast-steel globe control valve with a blue diaphragm actuator on a yoke and a grey positioner', tags: 'pneumatic actuator automatic اوتوماتيك هوائي'),
  _part('motor-valve', 'Motorised valve', 'محبس كهربائي', Family.pipework, 'electric actuator', sizes: dnAll, (dn) {
    final f = valveF(dn) / 2, r = od(dn) / 2, y = r * 2.6;
    return [
      ..._inlineBody(dn, f, steelDark), ..._cy(V3(0, r, 0), V3(0, y, 0), r * 0.8 + 1, steelDark),
      ..._bx(0, y + 6, 0, 12, 12, 13, motorBlue), ..._cy(V3(0, y + 6, -6), V3(0, y + 6, -20), 4.6, motorBlue), // gearbox + motor
      ..._cy(V3(0, y + 6, 6.5), V3(0, y + 6, 10), 1.2, galvanised, sides: 8), ...ring(V3(0, y + 6, 10), _pz, 6, 0.7, rubber), // hand override
    ];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, valveF(dn) / 2), words: 'steel gate valve with a blue electric actuator and a small side handwheel', tags: 'MOV actuator electric موتور'),
  _part('relief-valve', 'Relief valve', 'محبس أمان', Family.pipework, 'spring loaded · angle', sizes: _dn, (dn) {
    final c = teeC(dn) + 5, r = od(dn) / 2;
    return [
      ..._nozzle(V3(0, 0, 0), V3(0, -c, 0), dn, fireRed), ..._nozzle(V3(0, 0, 0), V3(c, 0, 0), dn, fireRed),
      ..._cy(V3(0, -r, 0), V3(0, r * 1.4, 0), r * 1.35, fireRed, sides: 18), ..._cy(V3(0, r * 1.4, 0), V3(0, r * 1.4 + 18, 0), r * 0.8 + 1, fireRed),
      ..._cy(V3(0, r * 1.4 + 18, 0), V3(0, r * 1.4 + 23, 0), 2, brass, sides: 8), ..._bx(-5, r * 1.4 + 19, 0, 14, 1.5, 2, galvanised),
    ];
  }, ports: (dn) => [Port('in', PortType.flangeFace, dn, V3(0, -teeC(dn) - 5, 0), _ny), Port('out', PortType.flangeFace, dn, V3(teeC(dn) + 5, 0, 0), _px)],
      words: 'red spring-loaded angle pressure relief valve with a test lever', tags: 'PSV PRV safety pressure سيفتي ضغط'),
  _part('flow-meter', 'Flow meter', 'عداد تدفق', Family.pipework, 'magnetic · display', sizes: dnAll, (dn) {
    final f = valveF(dn) / 2 + 3, r = od(dn) / 2;
    return [
      ..._inlineBody(dn, f, motorBlue, fat: 1.5), ..._cy(V3(0, r * 1.4, 0), V3(0, r * 1.5 + 7, 0), 1.8, motorBlue),
      ..._bx(0, r * 1.5 + 13, 0, 14, 12, 9, _white), ..._bx(0, r * 1.5 + 14, 4.6, 9, 5, 0.4, _screen),
    ];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, valveF(dn) / 2 + 3), words: 'blue flanged magnetic flow meter with a white transmitter head and small display', tags: 'instrument magmeter FT قياس'),
  _part('pressure-transmitter', 'Pressure transmitter', 'حساس ضغط', Family.pipework, 'on a 40 cm spool', sizes: dnAll, (dn) {
    final r = od(dn) / 2;
    return [
      ...tube(const V3(-20, 0, 0), const V3(20, 0, 0), r, galvanised), ..._cy(V3(0, r - 1, 0), V3(0, r + 12, 0), 0.9, galvanised, sides: 8), ..._bx(0, r + 5, 0, 4, 3, 4, brass),
      ..._bx(0, r + 14, 0, 6, 5, 6, galvanised), ..._cy(V3(0, r + 21, -6), V3(0, r + 21, 6), 5, motorBlue, sides: 18), ..._cy(V3(0, r + 21, 6), V3(0, r + 21, 6.3), 3.6, _screen, sides: 18),
    ];
  }, ports: (dn) => _ab(PortType.pipeEnd, dn, 20), words: 'galvanised pipe spool with a blue electronic pressure transmitter on a small isolation valve', tags: 'instrument PT sensor سنسر'),
  _part('temperature-probe', 'Temperature probe', 'حساس حرارة', Family.pipework, 'thermowell on a 40 cm spool', sizes: dnAll, (dn) {
    final r = od(dn) / 2;
    return [
      ...tube(const V3(-20, 0, 0), const V3(20, 0, 0), r, galvanised), ..._cy(V3(0, r - 1, 0), V3(0, r + 5, 0), 2.2, galvanised), ..._cy(V3(0, r + 5, 0), V3(0, r + 15, 0), 0.9, alu, sides: 8),
      ..._cy(V3(0, r + 15, 0), V3(0, r + 22, 0), 4.2, aluminium), ..._cy(V3(0, r + 22, 0), V3(0, r + 24, 0), 4.7, aluminium), ..._cy(V3(4, r + 18, 0), V3(9, r + 18, 0), 1.1, _cable, sides: 8),
    ];
  }, ports: (dn) => _ab(PortType.pipeEnd, dn, 20), words: 'galvanised pipe spool with a thermowell and aluminium temperature probe head', tags: 'thermocouple RTD TT instrument sensor سنسر'),
  _part('sight-glass', 'Sight glass', 'زجاجة بيان', Family.pipework, 'inline · tube glass', sizes: _dn, (dn) {
    final f = valveF(dn) / 2, half = flangeDisc(valveF(dn) / 2 - 2, valveF(dn) / 2, dn, steelDark, bolts: false);
    return [
      ..._mirrorFaces(half), ...half, for (final f in cylinder(V3(-f + 2, 0, 0), V3(f - 2, 0, 0), od(dn) / 2, glass, sides: 18, caps: false)) Face(f.pts, f.color, normal: f.normal, normals: f.normals, opacity: 0.55, edge: false),
      for (var i = 0; i < 4; i++) ..._cy(V3(-f + 2, flangeOd(dn) * 0.42 * math.cos(i * math.pi / 2 + 0.78), flangeOd(dn) * 0.42 * math.sin(i * math.pi / 2 + 0.78)), V3(f - 2, flangeOd(dn) * 0.42 * math.cos(i * math.pi / 2 + 0.78), flangeOd(dn) * 0.42 * math.sin(i * math.pi / 2 + 0.78)), 0.7, galvanised, sides: 6),
    ];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, valveF(dn) / 2), words: 'inline tubular sight glass between dark steel flanges with four tie rods', tags: 'window view'),
  _part('spectacle-blind', 'Spectacle blind', 'بلايند نظارة', Family.pipework, 'line isolation', sizes: dnAll, (dn) {
    final r = flangeOd(dn) / 2 * 0.72;
    return [..._cy(const V3(-1, 0, 0), const V3(1, 0, 0), r, steelDark, sides: 20), ..._bx(0, r * 1.25, 0, 2, r * 0.9, 5, steelDark), ...ring(V3(0, r * 2.4, 0), _px, r * 0.75, r * 0.22, steelDark, segs: 18)];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, 1), words: 'dark steel spectacle blind (figure-8) between two flanges, open side out', tags: 'figure 8 isolation عزل'),
  _part('pipe-cross', 'Pipe cross', 'وصلة صليب', Family.pipework, 'equal cross', sizes: dnAll, (dn) {
    final c = teeC(dn), r = od(dn) / 2;
    return [..._cy(V3(-c, 0, 0), V3(c, 0, 0), r, galvanised, sides: 16), ..._cy(V3(0, 0, -c), V3(0, 0, c), r, galvanised, sides: 16)];
  }, ports: (dn) => [..._ab(PortType.pipeEnd, dn, teeC(dn)), Port('c', PortType.pipeEnd, dn, V3(0, 0, teeC(dn)), _pz), Port('d', PortType.pipeEnd, dn, V3(0, 0, -teeC(dn)), _nz)], words: 'galvanised steel equal cross', tags: '4 way four'),
  _part('pipe-wall-bracket', 'Pipe on wall bracket', 'أنبوب على حامل جدار', Family.pipework, '100 cm · 30 cm off the wall', sizes: dnAll, (dn) {
    final r = od(dn) / 2, y = -r - 3;
    return [
      ...tube(const V3(-50, 0, 0), const V3(50, 0, 0), r, galvanised), ..._bx(0, y, -13, 6, 6, 34, structural), ..._bx(0, y - 8, -31, 12, 34, 2, structural), // arm, wall plate
      ..._strut(V3(0, y - 22, -30), V3(0, y - 2, -6), 4, structural), ...ring(V3.zero, _px, r + 0.8, 0.7, galvanised, from: 0, to: math.pi, segs: 10),
    ];
  }, ports: (dn) => _ab(PortType.pipeEnd, dn, 50), words: 'galvanised pipe held by a U-bolt on a grey braced steel wall bracket, plate bolted to the wall', tags: 'support cantilever ساند'),
  _part('pipe-hanger', 'Pipe on hanger', 'أنبوب معلق', Family.pipework, '100 cm · 80 cm rod', sizes: dnAll, (dn) {
    final r = od(dn) / 2;
    return [
      ...tube(const V3(-50, 0, 0), const V3(50, 0, 0), r, galvanised), ...ring(V3.zero, _px, r + 0.8, 0.9, steelDark, segs: 18),
      ..._cy(V3(0, r + 1, 0), V3(0, 80, 0), 0.8, galvanised, sides: 8), ..._bx(0, 81, 0, 14, 2, 10, steelDark),
    ];
  }, ports: (dn) => _ab(PortType.pipeEnd, dn, 50), words: 'galvanised pipe hung from above by a clevis hanger and threaded rod', tags: 'support ceiling سقف'),
  _part('steam-trap', 'Steam trap', 'مصيدة بخار', Family.pipework, 'ball float', sizes: const ['DN25', 'DN50'], (dn) {
    final f = valveF(dn) / 2 + 1;
    return [..._inlineBody(dn, f, castIron), ..._cy(V3(0, -od(dn) - 7, 0), V3(0, od(dn) / 2, 0), f * 0.8, castIron, sides: 18), ..._cy(V3(0, od(dn) / 2, 0), V3(0, od(dn) / 2 + 2, 0), f * 0.9, castIron, sides: 18)];
  }, ports: (dn) => _ab(PortType.flangeFace, dn, valveF(dn) / 2 + 1), words: 'cast-iron flanged float steam trap', tags: 'condensate'),
  _part('filter-vessel', 'Cartridge filter', 'فلتر خرطوشة', Family.pipework, '120 cm vessel · on legs', sizes: _dn, (dn) => [
        for (final a in [0.5, 2.6, 4.7]) ..._bx(18 * math.cos(a), 20, 18 * math.sin(a), 4, 40, 4, steelDark),
        ..._cy(const V3(0, 35, 0), const V3(0, 125, 0), 21, aluminium, sides: 24), ...dome(const V3(0, 35, 0), _ny, 21, 7, aluminium),
        ..._cy(const V3(0, 125, 0), const V3(0, 129, 0), 26, aluminium, sides: 24), ...dome(const V3(0, 129, 0), _py, 22, 8, aluminium),
        ..._nozzle(const V3(-18, 55, 0), const V3(-36, 55, 0), dn, aluminium), ..._nozzle(const V3(18, 105, 0), const V3(36, 105, 0), dn, aluminium),
      ], ports: (dn) => [Port('in', PortType.flangeFace, dn, const V3(-36, 55, 0), _nx), Port('out', PortType.flangeFace, dn, const V3(36, 105, 0), _px)],
      words: 'stainless-steel cartridge filter vessel on three legs with a bolted domed lid', tags: 'strainer water تصفية'),
  _part('hose-reel', 'Fire hose reel', 'بكرة خرطوم حريق', Family.pipework, 'DN25 · 30 m hose', sizes: const ['DN25'], (_) => [
        ..._bx(0, 100, -12, 14, 200, 4, structural), ..._bx(0, 1, -5, 40, 2, 40, structural), ..._cy(const V3(0, 130, -10), const V3(0, 130, 18), 4, steelDark),
        for (final z in [-6.0, 14.0]) ..._cy(V3(0, 130, z), V3(0, 130, z + 1.5), 30, fireRed, sides: 28),
        for (final r in [15.0, 20.0, 25.0]) for (final z in [-1.0, 4.0, 10.0]) ...ring(V3(0, 130, z), _pz, r, 2.3, rubber, segs: 20), ..._cy(const V3(-30, 60, 0), const V3(0, 60, 0), 1.7, fireRed), ..._cy(const V3(0, 60, 0), const V3(0, 130, 0), 1.7, fireRed),
      ], ports: (_) => [const Port('supply', PortType.pipeEnd, 'DN25', V3(-30, 60, 0), _nx)], words: 'red fire hose reel with black hose on a grey steel post', tags: 'fire fighting طوارئ هوز'),
  _part('water-tap', 'Water tap post', 'حنفية ماي', Family.pipework, 'DN25 · 100 cm post', sizes: const ['DN25'], (_) => [
        ..._bx(0, 1, 0, 25, 2, 25, concrete), ..._cy(const V3(0, 2, 0), const V3(0, 100, 0), 1.7, galvanised), ..._cy(const V3(-20, 15, 0), const V3(0, 15, 0), 1.7, galvanised),
        ..._cy(const V3(0, 92, 0), const V3(12, 92, 0), 1.6, brass), ..._cy(const V3(11, 92, 0), const V3(11, 85, 0), 1.4, brass), ..._bx(6, 96, 0, 2, 5, 7, motorBlue),
      ], ports: (_) => [const Port('supply', PortType.pipeEnd, 'DN25', V3(-20, 15, 0), _nx)], words: 'brass water tap on a galvanised standpipe', tags: 'faucet hose bib صنبور'),

  // ── machines ──
  _part('vertical-pump', 'Vertical pump', 'مضخة عمودية', Family.equipment, 'inline multistage · motor on top', sizes: _dn, (dn) => [
        ..._bx(0, 1.5, 0, 34, 3, 34, castIron), ..._cy(const V3(0, 3, 0), const V3(0, 28, 0), 13, castIron, sides: 20), ..._cy(const V3(0, 28, 0), const V3(0, 75, 0), 10, aluminium, sides: 20),
        ..._cy(const V3(0, 75, 0), const V3(0, 84, 0), 12, castIron, sides: 20), ..._cy(const V3(0, 84, 0), const V3(0, 122, 0), 13, motorBlue, sides: 20), ..._cy(const V3(0, 122, 0), const V3(0, 129, 0), 12, tone(motorBlue, -0.15), sides: 20), ..._bx(0, 102, 15, 11, 12, 7, motorBlue),
        ..._nozzle(const V3(-10, 18, 0), const V3(-26, 18, 0), dn, castIron), ..._nozzle(const V3(10, 18, 0), const V3(26, 18, 0), dn, castIron),
      ], ports: (dn) => [Port('suction', PortType.flangeFace, dn, const V3(-26, 18, 0), _nx), Port('discharge', PortType.flangeFace, dn, const V3(26, 18, 0), _px)],
      words: 'vertical inline multistage pump with a stainless sleeve and a blue motor on top', tags: 'booster water ماي'),
  _part('gear-pump', 'Gear pump', 'مضخة تروس', Family.equipment, 'oil · motor on a base frame', sizes: const ['DN50', 'DN80'], (dn) => [
        ..._bx(10, 5, 0, 100, 10, 36, steelDark), ..._bx(-25, 28, 0, 22, 26, 24, _orange), ..._motor(8, 50, 28, 13, motorBlue), ..._bx(-6, 28, 0, 18, 14, 14, safetyYellow),
        ..._nozzle(const V3(-25, 28, 10), const V3(-25, 28, 28), dn, _orange), ..._nozzle(const V3(-25, 28, -10), const V3(-25, 28, -28), dn, _orange),
      ], ports: (dn) => [Port('suction', PortType.flangeFace, dn, const V3(-25, 28, 28), _pz), Port('discharge', PortType.flangeFace, dn, const V3(-25, 28, -28), _nz)],
      words: 'orange gear pump with a yellow coupling guard and blue motor on a dark steel base', tags: 'oil hydraulic lube زيت'),
  _part('dosing-pump', 'Dosing pump skid', 'مضخة حقن', Family.equipment, 'DN25 · with chemical tank', sizes: const ['DN25'], (_) => [
        ..._bx(0, 4, 0, 130, 8, 80, _panel), ..._cy(const V3(-30, 8, 0), const V3(-30, 90, 0), 30, _white, sides: 26), ..._cy(const V3(-30, 90, 0), const V3(-30, 95, 0), 14, rubber, sides: 20),
        ..._bx(38, 30, 0, 24, 44, 24, _panel), ..._cy(const V3(38, 52, 0), const V3(38, 78, 0), 9, motorBlue), ..._cy(const V3(26, 40, 0), const V3(18, 40, 0), 7, _white),
        ..._cy(const V3(20, 40, 0), const V3(20, 104, 0), 1.7, _cable), ..._cy(const V3(20, 104, 0), const V3(65, 104, 0), 1.7, _cable),
      ], ports: (_) => [const Port('discharge', PortType.pipeEnd, 'DN25', V3(65, 104, 0), _px)], words: 'chemical dosing skid: white plastic tank, small blue diaphragm dosing pump and black hose', tags: 'chemical chlorine كيماوي'),
  _part('sump-pump', 'Submersible pump', 'مضخة غاطسة', Family.equipment, 'stands in the sump', sizes: _dn, (dn) => [
        for (final a in [0.0, 2.1, 4.2]) ..._bx(13 * math.cos(a), 5, 13 * math.sin(a), 4, 10, 4, castIron), ..._cy(const V3(0, 8, 0), const V3(0, 24, 0), 18, castIron, sides: 22), ..._cy(const V3(0, 24, 0), const V3(0, 62, 0), 12, motorBlue, sides: 20), ...dome(const V3(0, 62, 0), _py, 12, 6, motorBlue),
        ...ring(const V3(0, 68, 0), _pz, 6, 0.9, galvanised), ..._cy(const V3(6, 64, 0), const V3(10, 110, 0), 1.2, _cable, sides: 8), ..._nozzle(const V3(14, 16, 0), const V3(32, 16, 0), dn, castIron),
      ], ports: (dn) => [Port('discharge', PortType.flangeFace, dn, const V3(32, 16, 0), _px)], words: 'submersible sump pump with a cast-iron volute, blue motor body, lifting handle and black cable', tags: 'sump drain pit حفرة'),
  _part('air-compressor', 'Air compressor', 'كمبريسور هوا', Family.equipment, 'screw · 37 kW · 160 × 90 × 150', sizes: const ['DN50'], (_) => [
        ..._bx(0, 5, 0, 156, 10, 86, steelDark), ..._bx(0, 80, 0, 160, 140, 90, motorBlue), ..._bx(-38, 80, 45.6, 74, 130, 1.2, tone(motorBlue, 0.06)), ..._bx(38, 80, 45.6, 74, 130, 1.2, tone(motorBlue, 0.06)),
        ..._bx(45, 115, 46.6, 24, 18, 1, _screen), for (var i = 0; i < 6; i++) ..._bx(-38, 40 + i * 6.0, 46.8, 50, 2, 1, rubber), ..._bx(0, 151, 0, 70, 2, 60, rubber), ..._nozzle(const V3(80, 120, -20), const V3(92, 120, -20), 'DN50', galvanised),
      ], ports: (_) => [const Port('discharge', PortType.flangeFace, 'DN50', V3(92, 120, -20), _px)], words: 'blue enclosed rotary-screw air compressor package with louvres and a control display', tags: 'screw compressed ضاغط'),
  _part('blower', 'Roots blower', 'بلاور', Family.equipment, 'with silencer and filter', sizes: _dn, (dn) => [
        ..._bx(0, 6, 0, 150, 12, 70, steelDark), ..._bx(-35, 38, 0, 40, 44, 40, pumpGrey), ..._motor(5, 60, 34, 17, motorBlue, z: 0), ..._bx(-10, 38, 0, 10, 50, 44, safetyYellow),
        ..._cy(const V3(-35, 60, 0), const V3(-35, 78, 0), 8, pumpGrey), ..._cy(const V3(-35, 78, 0), const V3(-35, 120, 0), 20, _white, sides: 24), ..._nozzle(const V3(-52, 38, 0), const V3(-78, 38, 0), dn, pumpGrey),
      ], ports: (dn) => [Port('discharge', PortType.flangeFace, dn, const V3(-78, 38, 0), _nx)], words: 'roots blower on a steel base with a yellow belt guard, blue motor and white inlet filter silencer', tags: 'air aeration هوا نفاخ'),
  _part('centrifugal-fan', 'Centrifugal fan', 'مروحة طرد مركزي', Family.equipment, '60 × 60 ducts · 15 kW', sizes: const ['600x600'], (_) => [
        ..._bx(20, 6, 0, 190, 12, 90, steelDark), ..._cy(const V3(-35, 85, 0), const V3(25, 85, 0), 68, galvanised, sides: 36), ..._bx(-5, 130, -38, 60, 90, 60, galvanised), ..._bx(-52, 85, 0, 36, 60, 60, galvanised),
        for (final z in [-40.0, 40.0]) ..._bx(-5, 20, z, 50, 30, 8, steelDark), ..._bx(70, 40, 0, 70, 56, 44, steelDark), ..._motor(52, 56, 85, 17, motorBlue), ..._cy(const V3(25, 85, 0), const V3(52, 85, 0), 7, safetyYellow),
      ], ports: (_) => [const Port('a', PortType.ductOpening, '600x600', V3(-70, 85, 0), _nx), const Port('b', PortType.ductOpening, '600x600', V3(-5, 175, -38), _py)],
      words: 'large galvanised centrifugal fan with a scroll casing, side inlet duct, top outlet and blue motor on a steel pedestal', tags: 'ID fan exhaust شفاط'),
  _part('heat-exchanger', 'Heat exchanger', 'مبادل حراري', Family.equipment, 'shell and tube · 3 m', sizes: _dn, (dn) => [
        for (final x in [-70.0, 70.0]) ..._bx(x, 25, 0, 14, 50, 50, steelDark), ...tube(const V3(-110, 75, 0), const V3(110, 75, 0), 27, pumpGrey, slice: 60, sides: 26),
        for (final x in [-114.0, 114.0]) ..._cy(V3(x - 4, 75, 0), V3(x + 4, 75, 0), 33, pumpGrey, sides: 26), ...tube(const V3(-140, 75, 0), const V3(-118, 75, 0), 27, motorBlue, sides: 26), ...dome(const V3(-140, 75, 0), _nx, 27, 9, motorBlue), ...dome(const V3(118, 75, 0), _px, 27, 9, motorBlue),
        ..._nozzle(const V3(-85, 95, 0), const V3(-85, 122, 0), dn, pumpGrey), ..._nozzle(const V3(85, 55, 0), const V3(85, 30, 0), dn, pumpGrey), ..._nozzle(const V3(-130, 95, 0), const V3(-130, 122, 0), dn, motorBlue), ..._nozzle(const V3(-130, 55, 0), const V3(-130, 30, 0), dn, motorBlue),
      ], ports: (dn) => [Port('s-in', PortType.flangeFace, dn, const V3(-85, 122, 0), _py), Port('s-out', PortType.flangeFace, dn, const V3(85, 30, 0), _ny), Port('t-in', PortType.flangeFace, dn, const V3(-130, 30, 0), _ny), Port('t-out', PortType.flangeFace, dn, const V3(-130, 122, 0), _py)],
      words: 'horizontal shell-and-tube heat exchanger, grey-blue shell with bolted girth flanges and a blue channel head, on two saddles', tags: 'cooler تبريد'),
  _part('plate-exchanger', 'Plate heat exchanger', 'مبادل ألواح', Family.equipment, '45 × 80 × 140', sizes: _dn, (dn) => [
        for (final x in [-32.0, 32.0]) ..._bx(x, 70, 0, 5, 140, 48, motorBlue), for (var i = 0; i < 12; i++) ..._bx(-26 + i * 4.6, 68, 0, 3.2, 116, 42, i.isEven ? aluminium : rubber), ..._cy(const V3(-34, 134, 0), const V3(60, 134, 0), 2.5, galvanised), ..._bx(60, 68, 0, 6, 136, 10, motorBlue),
        for (final y in [30.0, 110.0]) for (final z in [-13.0, 13.0]) ..._nozzle(V3(-34, y, z), V3(-48, y, z), dn == 'DN150' ? 'DN80' : dn, aluminium),
      ], ports: (dn) { final d = dn == 'DN150' ? 'DN80' : dn; return [Port('s-in', PortType.flangeFace, d, const V3(-48, 110, -13), _nx), Port('s-out', PortType.flangeFace, d, const V3(-48, 30, -13), _nx), Port('t-in', PortType.flangeFace, d, const V3(-48, 30, 13), _nx), Port('t-out', PortType.flangeFace, d, const V3(-48, 110, 13), _nx)]; },
      words: 'gasketed plate heat exchanger with a stack of stainless plates between two blue frame plates and tie bars', tags: 'cooler PHE تبريد'),
  _part('cooling-tower', 'Cooling tower', 'برج تبريد', Family.equipment, '240 × 240 × 330', sizes: const ['DN100', 'DN150'], (dn) => [
        ..._bx(0, 25, 0, 240, 50, 240, _cream), ..._bx(0, 160, 0, 230, 220, 230, _cream), for (var i = 0; i < 9; i++) ...[for (final z in [-116.0, 116.0]) ..._bx(0, 70 + i * 13.0, z, 210, 3, 3, tone(_cream, -0.2))],
        ..._cy(const V3(0, 270, 0), const V3(0, 318, 0), 88, _cream, sides: 40), disc(const V3(0, 318.4, 0), _py, 80, ductInside, sides: 40), for (final y in [0.0, 60.0, 120.0]) ..._strut(V3(-76 * math.cos(y * math.pi / 180), 320, -76 * math.sin(y * math.pi / 180)), V3(76 * math.cos(y * math.pi / 180), 320, 76 * math.sin(y * math.pi / 180)), 6, aluminium), ..._cy(const V3(0, 318, 0), const V3(0, 326, 0), 14, motorBlue),
        ..._nozzle(const V3(112, 220, 0), const V3(135, 220, 0), dn, galvanised), ..._nozzle(const V3(118, 25, 50), const V3(135, 25, 50), dn, galvanised),
      ], ports: (dn) => [Port('return', PortType.flangeFace, dn, const V3(135, 220, 0), _px), Port('supply', PortType.flangeFace, dn, const V3(135, 25, 50), _px)], words: 'cream fibreglass induced-draught cooling tower with louvres, a cold-water basin and a fan stack on top', tags: 'water chiller ماي'),
  _part('vertical-tank', 'Vertical tank', 'خزان عمودي', Family.equipment, '10 m³ · Ø200 × 350', sizes: _dn, (dn) => [
        ..._bx(0, 5, 0, 230, 10, 230, concrete), ...tube(const V3(0, 10, 0), const V3(0, 320, 0), 100, _white, slice: 110, sides: 40), ...lathe(const V3(0, 320, 0), _py, [(0, 101), (30, 10), (30, 0)], _white, sides: 40),
        for (final y in [90.0, 200.0]) ...ring(V3(0, y, 0), _py, 100, 1.5, tone(_white, -0.12), segs: 28), ..._cy(const V3(0, 60, 98), const V3(0, 60, 112), 30, tone(_white, -0.08), sides: 24),
        ..._nozzle(const V3(-95, 280, 0), const V3(-120, 280, 0), dn, galvanised), ..._nozzle(const V3(95, 35, 0), const V3(120, 35, 0), dn, galvanised), ..._cy(const V3(0, 345, 0), const V3(0, 365, 0), 5, galvanised),
      ], ports: (dn) => [Port('inlet', PortType.flangeFace, dn, const V3(-120, 280, 0), _nx), Port('outlet', PortType.flangeFace, dn, const V3(120, 35, 0), _px)], words: 'white vertical steel storage tank with a cone roof, vent and round manway on a concrete base', tags: 'storage water oil خزان ماي زيت'),
  _part('horizontal-tank', 'Horizontal tank', 'خزان أفقي', Family.equipment, '5 m³ · on saddles', sizes: _dn, (dn) => [
        for (final x in [-80.0, 80.0]) ..._bx(x, 25, 0, 18, 50, 110, steelDark), ...tube(const V3(-120, 100, 0), const V3(120, 100, 0), 65, _white, slice: 80, sides: 36), ...dome(const V3(-120, 100, 0), _nx, 65, 20, _white, sides: 36), ...dome(const V3(120, 100, 0), _px, 65, 20, _white, sides: 36),
        ..._cy(const V3(0, 160, 0), const V3(0, 174, 0), 28, _white, sides: 24), ..._nozzle(const V3(-90, 160, 0), const V3(-90, 180, 0), dn, galvanised), ..._nozzle(const V3(135, 60, 0), const V3(155, 60, 0), dn, galvanised),
      ], ports: (dn) => [Port('inlet', PortType.flangeFace, dn, const V3(-90, 180, 0), _py), Port('outlet', PortType.flangeFace, dn, const V3(155, 60, 0), _px)], words: 'white horizontal steel tank with dished ends and a top manway on two dark saddles', tags: 'fuel diesel ديزل'),
  _part('mixing-tank', 'Mixing tank', 'خزان خلط', Family.equipment, 'agitator · on legs · 3 m³', sizes: _dn, (dn) => [
        for (final a in [0.79, 2.36, 3.93, 5.5]) ..._bx(62 * math.cos(a), 45, 62 * math.sin(a), 9, 90, 9, steelDark), ...tube(const V3(0, 80, 0), const V3(0, 220, 0), 75, aluminium, slice: 80, sides: 36), ...lathe(const V3(0, 80, 0), _ny, [(0, 75), (35, 12), (35, 0)], aluminium, sides: 36), ...dome(const V3(0, 220, 0), _py, 75, 14, aluminium, sides: 36),
        ..._bx(0, 240, 0, 26, 16, 26, steelDark), ..._cy(const V3(0, 248, 0), const V3(0, 285, 0), 13, motorBlue, sides: 20), ..._nozzle(const V3(-40, 225, 0), const V3(-40, 250, 0), dn, aluminium), ..._nozzle(const V3(0, 50, 0), const V3(0, 26, 0), dn, aluminium),
      ], ports: (dn) => [Port('inlet', PortType.flangeFace, dn, const V3(-40, 250, 0), _py), Port('outlet', PortType.flangeFace, dn, const V3(0, 26, 0), _ny)], words: 'stainless-steel mixing tank with a cone bottom on four legs and a blue agitator motor on top', tags: 'agitator stirrer خلاط'),
  _part('ibc-tank', 'IBC tank', 'خزان IBC', Family.equipment, '1000 L · 120 × 100 × 116', sizes: const ['DN50'], (_) => [
        ..._bx(0, 8, 0, 120, 16, 100, _wood), ..._bx(0, 64, 0, 112, 94, 92, _white), for (var i = 0; i < 6; i++) for (final z in [-48.0, 48.0]) ..._bx(-55 + i * 22.0, 65, z, 2, 98, 2, galvanised), for (var i = 0; i < 5; i++) for (final x in [-58.0, 58.0]) ..._bx(x, 65, -44 + i * 22.0, 2, 98, 2, galvanised),
        for (final y in [40.0, 75.0, 112.0]) ...[for (final z in [-49.0, 49.0]) ..._bx(0, y, z, 118, 2, 2, galvanised), for (final x in [-59.0, 59.0]) ..._bx(x, y, 0, 2, 2, 98, galvanised)], ..._cy(const V3(0, 111, 0), const V3(0, 116, 0), 11, fireRed), ..._nozzle(const V3(54, 24, 0), const V3(68, 24, 0), 'DN50', rubber),
      ], ports: (_) => [const Port('outlet', PortType.flangeFace, 'DN50', V3(68, 24, 0), _px)], words: 'white 1000-litre IBC tote in a galvanised cage on a wooden pallet', tags: 'tote chemical كيماوي'),
  _part('hopper', 'Hopper', 'هوبر', Family.equipment, '200 × 200 · on legs', (_) => [
        ..._legs(92, 92, 260, 12, structural), ..._bx(0, 230, 0, 200, 60, 200, galvanised), ..._pyramid(const V3(0, 200, 0), 100, 18, -110, galvanised), ..._bx(0, 85, 0, 44, 12, 44, steelDark), for (final z in [-92.0, 92.0]) ..._bx(0, 60, z, 184, 8, 8, structural), for (final x in [-92.0, 92.0]) ..._bx(x, 60, 0, 8, 8, 184, structural),
      ], words: 'square galvanised hopper with a pyramid bottom and slide gate on a grey braced steel frame', tags: 'alumina bin قمع'),
  _part('silo', 'Silo', 'صومعة', Family.equipment, 'Ø300 × 900', (_) => [
        for (final a in [0.79, 2.36, 3.93, 5.5]) ..._bx(140 * math.cos(a), 150, 140 * math.sin(a), 18, 300, 18, structural), ...tube(const V3(0, 280, 0), const V3(0, 840, 0), 150, aluminium, slice: 190, sides: 44), ...lathe(const V3(0, 280, 0), _ny, [(0, 150), (180, 20), (180, 0)], aluminium, sides: 44), ...lathe(const V3(0, 840, 0), _py, [(0, 151), (45, 20), (45, 0)], aluminium, sides: 44),
        ...ring(const V3(0, 285, 0), _py, 151, 6, structural, segs: 30), ..._cy(const V3(0, 100, 0), const V3(0, 80, 0), 26, steelDark), ..._bx(60, 895, 0, 40, 40, 40, galvanised),
      ], words: 'tall aluminium alumina storage silo with a cone bottom on four grey steel legs and a small filter on the roof', tags: 'alumina storage الومينا'),
  _part('belt-conveyor', 'Belt conveyor', 'سير ناقل', Family.equipment, '3 m section · 65 cm belt', (_) => [
        for (final z in [-38.0, 38.0]) ..._bx(0, 80, z, 300, 14, 5, structural), for (final x in [-110.0, 110.0]) for (final z in [-38.0, 38.0]) ..._bx(x, 37, z, 8, 74, 6, structural), for (final x in [-110.0, 110.0]) ..._bx(x, 20, 0, 6, 6, 72, structural),
        for (var i = 0; i < 6; i++) ..._cy(V3(-125 + i * 50.0, 86, -34), V3(-125 + i * 50.0, 86, 34), 5, galvanised), ..._bx(0, 92, 0, 300, 1.6, 65, rubber), ..._bx(0, 68, 0, 300, 1.6, 65, rubber),
      ], ports: (_) => _sections('belt65', 150, 80), words: 'belt conveyor section with a black rubber belt on rollers and a grey steel frame', tags: 'transport ore كونفير'),
  _part('conveyor-drive', 'Conveyor drive end', 'راس السير مع موتور', Family.equipment, 'head drum and motor', (_) => [
        for (final z in [-38.0, 38.0]) ..._bx(-25, 80, z, 90, 14, 5, structural), for (final z in [-38.0, 38.0]) ..._bx(0, 37, z, 10, 74, 6, structural), ..._cy(const V3(0, 80, -33), const V3(0, 80, 33), 14, rubber, sides: 26), ..._bx(-35, 93, 0, 70, 1.6, 65, rubber), ..._bx(-35, 67, 0, 70, 1.6, 65, rubber),
        ..._bx(0, 80, 52, 26, 30, 22, steelDark), ..._cy(const V3(0, 80, 63), const V3(0, 80, 102), 13, motorBlue, sides: 20), ..._bx(18, 82, 0, 2, 30, 70, safetyYellow),
      ], ports: (_) => [const Port('a', PortType.section, 'belt65', V3(-70, 80, 0), _nx)], words: 'conveyor head end with a rubber-lagged drum, gearbox, blue motor and yellow guard', tags: 'pulley كونفير'),
  _part('screw-conveyor', 'Screw conveyor', 'ناقل حلزوني', Family.equipment, '3 m trough · Ø30', (_) => [
        ..._bx(0, 60, 0, 300, 36, 40, galvanised), ..._bx(0, 79, 0, 300, 2, 46, tone(galvanised, 0.06)), for (final x in [-120.0, 120.0]) ..._bx(x, 21, 0, 10, 42, 40, structural), ..._bx(-110, 92, 0, 36, 24, 36, galvanised), ..._bx(110, 34, 0, 36, 18, 36, galvanised), ..._motor(150, 50, 60, 14, motorBlue),
      ], words: 'enclosed galvanised screw conveyor with a feed inlet, bottom outlet and blue end motor', tags: 'auger powder بودرة'),
  _part('bucket-elevator', 'Bucket elevator', 'مصعد دلاء', Family.equipment, '6 m high', (_) => [
        ..._bx(0, 40, 0, 110, 80, 60, steelDark), for (final x in [-28.0, 28.0]) ..._bx(x, 310, 0, 40, 460, 46, galvanised), ..._bx(0, 570, 0, 120, 70, 60, steelDark), ..._bx(82, 535, 0, 44, 40, 40, galvanised), ..._bx(-75, 70, 0, 50, 40, 40, galvanised), ..._cy(const V3(0, 575, 30), const V3(0, 575, 80), 14, motorBlue, sides: 20),
      ], words: 'tall galvanised bucket elevator with a dark boot and head section and a blue drive motor', tags: 'vertical alumina رافعة'),
  _part('electric-motor', 'Electric motor', 'موتور كهربائي', Family.equipment, '30 kW · foot mounted', (_) => [..._motor(-30, 60, 22, 20, motorBlue), ..._cy(const V3(-42, 22, 0), const V3(-30, 22, 0), 2.6, alu)], words: 'blue finned foot-mounted electric motor with a terminal box', tags: 'drive محرك'),
  _part('gearbox', 'Gearbox', 'جير بوكس', Family.equipment, 'helical · 60 × 40 × 45', (_) => [
        ..._bx(0, 4, 0, 66, 8, 44, castIron), ..._bx(0, 25, 0, 58, 36, 34, motorBlue), ..._bx(0, 44, 0, 50, 4, 30, motorBlue), ..._cy(const V3(-18, 28, 17), const V3(-18, 28, 34), 3, alu), ..._cy(const V3(16, 28, -17), const V3(16, 28, -38), 5, alu),
        for (final (x, z) in [(-18.0, 17.0), (16.0, -20.0)]) ..._cy(V3(x, 28, z), V3(x, 28, z + 3), 10, castIron, sides: 20),
      ], words: 'blue helical gearbox with bright input and output shafts', tags: 'reducer drive'),
  _part('generator', 'Diesel generator', 'مولد ديزل', Family.equipment, '250 kVA · canopy', (_) => [
        ..._bx(0, 12, 0, 380, 24, 120, steelDark), ..._bx(0, 105, 0, 370, 162, 116, _white), for (final x in [-120.0, -30.0, 60.0]) ..._bx(x, 100, 58.8, 82, 140, 1.4, tone(_white, -0.05)), for (var i = 0; i < 10; i++) ..._bx(145, 50 + i * 11.0, 59, 60, 3, 1.4, rubber),
        ..._cy(const V3(140, 186, 0), const V3(140, 215, 0), 9, steelDark), ..._bx(-150, 120, 60, 34, 40, 1.4, _screen),
      ], words: 'white canopied diesel generator set with louvres, side doors and an exhaust pipe on a dark skid', tags: 'power genset كهرباء'),
  _part('drum', 'Oil drum', 'برميل', Family.equipment, '200 L · Ø58 × 88', (_) => [..._cy(V3.zero, const V3(0, 88, 0), 28.5, motorBlue, sides: 30), for (final y in [1.0, 30.0, 58.0, 87.0]) ...ring(V3(0, y, 0), _py, 28.5, 1, motorBlue, segs: 22), ..._cy(const V3(14, 88, 0), const V3(14, 89.5, 0), 3, galvanised)], words: 'blue 200-litre steel drum', tags: 'barrel oil زيت'),

  // ── electrical and control ──
  _part('cable-tray', 'Cable tray', 'كيبل تري', Family.electric, '3 m · 30 cm wide', (_) => [
        ..._bx(0, -4, 0, 300, 0.6, 30, galvanised), for (final z in [-15.0, 15.0]) ..._bx(0, 0, z, 300, 9, 0.8, galvanised), for (final (z, r) in [(-9.0, 2.0), (-4.0, 1.6), (1.0, 2.2), (7.0, 1.4)]) ...tube(V3(-150, -3.6 + r, z), V3(150, -3.6 + r, z), r, _cable, slice: 100, sides: 8),
      ], ports: (_) => _sections('tray30', 150), words: 'galvanised perforated cable tray carrying black power cables', tags: 'cable electrical كيبل'),
  _part('cable-tray-bend', 'Cable tray bend', 'كوع كيبل تري', Family.electric, '90° · flat', (_) => [
        Face([for (final (x, z) in [(-45.0, -15.0), (0.0, -15.0), (15.0, 0.0), (15.0, 45.0), (-15.0, 45.0), (-15.0, 25.0), (-25.0, 15.0), (-45.0, 15.0)]) V3(x, -4, z)], galvanised, twoSided: true),
        for (final (a, b) in [(const V3(-45, 0, -15), const V3(0, 0, -15)), (const V3(0, 0, -15), const V3(15, 0, 0)), (const V3(15, 0, 0), const V3(15, 0, 45)), (const V3(-15, 0, 45), const V3(-15, 0, 25)), (const V3(-15, 0, 25), const V3(-25, 0, 15)), (const V3(-25, 0, 15), const V3(-45, 0, 15))])
          Face([a + const V3(0, -4.3, 0), b + const V3(0, -4.3, 0), b + const V3(0, 4.5, 0), a + const V3(0, 4.5, 0)], galvanised, twoSided: true),
        for (final z in [-7.0, 0.0]) ...[..._cy(V3(-45, -1.8, z), V3(-z, -1.8, z), 1.8, _cable, sides: 8), ..._cy(V3(-z, -1.8, z), V3(-z, -1.8, 45), 1.8, _cable, sides: 8)],
      ], ports: (_) => [const Port('a', PortType.section, 'tray30', V3(-45, 0, 0), _nx), const Port('b', PortType.section, 'tray30', V3(0, 0, 45), _pz)], words: 'galvanised 90° cable tray bend with black cables', tags: 'elbow كيبل'),
  _part('cable-tray-support', 'Cable tray on stand', 'كيبل تري على ستاند', Family.electric, '1 m tray · 220 cm high', (_) => [
        ..._bx(0, -4, 0, 100, 0.6, 30, galvanised), for (final z in [-15.0, 15.0]) ..._bx(0, 0, z, 100, 9, 0.8, galvanised), for (final z in [-8.0, 0.0, 8.0]) ..._cy(V3(-50, -1.8, z), V3(50, -1.8, z), 1.8, _cable, sides: 8), ..._bx(0, -7, -6, 6, 5, 48, structural), ..._bx(0, -112, -28, 9, 214, 9, structural), ..._bx(0, -219, -28, 28, 2, 28, structural),
      ], ports: (_) => _sections('tray30', 50), words: 'galvanised cable tray on a grey cantilever steel post bolted to the floor', tags: 'support كيبل'),
  _part('control-panel', 'Control panel', 'لوحة تحكم', Family.electric, '80 × 200 × 40', (_) => [
        ..._bx(0, 5, 0, 80, 10, 38, steelDark), ..._bx(0, 105, 0, 80, 190, 40, _panel), ..._bx(0, 105, 20.6, 76, 184, 1.2, tone(_panel, 0.05)), ..._bx(0, 150, 21.6, 30, 20, 1, _screen),
        for (final (x, c) in [(-15.0, safetyGreen), (-5.0, fireRed), (5.0, safetyYellow), (15.0, motorBlue)]) ..._cy(V3(x, 128, 21), V3(x, 128, 23), 2.4, c, sides: 16), ..._cy(const V3(0, 112, 21), const V3(0, 112, 25), 4, fireRed), ..._bx(33, 105, 22, 3, 14, 2, rubber),
      ], words: 'light-grey floor-standing control panel with a touch screen, pilot lights and a red emergency stop', tags: 'PLC HMI board بانل'),
  _part('mcc-panel', 'MCC switchboard', 'لوحة كهرباء MCC', Family.electric, '3 cubicles · 240 × 220 × 60', (_) => [
        ..._bx(0, 5, 0, 240, 10, 58, steelDark), for (final x in [-80.0, 0.0, 80.0]) ...[..._bx(x, 115, 0, 79, 210, 60, _panel), for (var i = 0; i < 4; i++) ...[..._bx(x, 38 + i * 50.0, 30.6, 72, 46, 1.2, tone(_panel, 0.05)), ..._bx(x + 24, 38 + i * 50.0, 32, 6, 14, 2, i == 3 ? fireRed : rubber), ..._bx(x - 18, 46 + i * 50.0, 31.6, 14, 8, 1, _screen)]],
      ], words: 'light-grey three-cubicle motor control centre with drawers, handles and meters', tags: 'switchgear breaker electrical كهرباء قاطع'),
  _part('junction-box', 'Junction box', 'صندوق توصيل', Family.electric, 'on a post · 120 cm', (_) => [..._bx(0, 1, 0, 25, 2, 25, steelDark), ..._bx(0, 60, 0, 6, 118, 6, galvanised), ..._bx(0, 118, 7, 36, 40, 16, _panel), ..._bx(0, 118, 15.4, 32, 36, 1, tone(_panel, 0.05)), for (final x in [-9.0, 0.0, 9.0]) ..._cy(V3(x, 98, 8), V3(x, 92, 8), 1.6, rubber)], words: 'grey electrical junction box with cable glands on a galvanised post', tags: 'JB terminal كهرباء'),
  _part('push-button-station', 'Start / stop station', 'محطة تشغيل وإيقاف', Family.electric, 'on a post · 120 cm', (_) => [..._bx(0, 1, 0, 25, 2, 25, steelDark), ..._bx(0, 55, 0, 6, 108, 6, galvanised), ..._bx(0, 118, 2, 16, 34, 12, safetyYellow), ..._cy(const V3(0, 127, 8), const V3(0, 127, 10), 3, safetyGreen, sides: 18), ..._cy(const V3(0, 114, 8), const V3(0, 114, 12), 4.6, fireRed, sides: 20)], words: 'yellow push-button station with a green start and red mushroom stop on a post', tags: 'emergency stop e-stop طوارئ زر'),
  _part('transformer', 'Transformer', 'محول كهرباء', Family.electric, '1000 kVA · oil filled', (_) => [
        ..._bx(0, 8, 0, 180, 16, 100, concrete), ..._bx(0, 80, 0, 130, 124, 70, structural), for (var i = 0; i < 12; i++) for (final z in [-46.0, 46.0]) ..._bx(-58 + i * 10.6, 80, z, 2, 100, 22, structural), ..._bx(0, 144, 0, 138, 5, 78, structural),
        for (final x in [-35.0, 0.0, 35.0]) ...[..._cy(V3(x, 146, -15), V3(x, 176, -15), 4, refractory), for (final y in [152.0, 160.0, 168.0]) ..._cy(V3(x, y, -15), V3(x, y + 2, -15), 7, refractory)], ..._cy(const V3(-60, 172, 22), const V3(40, 172, 22), 13, structural, sides: 20), ..._bx(-20, 153, 22, 5, 14, 5, structural),
      ], words: 'grey oil-filled power transformer with cooling fins, brown bushings and a conservator tank on a concrete pad', tags: 'power electrical كهرباء ترانس'),
  _part('light-pole', 'Flood light pole', 'عمود إنارة', Family.electric, '6 m · 2 LED floods', (_) => [..._bx(0, 10, 0, 50, 20, 50, concrete), ...tube(const V3(0, 20, 0), const V3(0, 600, 0), 7, galvanised, slice: 150), ..._bx(0, 596, 0, 130, 7, 7, galvanised), for (final x in [-50.0, 50.0]) ...[..._bx(x, 584, 7, 40, 28, 9, castIron), ..._bx(x, 584, 11.8, 35, 23, 0.8, _lamp)]], words: 'galvanised 6 m lighting pole with two LED flood lights', tags: 'lamp lighting ليت'),
  _part('light-fitting', 'Linear light', 'إنارة سقف', Family.electric, 'LED · 120 cm · hanging', (_) => [for (final x in [-45.0, 45.0]) ..._cy(V3(x, 4, 0), V3(x, 50, 0), 0.4, galvanised, sides: 6), ..._bx(0, 2, 0, 122, 6, 14, _white), ..._bx(0, -2, 0, 116, 3, 11, _lamp)], words: 'white hanging linear LED light fitting', tags: 'lamp lighting ليت'),
  _part('camera-pole', 'CCTV camera', 'كاميرا مراقبة', Family.electric, 'on a 4 m pole', (_) => [..._bx(0, 8, 0, 40, 16, 40, concrete), ...tube(const V3(0, 16, 0), const V3(0, 400, 0), 5, _white, slice: 130), ..._bx(18, 390, 0, 36, 4, 4, _white), ..._bx(36, 380, 0, 32, 12, 12, _white), ..._cy(const V3(52, 380, 0), const V3(54, 380, 0), 4.5, rubber), ..._bx(0, 150, 9, 24, 32, 12, _panel)], words: 'white CCTV camera on a pole with a small cabinet', tags: 'security camera'),
  _part('beacon', 'Alarm beacon', 'إنذار ضوئي', Family.electric, 'light and siren on a post', (_) => [..._bx(0, 1, 0, 25, 2, 25, steelDark), ..._cy(const V3(0, 2, 0), const V3(0, 210, 0), 3, galvanised), ..._bx(0, 200, 6, 18, 14, 8, _panel), ..._cy(const V3(0, 210, 0), const V3(0, 214, 0), 8, rubber), ..._cy(const V3(0, 214, 0), const V3(0, 228, 0), 6.5, _orange, sides: 20), ...dome(const V3(0, 228, 0), _py, 6.5, 4, _orange), ...lathe(const V3(0, 190, 3), _pz, [(0, 3), (12, 9)], fireRed)], words: 'orange flashing beacon and red siren horn on a galvanised post', tags: 'siren alarm horn صفارة'),

  // ── platforms and access ──
  _part('caged-ladder', 'Caged ladder', 'سلم بقفص', Family.platform, '500 cm · safety cage', (_) => [
        for (final x in [-22.5, 22.5]) ..._bx(x, 250, 0, 1.5, 500, 6, galvanised), for (var i = 0; i < 16; i++) ..._cy(V3(-22, 25 + i * 30.0, 0), V3(22, 25 + i * 30.0, 0), 1.1, galvanised, sides: 8),
        for (var i = 0; i < 4; i++) ...ring(V3(0, 235 + i * 85.0, 0), _py, 36, 1.4, safetyYellow, segs: 20), for (final a in [0.35, 0.95, 1.57, 2.19, 2.79]) ..._bx(36 * math.cos(a), 362, 36 * math.sin(a), 2, 262, 2, safetyYellow),
      ], sizes: const ['45'], ports: (_) => [const Port('top', PortType.ladderTop, '45', V3(0, 500, 0), _nz)], words: 'galvanised fixed ladder with a yellow safety cage', tags: 'access climb درج'),
  _part('work-platform', 'Work platform', 'منصة عمل', Family.platform, '200 × 150 · 200 high', (_) => [
        ..._legs(94, 69, 200, 8, structural), ..._bx(0, 202, 0, 200, 5, 150, galvanised), for (final z in [-73.0, 73.0]) ...[for (final y in [255.0, 310.0]) ..._bx(0, y, z, 200, 4, 4, safetyYellow), for (final x in [-98.0, 0.0, 98.0]) ..._bx(x, 257, z, 4, 106, 4, safetyYellow)],
        for (final y in [255.0, 310.0]) ..._bx(-98, y, 0, 4, 4, 146, safetyYellow), for (final z in [-69.0, 69.0]) ...[..._strut(V3(-90, 20, z), V3(90, 185, z), 4, structural)],
      ], words: 'free-standing steel work platform with grating floor, grey braced legs and yellow handrails on three sides', tags: 'mezzanine access سكة'),
  _part('crossover', 'Crossover steps', 'درج عبور', Family.platform, 'over a pipe · 90 high', (_) => [
        ..._bx(0, 90, 0, 80, 4, 70, galvanised), for (final s in [-1.0, 1.0]) for (var i = 1; i < 4; i++) ..._bx(s * (40 + i * 24.0 - 10), 90 - i * 22.5, 0, 24, 3, 70, galvanised), for (final z in [-36.0, 36.0]) for (final s in [-1.0, 1.0]) ...[..._strut(V3(s * 112, 0, z), V3(s * 38, 88, z), 5, structural), ..._bx(s * 38, 140, z, 4, 100, 4, safetyYellow), ..._strut(V3(s * 108, 92, z), V3(s * 38, 188, z), 3, safetyYellow), ..._bx(s * 108, 48, z, 4, 90, 4, safetyYellow)],
        for (final z in [-36.0, 36.0]) ..._bx(0, 188, z, 80, 4, 4, safetyYellow),
      ], words: 'galvanised crossover steps with yellow handrails, passing over a pipe', tags: 'stile bridge عبور'),
  _part('scaffold', 'Scaffold tower', 'سقالة', Family.platform, '250 × 130 · 400 high', (_) => [
        for (final x in [-125.0, 125.0]) for (final z in [-65.0, 65.0]) ...[..._cy(V3(x, 4, z), V3(x, 500, z), 2.4, galvanised, sides: 6), ..._bx(x, 2, z, 15, 4, 15, _wood)], for (final y in [30.0, 210.0, 388.0, 445.0, 495.0]) ...[for (final z in [-65.0, 65.0]) ..._cy(V3(-125, y, z), V3(125, y, z), 2.4, galvanised, sides: 6), for (final x in [-125.0, 125.0]) ..._cy(V3(x, y, -65), V3(x, y, 65), 2.4, galvanised, sides: 6)],
        for (final z in [-65.0, 65.0]) ..._cy(V3(-125, 30, z), V3(125, 200, z), 2.2, galvanised, sides: 6), ..._bx(0, 396, 0, 244, 4, 122, _wood),
      ], words: 'tube-and-fitting scaffold tower with a timber board deck and guard rails', tags: 'scaffolding access سكافولد'),

  // ── steelwork ──
  _part('roof-truss', 'Roof truss', 'جمالون', Family.structure, '6 m span', (_) => [
        ..._bx(0, 4, 0, 600, 8, 8, structural), for (final s in [-1.0, 1.0]) ...[..._strut(V3(s * 298, 6, 0), V3(0, 110, 0), 8, structural), ..._strut(V3(s * 150, 6, 0), V3(0, 106, 0), 5, structural), ..._strut(V3(s * 150, 6, 0), V3(s * 150, 58, 0), 5, structural), ..._bx(s * 290, -1, 0, 24, 2, 20, structural)], ..._strut(const V3(0, 6, 0), const V3(0, 108, 0), 5, structural),
      ], words: 'grey welded steel roof truss', tags: 'roof frame سقف'),
  _part('cross-brace', 'Cross bracing', 'تربيط متقاطع', Family.structure, '300 × 300', (_) => [..._strut(const V3(-150, 5, 0), const V3(150, 295, 0), 5, structural), ..._strut(const V3(-150, 295, 6), const V3(150, 5, 6), 5, structural), ..._bx(0, 150, 3, 26, 26, 1.5, structural), for (final x in [-146.0, 146.0]) for (final y in [10.0, 290.0]) ..._bx(x, y, 3, 26, 26, 1.5, structural)], words: 'grey steel X-bracing with gusset plates', tags: 'stiffener'),
  _part('steel-channel', 'Steel channel', 'حديد مجرى', Family.structure, 'UPN160 · 300 cm', (_) => [..._bx(0, 8, -2.9, 300, 16, 0.8, structural), for (final y in [0.5, 15.5]) ..._bx(0, y, 0, 300, 1, 6.5, structural)], words: 'grey steel C-channel', tags: 'UPN C beam'),
  _part('square-tube', 'Square tube', 'تيوب مربع', Family.structure, '10 × 10 · 300 cm', (_) => [..._bx(0, 5, 0, 300, 10, 10, structural)], words: 'grey square hollow steel section', tags: 'SHS box section'),
  _part('concrete-plinth', 'Concrete plinth', 'قاعدة خرسانة', Family.structure, '200 × 100 × 20', (_) => [..._bx(0, 10, 0, 200, 20, 100, concrete), for (final x in [-80.0, 80.0]) for (final z in [-35.0, 35.0]) ..._cy(V3(x, 20, z), V3(x, 26, z), 1, galvanised, sides: 6)], words: 'concrete equipment plinth with four anchor bolts', tags: 'foundation base pump أساس'),
  _part('concrete-column', 'Concrete column', 'عمود خرسانة', Family.structure, '40 × 40 · 400 cm', (_) => _bx(0, 200, 0, 40, 400, 40, concrete), words: 'square concrete column', tags: 'pillar'),

  // ── building and site ──
  _part('wall-plain', 'Block wall', 'جدار طابوق', Family.building, '300 × 280 × 20', (_) => _wall(), ports: (_) => _sections('wall', 150, 140), words: 'plain grey blockwork wall', tags: 'brick building بناء'),
  _part('wall-door', 'Wall with door', 'جدار مع باب', Family.building, 'steel door 100 × 210', (_) => [..._wall(w: 100, h: 210), ..._bx(0, 105, 2, 98, 208, 5, motorBlue), ..._bx(38, 105, 6, 3, 12, 4, alu), ..._bx(0, 165, 4.8, 30, 40, 0.8, glass)], ports: (_) => _sections('wall', 150, 140), words: 'grey blockwork wall with a blue steel door', tags: 'building entrance باب'),
  _part('wall-window', 'Wall with window', 'جدار مع دريشة', Family.building, 'window 140 × 110', (_) => [..._wall(w: 140, h: 110, sill: 100), ..._bx(0, 155, 0, 136, 106, 2, glass), ..._bx(0, 155, 0, 4, 108, 6, _white), for (final y in [102.0, 208.0]) ..._bx(0, y, 0, 140, 4, 8, _white), for (final x in [-68.0, 68.0]) ..._bx(x, 155, 0, 4, 110, 8, _white)], ports: (_) => _sections('wall', 150, 140), words: 'grey blockwork wall with a white-framed window', tags: 'building glass نافذة شباك'),
  _part('roller-door', 'Roller shutter', 'باب رول', Family.building, '400 × 400', (_) => [for (var i = 0; i < 20; i++) ..._bx(0, 10 + i * 19.5, 0, 392, 18.6, 4, i.isEven ? galvanised : tone(galvanised, -0.05)), for (final x in [-202.0, 202.0]) ..._bx(x, 200, 0, 12, 400, 14, structural), ..._bx(0, 420, 0, 416, 42, 42, structural)], words: 'galvanised industrial roller shutter door with grey guides and a top box', tags: 'shutter garage شتر'),
  _part('roof-sheet', 'Roof sheet', 'صفيح سقف', Family.building, '300 × 200 · corrugated', (_) => [..._bx(0, 1, 0, 300, 1, 200, aluminium), for (var i = 0; i < 13; i++) ..._bx(-144 + i * 24.0, 3, 0, 7, 4, 200, aluminium)], words: 'corrugated aluminium roof sheeting', tags: 'cladding شينكو'),
  _part('site-cabin', 'Site cabin', 'كبينة موقع', Family.building, '600 × 245 × 260', (_) => [..._bx(0, 8, 0, 600, 16, 245, steelDark), ..._bx(0, 136, 0, 596, 240, 241, _white), ..._bx(0, 258, 0, 604, 6, 249, _panel), ..._bx(-180, 121, 121.4, 90, 205, 2, motorBlue), for (final x in [20.0, 190.0]) ...[..._bx(x, 155, 121.4, 120, 90, 2, _panel), ..._bx(x, 155, 122.4, 110, 80, 1, glass)], ..._bx(303, 200, 0, 30, 55, 80, _panel)], words: 'white portable site cabin with a blue door, two windows and an air-conditioner', tags: 'office portacabin مكتب بورتكابن'),
  _part('fence', 'Fence panel', 'سياج', Family.building, '300 × 200 · mesh', (_) => [for (final x in [-150.0, 150.0]) ..._bx(x, 105, 0, 6, 210, 6, galvanised), for (final y in [12.0, 105.0, 198.0]) ..._bx(0, y, 0, 296, 3, 3, galvanised), for (var i = 0; i < 24; i++) ..._bx(-138 + i * 12.0, 105, 0, 0.8, 186, 0.8, galvanised)], ports: (_) => _sections('fence', 153, 105), words: 'galvanised steel mesh fence panel', tags: 'security شبك'),
  _part('guard-barrier', 'Crash barrier', 'حاجز حماية', Family.building, '200 cm · floor bolted', (_) => [for (final x in [-85.0, 85.0]) ...[..._bx(x, 30, 0, 14, 60, 12, safetyYellow), ..._bx(x, 1, 0, 28, 2, 28, safetyYellow)], for (final y in [25.0, 47.0]) ..._bx(0, y, 8, 200, 14, 5, safetyYellow)], words: 'yellow steel crash barrier bolted to the floor', tags: 'forklift protection safety سلامة'),
  _part('bollard', 'Bollard', 'عمود حماية', Family.building, '100 cm · Ø17', (_) => [for (var i = 0; i < 5; i++) ..._cy(V3(0, i * 20.0, 0), V3(0, i * 20.0 + 20, 0), 8.4, i.isEven ? safetyYellow : rubber, sides: 18), ...dome(const V3(0, 100, 0), _py, 8.4, 4, safetyYellow)], words: 'yellow and black striped steel bollard', tags: 'protection post سلامة'),
  _part('concrete-barrier', 'Concrete barrier', 'حاجز خرسانة', Family.building, '300 × 80', (_) => [..._bx(0, 10, 0, 300, 20, 60, concrete), ..._bx(0, 35, 0, 300, 30, 36, concrete), ..._bx(0, 65, 0, 300, 30, 20, concrete)], words: 'concrete jersey barrier', tags: 'road jersey طريق'),
  _part('bund', 'Bund', 'حوض احتواء', Family.building, '400 × 300 × 50', (_) => [..._bx(0, 2, 0, 400, 4, 300, concrete), for (final z in [-142.0, 142.0]) ..._bx(0, 27, z, 400, 46, 16, concrete), for (final x in [-192.0, 192.0]) ..._bx(x, 27, 0, 16, 46, 268, concrete)], words: 'low concrete bund wall for spill containment', tags: 'spill containment تسرب'),
  _part('fire-extinguisher', 'Fire extinguisher', 'طفاية حريق', Family.building, '9 kg on a stand', (_) => [..._bx(0, 1, 0, 32, 2, 32, steelDark), ..._bx(0, 55, -11, 5, 108, 3, fireRed), ..._cy(const V3(0, 12, 0), const V3(0, 58, 0), 8.5, fireRed, sides: 20), ...dome(const V3(0, 58, 0), _py, 8.5, 5, fireRed), ..._bx(0, 66, 0, 4, 6, 10, rubber), ..._bx(0, 120, -10, 26, 26, 1.5, fireRed)], words: 'red fire extinguisher on a stand with a red sign', tags: 'safety fire سلامة'),
  _part('safety-sign', 'Safety sign', 'لوحة سلامة', Family.building, 'on a post · 220 cm', (_) => [..._bx(0, 1, 0, 28, 2, 28, steelDark), ..._bx(0, 110, 0, 5, 218, 5, galvanised), ..._bx(0, 190, 3.5, 60, 50, 1.5, safetyYellow), Face([const V3(-16, 176, 4.5), const V3(16, 176, 4.5), const V3(0, 206, 4.5)], rubber, normal: _pz)], words: 'yellow warning sign on a galvanised post', tags: 'warning تحذير'),
  _part('traffic-cone', 'Traffic cone', 'مخروط مرور', Family.building, '75 cm', (_) => [..._bx(0, 2, 0, 40, 4, 40, rubber), ...lathe(const V3(0, 4, 0), _py, [(0, 14), (26, 10)], _orange), ...lathe(const V3(0, 30, 0), _py, [(0, 10), (16, 7)], _white), ...lathe(const V3(0, 46, 0), _py, [(0, 7), (29, 2.5), (29, 0)], _orange)], words: 'orange traffic cone with a white band', tags: 'road قمع'),
  _part('pallet', 'Pallet', 'طبلية', Family.building, '120 × 100 · wood', (_) => [for (final z in [-44.0, 0.0, 44.0]) ...[..._bx(0, 1, z, 120, 2, 12, _wood), for (final x in [-53.0, 0.0, 53.0]) ..._bx(x, 6, z, 14, 8, 12, _wood)], for (var i = 0; i < 7; i++) ..._bx(-52.5 + i * 17.5, 12, 0, 13, 3, 100, _wood)], words: 'wooden pallet', tags: 'forklift خشب'),
  _part('waste-skip', 'Waste skip', 'حاوية نفايات', Family.building, '360 × 170 × 130', (_) => [
        ..._slab([const V3(-120, 6, 0), const V3(120, 6, 0), const V3(180, 130, 0), const V3(-180, 130, 0)], 170, safetyGreen), ..._bx(0, 131, 0, 340, 1, 150, tone(safetyGreen, -0.3)), for (final z in [-88.0, 88.0]) for (final x in [-90.0, 90.0]) ..._cy(V3(x, 90, z - 4), V3(x, 90, z + 4), 6, steelDark),
      ], words: 'green steel waste skip', tags: 'garbage container زبالة'),
  _part('person', 'Person (for scale)', 'شخص للمقياس', Family.building, '175 cm', (_) => [
        for (final z in [-9.0, 9.0]) ...[..._bx(4, 4, z, 26, 8, 10, rubber), ..._cy(V3(0, 8, z), V3(0, 86, z), 7, _navy)], ..._cy(const V3(0, 84, 0), const V3(0, 142, 0), 15, _orange, sides: 20), ..._bx(0, 112, 0, 31.5, 5, 31.5, _dial), for (final z in [-20.0, 20.0]) ...[..._cy(V3(0, 138, z), V3(4, 88, z * 1.15), 5, _orange), ..._cy(V3(4, 88, z * 1.15), V3(5, 80, z * 1.15), 4.4, _skin)],
        ..._cy(const V3(0, 142, 0), const V3(0, 150, 0), 5.5, _skin), ..._cy(const V3(0, 149, 0), const V3(0, 166, 0), 9, _skin, sides: 20), ...dome(const V3(0, 164, 0), _py, 12, 12, _white), ..._cy(const V3(4, 163, 0), const V3(4, 164.5, 0), 14, _white, sides: 20),
      ], words: 'worker in an orange hi-vis jacket, navy trousers and a white hard hat, standing for scale', tags: 'man human worker size عامل'),

  // ── lifting ──
  _part('overhead-crane', 'Overhead crane', 'كرين علوي', Family.lifting, '1 t hook · 8 m span', (_) => [
        for (final z in [-45.0, 45.0]) ...bar(V3(0, 610, z), const V3(800, 50, 16), safetyYellow, slice: 210), for (final x in [-400.0, 400.0]) ..._bx(x, 582, 0, 30, 30, 260, safetyYellow), for (final x in [-400.0, 400.0]) ...[..._bx(x, 555, 0, 24, 24, 300, structural), for (final z in [-130.0, 130.0]) ..._bx(x, 271, z, 24, 543, 24, structural)],
        ..._bx(80, 645, 0, 90, 20, 110, steelDark), ..._cy(const V3(80, 668, -40), const V3(80, 668, 40), 16, motorBlue, sides: 22), for (final z in [-6.0, 6.0]) ..._cy(V3(80, 640, z), V3(80, 440, z), 0.8, castIron, sides: 6), ..._bx(80, 430, 0, 20, 22, 18, safetyYellow),
      ], sizes: const ['1t'], ports: (_) => [const Port('eye', PortType.hook, '1t', V3(80, 419, 0), _ny)], words: 'yellow double-girder overhead travelling crane on grey runway columns with a hoist trolley and hook block', tags: 'bridge EOT رافعة'),
  _part('gantry', 'A-frame gantry', 'رافعة متنقلة', Family.lifting, '1 t · 3 m high · on wheels', (_) => [
        ...bar(const V3(0, 300, 0), const V3(340, 18, 10), safetyYellow, slice: 120), for (final x in [-145.0, 145.0]) ...[for (final s in [-1.0, 1.0]) ..._strut(V3(x, 16, s * 80), V3(x, 292, s * 6), 8, safetyYellow), ..._bx(x, 18, 0, 8, 8, 170, safetyYellow), for (final z in [-78.0, 78.0]) ..._cy(V3(x - 3, 8, z), V3(x + 3, 8, z), 8, rubber, sides: 18)], ..._bx(0, 286, 0, 22, 12, 16, steelDark),
      ], sizes: const ['1t'], ports: (_) => [const Port('eye', PortType.hook, '1t', V3(0, 280, 0), _ny)], words: 'yellow mobile A-frame lifting gantry on wheels with a trolley', tags: 'portable lift كرين'),
  _part('scissor-lift', 'Scissor lift', 'سيزر لفت', Family.lifting, 'platform at 300 cm', (_) => [
        for (final x in [-70.0, 70.0]) for (final z in [-36.0, 36.0]) ..._cy(V3(x, 16, z - 5), V3(x, 16, z + 5), 16, rubber, sides: 20), ..._bx(0, 36, 0, 200, 34, 74, _orange), for (var i = 0; i < 3; i++) for (final z in [-28.0, 28.0]) ...[..._strut(V3(-80, 56 + i * 80.0, z), V3(80, 134 + i * 80.0, z), 6, steelDark), ..._strut(V3(-80, 134 + i * 80.0, z * 0.8), V3(80, 56 + i * 80.0, z * 0.8), 6, steelDark)],
        ..._bx(0, 300, 0, 210, 8, 78, _orange), for (final z in [-37.0, 37.0]) ...[for (final y in [355.0, 405.0]) ..._bx(0, y, z, 210, 3, 3, _orange), for (final x in [-103.0, 0.0, 103.0]) ..._bx(x, 355, z, 3, 104, 3, _orange)], for (final x in [-103.0, 103.0]) for (final y in [355.0, 405.0]) ..._bx(x, y, 0, 3, 3, 74, _orange),
      ], words: 'orange electric scissor lift raised to 3 m with guard rails', tags: 'MEWP access منصة رفع'),
  _part('forklift', 'Forklift', 'رافعة شوكية', Family.lifting, '2.5 t', (_) => [
        for (final z in [-48.0, 48.0]) ...[..._cy(V3(60, 32, z - 10), V3(60, 32, z + 10), 32, rubber, sides: 26), ..._cy(V3(-70, 26, z - 9), V3(-70, 26, z + 9), 26, rubber, sides: 26)], ..._bx(-15, 62, 0, 170, 56, 90, safetyYellow), ..._bx(-85, 85, 0, 40, 60, 96, steelDark), ..._bx(-30, 100, 0, 44, 20, 50, rubber), ..._bx(-50, 122, 0, 10, 36, 50, rubber),
        for (final x in [-78.0, 45.0]) for (final z in [-42.0, 42.0]) ..._bx(x, 148, z, 6, 124, 6, steelDark), ..._bx(-16, 212, 0, 132, 5, 94, steelDark), for (final z in [-28.0, 28.0]) ...[..._bx(94, 112, z, 12, 208, 10, steelDark), ..._bx(158, 9, z, 116, 5, 12, castIron)], for (final y in [30.0, 70.0]) ..._bx(103, y, 0, 6, 10, 90, steelDark),
      ], words: 'yellow counterbalance forklift with a dark mast and roof guard', tags: 'truck vehicle كلارك'),
];

/// Four sloping sides from a square of half-width [a] at [o] to half-width [b], [h] higher (or lower), closed at the end.
List<Face> _pyramid(V3 o, double a, double b, double h, Color c) {
  final hull = <Face>[], mid = o + V3(0, h / 2, 0);
  const q = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)];
  for (var i = 0; i < 4; i++) {
    final (x0, z0) = q[i];
    final (x1, z1) = q[(i + 1) % 4];
    hull.add(_outward([o + V3(x0 * a, 0, z0 * a), o + V3(x1 * a, 0, z1 * a), o + V3(x1 * b, h, z1 * b), o + V3(x0 * b, h, z0 * b)], mid, c));
  }
  for (final (w, y) in [(a, 0.0), (b, h)]) {
    hull.add(_outward([for (final (x, z) in q) o + V3(x * w, y, z * w)], mid, c));
  }
  return hull;
}

/// A flat outline (in the x-y plane) given [d] of thickness along z.
List<Face> _slab(List<V3> outline, double d, Color c) {
  final f = [for (final p in outline) p + V3(0, 0, d / 2)], b = [for (final p in outline) p - V3(0, 0, d / 2)];
  final mid = [...f, ...b].reduce((x, y) => x + y) * (1 / (2 * outline.length));
  return [_outward(f, mid, c), _outward(b, mid, c), for (var i = 0; i < f.length; i++) _outward([f[i], f[(i + 1) % f.length], b[(i + 1) % f.length], b[i]], mid, c)];
}

Face _outward(List<V3> pts, V3 inside, Color c) {
  final n = (pts[1] - pts[0]).cross(pts[2] - pts[1]);
  return Face(n.dot(pts[0] - inside) < 0 ? pts.reversed.toList() : pts, c);
}

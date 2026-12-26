// The Workshop's model: placed parts, the joins between their ports, and the plan's rules (docs/workshop-plan.md §2)
// with a plain reason for every refusal. No drawing here, so it is fully testable.
import 'dart:math' as math;

import 'drawn.dart';
import 'iso.dart';
import 'parts.dart';
import 'surface.dart';

class Placed {
  Placed({required this.uid, required this.partId, required this.size, required this.pos, this.turns = 0});
  final String uid;
  final String partId;
  String size;
  V3 pos; // world position of the part's origin, cm
  int turns; // quarter turns about y
  int up = 0; // which side it stands on, before turning ([V3.tip]): a riser is a pipe with its end up
  bool closed = false; // a valve or damper he shut while running
  String? run; // laid by Ammarc as part of this pipe run: laid again when an end moves
  String? set; // drawn together (the walls of a room): they move and turn as one
  String? paint, wear; // the colour and condition he gave it (surface.dart)
  String? mat, sch; // pipework: material and wall schedule he chose (null = the part's usual)

  PartDef get def => partById(partId);
  String get en => partId == 'drawn' ? Drawn.of(size).en : def.en;
  String get ar => partId == 'drawn' ? Drawn.of(size).ar : def.ar;
  List<Port> get ports => def.ports(size);
  Port port(String id) => ports.firstWhere((p) => p.id == id);
  V3 out(V3 v) => v.tip(up).turn(turns); // part space to world directions
  V3 worldPos(Port p) => pos + out(p.pos);
  V3 worldFacing(Port p) => out(p.facing);

  /// Stand and turn it so its own x points along [x] and its own y along [y].
  void face(V3 x, V3 y) {
    for (up = 0; up < 6; up++) {
      for (turns = 0; turns < 4; turns++) {
        if (_same(out(const V3(1, 0, 0)), x) && _same(out(const V3(0, 1, 0)), y)) return;
      }
    }
    throw ArgumentError('not square: $x $y');
  }

  static final _boxes = <String, (V3, V3)>{};
  (V3, V3) get worldBox {
    if (_boxes.length > 1000) _boxes.clear();
    final (lo, hi) = _boxes['$partId|$size'] ??= def.build(size).bounds;
    final a = pos + out(lo), b = pos + out(hi);
    return (V3(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z)), V3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z)));
  }

  Map<String, Object> toJson() => {'uid': uid, 'part': partId, 'size': size, 'pos': [pos.x, pos.y, pos.z], 'turns': turns, if (up != 0) 'up': up, if (closed) 'closed': true, if (run != null) 'run': run!, if (set != null) 'set': set!, if (mat != null) 'mat': mat!, if (sch != null) 'sch': sch!, if (paint != null) 'paint': paint!, if (wear != null) 'wear': wear!};
  factory Placed.fromJson(Map<String, dynamic> j) {
    final p = (j['pos'] as List).cast<num>();
    return Placed(uid: j['uid'] as String, partId: j['part'] as String, size: j['size'] as String, pos: V3(p[0].toDouble(), p[1].toDouble(), p[2].toDouble()), turns: j['turns'] as int)
      ..up = (j['up'] as int?) ?? 0
      ..closed = j['closed'] == true
      ..run = j['run'] as String?
      ..set = j['set'] as String?
      ..mat = j['mat'] as String?
      ..sch = j['sch'] as String?
      ..paint = j['paint'] as String?
      ..wear = j['wear'] as String?;
  }
}

/// One end of a join: a port on a placed part.
class End {
  const End(this.uid, this.port);
  final String uid, port;
  @override
  bool operator ==(Object o) => o is End && o.uid == uid && o.port == port;
  @override
  int get hashCode => Object.hash(uid, port);
}

class Join {
  const Join(this.a, this.b);
  final End a, b;
  bool touches(End e) => a == e || b == e;
  End other(End e) => a == e ? b : a;
}

/// The answer to "may these two ports join?": ok, or the reason in plain words.
class Verdict {
  const Verdict.ok()
      : ok = true,
        reason = null,
        turns = 0;
  const Verdict.no(String this.reason)
      : ok = false,
        turns = 0;
  const Verdict.turn(this.turns)
      : ok = true,
        reason = null;
  final bool ok;
  final String? reason;
  final int turns; // quarter turns the moving part needs so the two ports face each other
}

// Short names used in the pills ("DN100 flange won't meet DN150 pipe").
String _noun(String partId) => const {
      'pipe-straight': 'pipe',
      'pipe-elbow-90': 'elbow',
      'flange-pair': 'flange',
      'gate-valve': 'valve',
      'ball-valve': 'valve',
      'pipe-tee': 'tee',
      'blind-flange': 'blind flange',
      'pipe-short': 'pipe',
      'check-valve': 'valve',
      'steel-tank': 'tank nozzle',
      'duct-straight': 'duct',
      'duct-elbow': 'duct elbow',
    }[partId] ??
    partById(partId).en.toLowerCase();

const reasonFacing = 'These two connections face the same way. Turn one part round.';
const reasonTaken = 'That connection is already taken.';
const reasonA = "A plain pipe end can't bolt to a flange. Weld a flange set onto the pipe first.";
const reasonB = 'A door goes in the side of a duct, not across its open end.';
const reasonC = 'A door needs a duct wall to sit in, and a duct cut-out needs a door.';
const reasonD = 'A post stands on a grating panel, not on another post or a ladder.';
const reasonE = 'Handrails clamp to posts, not to the grating. Stand a post there first.';
const reasonF = 'A rail section has to run between two posts: post, rail, post.';
const reasonG = 'A ladder hooks onto the platform edge, not onto the handrail.';
const reasonH = "Two ladders can't hook onto each other. Hook the ladder onto a platform edge.";
const reasonJ = 'A hook hangs from the trolley under the beam, not from the end of the beam.';
const reasonK = 'Hang the hoist by its top hook from the trolley, and lift the load with its bottom hook. A load never hangs straight from the trolley.';
const reasonP = "These belong to different kinds of equipment. A pipe, a duct, a platform, steelwork and a hoist don't connect to each other.";
const reasonT = 'Only lengths of the same thing join here: tray to tray, belt to belt, wall to wall.';
const reasonS = 'A hinged cover sits on the edge of a trench, and a trench edge only takes a cover.';

class Assembly {
  final parts = <String, Placed>{};
  final joins = <Join>[];
  final runs = <String, (End, End)>{}; // pipes Ammarc laid between two joints
  int _next = 1;

  String newUid() => 'p${_next++}';

  Placed add(String partId, V3 pos, {String? size, int turns = 0}) {
    final def = partById(partId);
    final p = Placed(uid: newUid(), partId: partId, size: size ?? def.defaultSize, pos: pos, turns: turns);
    parts[p.uid] = p;
    return p;
  }

  bool isFree(End e) => !joins.any((j) => j.touches(e));
  Iterable<Join> joinsOf(String uid) => joins.where((j) => j.a.uid == uid || j.b.uid == uid);

  /// Every part rigidly connected to [uid] (itself included): they move together.
  Set<String> group(String uid) {
    final seen = {uid};
    final todo = [uid];
    while (todo.isNotEmpty) {
      final u = todo.removeLast();
      for (final j in joinsOf(u)) {
        final o = j.a.uid == u ? j.b.uid : j.a.uid;
        if (seen.add(o)) todo.add(o);
      }
      todo.addAll(_setOf(u).where(seen.add));
    }
    return seen;
  }

  Iterable<String> _setOf(String uid) => parts[uid]!.set == null ? const [] : [for (final p in parts.values) if (p.set == parts[uid]!.set) p.uid];

  /// The same, stopping at pipes Ammarc laid: those follow by being laid again.
  Set<String> rigid(String uid) {
    final seen = {uid}, todo = [uid];
    while (todo.isNotEmpty) {
      final u = todo.removeLast();
      for (final j in joinsOf(u)) {
        final o = j.a.uid == u ? j.b.uid : j.a.uid;
        if (parts[o]!.run == null && seen.add(o)) todo.add(o);
      }
      todo.addAll(_setOf(u).where(seen.add));
    }
    return seen;
  }

  /// He changed a laid pipe by hand: from now on it is ordinary pipe.
  void _settle(Iterable<String?> ids) {
    for (final id in ids.whereType<String>().toSet()) {
      runs.remove(id);
      for (final p in parts.values) {
        if (p.run == id) p.run = null;
      }
    }
  }

  void moveGroup(String uid, V3 delta) {
    for (final u in group(uid)) {
      parts[u]!.pos = parts[u]!.pos + delta;
    }
  }

  /// The plan's rules, in order: allowed pair → right kinds of part → sizes → free → facing.
  /// [mover] is the part being brought to [target]; it may be turned to face the target port.
  Verdict check(End mover, End target) {
    if (mover.uid == target.uid) return const Verdict.no(reasonTaken);
    final pa = parts[mover.uid]!, pb = parts[target.uid]!;
    final a = pa.port(mover.port), b = pb.port(target.port);
    final rule = _pairRule(pa, a, pb, b);
    if (rule != null) return Verdict.no(rule);
    if (_sizeMatters(a.type) && a.size != b.size) {
      if (a.type == PortType.section) return const Verdict.no(reasonT);
      return Verdict.no("${b.size} ${_noun(pb.partId)} won't meet ${a.size} ${_noun(pa.partId)}: different sizes. Put a Reducer between them.");
    }
    if (!isFree(mover) || !isFree(target)) return const Verdict.no(reasonTaken);
    // A post's base stands on top of a grating edge, whichever way the edge faces.
    if (_isPostBase(pa, a) || _isPostBase(pb, b)) return const Verdict.ok();
    final want = pb.worldFacing(b) * -1;
    final fa = pa.worldFacing(a);
    if (_same(fa, want)) return const Verdict.ok();
    // Horizontal ports can be met by turning the mover (only if it isn't joined to anything yet).
    if (fa.y.abs() < 0.5 && want.y.abs() < 0.5 && group(mover.uid).length == 1) {
      for (var k = 1; k < 4; k++) {
        if (_same(fa.turn(k), want)) return Verdict.turn(k);
      }
    }
    return const Verdict.no(reasonFacing);
  }

  /// Joins [mover] to [target]: turns the mover if the verdict says so, then moves its whole group so the two
  /// ports meet exactly. Returns the verdict (nothing changes when it's a refusal).
  Verdict join(End mover, End target) {
    final v = check(mover, target);
    if (!v.ok) return v;
    final pm = parts[mover.uid]!;
    if (v.turns != 0) pm.turns = (pm.turns + v.turns) % 4;
    final delta = parts[target.uid]!.worldPos(parts[target.uid]!.port(target.port)) - pm.worldPos(pm.port(mover.port));
    moveGroup(mover.uid, delta);
    joins.add(Join(mover, target));
    return v;
  }

  void unjoin(Join j) {
    joins.remove(j);
    _settle([parts[j.a.uid]?.run, parts[j.b.uid]?.run]);
  }

  /// Joins the just-added part [uid] to the first free joint of [toUid] it fits: its own size first, then its
  /// other sizes. Returns the joined pair, or null (and the part unchanged) when nothing fits.
  (End, End)? attach(String uid, String toUid) {
    final p = parts[uid]!, to = parts[toUid]!;
    final first = p.size;
    for (final s in [first, ...p.def.sizes.where((s) => s != first)]) {
      p.size = s;
      for (final tp in to.ports) {
        final t = End(toUid, tp.id);
        if (!isFree(t)) continue;
        for (final mp in p.ports) {
          final m = End(uid, mp.id);
          if (join(m, t).ok) return (m, t);
        }
      }
    }
    p.size = first;
    return null;
  }

  /// Turn a part a quarter turn about its own origin, carrying everything joined to it.
  void rotate(String uid) {
    final pivot = parts[uid]!.pos;
    for (final u in group(uid)) {
      final p = this.parts[u]!;
      p.pos = pivot + (p.pos - pivot).turn(1);
      p.turns = (p.turns + 1) % 4;
    }
  }

  Placed copy(String uid) {
    final p = parts[uid]!;
    final (lo, hi) = p.def.build(p.size).bounds;
    return add(p.partId, p.pos + V3(math.max(30, (hi.x - lo.x) * 0.6), 0, 20), size: p.size, turns: p.turns)
      ..up = p.up
      ..mat = p.mat
      ..sch = p.sch;
  }

  /// Sizes he may pick: any of the part's sizes when it's free; only its own size while it's joined.
  List<String> allowedSizes(String uid) {
    final p = parts[uid]!;
    return joinsOf(uid).isEmpty ? p.def.sizes : [p.size];
  }

  void remove(String uid) {
    _settle([parts[uid]?.run, for (final MapEntry(:key, :value) in runs.entries) if (value.$1.uid == uid || value.$2.uid == uid) key]);
    joins.removeWhere((j) => j.a.uid == uid || j.b.uid == uid);
    parts.remove(uid);
  }

  Map<String, Object> toJson() => {
        'next': _next,
        'parts': [for (final p in parts.values) p.toJson(), ..._unknown],
        'joins': [for (final j in joins) [j.a.uid, j.a.port, j.b.uid, j.b.port], ..._unknownJoins],
        if (runs.isNotEmpty) 'runs': {for (final MapEntry(:key, :value) in runs.entries) key: [value.$1.uid, value.$1.port, value.$2.uid, value.$2.port]},
      };

  final _unknown = <Map<String, dynamic>>[], _unknownJoins = <List<String>>[];

  void loadJson(Map<String, dynamic> j) {
    parts.clear();
    joins.clear();
    runs.clear();
    _unknown.clear();
    _unknownJoins.clear();
    _next = j['next'] as int;
    for (final p in j['parts'] as List) {
      final m = p as Map<String, dynamic>;
      // A saved part this phone doesn't have (yet): kept as it was and saved back untouched, never dropped.
      if (!partsById.containsKey(m['part'])) {
        _unknown.add(m);
        continue;
      }
      final pl = Placed.fromJson(m);
      parts[pl.uid] = pl;
    }
    for (final x in j['joins'] as List) {
      final l = (x as List).cast<String>();
      if (parts.containsKey(l[0]) && parts.containsKey(l[2])) {
        joins.add(Join(End(l[0], l[1]), End(l[2], l[3])));
      } else if (_unknown.any((u) => u['uid'] == l[0] || u['uid'] == l[2])) {
        _unknownJoins.add(l);
      }
    }
    for (final MapEntry(:key, :value) in ((j['runs'] as Map<String, dynamic>?) ?? const {}).entries) {
      final l = (value as List).cast<String>();
      if (parts.containsKey(l[0]) && parts.containsKey(l[2])) runs[key] = (End(l[0], l[1]), End(l[2], l[3]));
    }
    for (final p in parts.values) {
      if (!runs.containsKey(p.run)) p.run = null;
    }
    runs.removeWhere((k, _) => !parts.values.any((p) => p.run == k));
  }
}

bool _same(V3 a, V3 b) => (a - b).length < 1e-6;
bool _isPostBase(Placed p, Port port) => p.partId == 'handrail-post' && port.id == 'base';

bool _sizeMatters(PortType t) => switch (t) {
      PortType.pipeEnd || PortType.flangeFace || PortType.ductOpening || PortType.doorFrame || PortType.railPost || PortType.beamFlange || PortType.section => true,
      _ => false,
    };

/// Which type pairs may join, and the reason when not (plan §2 table). Null means allowed.
String? _pairRule(Placed pa, Port a, Placed pb, Port b) {
  final ta = a.type, tb = b.type;
  if (ta.family != tb.family) return reasonP;
  bool pair(PortType x, PortType y) => (ta == x && tb == y) || (ta == y && tb == x);
  switch (ta.family) {
    case Family.pipework:
      if (ta != tb) return reasonA;
      return null;
    case Family.ductwork:
      if (ta != tb) return reasonB;
      if (ta == PortType.doorFrame) {
        final ids = {pa.partId, pb.partId};
        return ids.containsAll(['duct-straight', 'inspection-door']) ? null : reasonC;
      }
      return null;
    case Family.platform:
      final postA = _isPostBase(pa, a), postB = _isPostBase(pb, b);
      if (pair(PortType.deckEdge, PortType.railPost)) return reasonE;
      if (pair(PortType.railPost, PortType.ladderTop)) return reasonG;
      if (ta == PortType.ladderTop && tb == PortType.ladderTop) return reasonH;
      if (pair(PortType.deckEdge, PortType.ladderTop)) {
        final deckIsPost = ta == PortType.deckEdge ? postA : postB;
        return deckIsPost ? reasonD : null;
      }
      if (ta == PortType.deckEdge && tb == PortType.deckEdge) return postA && postB ? reasonD : null; // grating–grating or post on grating
      if (ta == PortType.railPost && tb == PortType.railPost) {
        final kinds = {pa.partId, pb.partId};
        return kinds.length == 2 ? null : reasonF; // post ↔ rail section only
      }
      return null;
    case Family.lifting:
      if (ta != tb) return reasonJ;
      if (ta == PortType.hook) {
        String k(Placed p, Port port) => '${p.partId}.${port.id}';
        final s = {k(pa, a), k(pb, b)};
        // What a hoist hangs from, and the loads it (or a sling under it) can lift.
        final carrier = s.contains('beam-trolley.eye') || s.contains('jib-crane.eye') || s.contains('overhead-crane.eye') || s.contains('gantry.eye');
        final load = s.any((x) => x.startsWith('steel-tank.lug')) || s.contains('crucible.bail') || s.contains('anode-assembly.top');
        final ok = (s.contains('chain-hoist.top') && carrier) ||
            (s.contains('chain-hoist.load') && (load || s.contains('wire-sling.top'))) ||
            (s.contains('wire-sling.load') && load);
        return ok ? null : reasonK;
      }
      return null;
    case Family.structure:
      final trench = {pa.partId, pb.partId}.intersection({'concrete-trench', 'hinged-cover'});
      final isEdge = a.size == 'trench' || b.size == 'trench';
      if (isEdge) return trench.length == 2 && a.size == b.size ? null : reasonS;
      return null;
    case Family.equipment || Family.electric || Family.building:
      return null; // sections of the same thing: the size check has already matched them
  }
}

// ---------- the assembly as words, for the photo (Step 6) ----------
const partMaterial = {
  'pipe-straight': 'galvanised steel pipe',
  'pipe-elbow-90': 'galvanised steel 90° elbow',
  'flange-pair': 'steel flange pair (PN16), bolted',
  'gate-valve': 'cast-steel gate valve with handwheel',
  'ball-valve': 'steel flanged ball valve with a yellow quarter-turn lever',
  'pipe-tee': 'galvanised steel equal tee',
  'blind-flange': 'steel blind flange (PN16), bolted',
  'pipe-short': 'short galvanised steel pipe',
  'check-valve': 'dark steel flanged swing check valve with a yellow flow arrow',
  'duct-tee': 'galvanised sheet-steel duct tee',
  'duct-fan': 'inline duct fan with a blue motor',
  'stair-flight': 'galvanised steel stair flight with grating treads and yellow stringers',
  'wire-sling': 'steel wire rope sling with a red shackle',
  'duct-straight': 'galvanised sheet-steel duct',
  'duct-elbow': 'galvanised sheet-steel duct elbow',
  'inspection-door': 'galvanised steel inspection door with a small glass window',
  'grating-panel': 'galvanised steel floor grating',
  'handrail-section': 'safety-yellow steel handrail with knee rail and toe board',
  'handrail-post': 'safety-yellow steel handrail post',
  'ladder': 'galvanised steel fixed ladder',
  'chain-hoist': 'yellow 1 t chain hoist',
  'beam-trolley': 'steel HEB200 runway beam with a trolley',
  'steel-tank': 'steel tank with lifting lugs',
  'pipe-reducer': 'galvanised steel concentric reducer',
  'pipe-bend-180': 'galvanised steel 180° return bend (U-bend)',
  'pipe-support': 'galvanised pipe resting in a yellow U-bolt on a dark steel support stand bolted to the floor with anchor bolts',
  'flex-hose': 'braided stainless-steel flexible hose with galvanised flanges',
  'gauge-spool': 'short galvanised pipe with a red root valve and a black-cased 0–10 bar pressure gauge on top',
  'butterfly-valve': 'blue wafer butterfly valve with a red lever, clamped between flanges',
  'y-strainer': 'dark cast-steel flanged Y-strainer with its screen leg angled down',
  'globe-valve': 'dark cast-steel flanged globe valve with a round body and handwheel',
  'pipe-cap': 'galvanised welded pipe end cap',
  'expansion-joint': 'stainless-steel bellows expansion joint with tie rods between flanges',
  'centrifugal-pump': 'end-suction centrifugal pump: blue electric motor, yellow coupling guard, grey-blue volute casing, on a steel base frame',
  'air-receiver': 'green vertical compressed-air receiver tank on three legs, with a brass safety valve, pressure gauge and drain',
  'fire-hydrant': 'red pillar fire hydrant with two brass outlets on a concrete pad',
  'safety-shower': 'green emergency safety shower with eyewash bowl, pull rod and yellow handle',
  'duct-damper': 'galvanised duct damper with a yellow quadrant and red lever',
  'bag-filter': 'large galvanised bag-filter (dry scrubber) housing on dark steel legs with a hopper, rotary valve and roof handrail, as in an aluminium smelter gas treatment centre',
  'exhaust-stack': 'tall galvanised exhaust stack on a concrete base with a yellow sampling platform and red-and-white warning bands',
  'reduction-pot': 'aluminium smelter reduction pot (prebake electrolysis cell): long dark steel shell with cradles, aluminium hood covers, superstructure with aluminium anode rods and a copper anode beam, fume duct take-off',
  'safety-gate': 'safety-yellow self-closing spring gate in the handrail',
  'anchor-plate': 'dark steel base plate fixed to concrete with four anchor bolts',
  'steel-column': 'painted grey HEB200 steel column with cap and base plates',
  'steel-beam': 'painted grey HEB200 steel I-beam with bolted end plates',
  'angle-bracket': 'painted grey steel angle bracket with gusset, bolted',
  'flat-bar': 'galvanised flat bar stay bolted at both ends',
  'concrete-trench': 'concrete trench with galvanised steel edge angles',
  'hinged-cover': 'hinged steel chequer-plate cover on the trench edge',
  'crucible': 'dark steel metal-tapping crucible (ladle) with refractory lid, siphon tube and yellow bail',
  'anode-assembly': 'carbon anode block on a cast-iron stub yoke with a bright aluminium rod',
  'jib-crane': 'safety-yellow pillar jib crane on a concrete pad with a trolley on the arm',
};

String materialOf(PartDef d) => d.words ?? partMaterial[d.id] ?? 'steel';

String _how(PortType a, PortType b) {
  final t = {a, b};
  if (t.length == 1 && a == PortType.pipeEnd) return 'welded';
  if (t.contains(PortType.flangeFace)) return t.contains(PortType.pipeEnd) ? 'welded' : 'bolted';
  if (t.contains(PortType.ductOpening) && t.length == 1) return 'flanged and bolted';
  if (t.contains(PortType.hook)) return 'hung';
  if (t.contains(PortType.boltPlate)) return 'bolted';
  return 'fitted';
}

extension Describe on Assembly {
  /// Overall size, cm: [width x, height y, depth z], from the parts' real geometry.
  List<double> extent() {
    double? x0, x1, y0, y1, z0, z1;
    for (final p in this.parts.values) {
      for (final f in p.def.build(p.size).faces) {
        for (final q in f.pts) {
          final w = p.pos + p.out(q);
          x0 = math.min(x0 ?? w.x, w.x); x1 = math.max(x1 ?? w.x, w.x);
          y0 = math.min(y0 ?? w.y, w.y); y1 = math.max(y1 ?? w.y, w.y);
          z0 = math.min(z0 ?? w.z, w.z); z1 = math.max(z1 ?? w.z, w.z);
        }
      }
    }
    if (x0 == null) return [0, 0, 0];
    return [x1! - x0, y1! - y0!, z1! - z0!];
  }

  /// The pipe run [uid] belongs to: metres of pipe and how many fittings, for the Overview.
  (double, int) run(String uid) {
    var cmPipe = 0.0, fittings = 0;
    for (final u in group(uid)) {
      final p = this.parts[u]!;
      if (p.def.family != Family.pipework) continue;
      final len = switch (p.partId) { 'pipe-straight' => pipeSpec(p.size).$2, 'pipe-short' => 50.0, 'pipe-support' => 100.0, 'flex-hose' => 60.0, 'gauge-spool' => 40.0, _ => null };
      if (len != null) {
        cmPipe += len;
      } else {
        fittings++;
      }
    }
    return (cmPipe, fittings);
  }

  /// Every part with its real size and material, then every join, then the overall size.
  String describe() {
    final names = <String, String>{};
    final count = <String, int>{};
    for (final p in this.parts.values) {
      final n = (count[p.partId] = (count[p.partId] ?? 0) + 1);
      final many = this.parts.values.where((x) => x.partId == p.partId).length > 1;
      names[p.uid] = '${p.en.toLowerCase()}${many ? ' $n' : ''}';
    }
    final lines = <String>['Parts:'];
    for (final p in this.parts.values) {
      final spec = [if (p.mat != null) p.mat!, if (p.sch != null) p.sch!, if (p.paint != null || p.wear != null) finishWords(p.paint, p.wear)].join(', ');
      lines.add('- ${names[p.uid]}: ${p.def.label(p.size)}, ${p.partId == 'drawn' ? Drawn.of(p.size).words : materialOf(p.def)}${spec.isEmpty ? '' : ' (specified: $spec)'}');
    }
    if (this.joins.isNotEmpty) lines.add('Joins:');
    for (final j in this.joins) {
      final pa = this.parts[j.a.uid]!, pb = this.parts[j.b.uid]!;
      final ta = pa.port(j.a.port).type, tb = pb.port(j.b.port).type;
      lines.add('- ${names[pa.uid]} ${ta.label} to ${names[pb.uid]} ${tb.label}, ${_how(ta, tb)}');
    }
    final e = extent();
    lines.add('Overall: ${e[0].round()} cm wide (x) × ${e[1].round()} cm high × ${e[2].round()} cm deep (z).');
    return lines.join('\n');
  }
}

// ---------- exploded view (secret mission) ----------
final _span = <String, double>{};

/// A part's largest real dimension, cm.
double partSpan(Placed p) => _span.putIfAbsent('${p.partId}|${p.size}', () {
      final pts = [for (final f in p.def.build(p.size).faces) ...f.pts];
      double d(double Function(V3) c) => pts.map(c).reduce(math.max) - pts.map(c).reduce(math.min);
      return [d((v) => v.x), d((v) => v.y), d((v) => v.z)].reduce(math.max);
    });

extension Explode on Assembly {
  /// How far each part moves when the assembly is exploded: every join slides its two parts apart along the
  /// joint's facing by [k] of the smaller part's span. Walks out from one part per group, so chains spread evenly.
  Map<String, V3> explodeOffsets([double k = 0.3]) {
    final off = <String, V3>{};
    for (final root in this.parts.keys) {
      if (off.containsKey(root)) continue;
      off[root] = V3.zero;
      final queue = [root];
      while (queue.isNotEmpty) {
        final u = queue.removeLast();
        for (final j in this.joins) {
          final mine = j.a.uid == u ? j.a : (j.b.uid == u ? j.b : null);
          if (mine == null) continue;
          final other = j.other(mine);
          if (off.containsKey(other.uid)) continue;
          final pu = this.parts[u]!, po = this.parts[other.uid]!;
          final gap = k * math.min(partSpan(pu), partSpan(po));
          off[other.uid] = off[u]! + pu.worldFacing(pu.port(mine.port)) * gap;
          queue.add(other.uid);
        }
      }
    }
    return off;
  }
}

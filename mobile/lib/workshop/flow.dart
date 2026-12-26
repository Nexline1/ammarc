// "Run": what moves through a finished build, where it goes, and what stops it. It follows the joints from each pump
// or fan. It shows the path, not pressures or flow rates: it is an illustration, and the screen says so.
import 'assembly.dart';
import 'parts.dart';

const _movers = {
  'centrifugal-pump': ('suction', 'discharge'), 'vertical-pump': ('suction', 'discharge'), 'gear-pump': ('suction', 'discharge'),
  'duct-fan': ('a', 'b'), 'centrifugal-fan': ('a', 'b'),
  'air-compressor': ('', 'discharge'), 'blower': ('', 'discharge'), 'sump-pump': ('', 'discharge'), 'dosing-pump': ('', 'discharge'),
};
/// These draw from where they stand, so only their outlet needs a pipe.
const _draws = <String, Words>{
  'air-compressor': (en: 'the open air', ar: 'الهوا الخارجي'), 'blower': (en: 'the open air', ar: 'الهوا الخارجي'),
  'sump-pump': (en: 'the sump', ar: 'الحفرة'), 'dosing-pump': (en: 'its own tank', ar: 'خزانها'),
};
const _airy = {'duct-fan', 'centrifugal-fan', 'air-compressor', 'blower'};
const _fans = {'duct-fan', 'centrifugal-fan'};
const _stores = {'air-receiver', 'steel-tank', 'vertical-tank', 'horizontal-tank', 'mixing-tank', 'ibc-tank', 'cooling-tower'};
bool _isStore(Placed p) => _stores.contains(p.partId) || p.partId == 'drawn'; // a drawn shape with a pipe joint is a tank
const _sources = {'reduction-pot'};
const _outlets = {'fire-hydrant', 'safety-shower', 'exhaust-stack', 'hose-reel', 'water-tap'};
const _deadEnds = {'blind-flange', 'pipe-cap'};
const valves = {'gate-valve', 'ball-valve', 'butterfly-valve', 'globe-valve', 'control-valve', 'motor-valve', 'duct-damper'};

typedef Words = ({String en, String ar});

/// One part's share of the stream: in at one joint, out at another, [at] cm along from the pump.
typedef Leg = ({String uid, String from, String to, double at});

class Sim {
  final legs = <Leg>[];
  final air = <String>{}; // parts carrying air, not water
  final turning = <String>{}; // pumps and fans that are doing their job
  final fills = <String, int>{}; // tanks: +1 filling, -1 emptying, 0 both
  final ends = <(End, bool)>[]; // open pipe ends carrying on into the plant; true = flowing out
  final problems = <Words>[];
  Words? story;
  bool get ok => turning.isNotEmpty && problems.isEmpty;
}

Iterable<Port> _through(Placed p) => p.ports.where((x) => const {PortType.pipeEnd, PortType.flangeFace, PortType.ductOpening}.contains(x.type));

/// Everything reachable from [start], a joint of a pump. [down]: with the flow (else back towards the supply).
({List<Leg> legs, List<Words> to, List<Words> stops, Map<String, int> fills, List<(End, bool)> ends}) _trace(Assembly a, End start, bool down) {
  final came = <String, (String, String)>{}; // part -> (the part before it, the joint we came in by)
  final left = <String, String>{}; // part -> the joint of the part before that led here
  final dist = <String, double>{start.uid: 0};
  final to = <Words>[], stops = <Words>[], fills = <String, int>{}, ends = <(End, bool)>[];
  final legs = <String, Leg>{};

  void mark(String uid, String out) {
    // Walk back to the pump, so branches that lead nowhere stay still.
    var u = uid, o = out;
    while (came[u] != null) {
      final (before, enter) = came[u]!;
      legs['$u|$enter|$o'] = down ? (uid: u, from: enter, to: o, at: dist[u]!) : (uid: u, from: o, to: enter, at: -dist[u]! - _len(a, u, enter, o));
      o = left[u]!;
      u = before;
    }
  }

  final queue = [start];
  while (queue.isNotEmpty) {
    final e = queue.removeAt(0);
    if (a.isFree(e)) {
      if (e == start) {
        stops.add(down ? (en: 'Nothing is connected to its outlet.', ar: 'مخرجها مو موصول بشي.') : (en: 'Nothing is connected to its inlet.', ar: 'مدخلها مو موصول بشي.'));
      } else {
        mark(e.uid, e.port);
        ends.add((e, down));
        to.add(down ? (en: 'the plant line', ar: 'خط المصنع') : (en: 'the supply line', ar: 'خط التغذية'));
      }
      continue;
    }
    final o = a.joins.firstWhere((j) => j.touches(e)).other(e), p = a.parts[o.uid]!;
    if (came.containsKey(p.uid) || p.uid == start.uid) continue;
    final Words name = (en: 'the ${p.en.toLowerCase()}', ar: p.ar);
    if (_deadEnds.contains(p.partId)) {
      stops.add((en: 'The line ends at ${name.en}.', ar: 'الخط مسدود عند ${name.ar}.'));
      continue;
    }
    if (p.closed) {
      stops.add((en: '${_cap(name.en)} is closed.', ar: '${name.ar} مسكّر.'));
      continue;
    }
    final mover = _movers[p.partId];
    if ((p.partId == 'check-valve' && o.port != (down ? 'a' : 'b')) || (mover != null && o.port != (down ? mover.$1 : mover.$2))) {
      stops.add((en: '${_cap(name.en)} faces the wrong way.', ar: '${name.ar} مركّب بالعكس.'));
      continue;
    }
    if (_isStore(p) || (down ? _outlets : _sources).contains(p.partId)) {
      mark(e.uid, e.port);
      if (_isStore(p)) fills[p.uid] = down ? 1 : -1;
      to.add(name);
      continue;
    }
    if (_outlets.contains(p.partId) || _sources.contains(p.partId)) {
      stops.add((en: 'Nothing can come from ${name.en}.', ar: 'ما يجي شي من ${name.ar}.'));
      continue;
    }
    came[p.uid] = (e.uid, o.port);
    left[p.uid] = e.port;
    final before = came[e.uid];
    dist[p.uid] = dist[e.uid]! + (before == null ? 0 : _len(a, e.uid, before.$2, e.port));
    queue.addAll([for (final x in _through(p)) if (x.id != o.port && (!p.partId.endsWith('-exchanger') || x.id[0] == o.port[0])) End(p.uid, x.id)]); // an exchanger's two sides never mix
  }
  return (legs: legs.values.toList(), to: to, stops: stops, fills: fills, ends: ends);
}

double _len(Assembly a, String uid, String x, String y) => (a.parts[uid]!.port(x).pos - a.parts[uid]!.port(y).pos).length;
String _cap(String s) => s[0].toUpperCase() + s.substring(1);

Sim simulate(Assembly a) {
  final sim = Sim(), told = <String>[], toldAr = <String>[];
  final movers = a.parts.values.where((p) => _movers.containsKey(p.partId)).toList();
  if (movers.isEmpty) {
    sim.problems.add((en: 'Add a pump or a fan, and connect it, to see it run.', ar: 'ركّب مضخة أو مروحة ووصّلها عشان تشوفها تشتغل.'));
    return sim;
  }
  for (final m in movers) {
    final (i, o) = _movers[m.partId]!;
    final draws = _draws[m.partId];
    final up = draws == null ? _trace(a, End(m.uid, i), false) : (legs: <Leg>[], to: [draws], stops: <Words>[], fills: <String, int>{}, ends: <(End, bool)>[]);
    final down = _trace(a, End(m.uid, o), true);
    final pump = !_airy.contains(m.partId), fan = _fans.contains(m.partId);
    final Words it = pump ? (en: 'pump', ar: 'المضخة') : fan ? (en: 'fan', ar: 'المروحة') : (en: m.en.toLowerCase(), ar: m.ar);
    if (up.to.isEmpty) {
      final why = up.stops.firstOrNull;
      sim.problems.add((en: '${why?.en ?? ''} The ${pump ? 'pump would run dry' : 'fan pulls nothing'}.', ar: '${why?.ar ?? ''} ${pump ? 'المضخة بتشتغل ناشفة' : 'المروحة ما تسحب شي'}.'));
      continue;
    }
    if (down.to.isEmpty) {
      final why = down.stops.firstOrNull;
      sim.problems.add((en: '${why?.en ?? ''} The ${it.en} pushes against a blocked line.', ar: '${why?.ar ?? ''} ${it.ar} تدفع على خط مسدود.'));
      continue;
    }
    sim.turning.add(m.uid);
    final legs = [...up.legs, if (draws == null) (uid: m.uid, from: i, to: o, at: 0.0), ...down.legs];
    sim.legs.addAll(legs);
    if (!pump) sim.air.addAll([for (final l in legs) l.uid]);
    for (final f in [up.fills, down.fills]) {
      f.forEach((k, v) => sim.fills[k] = (sim.fills[k] ?? 0) + v);
    }
    sim.ends.addAll([...up.ends, ...down.ends]);
    final en = down.to.map((w) => w.en).toSet().join(' and '), ar = down.to.map((w) => w.ar).toSet().join(' و');
    told.add('${pump ? 'Water' : 'Air'} goes from ${up.to.first.en} to $en.');
    toldAr.add('${pump ? 'الماي' : 'الهوا'} يمشي من ${up.to.first.ar} إلى $ar.');
  }
  if (told.isNotEmpty) sim.story = (en: told.toSet().join(' '), ar: toldAr.toSet().join(' '));
  return sim;
}

// His own Workshop parts, made from a photo of a machine (pump, motor, fan, tank…). Claude describes it as boxes and
// cylinders plus the pipe connections it can see; here that becomes a PartDef like any built-in one: the same flat
// Workshop shading, real size, and flanged nozzles that flange sets, valves and elbows snap to.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import 'iso.dart';
import 'parts.dart';

const _colours = {
  'grey': galvanised, 'aluminium': aluminium, 'blue': Color(0xFF2F5D8C), 'green': Color(0xFF3C7A4E), 'yellow': safetyYellow,
  'orange': Color(0xFFE07B24), 'red': fireRed, 'black': rubber, 'copper': copper, 'white': Color(0xFFE8E8E4),
};
const _dns = ['DN50', 'DN100', 'DN150'];
const _cacheKey = 'workshop.models';

/// His parts that show in the tray (hidden ones stay registered, so a placed one still draws).
final myParts = <PartDef>[];

/// One saved spec → a part. Sizes are the pipe sizes, so the size picker fixes a wrong guess for every nozzle.
PartDef customPart(Map<String, dynamic> j) {
  double n(Object? v) => (v as num).toDouble();
  final w = n(j['w']), h = n(j['h']), d = n(j['d']);
  final nozzles = [for (final z in (j['nozzles'] as List? ?? const [])) z as Map<String, dynamic>];
  final seen = [for (final z in nozzles) z['dn'] as String];
  final common = seen.isEmpty ? 'DN100' : _dns.reduce((a, b) => seen.where((s) => s == b).length > seen.where((s) => s == a).length ? b : a);

  // Where each nozzle leaves the body, and which way it faces: snapped in code to the face of the overall size,
  // so a rough guess from the photo still gives a connection he can use.
  (V3, V3) place(Map<String, dynamic> z, double r) {
    final across = n(z['across']).clamp(0.0, 1.0), up = n(z['up']).clamp(0.0, 1.0);
    double fit(double v, double span) => span > 2 * r ? v.clamp(r, span - r) : span / 2;
    final y = fit(up * h, h);
    return switch (z['side']) {
      'left' => (V3(-w / 2, y, fit(across * d, d) - d / 2), const V3(-1, 0, 0)),
      'front' => (V3(fit(across * w, w) - w / 2, y, d / 2), const V3(0, 0, 1)),
      'back' => (V3(w / 2 - fit(across * w, w), y, -d / 2), const V3(0, 0, -1)),
      _ => (V3(w / 2, y, d / 2 - fit(across * d, d)), const V3(1, 0, 0)),
    };
  }

  // The default size keeps each nozzle as seen in the photo; picking another size sets them all to it.
  String dnOf(Map<String, dynamic> z, String size) => _dns.contains(size) && size != common ? size : z['dn'] as String;

  return PartDef(
    id: j['id'] as String, en: j['en'] as String, ar: j['ar'] as String, family: Family.pipework,
    sizes: nozzles.isEmpty ? const ['as built'] : [common, ..._dns.where((s) => s != common)],
    label: (size) => '${w.round()} × ${h.round()} × ${d.round()} cm${nozzles.isEmpty ? '' : ' · ${nozzles.length} pipe ${nozzles.length == 1 ? 'connection' : 'connections'}'}',
    build: (size) {
      final faces = <Face>[];
      for (final s in (j['shapes'] as List).cast<Map<String, dynamic>>()) {
        final at = (s['at'] as List).map(n).toList(), sz = (s['size'] as List).map(n).toList();
        final c = _colours[s['colour']] ?? galvanised;
        // Every shape is clipped to the part's own size: a stray number from the photo can't make a giant.
        V3 inside(V3 p) => V3(p.x.clamp(-w / 2, w / 2), p.y.clamp(0, h), p.z.clamp(-d / 2, d / 2));
        final centre = V3(at[0], at[1], at[2]);
        if (s['shape'] == 'cylinder') {
          final axis = switch (s['axis']) { 'x' => const V3(1, 0, 0), 'z' => const V3(0, 0, 1), _ => const V3(0, 1, 0) };
          final a0 = inside(centre - axis * (sz[1] / 2)), b0 = inside(centre + axis * (sz[1] / 2));
          final room = [w, h, d].reduce(math.min);
          if ((b0 - a0).length > 0.5) faces.addAll(cylinder(a0, b0, math.min(sz[0], room) / 2, c, sides: 18));
        } else {
          final lo = inside(centre - V3(sz[0], sz[1], sz[2]) * 0.5), hi = inside(centre + V3(sz[0], sz[1], sz[2]) * 0.5);
          final size = hi - lo;
          if (size.x > 0.5 && size.y > 0.5 && size.z > 0.5) faces.addAll(box((lo + hi) * 0.5, size, c));
        }
      }
      for (final z in nozzles) {
        final dn = dnOf(z, size);
        final r = od(dn) / 2;
        final (p, f) = place(z, flangeOd(dn) / 2);
        faces.addAll(cylinder(p, p + f * 12, r + 0.5, galvanised, sides: 16)); // the nozzle
        faces.addAll(cylinder(p + f * 12, p + f * 14, flangeOd(dn) / 2, tone(galvanised, -0.05), sides: 20)); // its flange
      }
      return Mesh(faces);
    },
    ports: (size) => [
      for (final (i, z) in nozzles.indexed)
        () {
          final dn = dnOf(z, size);
          final (p, f) = place(z, flangeOd(dn) / 2);
          return Port('n${i + 1}', PortType.flangeFace, dn, p + f * 14, f);
        }(),
    ],
    first: nozzles.isEmpty ? 'as built' : common,
  );
}

List<Map<String, dynamic>> _specs = [];

void _register(List<Map<String, dynamic>> specs) {
  _specs = specs;
  myParts.clear();
  for (final j in specs) {
    try {
      final def = customPart(j);
      partsById[def.id] = def;
      if (j['hidden'] != true) myParts.add(def);
    } catch (_) {
      // One unreadable spec doesn't stop the rest.
    }
  }
}

/// This phone's copy at once (works offline); [loadMyPartsRemote] then adds the server's (his parts from other
/// devices) and returns true when that changed what's registered.
Future<void> loadMyPartsLocal() async {
  final raw = (await SharedPreferences.getInstance()).getString(_cacheKey);
  if (raw != null) _register((jsonDecode(raw) as List).cast<Map<String, dynamic>>());
}

Future<bool> loadMyPartsRemote() async {
  final remote = (await Api.i.get('/api/models') as List).cast<Map<String, dynamic>>();
  // Merge by id, newest wins: a part made on this phone but not yet on the server isn't dropped.
  final byId = {for (final j in _specs) j['id'] as String: j};
  for (final j in remote) {
    final here = byId[j['id']];
    if (here == null || ((j['at'] as num?) ?? 0) >= ((here['at'] as num?) ?? 0)) byId[j['id'] as String] = j;
  }
  final merged = byId.values.toList()..sort((a, b) => ((b['at'] as num?) ?? 0).compareTo((a['at'] as num?) ?? 0));
  final changed = jsonEncode(merged) != jsonEncode(_specs);
  _register(merged);
  await (await SharedPreferences.getInstance()).setString(_cacheKey, jsonEncode(merged));
  for (final j in merged.where((j) => !remote.any((r) => r['id'] == j['id'] && r['at'] == j['at']))) {
    Api.i.post('/api/models', j).catchError((_) {}); // made offline: send it now
  }
  return changed;
}

/// Keep a new part (or hide one): this phone first, then the server.
Future<void> saveMyPart(Map<String, dynamic> spec) async {
  spec['at'] = DateTime.now().millisecondsSinceEpoch;
  _register([spec, ..._specs.where((j) => j['id'] != spec['id'])]);
  await (await SharedPreferences.getInstance()).setString(_cacheKey, jsonEncode(_specs));
  await Api.i.post('/api/models', spec).catchError((_) {});
}

Map<String, dynamic>? specOf(String id) => _specs.where((j) => j['id'] == id).firstOrNull;

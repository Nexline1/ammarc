// Claude places library parts by their real size and pipe ends: server/catalogue.txt must match the parts.
// After changing a part: flutter test --dart-define=WRITE=1 test/catalogue_test.dart
import 'dart:io';

import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';
import 'package:flutter_test/flutter_test.dart';

String n(double v) => v.round().toString();
String way(V3 f) => f.x.abs() > 0.7 ? (f.x > 0 ? '+x' : '-x') : f.y.abs() > 0.7 ? (f.y > 0 ? 'up' : 'down') : (f.z > 0 ? '+z' : '-z');

void main() {
  test('the sizes Claude reads are the sizes of the parts', () {
    final src = File('../shared/types.ts').readAsStringSync();
    List<String> ids(String name) => RegExp("'([a-z0-9-]+)'").allMatches(RegExp('$name = \\[(.*?)\\] as const', dotAll: true).firstMatch(src)![1]!).map((m) => m[1]!).toList();
    final out = StringBuffer();
    for (final id in {...ids('WORKSHOP_PARTS'), ...ids('SKETCH_PARTS')}) {
      final p = partsById[id];
      if (p == null) continue;
      final s = p.defaultSize;
      final (lo, hi) = p.build(s).bounds;
      // build3D stands it with its lowest point at the height asked for.
      final ends = [for (final e in p.ports(s)) if (e.type == PortType.pipeEnd || e.type == PortType.flangeFace) '${e.size} [${n(e.pos.x)}, ${n(e.pos.y - lo.y)}, ${n(e.pos.z)}] ${way(e.facing)}'];
      out.writeln('$id (${p.en}): x ${n(lo.x)} to ${n(hi.x)}, high ${n(hi.y - lo.y)}, z ${n(lo.z)} to ${n(hi.z)}${ends.isEmpty ? '' : '; pipe ends ${ends.join(', ')}'}');
    }
    final f = File('../server/catalogue.txt');
    if (const bool.hasEnvironment('WRITE')) f.writeAsStringSync(out.toString());
    expect(f.readAsStringSync().replaceAll('\r\n', '\n'), out.toString());
  });
}

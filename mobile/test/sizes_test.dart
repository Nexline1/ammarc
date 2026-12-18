import 'package:flutter_test/flutter_test.dart';
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
import 'package:ammarc/workshop/parts.dart';

void main() {
  test('every part builds at every size it offers', () {
    for (final p in parts) {
      for (final s in p.sizes) {
        expect(p.build(s).faces, isNotEmpty, reason: '${p.id} $s');
        expect(p.ports(s), isA<List<Port>>(), reason: '${p.id} $s');
        expect(p.label(s), isNotEmpty);
      }
    }
  });

  test('a straight pipe takes a length; old saves without one are 2 m', () {
    final pipe = partById('pipe-straight');
    expect(pipeSpec('DN100'), ('DN100', 200.0));
    expect(pipeSpec('DN150@350'), ('DN150', 350.0));
    final ends = pipe.ports('DN80@300');
    expect((ends[1].pos - ends[0].pos).length, closeTo(300, 0.01));
    expect(ends.first.size, 'DN80'); // ports carry the bore only, so joins compare bores
    expect(pipe.label('DN100@250'), 'DN100 (4") · 2.50 m');
  });

  test('a run adds up its pipe and counts its fittings; material and schedule are saved', () {
    final a = Assembly();
    final p1 = a.add('pipe-straight', V3.zero, size: 'DN100@300'), f = a.add('flange-pair', const V3(0, 0, 200));
    expect(a.join(End(f.uid, 'neck'), End(p1.uid, 'b')).ok, isTrue);
    expect(a.run(p1.uid), (300.0, 1));
    f.mat = 'Stainless 316';
    f.sch = 'Sch 40';
    final b = Assembly()..loadJson(a.toJson());
    expect(b.parts[f.uid]!.mat, 'Stainless 316');
    expect(b.parts[f.uid]!.sch, 'Sch 40');
    expect(b.describe(), contains('specified: Stainless 316, Sch 40'));
  });

  test('a DN150 pipe refuses a DN100 flange, and the matching reducer exists', () {
    final a = Assembly();
    final p = a.add('pipe-straight', V3.zero, size: 'DN150@200'), f = a.add('flange-pair', const V3(0, 0, 200), size: 'DN100');
    expect(a.check(End(f.uid, 'neck'), End(p.uid, 'b')).ok, isFalse);
    expect(partById('pipe-reducer').sizes, contains('DN150>DN100'));
  });
}

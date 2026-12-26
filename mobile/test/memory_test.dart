import 'package:ammarc/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the memory belongs to the picture: going back brings back what was true then', () {
    final p = Project(id: 'p', name: 'x', updatedAt: 1, versions: [
      Version(id: 'a', file: 'a', note: 'photo', at: 1),
      Version(id: 'b', file: 'b', note: 'add u pipe', parent: 'a', at: 2, did: 'Add a U-pipe', look: 'photo', design: ['a U-pipe']),
      Version(id: 'c', file: 'c', note: 'remove the bolts', parent: 'b', at: 3, design: ['a U-pipe', 'no bolts'], missed: 'left bolts'),
      Version(id: 'd', file: 'd', note: 'make it 3d', parent: 'b', at: 4),
    ], current: 'c');
    final back = Project.fromJson(p.toJson());
    expect(back.path.map((v) => v.id), ['a', 'b', 'c']); // not d: he went another way
    expect(back.version!.design, ['a U-pipe', 'no bolts']);
    expect(back.version!.missed, 'left bolts');
    back.current = 'b';
    expect(back.path.last.design, ['a U-pipe']);
  });
}

// Editing an earlier message: the chat and the picture go back to how they were just before it.
import 'package:ammarc/models.dart';
import 'package:flutter_test/flutter_test.dart';

Project _chat() => Project(id: 'p', name: 'n', updatedAt: 0, current: 'v3', versions: [
      Version(id: 'v1', file: 'a', note: 'photo', at: 1),
      Version(id: 'v2', file: 'b', note: '', parent: 'v1', at: 2),
      Version(id: 'v3', file: 'c', note: '', parent: 'v2', at: 3),
    ], messages: [
      Message(id: 'photo', role: 'user', text: '', version: 'v1'),
      Message(id: 'ask1', role: 'user', text: 'add a pipe'),
      Message(id: 'did1', role: 'agent', text: 'ok', version: 'v2'),
      Message(id: 'ask2', role: 'user', text: 'make it red'),
      Message(id: 'did2', role: 'agent', text: 'ok', version: 'v3'),
      Message(id: 'ask3', role: 'user', text: 'thanks'),
    ]);

void main() {
  for (final (id, left, picture) in [('ask1', 1, 'v1'), ('ask2', 3, 'v2'), ('ask3', 5, 'v3'), ('nope', 6, 'v3')]) {
    test('back to before $id', () {
      final p = _chat()..rewindTo(id);
      expect((p.messages.length, p.current, p.versions.length), (left, picture, 3)); // no picture is lost
    });
  }

  test('a photo sent later: back to the picture shown before', () {
    final p = _chat();
    p.versions.add(Version(id: 'v4', file: 'd', note: 'photo', at: 4));
    p.messages.add(Message(id: 'photo2', role: 'user', text: '', version: 'v4'));
    p.current = 'v4';
    p.rewindTo('ask3');
    expect(p.current, 'v3');
  });
}

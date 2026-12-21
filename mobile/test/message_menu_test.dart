// On a phone: tap his message for its menu; Ammarc's answer can be copied but never deleted.
import 'package:ammarc/chat.dart';
import 'package:ammarc/models.dart';
import 'package:ammarc/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('copy and delete', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    final his = Message(id: 'a', role: 'user', text: 'add a pipe'), answer = Message(id: 'b', role: 'agent', text: 'Done.');
    AppState.i.lang = 'en';
    AppState.i.project = Project(id: 'p', name: 'n', updatedAt: 0, messages: [his, answer]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [for (final m in [his, answer]) Bubble(m: m, latestImage: false, onSend: ([_]) {})]))));

    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing); // nothing on show deletes an answer
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    expect(copied, 'Done.');
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.text('add a pipe'));
    await tester.pumpAndSettle();
    for (final label in ['Copy', 'Edit', 'Select text', 'Delete']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, 'add a pipe');

    await tester.tap(find.text('add a pipe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect([for (final m in AppState.i.project!.messages) m.id], ['b']);
    AppState.i.project = null; // nothing to save, so the autosave timer ends quietly
    await tester.pump(const Duration(seconds: 1));
  });
}

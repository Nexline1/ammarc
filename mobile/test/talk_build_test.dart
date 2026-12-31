// "Tell me what to build": the pieces arrive one by one, a follow-up sends what is there, Undo takes a request back.
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/talk.dart';
import 'package:ammarc/workshop/workshop_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _box(double x) => {'en': 'Box', 'ar': 'صندوق', 'base': 'box', 'outline': [], 'at': [x, 0, 0], 'w': 40, 'h': 40, 'd': 40, 'lying': 'no', 'top': 'straight', 'colour': 'blue', 'holes': []};
Map<String, dynamic> _model(int boxes) => {'can_make': true, 'reply': 'Done.', 'blocks': [for (var i = 0; i < boxes; i++) _box(i * 100.0)], 'walls': [], 'roof': 'none', 'pipes': [], 'parts': []};

void main() {
  testWidgets('say it: pieces arrive one by one, a follow-up changes them, Undo takes it back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <Map<String, dynamic>>[];
    await tester.pumpWidget(MaterialApp(home: WorkshopView(sketch: (ask) async {
      asked.add(ask);
      return _model(asked.length == 1 ? 2 : 3);
    })));
    await tester.pumpAndSettle();
    final a = (tester.state(find.byType(WorkshopView)) as dynamic).a as Assembly;

    Future<void> say(String words) async {
      await tester.enterText(find.descendant(of: find.byType(TalkBar), matching: find.byType(TextField)), words);
      await tester.tap(find.byTooltip('Build it'));
      await tester.pump();
    }

    await say('two boxes');
    expect(a.parts.length, 1); // the first piece, before the second
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(a.parts.length, 2);

    await say('one more');
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(asked[1]['draft'], isNotNull);
    expect(a.parts.length, 3); // the earlier boxes were changed, not doubled

    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(a.parts.length, 2);
  });
}

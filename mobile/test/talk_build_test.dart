// "Tell me what to build": the pieces arrive one by one, a follow-up sends what is there, Undo takes a request back.
import 'dart:async';
import 'dart:convert';

import 'package:ammarc/api.dart';
import 'package:ammarc/workshop/assembly.dart';
import 'package:ammarc/workshop/iso.dart';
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
    var drop = <String>[], fail = false;
    await tester.pumpWidget(MaterialApp(home: WorkshopView(sketch: (ask, _) async {
      asked.add(ask);
      if (fail) throw ApiError('too busy');
      return {..._model(asked.length == 1 ? 2 : 3), 'drop': drop};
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

    // He moves a piece himself, then asks for something on top: Claude is told what stands there and where.
    final mine = a.parts.values.first;
    mine.pos = mine.pos + const V3(0, 0, 300);
    drop = [mine.uid];
    await say('a tank on top, and take that box away');
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(asked[2]['draft'], isNull);
    expect((asked[2]['table'] as List).length, 3);
    expect(((asked[2]['table'] as List).first as Map)['hi'][1], closeTo(40, 0.1));
    expect(a.parts.containsKey(mine.uid) && a.parts[mine.uid]!.pos.z > 200, isFalse);
    expect(a.parts.length, 2 + 3);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(a.parts.length, 3);

    // A failure says what it was, and his words stay in the box.
    fail = true;
    await say('a crane');
    await tester.pumpAndSettle();
    expect(find.textContaining('too busy'), findsOneWidget);
    expect(find.text('a crane'), findsOneWidget);
  });

  testWidgets('Arabic on a phone: nothing sent empty, a piece goes away when asked, and leaving midway is safe', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answers = <Completer<Map<String, dynamic>>>[];
    await tester.pumpWidget(MaterialApp(home: WorkshopView(arabic: true, sketch: (ask, _) => (answers..add(Completer())).last.future)));
    await tester.pumpAndSettle();
    final a = (tester.state(find.byType(WorkshopView)) as dynamic).a as Assembly;
    final box = find.descendant(of: find.byType(TalkBar), matching: find.byType(TextField));
    await tester.tap(find.byTooltip('ابنها'));
    await tester.pump();
    expect(answers, isEmpty); // nothing said, nothing paid

    a.add('gate-valve', V3.zero);
    final tank = a.add('steel-tank', const V3(200, 0, 0)).uid;
    await tester.enterText(box, 'شيل الخزان');
    await tester.tap(find.byTooltip('ابنها'));
    await tester.pump();
    expect(find.byTooltip('ابنها'), findsNothing); // busy: no second, paid request
    answers.last.complete({..._model(0), 'drop': [tank]});
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(a.parts.values.single.partId, 'gate-valve');

    await tester.enterText(box, 'كرين');
    await tester.tap(find.byTooltip('ابنها'));
    await tester.pump();
    answers.last.completeError(ApiError('a long reason from the server ' * 8));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull); // the message fits
    expect(find.textContaining('خطوات أصغر'), findsOneWidget);

    await tester.tap(find.byTooltip('ابنها'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    answers.last.complete(_model(2));
    await tester.pump(const Duration(seconds: 7));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pieces show while Claude is still writing; a failure puts the table back; his own hand wins', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late void Function(String) show;
    late Completer<Map<String, dynamic>> answer;
    await tester.pumpWidget(MaterialApp(home: WorkshopView(sketch: (ask, s) { show = s; return (answer = Completer()).future; })));
    await tester.pumpAndSettle();
    final a = (tester.state(find.byType(WorkshopView)) as dynamic).a as Assembly;
    Future<void> say(String words) async {
      await tester.enterText(find.descendant(of: find.byType(TalkBar), matching: find.byType(TextField)), words);
      await tester.tap(find.byTooltip('Build it'));
      await tester.pump();
    }

    await say('three boxes');
    show(jsonEncode({..._model(0), 'reply': 'Three boxes.'}));
    await tester.pump();
    expect(find.text('Three boxes.'), findsOneWidget); // he knows at once what is coming
    show(jsonEncode(_model(1)));
    await tester.pump();
    expect(a.parts.length, 1);
    expect(find.byTooltip('Build it'), findsNothing); // still busy once the start card is gone: no second, paid request
    show(jsonEncode(_model(2)));
    await tester.pump();
    expect(a.parts.length, 2);
    answer.complete(_model(3));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(a.parts.length, 3);

    await say('two more');
    show(jsonEncode(_model(4)));
    await tester.pump();
    expect(a.parts.length, 4);
    answer.completeError(ApiError('cut off'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(a.parts.length, 3);

    await say('two more'); // still a follow-up after the failure
    show(jsonEncode(_model(4)));
    await tester.pump();
    a.parts.values.first.pos = const V3(0, 0, 500);
    show(jsonEncode(_model(5)));
    answer.complete(_model(5));
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    expect(a.parts.length, 4);
    expect(a.parts.values.first.pos.z, 500);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(a.parts.length, 3); // one Undo per request, however many pieces
  });

  test('only what is new arrives step by step', () {
    final old = _model(3), now = {..._model(3), 'blocks': [..._model(3)['blocks'] as List, _box(900), _box(1000)]};
    expect(stepsOf(now, old), 2);
    expect((firstOf(now, 1, old)['blocks'] as List).length, 4);
  });
}

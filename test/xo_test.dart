// المرحلة ٧.٢: إكس أو. القوانين الملزمة بـ GameRulesTest.kt، وهون العرض واللمس.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/chat/xo_card.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/xo_game.dart';

const _peer = '11111111-1111-4111-8111-111111111111';

void main() {
  RasilConnection.autoStart = false;

  test('الحالة: دور، ربح، تعادل، نتيجة', () {
    XoGame g(bool first, List<int> m) => XoGame(iAmFirst: first, moves: m, wins: 2, losses: 1);
    expect(g(true, []).myTurn, isTrue);
    expect(g(false, []).myTurn, isFalse);
    final w = g(true, [0, 3, 1, 4, 2]);
    expect(w.winLine, [0, 1, 2]);
    expect(w.won, isTrue);
    expect([w.myScore, w.theirScore], [3, 1]);
    expect(g(false, [0, 3, 1, 4, 2]).won, isFalse);
    final d = g(true, [0, 1, 2, 4, 3, 5, 7, 6, 8]);
    expect(d.over, isTrue);
    expect(d.won, isNull);
    expect(XoGame.parse('كلام'), isNull);
    expect(XoGame.parse('{"g":"غير"}'), isNull);
  });

  testWidgets('محادثة: دعوة، لعب، شريط «دورك»، وجولة جديدة', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final now = DateTime.now().millisecondsSinceEpoch;
    final moves = <int>[4];
    var extra = 0;
    var games = 1;
    final played = <int>[];
    Map<String, Object?> game(int n) => {
          'id': 'g$n', 'peer': _peer, 'dir': n.isOdd ? 0 : 1, 'body': '🎮 لعبة إكس أو', 'ts': now, 'status': 1, //
          'pos': n.toDouble(),
          'game': jsonEncode({'g': 'xo', 'f': n.isEven, 'm': n == games && n == 1 ? moves : <int>[], 'a': 0, 'b': 0}),
        };
    final messenger = tester.binding.defaultBinaryMessenger;
    const ch = MethodChannel('app.rasil/chat');
    messenger.setMockMethodCallHandler(ch, (c) async {
      final a = c.arguments as Map<Object?, Object?>?;
      switch (c.method) {
        case 'messages':
          return [
            for (var i = 1; i <= games; i++) game(i),
            for (var i = 0; i < extra; i++)
              {'id': 't$i', 'peer': _peer, 'dir': 0, 'body': 'رسالة $i', 'ts': now, 'status': 1, 'pos': 10.0 + i},
          ].where((m) => a?['ids'] == null || (a!['ids'] as List).contains(m['id'])).toList();
        case 'contact':
          return {'peer': _peer, 'phone': '+963944000000', 'name': 'ليلى', 'unread': 0, 'verified': true, 'state': 1};
        case 'gamePlay':
          played.add(a!['cell'] as int);
          moves.add(a['cell'] as int);
          return true;
        case 'gameStart':
          games++;
          return 'g$games';
        case 'markRead':
          return 0;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
    Future<void> show() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _peer, title: 'ليلى')));
      await tester.pumpAndSettle();
    }

    await show();
    expect(find.text('دورك'), findsOneWidget);
    await tester.tap(find.byKey(const Key('xo-4'))); // مليانة
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    await tester.tap(find.byKey(const Key('xo-0')));
    await tester.pumpAndSettle();
    expect(played, [0]);
    expect(find.text('دور ليلى'), findsOneWidget);
    await tester.tap(find.byKey(const Key('xo-8'))); // مش دوري
    await tester.pumpAndSettle();
    expect(played, [0]);

    // قائمة الرسالة: بلا نسخ وبلا تعديل
    await tester.longPress(find.text('دور ليلى'));
    await tester.pumpAndSettle();
    expect(find.text('حذف'), findsOneWidget);
    expect(find.text('نسخ'), findsNothing);
    expect(find.text('تعديل'), findsNothing);
    await tester.tapAt(const Offset(20, 200));
    await tester.pumpAndSettle();

    // لعبت هي، والبطاقة طلعت لفوق: الشريط بيفتحها كبيرة
    moves.add(8);
    extra = 12;
    await show();
    await tester.tap(find.byType(XoTurnBar));
    await tester.pumpAndSettle();
    expect(find.byType(XoSheet), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(XoSheet), matching: find.byKey(const Key('xo-1'))));
    await tester.pumpAndSettle();
    expect(played, [0, 1]);
    Navigator.of(tester.element(find.byType(XoSheet))).pop();
    await tester.pumpAndSettle();

    // خلصت: «جولة جديدة»
    extra = 0;
    moves
      ..clear()
      ..addAll([4, 0, 8, 1, 5, 2]);
    await show();
    expect(find.text('فزت بهذه الجولة!'), findsOneWidget);
    expect(find.text('أنت 1 : 0'), findsOneWidget);
    await tester.tap(find.text('جولة جديدة'));
    await tester.pumpAndSettle();
    expect(games, 2);
    expect(tester.takeException(), isNull);
  });
}

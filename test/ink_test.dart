// المرحلة ٧: الحبر السري. (ما منستعمل pumpAndSettle: الغبار بيضل يتحرّك)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/chat/ink_text.dart';
import 'package:rasil/services/connection.dart';

const _peer = '11111111-1111-4111-8111-111111111111';

Future<void> _wait(WidgetTester t, [int ms = 1200]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  RasilConnection.autoStart = false;

  test('مدة الكشف بتكفي للقراءة وإلها حد', () {
    expect(InkText.openFor('مرحبا').inSeconds, 5);
    expect(InkText.openFor('ا' * 280).inSeconds, 25);
    expect(InkText.openFor('ا' * 4000).inSeconds, 40);
  });

  testWidgets('إرسال: من قائمة الإرفاق، لرسالة وحدة بس', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final now = DateTime.now().millisecondsSinceEpoch;
    final sent = <Map<Object?, Object?>>[];
    final msgs = <Map<String, Object?>>[
      {'id': 'a', 'peer': _peer, 'dir': 0, 'body': 'سر من ليلى', 'ts': now, 'status': 1, 'ink': true, 'pos': 1.0},
    ];
    final messenger = tester.binding.defaultBinaryMessenger;
    const ch = MethodChannel('app.rasil/chat');
    messenger.setMockMethodCallHandler(ch, (c) async {
      switch (c.method) {
        case 'messages':
          return msgs;
        case 'contact':
          return {'peer': _peer, 'phone': '+963944000000', 'name': 'ليلى', 'unread': 0, 'verified': true};
        case 'queueText':
          final a = c.arguments as Map<Object?, Object?>;
          sent.add(a);
          return {'id': 'b${sent.length}', 'peer': _peer, 'dir': 1, 'body': a['text'], 'ts': now, 'status': 0};
        case 'markRead':
          return 0;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _peer, title: 'ليلى')));
    await _wait(tester);
    expect(find.byType(InkText), findsOneWidget);
    // قارئ الشاشة ما بيقرا السر قبل ما ينكشف
    expect(find.bySemanticsLabel(RegExp('سر من ليلى')), findsNothing);

    // الواصلة: ما فيها «نسخ»
    await tester.longPress(find.byType(InkText));
    await _wait(tester);
    expect(find.text('رد'), findsOneWidget);
    expect(find.text('نسخ'), findsNothing);
    await tester.tap(find.text('رد'));
    await _wait(tester);
    expect(find.text('✨ رسالة بالحبر السري'), findsOneWidget); // الاقتباس مغطّى

    await tester.tap(find.byTooltip('إرفاق'));
    await _wait(tester);
    await tester.tap(find.text('رسالة بالحبر السري'));
    await _wait(tester);
    expect(find.byKey(const Key('ink-bar')), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'الهدية جاهزة');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await _wait(tester);
    expect(sent.single['ink'], true);
    expect(find.byKey(const Key('ink-bar')), findsNothing);

    await tester.enterText(find.byType(TextField), 'عادية');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await _wait(tester);
    expect(sent.last.containsKey('ink'), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('سحب وضغط وخروج من التطبيق: بلا أخطاء رسم', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: SizedBox(
          width: 220,
          child: InkText('نص طويل شوي لحتى ينزل على أكتر من سطر واحد هون',
              style: TextStyle(fontSize: 18, color: Colors.black), dust: [Colors.amber]),
        ),
      ),
    ));
    await _wait(tester, 300);
    await tester.drag(find.byType(InkText), const Offset(80, 0));
    await _wait(tester, 3000);
    await tester.tap(find.byType(InkText));
    await _wait(tester, 1000);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _wait(tester, 300);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _wait(tester, 300);
    expect(tester.takeException(), isNull);
  });
}

// الدفعة ٥: اللاسلكي والمحادثات المخفية. قنوات Kotlin وهمية هون.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/more/hidden_chats_screen.dart';
import 'package:rasil/services/chat_store.dart';

const _chat = MethodChannel('app.rasil/chat');
const _device = MethodChannel('app.rasil/device');

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _mock(WidgetTester tester, MethodChannel ch, Future<Object?>? Function(MethodCall call) h) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, h);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
}

void main() {
  test('وصف اللاسلكي والإخفاء من الخزنة', () {
    final m = ChatMsg.from({
      'id': 'v',
      'dir': 0,
      'body': '',
      'ts': 0,
      'status': 1,
      'mkind': 'voice',
      'mid': 'x',
      'msize': 10,
      'mstate': 2,
      'mwalkie': true,
    });
    expect(m.media!.walkie, isTrue);
    expect(Contact.from({'peer': 'p', 'hidden': true}).hidden, isTrue);
    expect(Contact.from({'peer': 'p'}).hidden, isFalse);
  });

  testWidgets('وضع اللاسلكي: زر كبير بدل شريط الكتابة', (tester) async {
    _phone(tester);
    const peer = '66666666-6666-4666-8666-666666666666';
    _mock(tester, _chat, (c) async => switch (c.method) {
          'messages' => <Object?>[],
          'contact' => {'peer': peer, 'phone': '+963944000006', 'name': 'باسل', 'state': 1},
          'markRead' => 0,
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'باسل')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('المزيد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('وضع اللاسلكي'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('walkie-button')), findsOneWidget);
    expect(find.text('اضغط مطولاً وتكلّم'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    // التنبيه (SnackBar) بيغطّي أسفل الشاشة: منستنّاه يختفي
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العودة إلى الكتابة'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('المحادثات المخفية: قفل الجهاز أولاً، وبعدها القائمة المخفية بس', (tester) async {
    _phone(tester);
    final chatCalls = <MethodCall>[];
    var authAsked = 0;
    _mock(tester, _device, (c) async {
      if (c.method == 'deviceAuth') {
        authAsked++;
        return true;
      }
      return null;
    });
    _mock(tester, _chat, (c) async {
      chatCalls.add(c);
      if (c.method == 'chats') {
        final hidden = (c.arguments as Map?)?['hidden'] == true;
        return hidden
            ? [
                {'peer': 'h1', 'name': 'سرّي', 'unread': 0, 'state': 1, 'last': 'مرحبا', 'ts': 1, 'dir': 0, 'hidden': true},
              ]
            : <Object?>[];
      }
      return null;
    });
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(onPressed: () => openHiddenChats(context), child: const Text('افتح')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(authAsked, 1);
    expect(find.text('المحادثات المخفية'), findsOneWidget);
    expect(find.text('سرّي'), findsOneWidget);
    expect(chatCalls.where((c) => c.method == 'chats').first.arguments, {'hidden': true});
  });
}

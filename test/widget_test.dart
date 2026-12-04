import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/data/session.dart';
import 'package:rasil/main.dart';
import 'package:rasil/screens/auth/verify_screen.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/register_api.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  // ما في سيرفر بالفحص: منطفّي الاتصال الدايم
  RasilConnection.autoStart = false;

  testWidgets('شاشات التسجيل بدون زر تخطي', (tester) async {
    _phone(tester);
    AppSession.verifiedPhone = '';
    AppSession.name = '';
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    expect(find.text('تخطي'), findsNothing);
    await tester.tap(find.text('ابدأ تجربة التواصل'));
    await tester.pumpAndSettle();
    expect(find.text('أهلاً بك'), findsOneWidget);
    expect(find.text('تخطي'), findsNothing);
    // رقم قصير: ما بيحكي مع السيرفر
    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('متابعة'));
    await tester.pump();
    expect(find.text('أدخل رقم هاتفك'), findsOneWidget);
  });

  testWidgets('شاشة التحقق فيها زر فتح تيليغرام', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: const VerifyScreen(
          start: RegisterStart(
            sessionId: 'test-session-000000',
            botUrl: 'https://t.me/RasilVerifyBot',
            phone: '+963933123456',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('أدخل رمز التحقق'), findsOneWidget);
    expect(find.text('فتح تيليغرام'), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('مسجّل: قائمة فاضية، مراسلة جديدة، والتنقل', (tester) async {
    _phone(tester);
    AppSession.verifiedPhone = '+963933123456';
    AppSession.name = 'سامر';
    AppSession.accountId = '00000000-0000-4000-8000-000000000000';
    addTearDown(() {
      AppSession.accountId = '';
      AppSession.verifiedPhone = '';
      AppSession.name = '';
    });
    // خزنة وهمية فاضية
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async => call.method == 'chats' ? <Object?>[] : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await tester.pumpWidget(const RasilApp());
    await tester.pumpAndSettle();
    expect(find.text('لا توجد محادثات بعد.'), findsOneWidget);
    await tester.tap(find.text('مراسلة جديدة'));
    await tester.pumpAndSettle();
    expect(find.text('راسل برقم الهاتف'), findsOneWidget);
    // رقم قصير: ما بيحكي مع السيرفر
    await tester.enterText(find.byType(TextField).first, '12');
    await tester.tap(find.text('ابدأ المحادثة'));
    await tester.pump();
    expect(find.text('أدخل رقم هاتف صحيحاً.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('المكالمات').last);
    await tester.pumpAndSettle();
    expect(find.text('الفائتة'), findsOneWidget);
    await tester.tap(find.text('إرسال جديد'));
    await tester.pumpAndSettle();
    expect(find.text('مراسلة جديدة'), findsOneWidget);
  });

  testWidgets('المحادثة الحقيقية: عرض الرسائل والإرسال', (tester) async {
    _phone(tester);
    const peer = '11111111-1111-4111-8111-111111111111';
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgs = <Map<String, Object?>>[
      {'id': 'a', 'peer': peer, 'dir': 0, 'body': 'أهلاً', 'ts': now, 'status': 1},
    ];
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'messages':
            return msgs;
          case 'contact':
            return {'peer': peer, 'phone': '+963944000000', 'name': 'ليلى', 'unread': 0, 'verified': true};
          case 'queueText':
            final args = call.arguments as Map;
            final m = {'id': 'b', 'peer': peer, 'dir': 1, 'body': args['text'], 'ts': now, 'status': 0};
            msgs.add(m);
            return m;
          case 'markRead':
            return 0;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'ليلى')));
    await tester.pumpAndSettle();
    expect(find.text('أهلاً'), findsOneWidget);
    expect(find.text('ليلى'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'مرحبا');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('مرحبا'), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    expect(calls, contains('queueText'));
  });

  testWidgets('الدفعة ١: محذوفة، معدّلة، رد، وقائمة الأوامر', (tester) async {
    _phone(tester);
    const peer = '22222222-2222-4222-8222-222222222222';
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgs = <Map<String, Object?>>[
      {'id': '33333333-3333-4333-8333-333333333333', 'peer': peer, 'dir': 0, 'body': 'السؤال', 'ts': now, 'status': 1},
      {'id': 'b', 'peer': peer, 'dir': 0, 'body': '', 'ts': now, 'status': 1, 'deleted': true},
      {
        'id': 'c', 'peer': peer, 'dir': 1, 'body': 'الجواب', 'ts': now, 'status': 3, 'edited': true,
        'reply_to': '33333333-3333-4333-8333-333333333333', 'reply_found': true, 'reply_body': 'السؤال',
        'reply_mine': false, 'reply_deleted': false,
      },
    ];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async => switch (call.method) {
        'messages' => msgs,
        'contact' => {'peer': peer, 'phone': '+963944000001', 'name': 'رامي', 'unread': 0, 'verified': true, 'state': 1},
        'markRead' => 0,
        _ => null,
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'رامي')));
    await tester.pumpAndSettle();
    expect(find.text('تم حذف هذه الرسالة'), findsOneWidget);
    expect(find.text('معدّلة'), findsOneWidget);
    expect(find.text('السؤال'), findsNWidgets(2)); // الرسالة نفسها + اقتباس الرد
    await tester.longPress(find.text('الجواب'));
    await tester.pumpAndSettle();
    expect(find.text('رد'), findsOneWidget);
    expect(find.text('نسخ'), findsOneWidget);
    expect(find.text('تعديل'), findsOneWidget);
    await tester.tap(find.text('تعديل'));
    await tester.pumpAndSettle();
    expect(find.text('تعديل الرسالة'), findsOneWidget);
  });

  testWidgets('الدفعة ١: طلب مراسلة بيبيّن قبول/تجاهل/حظر بدل الكتابة', (tester) async {
    _phone(tester);
    const peer = '44444444-4444-4444-8444-444444444444';
    final now = DateTime.now().millisecondsSinceEpoch;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async => switch (call.method) {
        'messages' => [
            {'id': 'a', 'peer': peer, 'dir': 0, 'body': 'مرحبا', 'ts': now, 'status': 0},
          ],
        'contact' => {'peer': peer, 'phone': '+963944000002', 'name': 'غريب', 'unread': 1, 'verified': false, 'state': 0},
        'markRead' => 0,
        _ => null,
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer)));
    await tester.pumpAndSettle();
    expect(find.text('قبول'), findsOneWidget);
    expect(find.text('تجاهل'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('الدفعة ٢: فقاعات الصورة والفيديو والصوت', (tester) async {
    _phone(tester);
    const peer = '55555555-5555-4555-8555-555555555555';
    final now = DateTime.now().millisecondsSinceEpoch;
    Map<String, Object?> media(String id, int dir, String kind, int state, String cap) => {
          'id': id, 'peer': peer, 'dir': dir, 'body': cap, 'ts': now, 'status': 2,
          'mkind': kind, 'mid': '66666666-6666-4666-8666-66666666666$id', 'msize': 300000,
          'mw': 800, 'mh': 600, 'mdur': 65000, 'mstate': state,
        };
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async => switch (call.method) {
        'messages' => [
            media('1', 0, 'video', 0, 'شوف هالفيديو'),
            media('2', 1, 'voice', 2, ''),
          ],
        'contact' => {'peer': peer, 'phone': '+963944000003', 'name': 'هدى', 'unread': 0, 'verified': true, 'state': 1},
        'markRead' => 0,
        _ => null,
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'هدى')));
    await tester.pumpAndSettle();
    expect(find.text('شوف هالفيديو'), findsOneWidget);
    expect(find.byIcon(Icons.download_rounded), findsOneWidget); // الفيديو بكبسة
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget); // الصوت جاهز
    expect(find.text('1:05'), findsNWidgets(1));
  });
}

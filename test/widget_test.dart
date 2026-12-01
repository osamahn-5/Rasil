import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/data/session.dart';
import 'package:rasil/main.dart';
import 'package:rasil/screens/auth/verify_screen.dart';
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

  testWidgets('مسجّل: فتح محادثة وإرسال رسالة، والتنقل', (tester) async {
    _phone(tester);
    AppSession.verifiedPhone = '+963933123456';
    AppSession.name = 'سامر';
    AppSession.accountId = '00000000-0000-4000-8000-000000000000';
    addTearDown(() {
      AppSession.accountId = '';
      AppSession.verifiedPhone = '';
      AppSession.name = '';
    });
    await tester.pumpWidget(const RasilApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('أبو خالد').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'مرحبا');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    expect(find.text('مرحبا'), findsOneWidget);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المكالمات').last);
    await tester.pumpAndSettle();
    expect(find.text('الفائتة'), findsOneWidget);
    await tester.tap(find.text('إرسال جديد'));
    await tester.pumpAndSettle();
    expect(find.text('مراسلة جديدة'), findsOneWidget);
  });
}

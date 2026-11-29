import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/main.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('التسجيل كامل لحد الدردشات', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    await tester.tap(find.text('ابدأ تجربة التواصل'));
    await tester.pumpAndSettle();
    expect(find.text('أهلاً بك'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '933123456');
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل رمز التحقق'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(find.text('أنشئ ملفك الشخصي'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'سامر');
    await tester.tap(find.text('ابدأ'));
    await tester.pumpAndSettle();
    expect(find.text('أبو خالد'), findsWidgets);
  });

  testWidgets('تخطي، فتح محادثة وإرسال رسالة، والتنقل', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    await tester.tap(find.text('تخطي'));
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

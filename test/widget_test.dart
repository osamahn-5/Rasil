import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/main.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('splash goes to register', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    expect(find.text('ابدأ تجربة التواصل'), findsOneWidget);
    await tester.tap(find.text('ابدأ تجربة التواصل'));
    await tester.pumpAndSettle();
    expect(find.text('أهلاً بك'), findsOneWidget);
  });

  testWidgets('full flow reaches chats and sends a message', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.tap(find.text('ابدأ تجربة التواصل'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '933123456');
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل رمز التحقق'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(find.text('ملفك الشخصي'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'سامر');
    await tester.tap(find.text('ابدأ'));
    await tester.pumpAndSettle();
    expect(find.text('أبو خالد'), findsWidgets);
    await tester.tap(find.text('أبو خالد').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'مرحبا');
    await tester.pump();
    await tester.tap(find.byType(Image).last);
    await tester.pump();
    expect(find.text('مرحبا'), findsOneWidget);
  });
}

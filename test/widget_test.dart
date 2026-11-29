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
  testWidgets('skip goes to chats, opens a chat and sends', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    expect(find.text('تخطي'), findsOneWidget);
    await tester.tap(find.text('تخطي'));
    await tester.pumpAndSettle();
    // أول محادثة بالقائمة
    await tester.tapAt(const Offset(200, 294));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'مرحبا');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(find.text('مرحبا'), findsOneWidget);
  });

  testWidgets('registration flow reaches chats', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    await tester.tapAt(const Offset(198, 719));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '933123456');
    await tester.tapAt(const Offset(198, 719));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'سامر');
    await tester.tapAt(const Offset(195, 728));
    await tester.pumpAndSettle();
    expect(find.text('تخطي'), findsNothing);
  });
}

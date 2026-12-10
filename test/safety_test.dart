// رمز الأمان: العرض، «تم التحقق»، وحالة «تغيّر الرمز» (الإرسال موقوف لحتى التأكيد).
// قناة Kotlin وهمية هون (الحساب الحقيقي مفحوص بـ SafetyTest.kt).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/more/contact_info_screen.dart';
import 'package:rasil/screens/more/safety_number_screen.dart';
import 'package:rasil/services/chat_store.dart';
import 'package:rasil/services/connection.dart';

const _chat = MethodChannel('app.rasil/chat');
const _peer = '88888888-8888-4888-8888-888888888888';
const _digits = '123451234512345123451234512345123451234512345123451234512345';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _mock(WidgetTester tester, Future<Object?>? Function(MethodCall call) h) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_chat, h);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_chat, null));
}

void main() {
  RasilConnection.autoStart = false;

  test('SafetyInfo بيقسم الرمز لـ ١٢ مجموعة × ٥', () {
    final i = SafetyInfo('${'0' * 55}98765', SafetyState.none);
    expect(i.groups.length, 12);
    expect(i.groups.last, '98765');
    expect(safetyFrom(2), SafetyState.changed);
    expect(safetyFrom(null), SafetyState.none);
  });

  testWidgets('الرمز بيبيّن، و«تم التحقق» بتنحفظ', (tester) async {
    _phone(tester);
    var safety = 0;
    final calls = <MethodCall>[];
    _mock(tester, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'safetyNumber':
          return {'digits': _digits, 'safety': safety};
        case 'setSafety':
          safety = (call.arguments as Map)['verified'] == true ? 1 : 0;
          return true;
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: SafetyNumberScreen(peer: _peer, title: 'سامر')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sg-0')), findsOneWidget);
    expect(find.byKey(const Key('sg-11')), findsOneWidget);
    expect(find.text('12345'), findsNWidgets(12));

    await tester.tap(find.text('وضع علامة «تم التحقق»'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'setSafety').single.arguments, {'peer': _peer, 'verified': true});
    expect(find.text('تم التحقق'), findsOneWidget);
    expect(find.text('إلغاء التحقق'), findsOneWidget);
  });

  testWidgets('بلا مفتاح بعد: رسالة واضحة بدل الأرقام', (tester) async {
    _phone(tester);
    _mock(tester, (call) async => null);
    await tester.pumpWidget(const MaterialApp(home: SafetyNumberScreen(peer: _peer, title: 'سامر')));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يتوفر رمز أمان بعد'), findsOneWidget);
    expect(find.byKey(const Key('sg-0')), findsNothing);
  });

  testWidgets('الرمز تغيّر بعد التحقق: تحذير، والمتابعة بلا تحقق بدها تأكيد', (tester) async {
    _phone(tester);
    var safety = 2;
    final sets = <Object?>[];
    _mock(tester, (call) async {
      switch (call.method) {
        case 'safetyNumber':
          return {'digits': _digits, 'safety': safety};
        case 'setSafety':
          sets.add(call.arguments);
          safety = (call.arguments as Map)['verified'] == true ? 1 : 0;
          return true;
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: SafetyNumberScreen(peer: _peer, title: 'سامر')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('safety-changed')), findsOneWidget);

    // إلغاء بالحوار: ما بيتغيّر شي
    await tester.tap(find.text('متابعة دون تحقق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(sets, isEmpty);

    // تأكيد الرمز الجديد
    await tester.tap(find.text('تطابق الرمز الجديد، تأكيد'));
    await tester.pumpAndSettle();
    expect(sets, [
      {'peer': _peer, 'verified': true},
    ]);
    expect(find.byKey(const Key('safety-changed')), findsNothing);
  });

  testWidgets('معلومات الشخص: سطر رمز الأمان، والمكالمة ممنوعة إذا الرمز تغيّر', (tester) async {
    _phone(tester);
    _mock(tester, (call) async {
      switch (call.method) {
        case 'contact':
          return {
            'peer': _peer, 'phone': '+963944000088', 'name': 'سامر', 'unread': 0,
            'verified': true, 'state': 1, 'muted': false, 'safety': 2,
          };
        case 'mediaCount':
          return 0;
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: ContactInfoScreen(peer: _peer, title: 'سامر')));
    await tester.pumpAndSettle();
    expect(find.text('رمز الأمان'), findsOneWidget);
    expect(find.text('تغيّر الرمز، راجعه'), findsOneWidget);

    await tester.tap(find.text('صوتية'));
    await tester.pump();
    expect(find.text('تغيّر رمز الأمان. راجعه وأكّده أولاً'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}

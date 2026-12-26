// الدفعة ٨: النسخة الاحتياطية. قنوات Kotlin وهمية هون (التشفير مفحوص بـ BackupFileTest.kt).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/more/backup_screen.dart';
import 'package:rasil/services/chat_store.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/theme/rasil_widgets.dart';

const _backup = MethodChannel('app.rasil/backup');
final _code = 'ab12' * 16;

List<MethodCall> _mock(WidgetTester tester, Future<Object?>? Function(MethodCall call) h) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final calls = <MethodCall>[];
  final m = tester.binding.defaultBinaryMessenger;
  m.setMockMethodCallHandler(_backup, (c) {
    calls.add(c);
    return h(c);
  });
  addTearDown(() => m.setMockMethodCallHandler(_backup, null));
  return calls;
}

void main() {
  RasilConnection.autoStart = false;

  test('وسائط مش موجودة بالنسخة: حالة لحالها', () {
    final m = MediaInfo.from({'mkind': 'image', 'mid': 'x', 'mstate': -2});
    expect(m.state, MediaState.gone);
  });

  testWidgets('أول نسخة: لازم يحفظ الرمز ويأكّد قبل ما ينكتب الملف', (tester) async {
    var ready = false;
    final calls = _mock(tester, (c) async => switch (c.method) {
          'info' => {'ready': ready, 'last': 0, 'media': 5 * 1024 * 1024},
          'code' => _code,
          'confirmCode' => ready = true,
          'create' => {'messages': 12, 'files': 1},
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: BackupScreen()));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نسخة بعد'), findsOneWidget);
    expect(find.text('نحو 5 ميغابايت'), findsOneWidget);

    await tester.tap(find.byType(RasilSwitch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء نسخة احتياطية'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('code-15')), findsOneWidget);
    // بلا تأكيد: الزر ما بيعمل شي
    await tester.ensureVisible(find.text('متابعة'));
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'confirmCode'), isFalse);

    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    expect(calls.singleWhere((c) => c.method == 'create').arguments, {'media': false});
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
  });

  testWidgets('إلغاء اختيار المكان: ما في رسالة نجاح', (tester) async {
    _mock(tester, (c) async => c.method == 'info' ? {'ready': true, 'last': 0, 'media': 0} : null);
    await tester.pumpWidget(const MaterialApp(home: BackupScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء نسخة احتياطية'));
    await tester.pumpAndSettle();
    expect(find.textContaining('حُفظت'), findsNothing);
    expect(find.text('إنشاء نسخة احتياطية'), findsOneWidget);
  });

  testWidgets('الاستعادة: ملف، رمز ناقص، رمز غلط، وبعدها نجاح', (tester) async {
    var wrong = true;
    final calls = _mock(tester, (c) async {
      switch (c.method) {
        case 'pick':
          return {'size': 100};
        case 'restore':
          if (wrong) throw PlatformException(code: 'backup', message: 'wrong_code');
          return {'messages': 42, 'chats': 3, 'files': 0};
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: RestoreScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('١. اختر ملف النسخة'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'AB12 AB12');
    await tester.pumpAndSettle();
    expect(find.text('8 من 64'), findsOneWidget);
    await tester.tap(find.text('استعادة'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'restore'), isFalse);
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), ('AB12 ' * 16).trim());
    await tester.pumpAndSettle();
    await tester.tap(find.text('استعادة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يفتح هذه النسخة'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget); // بيقدر يجرّب مرة تانية
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();

    wrong = false;
    await tester.tap(find.text('استعادة'));
    await tester.pumpAndSettle();
    expect(find.text('تمت الاستعادة'), findsOneWidget);
    expect(find.text('عدد الرسائل المستعادة: 42'), findsOneWidget);
    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets('ملف مش إلنا: رسالة واضحة وما بيطلب رمز', (tester) async {
    _mock(tester, (c) async {
      if (c.method == 'pick') throw PlatformException(code: 'backup', message: 'not_backup');
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: RestoreScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('١. اختر ملف النسخة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ليس نسخة احتياطية'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 12));
  });
}

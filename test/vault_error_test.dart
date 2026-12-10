import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/data/session.dart';
import 'package:rasil/main.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/device.dart';

/// القراءة من الخزنة (القناة) بتحتاج وقت حقيقي، بعدين منرسم.
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  RasilConnection.autoStart = false;

  const vault = MethodChannel('app.rasil/vault');
  const device = MethodChannel('app.rasil/device');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(vault, null);
    messenger.setMockMethodCallHandler(device, null);
    AppSession.loadFailed = false;
    AppSession.accountId = '';
    AppSession.name = '';
    AppSession.verifiedPhone = '';
  });

  testWidgets('فشل فتح الخزنة: شاشة «أعد المحاولة» بدل التسجيل', timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var fail = true;
    messenger.setMockMethodCallHandler(vault, (call) async {
      if (call.method != 'state') return null;
      if (fail) throw PlatformException(code: 'vault', message: 'KeyStoreException');
      return <String, dynamic>{'registered': false, 'account_id': null, 'phone': null, 'name': null, 'ticket': null};
    });

    await tester.runAsync(AppSession.load);
    expect(AppSession.loadFailed, isTrue);
    expect(AppSession.isRegistered, isFalse);

    await tester.pumpWidget(const RasilApp());
    await tester.pump();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('ابدأ تجربة التواصل'), findsNothing);

    // لسا فاشلة: منضل بنفس الشاشة مع رسالة
    await tester.tap(find.text('إعادة المحاولة'));
    await _settleIo(tester);
    expect(find.text('تعذّر فتح البيانات المحفوظة. أعد المحاولة.'), findsOneWidget);
    expect(find.text('ابدأ تجربة التواصل'), findsNothing);

    // انفتحت: مو مسجّل، فبتطلع شاشة البداية
    fail = false;
    await tester.pump(const Duration(seconds: 5)); // السناك بار يروح
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('إعادة المحاولة'));
    await _settleIo(tester);
    expect(AppSession.loadFailed, isFalse);
    expect(find.text('ابدأ تجربة التواصل'), findsOneWidget);
  });

  test('بدون خزنة (MissingPlugin): مو فشل، منبلّش فاضيين', () async {
    await AppSession.load();
    expect(AppSession.loadFailed, isFalse);
  });

  test('منع لقطات الشاشة: getSecure/setSecure', () async {
    bool? stored;
    messenger.setMockMethodCallHandler(device, (call) async {
      switch (call.method) {
        case 'setSecure':
          stored = (call.arguments as Map)['on'] as bool;
          return true;
        case 'getSecure':
          return stored ?? false;
      }
      return null;
    });
    expect(await getSecure(), isFalse);
    await setSecure(true);
    expect(stored, isTrue);
    expect(await getSecure(), isTrue);
    await setSecure(false);
    expect(await getSecure(), isFalse);
  });
}

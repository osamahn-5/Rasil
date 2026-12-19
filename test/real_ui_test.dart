// شاشات كانت وهمية وصارت حقيقية: معلومات الشخص، سجل المكالمات، تسجيل الخروج،
// توفير البيانات، وتنبيه التحديث. كل القنوات (Kotlin) وهمية هون.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/data/session.dart';
import 'package:rasil/screens/home/calls_tab.dart';
import 'package:rasil/screens/more/contact_info_screen.dart';
import 'package:rasil/screens/more/settings_screen.dart';
import 'package:rasil/services/account_api.dart';
import 'package:rasil/services/app_update.dart';
import 'package:rasil/services/chat_store.dart' show ChatError;
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/media_service.dart';
import 'package:rasil/widgets/update_widgets.dart';

const _chat = MethodChannel('app.rasil/chat');
const _vault = MethodChannel('app.rasil/vault');
const _media = MethodChannel('app.rasil/media');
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

Future<void> _reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

void main() {
  RasilConnection.autoStart = false;

  testWidgets('معلومات الشخص: بيانات حقيقية، كتم، وحظر بعد تأكيد', (tester) async {
    _phone(tester);
    const peer = '77777777-7777-4777-8777-777777777777';
    var state = 1;
    var muted = false;
    final calls = <MethodCall>[];
    _mock(tester, _chat, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'contact':
          return {
            'peer': peer, 'phone': '+963944000077', 'name': 'ليلى', 'unread': 0,
            'verified': true, 'state': state, 'muted': muted,
          };
        case 'mediaCount':
          return 3;
        case 'setMuted':
          muted = (call.arguments as Map)['muted'] == true;
          return true;
        case 'setBlocked':
          state = (call.arguments as Map)['blocked'] == true ? 2 : 1;
          return true;
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: ContactInfoScreen(peer: peer, title: 'ليلى')));
    await tester.pumpAndSettle();
    expect(find.text('ليلى'), findsOneWidget);
    expect(find.text('+963944000077'), findsOneWidget);
    expect(find.text('رقم موثّق من رَسيل'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('بحث'), findsNothing);

    // الكتم حقيقي
    await tester.ensureVisible(find.text('كتم الإشعارات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كتم الإشعارات'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'setMuted').single.arguments, {'peer': peer, 'muted': true});

    // الحظر: تأكيد أول. «إلغاء» ما بيعمل شي
    await tester.ensureVisible(find.text('حظر ليلى'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حظر ليلى'));
    await tester.pumpAndSettle();
    expect(find.text('حظر ليلى؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'setBlocked'), isFalse);

    await tester.ensureVisible(find.text('حظر ليلى'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حظر ليلى'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حظر'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'setBlocked').single.arguments, {'peer': peer, 'blocked': true});
    expect(find.text('إلغاء حظر ليلى'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('معلومات الشخص: الإبلاغ بعد تأكيد، وخطأ السيرفر القديم بيبيّن رسالة', (tester) async {
    _phone(tester);
    const peer = '88888888-8888-4888-8888-888888888888';
    _mock(tester, _chat, (call) async => switch (call.method) {
          'contact' => {'peer': peer, 'phone': '+963944000088', 'name': 'سعيد', 'state': 1},
          'mediaCount' => 0,
          _ => null,
        });
    final posts = <String>[];
    final old = AccountApi.post;
    addTearDown(() => AccountApi.post = old);
    AccountApi.post = (path, body, unavailable) async {
      posts.add('$path ${body['id']}');
      if (posts.length > 1) throw ChatError('not_found', unavailable);
      return {'ok': true};
    };
    await tester.pumpWidget(const MaterialApp(home: ContactInfoScreen(peer: peer)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('الإبلاغ عن مستخدم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإبلاغ عن مستخدم'));
    await tester.pumpAndSettle();
    expect(posts, isEmpty); // لسا ما أكّد
    await tester.tap(find.text('إبلاغ'));
    await tester.pumpAndSettle();
    expect(posts, ['/v1/report $peer']);
    expect(find.text('هل تريد حظره أيضاً؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));

    // سيرفر قديم (not_found): رسالة واضحة وبس
    await tester.ensureVisible(find.text('الإبلاغ عن مستخدم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإبلاغ عن مستخدم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إبلاغ'));
    await tester.pumpAndSettle();
    expect(find.text('الإبلاغ غير متاح حالياً. حاول لاحقاً.'), findsOneWidget);
    expect(find.text('هل تريد حظره أيضاً؟'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('سجل المكالمات: فاضي', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (call) async => call.method == 'callHistory' ? <Object?>[] : null);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: CallsTab())));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مكالمات بعد'), findsOneWidget);
  });

  testWidgets('سجل المكالمات: حقيقي، والفائتة لحالها', (tester) async {
    _phone(tester);
    final now = DateTime.now().millisecondsSinceEpoch;
    _mock(tester, _chat, (call) async {
      if (call.method != 'callHistory') return null;
      return [
        {'peer': '11111111-1111-4111-8111-111111111111', 'name': 'ليلى', 'ts': now, 'text': '📞 مكالمة فائتة', 'state': 1},
        {'peer': '22222222-2222-4222-8222-222222222222', 'name': 'رامي', 'ts': now - 1000, 'text': '🎥 مكالمة فيديو · 2:31', 'state': 1},
        {'peer': '33333333-3333-4333-8333-333333333333', 'name': 'هدى', 'ts': now - 2000, 'text': '📞 مكالمة لم يُرد عليها', 'state': 1},
      ];
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: CallsTab())));
    await tester.pumpAndSettle();
    expect(find.text('ليلى'), findsOneWidget);
    expect(find.text('رامي'), findsOneWidget);
    expect(find.text('هدى'), findsOneWidget);
    expect(find.textContaining('مكالمة فيديو · 2:31'), findsOneWidget);
    await tester.tap(find.text('الفائتة'));
    await tester.pumpAndSettle();
    expect(find.text('ليلى'), findsOneWidget);
    expect(find.text('هدى'), findsOneWidget);
    expect(find.text('رامي'), findsNothing);
  });

  testWidgets('تسجيل الخروج: تأكيد، ثم مسح الخزنة والرجوع للبداية', (tester) async {
    _phone(tester);
    AppSession.name = 'سامر';
    AppSession.verifiedPhone = '+963933123456';
    AppSession.accountId = '00000000-0000-4000-8000-000000000000';
    addTearDown(() {
      AppSession.name = '';
      AppSession.verifiedPhone = '';
      AppSession.accountId = '';
    });
    final vault = <String>[];
    _mock(tester, _vault, (call) async {
      vault.add(call.method);
      return true;
    });
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('تسجيل الخروج'));
    await tester.tap(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يمكن استرجاعها'), findsOneWidget);
    // «إلغاء» ما بيمسح شي
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(vault, isNot(contains('reset')));

    await tester.tap(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف وخروج'));
    await tester.pumpAndSettle();
    expect(vault, contains('reset'));
    expect(AppSession.accountId, isEmpty);
    expect(find.text('ابدأ تجربة التواصل'), findsOneWidget);
  });

  testWidgets('حذف الحساب: كلمة «حذف»، وإذا السيرفر رفض ما منمسح شي', (tester) async {
    _phone(tester);
    AppSession.name = 'سامر';
    addTearDown(() => AppSession.name = '');
    final vault = <String>[];
    _mock(tester, _vault, (call) async {
      vault.add(call.method);
      return true;
    });
    final old = AccountApi.post;
    addTearDown(() => AccountApi.post = old);
    AccountApi.post = (path, body, unavailable) async => throw ChatError('not_found', unavailable);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('حذف الحساب'));
    await tester.tap(find.text('حذف الحساب'));
    await tester.pumpAndSettle();
    final confirm = find.text('حذف الحساب نهائياً');
    // الزر مقفول لحد ما يكتب «حذف»
    expect(tester.widget<TextButton>(find.ancestor(of: confirm, matching: find.byType(TextButton))).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'حذف');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('حذف الحساب غير متاح حالياً. حاول لاحقاً.'), findsOneWidget);
    expect(vault, isNot(contains('reset')));
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('توفير البيانات: بينحفظ، بيفرض الإعدادات، وبيرجّعها', (tester) async {
    _phone(tester);
    final prefs = <String, String>{'quality': 'medium', 'auto': 'wifi'};
    _mock(tester, _media, (call) async {
      final a = (call.arguments as Map?) ?? const {};
      switch (call.method) {
        case 'getPref':
          return prefs[a['key']];
        case 'setPref':
          prefs[a['key'] as String] = a['value'] as String;
          return true;
      }
      return null;
    });
    MediaService.instance.resetPrefsForTest();
    addTearDown(MediaService.instance.resetPrefsForTest);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('توفير البيانات'));
    await tester.tap(find.text('توفير البيانات'));
    await tester.pumpAndSettle();
    expect(prefs['saver'], '1');
    expect(prefs['quality'], 'low');
    expect(prefs['auto'], 'never');
    expect(find.text('موفّرة (يفرضها توفير البيانات)'), findsOneWidget);

    // بعد إعادة التشغيل: بيضل شغّال
    MediaService.instance.resetPrefsForTest();
    await MediaService.instance.loadPrefs();
    expect(MediaService.instance.saver.value, isTrue);

    await tester.tap(find.text('توفير البيانات'));
    await tester.pumpAndSettle();
    expect(prefs['saver'], '0');
    expect(prefs['quality'], 'medium');
    expect(prefs['auto'], 'wifi');
    expect(find.text('موفّرة (يفرضها توفير البيانات)'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('التحديث: شريط «إصدار أحدث» بيتسكّر، وشاشة «يجب التحديث» لما أقدم من الأقل', (tester) async {
    _phone(tester);
    _mock(tester, _device, (call) async => call.method == 'appBuild' ? 7 : null);
    final u = AppUpdate.instance;
    u.resetForTest();
    addTearDown(u.resetForTest);
    await tester.pumpWidget(const MaterialApp(
      home: UpdateGate(child: Scaffold(body: Column(children: [UpdateBanner(), Text('المحادثات')]))),
    ));
    // ready بدون app (سيرفر قديم): ولا شي
    await u.onReady({'t': 'ready', 'pending': 0});
    await tester.pump();
    expect(find.text('يتوفر إصدار أحدث من رَسيل'), findsNothing);

    await u.onReady({
      't': 'ready',
      'app': {'min': 5, 'latest': 9, 'url': 'https://example.com/rasil.apk'},
    });
    await tester.pump();
    expect(find.text('يتوفر إصدار أحدث من رَسيل'), findsOneWidget);
    expect(find.text('يجب تحديث رَسيل'), findsNothing);
    await tester.tap(find.byTooltip('إغلاق'));
    await tester.pump();
    expect(find.text('يتوفر إصدار أحدث من رَسيل'), findsNothing);

    await u.onReady({
      't': 'ready',
      'app': {'min': 8, 'latest': 9, 'url': 'https://example.com/rasil.apk'},
    });
    await tester.pump();
    expect(find.text('يجب تحديث رَسيل'), findsOneWidget);

    // نفس النسخة أو أحدث: ولا شي
    await u.onReady({
      't': 'ready',
      'app': {'min': 7, 'latest': 7, 'url': 'https://example.com/rasil.apk'},
    });
    await tester.pump();
    expect(find.text('يجب تحديث رَسيل'), findsNothing);
  });
}

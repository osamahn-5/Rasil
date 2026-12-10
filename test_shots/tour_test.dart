// جولة صور بالبيانات (قنوات Kotlin وهمية ببيانات تجريبية)، لمراجعة شكل الشاشات.
// التشغيل: flutter test test_shots/tour_test.dart --update-goldens
// (مش جزء من الفحص العادي؛ الصور بتطلع بـ test_shots/goldens/tour_*.png)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/home/home_shell.dart';
import 'package:rasil/screens/more/about_screen.dart';
import 'package:rasil/screens/more/contact_info_screen.dart';
import 'package:rasil/screens/more/safety_number_screen.dart';
import 'package:rasil/screens/more/settings_screen.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _omar = '00000000-0000-4000-8000-000000000001';
const _layla = '00000000-0000-4000-8000-000000000002';
const _sami = '00000000-0000-4000-8000-000000000003';

/// حالة رمز الأمان لعمر (بتتغيّر بين الصور).
var _omarSafety = 0;

final _now = DateTime(2026, 12, 10, 14, 30).millisecondsSinceEpoch;
int _ago(int minutes) => _now - minutes * 60 * 1000;

Map<String, Object?> _contact(String peer, String name, String phone, {int state = 1, int safety = 0}) => {
      'peer': peer, 'phone': phone, 'name': name, 'unread': 0,
      'verified': true, 'state': state, 'muted': false, 'safety': safety,
    };

Map<String, Object?> _msg(String id, int dir, String body, int ago, {int status = 3, double pos = 0}) => {
      'id': id, 'peer': _omar, 'dir': dir, 'body': body, 'ts': _ago(ago),
      'status': status, 'edited': false, 'deleted': false, 'pos': pos,
    };

Future<Object?> _chat(MethodCall call) async {
  final a = (call.arguments as Map?) ?? const {};
  switch (call.method) {
    case 'chats':
      return [
        {..._contact(_omar, 'عمر', '+963944000001', safety: _omarSafety), 'unread': 2,
          'last': 'تمام، نلتقي الساعة الخامسة', 'ts': _ago(3), 'dir': 0, 'status': 0},
        {..._contact(_layla, 'ليلى', '+963944000002'),
          'last': 'وصلت الصور، شكراً!', 'ts': _ago(80), 'dir': 1, 'status': 3},
        {..._contact(_sami, 'سامي', '+963944000003'),
          'last': '', 'ts': _ago(60 * 26), 'dir': 0, 'status': 0, 'mkind': 'voice'},
      ];
    case 'messages':
      if (a['ids'] != null) return const [];
      return [
        {..._msg('s1', 2, 'الرسائل مشفّرة من طرف إلى طرف.', 60 * 25), 'pos': 1.0},
        _msg('m1', 0, 'مرحباً! كيف حالك؟', 60 * 24 + 10, pos: 2),
        _msg('m2', 1, 'أهلاً عمر، بخير الحمد لله. وأنت؟', 60 * 24, pos: 3),
        _msg('m3', 0, 'بخير. هل نلتقي اليوم لنراجع الخطة؟', 40, pos: 4),
        _msg('m4', 1, 'أكيد، ما رأيك بالساعة الخامسة؟', 30, pos: 5),
        _msg('m5', 0, 'تمام، نلتقي الساعة الخامسة', 3, pos: 6),
        if (_omarSafety == 2) ...[
          {..._msg('s2', 2, 'تغيّر رمز الأمان لجهة اتصال تحقّقت منها. أُوقف الإرسال حتى تراجع الرمز الجديد وتؤكّده.', 2), 'pos': 7.0},
          _msg('m6', 1, 'وصلت؟', 1, status: 0, pos: 8),
        ],
      ];
    case 'contact':
      final p = a['peer'];
      if (p == _omar) return _contact(_omar, 'عمر', '+963944000001', safety: _omarSafety);
      if (p == _layla) return _contact(_layla, 'ليلى', '+963944000002');
      return _contact(_sami, 'سامي', '+963944000003');
    case 'mediaCount':
      return 12;
    case 'callHistory':
      return [
        {'peer': _layla, 'name': 'ليلى', 'ts': _ago(50), 'text': '📞 مكالمة صوتية · ٤:١٢', 'state': 1},
        {'peer': _omar, 'name': 'عمر', 'ts': _ago(60 * 5), 'text': '🎥 مكالمة فيديو فائتة', 'state': 1},
        {'peer': _sami, 'name': 'سامي', 'ts': _ago(60 * 30), 'text': '📞 مكالمة صوتية · ١٢:٠٥', 'state': 1},
      ];
    case 'safetyNumber':
      return {'digits': '052193817463920184736501928374650192837465019283746501928374', 'safety': _omarSafety};
    case 'seenPolicy':
      return 'contacts';
    case 'markRead':
      return 0;
  }
  return null;
}

Future<void> _loadFonts() async {
  final taj = FontLoader('Tajawal');
  for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync();
    taj.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await taj.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    await icons.load();
  }
}

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: RasilTheme.light(),
      home: home,
    );

Future<void> _shot(WidgetTester tester, String name, Widget home, {Future<void> Function(WidgetTester t)? act}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  tester.view.padding = const FakeViewPadding(top: 80, bottom: 50);
  addTearDown(tester.view.reset);
  final m = tester.binding.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), _chat);
  addTearDown(() => m.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
  await tester.pumpWidget(_app(home));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  if (act != null) {
    await act(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/tour_$name.png'));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  RasilConnection.autoStart = false;
  setUpAll(_loadFonts);
  setUp(() => _omarSafety = 0);

  testWidgets('chats', (t) => _shot(t, '01_chats', const HomeShell()));
  testWidgets('calls', (t) => _shot(t, '02_calls', const HomeShell(), act: (t) async {
        await t.tap(find.text('المكالمات').last);
      }));
  testWidgets('chat', (t) => _shot(t, '03_chat', const ChatScreen(peer: _omar, title: 'عمر')));
  testWidgets('contact', (t) => _shot(t, '04_contact', const ContactInfoScreen(peer: _omar, title: 'عمر')));
  testWidgets('safety', (t) => _shot(t, '05_safety', const SafetyNumberScreen(peer: _omar, title: 'عمر')));
  testWidgets('safety verified', (t) {
    _omarSafety = 1;
    return _shot(t, '06_safety_verified', const SafetyNumberScreen(peer: _omar, title: 'عمر'));
  });
  testWidgets('safety changed chat', (t) {
    _omarSafety = 2;
    return _shot(t, '07_chat_safety_changed', const ChatScreen(peer: _omar, title: 'عمر'));
  });
  testWidgets('safety changed screen', (t) {
    _omarSafety = 2;
    return _shot(t, '08_safety_changed', const SafetyNumberScreen(peer: _omar, title: 'عمر'));
  });
  testWidgets('settings', (t) => _shot(t, '09_settings', const SettingsScreen()));
  testWidgets('about', (t) => _shot(t, '10_about', const AboutScreen()));
}

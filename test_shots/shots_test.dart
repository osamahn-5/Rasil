// صور للشاشات للمراجعة (مش جزء من الفحص العادي).
// التشغيل: flutter test test_shots --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/auth/profile_screen.dart';
import 'package:rasil/screens/auth/register_screen.dart';
import 'package:rasil/screens/auth/splash_screen.dart';
import 'package:rasil/screens/auth/verify_screen.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/register_api.dart';
import 'package:rasil/screens/home/home_shell.dart';
import 'package:rasil/screens/more/contact_info_screen.dart';
import 'package:rasil/screens/more/requests_screen.dart';
import 'package:rasil/screens/more/settings_screen.dart';
import 'package:rasil/screens/more/walkie_screen.dart';
import 'package:rasil/theme/rasil_theme.dart';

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
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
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

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget home, {
  Future<void> Function(WidgetTester t)? act,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  tester.view.padding = const FakeViewPadding(top: 80, bottom: 50);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(home));
  Future<void> cache() async {
    await tester.runAsync(() async {
      for (final e in find.byType(Image, skipOffstage: false).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump(const Duration(milliseconds: 400));
  }

  await cache();
  if (act != null) {
    await act(tester);
    await cache();
  }
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  await tester.pumpWidget(const SizedBox());
}

void main() {
  RasilConnection.autoStart = false;
  setUpAll(_loadFonts);

  testWidgets('01 splash', (t) => _shot(t, '01_splash', const SplashScreen()));
  testWidgets('02 register', (t) => _shot(t, '02_register', const RegisterScreen()));
  testWidgets('03 verify', (t) => _shot(
        t,
        '03_verify',
        const VerifyScreen(
          start: RegisterStart(
            sessionId: 'preview-session-0000',
            botUrl: 'https://t.me/RasilVerifyBot',
            phone: '+963900000000',
          ),
        ),
      )));
  testWidgets('04 profile', (t) => _shot(t, '04_profile', const ProfileScreen()));
  testWidgets('05 chats', (t) => _shot(t, '05_chats', const HomeShell()));
  testWidgets('06 newchat', (t) => _shot(t, '06_newchat', const HomeShell(), act: (t) async {
        await t.tap(find.text('إرسال جديد'));
        await t.pump(const Duration(milliseconds: 300));
      }));
  testWidgets('07 calls', (t) => _shot(t, '07_calls', const HomeShell(), act: (t) async {
        await t.tap(find.text('المكالمات').last);
        await t.pump(const Duration(milliseconds: 300));
      }));
  testWidgets('08 chat', (t) => _shot(t, '08_chat', const ChatScreen(peer: '00000000-0000-4000-8000-000000000001', title: 'عمر')));
  testWidgets('09 contact', (t) => _shot(t, '09_contact', const ContactInfoScreen()));
  testWidgets('10 settings', (t) => _shot(t, '10_settings', const SettingsScreen()));
  testWidgets('11 requests', (t) => _shot(t, '11_requests', const RequestsScreen()));
  testWidgets('12 walkie', (t) => _shot(t, '12_walkie', const WalkieScreen()));
}

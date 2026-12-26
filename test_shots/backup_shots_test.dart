// صور شاشات النسخة الاحتياطية (الدفعة ٨) للمراجعة:
// flutter test test_shots/backup_shots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/more/backup_screen.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _code = 'k7m2x9qf4b0rt6hw1zc8vn3js5dyp2ga9e4ul7xk0o3mq8tb6fi1rw5hc2zn9vs4';

Future<void> _fonts() async {
  final taj = FontLoader('Tajawal');
  for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
    taj.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync())));
  }
  await taj.load();
  final f = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  }
}

Future<void> _shot(WidgetTester tester, String name, Widget home, [Future<void> Function()? act]) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  tester.view.padding = const FakeViewPadding(top: 80, bottom: 50);
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/backup'), (c) async {
    return switch (c.method) {
      'info' => {'ready': true, 'last': DateTime(2026, 12, 26, 14, 30).millisecondsSinceEpoch, 'media': 212 * 1024 * 1024},
      'code' => _code,
      'pick' => {'size': 1},
      _ => null,
    };
  });
  await tester.pumpWidget(MaterialApp(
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
  ));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pumpAndSettle();
  if (act != null) await act();
  await tester.pumpAndSettle();
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/backup_$name.png'));
}

void main() {
  setUpAll(_fonts);
  testWidgets('main', (t) => _shot(t, '1', const BackupScreen()));
  testWidgets('code', (t) => _shot(t, '2', const RecoveryCodeScreen(confirm: true)));
  testWidgets('restore', (t) => _shot(t, '3', const RestoreScreen(), () async {
        await t.tap(find.text('١. اختر ملف النسخة'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), 'K7M2 X9QF 4B0R T6HW 1ZC8');
      }));
}

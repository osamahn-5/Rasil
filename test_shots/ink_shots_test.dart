// صور الحبر السري للمراجعة: flutter test test_shots/ink_shots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/chat/ink_text.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _peer = '11111111-1111-4111-8111-111111111111';

void main() {
  RasilConnection.autoStart = false;
  setUpAll(() async {
    final taj = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      taj.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync())));
    }
    await taj.load();
    final f = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  });
  testWidgets('ink', (t) async {
    t.view.physicalSize = const Size(1080, 1700);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final ts = DateTime(2026, 12, 27, 14, 30).millisecondsSinceEpoch;
    Map<String, Object?> m(String id, int dir, String b, double pos, {bool ink = true}) =>
        {'id': id, 'peer': _peer, 'dir': dir, 'body': b, 'ts': ts, 'status': dir == 1 ? 3 : 1, 'ink': ink, 'pos': pos};
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), (c) async => switch (c.method) {
          'messages' => [
              m('a', 0, 'عندي إلك مفاجأة…', 1, ink: false),
              m('b', 0, 'حجزت لنا طاولة في المطعم الذي تحبه، الخميس الساعة الثامنة مساءً', 2),
              m('c', 1, 'لا تخبري أحداً، الهدية صارت عندي في البيت!', 3),
            ],
          'contact' => {'peer': _peer, 'phone': '+963944000000', 'name': 'ليلى', 'unread': 0, 'verified': true},
          'markRead' => 0,
          _ => null,
        });
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: RasilTheme.light(),
      home: const Directionality(textDirection: TextDirection.rtl, child: ChatScreen(peer: _peer, title: 'ليلى')),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    Future<void> wait(int n) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await wait(10);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ink_1.png'));
    final b = t.getRect(find.byType(InkText).first);
    final g = await t.startGesture(b.topRight + const Offset(-6, 12));
    for (var i = 0; i < 14; i++) {
      await g.moveBy(const Offset(-10, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ink_2.png'));
    await g.up();
    await t.tap(find.byType(InkText).last);
    await wait(12);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ink_3.png'));
    await t.pumpWidget(const SizedBox());
  });
}

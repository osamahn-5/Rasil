// صور إكس أو للمراجعة: flutter test test_shots/xo_shots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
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
  testWidgets('xo', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final ts = DateTime(2026, 12, 27, 14, 30).millisecondsSinceEpoch;
    Map<String, Object?> g(String id, int dir, bool first, List<int> moves, double pos, int a, int b) => {
          'id': id, 'peer': _peer, 'dir': dir, 'body': '', 'ts': ts, 'status': dir == 1 ? 3 : 1, 'pos': pos, //
          'game': '{"g":"xo","f":$first,"m":$moves,"a":$a,"b":$b}',
        };
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), (c) async => switch (c.method) {
          'messages' => [
              g('a', 1, true, [4, 0, 2, 6, 3, 5, 8, 1, 7], 1, 0, 0),
              g('b', 0, false, [4, 0, 8, 1, 2, 5, 6], 2, 0, 0),
              g('c', 1, true, [4, 0], 3, 0, 1),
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
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/xo_1.png'));
  });
}

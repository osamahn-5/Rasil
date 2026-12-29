// صور السبورة للمراجعة: flutter test test_shots/board_shots_test.dart --update-goldens
// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/live/board_screen.dart';
import 'package:rasil/screens/live/live_invite_host.dart';
import 'package:rasil/services/board_model.dart';
import 'package:rasil/services/calls.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _peer = '22222222-2222-4222-8222-222222222222';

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
  tearDown(() => LiveLink.debugDeps(null));

  Future<void> frames(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  void line(BoardModel m, int color, int width, (double, double) Function(double) f, {int n = 60, bool end = true}) {
    for (var i = 0; i <= n; i++) {
      final (x, y) = f(i / n);
      final a = (x * 4000).round(), b = (y * 4800).round();
      i == 0 ? m.begin(color, width, a, b) : m.extend(a, b);
    }
    if (end) m.end();
  }

  (double, double) Function(double) ring(double x, double y, double r) =>
      (k) => (x + cos(k * 2 * pi) * r, y + sin(k * 2 * pi) * r * 4000 / 4800);

  Future<(LiveLink, LiveLink, BoardModel)> open(WidgetTester t, Size s) async {
    t.view.physicalSize = s * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'),
        (c) async => c.method == 'contact' ? {'peer': _peer, 'phone': '+963944000000', 'name': 'ليلى', 'state': 1} : null);
    final (a, b) = LiveLink.debugPair(LiveKind.board);
    final him = BoardModel(first: b.isCaller, emit: b.send)..online = true;
    b.messages.listen(him.receive);
    addTearDown(him.dispose);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: RasilTheme.light(),
      navigatorKey: rasilNavigatorKey,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (_, c) => LiveInviteHost(child: c!),
      home: BoardScreen(link: a, title: 'ليلى'),
    ));
    await t.runAsync(() => precacheImage(const AssetImage('assets/bg/bg_cream.jpg'), t.element(find.byType(BoardScreen))));
    await frames(t);
    return (a, b, him);
  }

  Future<void> draw(WidgetTester t, BoardModel him) async {
    // ليلى: وردة وشمس. أنا: بيت.
    for (var k = 0; k < 5; k++) {
      line(him, 2, 1, ring(.72 + cos(k * 1.257) * .07, .3 + sin(k * 1.257) * .06, .05));
    }
    line(him, 4, 2, ring(.72, .3, .02));
    line(him, 3, 1, (k) => (.72 + sin(k * 4) * .02, .4 + k * .3));
    line(him, 4, 1, ring(.2, .16, .07));
    for (var k = 0; k < 8; k++) {
      line(him, 4, 0, (q) => (.2 + cos(k * .785) * (.1 + q * .05), .16 + sin(k * .785) * (.085 + q * .04)), n: 6);
    }
    await frames(t);
    final box = t.getRect(find.byKey(const Key('board')));
    Future<void> me(List<(double, double)> p) async {
      Offset o((double, double) q) => box.topLeft + Offset(q.$1 * box.width, q.$2 * box.height);
      final g = await t.startGesture(o(p.first));
      for (var i = 1; i < p.length; i++) {
        for (var k = 1; k <= 12; k++) {
          await g.moveTo(Offset.lerp(o(p[i - 1]), o(p[i]), k / 12)!);
        }
      }
      await g.up();
      await t.pump(const Duration(milliseconds: 60));
    }

    await me([(.12, .82), (.12, .56), (.46, .56), (.46, .82), (.12, .82)]);
    await t.tap(find.byKey(const Key('color-1')));
    await me([(.08, .57), (.29, .4), (.5, .57)]);
    await t.tap(find.byKey(const Key('color-5')));
    await me([(.24, .82), (.24, .69), (.34, .69), (.34, .82)]);
    // ولسا عم ترسم
    line(him, 1, 1, (k) => (.58 + k * .3, .86 + sin(k * 9) * .03), end: false);
    await frames(t, 3);
  }

  for (final (tag, s) in [('small', const Size(360, 640)), ('tall', const Size(393, 851))]) {
    testWidgets('السبورة $tag', (t) async {
      final (_, b, him) = await open(t, s);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_${tag}_empty.png'));
      await draw(t, him);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_$tag.png'));
      him.end();
      await t.tap(find.byKey(const Key('eraser')));
      await b.close();
      await frames(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_${tag}_closed.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });
  }

  testWidgets('الدعوة والانتظار والمغادرة', (t) async {
    final (a, _, him) = await open(t, const Size(360, 640));
    await draw(t, him);
    await t.binding.handlePopRoute();
    await frames(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_leave.png'));
    await t.tap(find.text('إلغاء'));
    await frames(t);
    await a.close();
    await LiveLink.onSignal(_peer, {'k': 'live', 'op': 'inv', 'sid': '1' * 32, 'kind': 'board'});
    await frames(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_invite.png'));
    LiveLink.reset();
    await frames(t);
    final w = await LiveLink.invite(_peer, LiveKind.board);
    rasilNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => BoardScreen(link: w, title: 'ليلى')));
    await frames(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/board_waiting.png'));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
  });
}

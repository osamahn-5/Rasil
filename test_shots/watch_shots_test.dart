// صور «مشاهدة معاً» للمراجعة: flutter test test_shots/watch_shots_test.dart --update-goldens
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/live/watch_screen.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/services/watch_sync.dart';
import 'package:rasil/theme/rasil_theme.dart';

import '../test/watch_fakes.dart';

Future<ByteData> _file(String p) async => ByteData.sublistView(File(p).readAsBytesSync());

void main() {
  RasilConnection.autoStart = false;
  setUpAll(() async {
    final taj = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      taj.addFont(_file('assets/fonts/Tajawal-$w.ttf'));
    }
    await taj.load();
    final root = Platform.environment['FLUTTER_ROOT'];
    await (FontLoader('MaterialIcons')
          ..addFont(_file('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')))
        .load();
    // الرموز: إذا الخط موجود عالجهاز (بدونه بتطلع مربعات بالصورة بس)
    const emoji = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';
    if (File(emoji).existsSync()) await (FontLoader('Emoji')..addFont(_file(emoji))).load();
  });

  Future<void> wait(WidgetTester t, int ms) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  void shot(String name, Future<void> Function(WidgetTester t, FakeLaila laila) then,
      {Size size = const Size(393, 851), int state = 2, int w = 1280, int h = 720}) {
    testWidgets(name, (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = size * 2;
      addTearDown(t.view.reset);
      FakeVault(t, state: state, w: w, h: h);
      int now() => t.binding.clock.now().millisecondsSinceEpoch;
      final (a, b) = LiveLink.debugPair(LiveKind.watch, info: {'id': watchId});
      final laila = FakeLaila(b, now);
      final base = RasilTheme.light();
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(textTheme: base.textTheme.apply(fontFamilyFallback: ['Emoji'])),
        builder: (c, x) => Directionality(
          textDirection: TextDirection.rtl,
          child: DefaultTextStyle.merge(style: const TextStyle(fontFamilyFallback: ['Emoji']), child: x!),
        ),
        home: WatchScreen(link: a, info: const {'id': watchId}, player: FakePlayer(now, shape: w / h), now: now),
      ));
      for (final e in t.elementList(find.byType(Image))) {
        await t.runAsync(() => precacheImage((e.widget as Image).image, e));
      }
      await wait(t, 2500);
      await then(t, laila);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
      laila.timer.cancel();
      await t.pumpWidget(const SizedBox());
      await wait(t, 1000);
      LiveLink.debugDeps(null);
    });
  }

  Future<void> busy(WidgetTester t, FakeLaila l) async {
    l.sync.pause();
    await wait(t, 1500);
    await t.tap(find.byKey(const Key('watch-play')));
    await wait(t, 1500);
    l.sync.seekTo(24000);
    await wait(t, 1200);
    await t.tap(find.byKey(const Key('watch-react-0')));
    l.sync.react(1);
    await wait(t, 500);
    l.sync.react(4);
    await wait(t, 400);
  }

  Future<void> peerBusy(WidgetTester t, FakeLaila l) async {
    l.sync.setMyStatus(WatchReady.downloading, progress: 40);
    await wait(t, 800);
  }

  shot('watch_1_playing', busy);
  shot('watch_2_small', busy, size: const Size(360, 640));
  shot('watch_3_waiting', peerBusy);
  shot('watch_4_download', (t, l) async {}, state: 0, size: const Size(360, 640));
  shot('watch_5_landscape', busy, size: const Size(800, 360));
  shot('watch_6_portrait_video', (t, l) async {
    l.sync.pause();
    await wait(t, 600);
  }, size: const Size(360, 640), w: 720, h: 1280);
  shot('watch_7_ended', (t, l) async {
    await l.link.close();
    await wait(t, 500);
  });
  shot('watch_8_leave', (t, l) async {
    await t.tap(find.byTooltip('رجوع'));
    await wait(t, 500);
  }, size: const Size(360, 640));

  testWidgets('watch_9_menu', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(720, 1280);
    addTearDown(t.view.reset);
    FakeVault(t);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: RasilTheme.light(),
      builder: (c, x) => Directionality(textDirection: TextDirection.rtl, child: x!),
      home: const ChatScreen(peer: watchPeer, title: 'ليلى'),
    ));
    await wait(t, 500);
    await t.longPress(find.textContaining('12.3 ميغا').first);
    await wait(t, 600);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/watch_9_menu.png'));
    await t.pumpWidget(const SizedBox());
    await wait(t, 1000);
  });
}

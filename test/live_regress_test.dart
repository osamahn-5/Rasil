// ignore_for_file: annotate_overrides
// أخطاء طلعت بالمراجعة وتصلّحت: كبستين على «قبول»، وفيديو جهز متأخر.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/live/live_invite_host.dart';
import 'package:rasil/screens/live/watch_screen.dart';
import 'package:rasil/services/calls.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/theme/rasil_theme.dart';
import 'watch_fakes.dart';

class L extends LiveLine {
  @override int get buffered => 0;
  @override Future<String> offer({bool restart = false}) async => 'x';
  @override Future<String> answer(String o) async => 'x';
  @override Future<void> accept(String a) async {}
  @override void send(String t) {}
  @override Future<void> close() async {}
}
class D extends LiveDeps {
  final out = <Map<String, Object?>>[];
  @override Future<bool> signal(String p, Map<String, Object?> s, {bool wake = false}) async { out.add(s); return true; }
  @override Future<LiveLine> line() async => L();
  @override Future<bool> reachable(String p) async => true;
  @override bool get inCall => false;
  @override bool get callBusy => false;
  @override final Listenable callChanges = ValueNotifier(0);
  @override String get account => 'a';
}
void main() {
  RasilConnection.autoStart = false;
  tearDown(() => LiveLink.debugDeps(null));
  testWidgets('كبستين على قبول والبانر عم يختفي: إشارة وحدة', (t) async {
    FakeVault(t);
    final d = D();
    LiveLink.debugDeps(d);
    await t.pumpWidget(MaterialApp(theme: RasilTheme.light(), navigatorKey: rasilNavigatorKey,
      builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: LiveInviteHost(child: c!)),
      home: const Scaffold(body: Text('h'))));
    await LiveLink.onSignal(watchPeer, {'op': 'inv', 'sid': '0' * 32, 'kind': 'board'});
    await t.pump(); await t.pump(const Duration(milliseconds: 400));
    final at = t.getCenter(find.text('قبول'));
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 400));
    expect([for (final s in d.out) s['op']], ['acc']);
    LiveLink.reset();
    await t.pump(const Duration(seconds: 3));
  });
  testWidgets('الفيديو جهز بعد ما فتحت الشاشة: بيبيّن الفيديو مش الصورة المصغّرة', (t) async {
    final v = FakeVault(t, state: 2);
    const ch = MethodChannel('app.rasil/watch');
    var ready = false, playing = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      if (c.method == 'play') playing = true;
      if (c.method == 'pause') playing = false;
      return {'tex': 3, 'ready': ready, 'ended': false, 'playing': playing, 'pos': 0, 'dur': 60000, 'speed': 1.0, 'w': 1280, 'h': 720, 'rot': 0, 'failed': false};
    });
    int now() => t.binding.clock.now().millisecondsSinceEpoch;
    final (a, b) = LiveLink.debugPair(LiveKind.watch, info: {'id': watchId});
    final laila = FakeLaila(b, now);
    await t.pumpWidget(MaterialApp(theme: RasilTheme.light(), home: WatchScreen(link: a, info: const {'id': watchId}, now: now)));
    for (var i = 0; i < 20; i++) await t.pump(const Duration(milliseconds: 100));
    ready = true;
    for (var i = 0; i < 60; i++) await t.pump(const Duration(milliseconds: 100));
    expect(playing, isTrue);
    expect(find.byType(Texture), findsOneWidget);
    laila.timer.cancel();
    await t.pumpWidget(const SizedBox());
    LiveLink.debugDeps(null);
    await t.pump(const Duration(seconds: 3));
    v.row = null;
  });
}

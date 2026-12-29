// المرحلة ٧.٤: مشاهدة معاً. موبايلين وهميين مع تأخير وتفاوت بالشبكة وساعات مختلفة.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/live/watch_entry.dart';
import 'package:rasil/screens/live/watch_player.dart';
import 'package:rasil/screens/live/watch_screen.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/services/messenger.dart';
import 'package:rasil/services/watch_sync.dart';
import 'package:rasil/theme/rasil_theme.dart';

import 'watch_fakes.dart';

/// مشغّل وهمي: بيمشي مع الوقت (بسرعته الخاصة)، والتقديم بياخد وقت متل الموبايل الحقيقي.
class SimPlayer implements WatchDriver {
  SimPlayer(this.time, {this.seekMs = 120, this.wobble = 1, this.canSpeed = true, this.durMs = 180000});

  int Function() time;
  final int seekMs, durMs;

  /// موبايل مشغّله أسرع أو أبطأ شوي من الحقيقة.
  double wobble;
  final bool canSpeed;
  bool open = true;
  double pos = 0;
  double rate = 1;
  bool on = false;
  int busyUntil = 0;
  int seeks = 0;

  bool get buffering => time() < busyUntil;
  void advance(int dt) {
    if (open && on && !buffering) pos = min(durMs.toDouble(), pos + dt * rate * wobble);
  }

  @override
  PlayerSnap get snap => PlayerSnap(
        open: open, buffering: buffering, playing: on, ended: pos >= durMs, //
        posMs: pos.round(), durMs: durMs, speed: rate, at: time(),
      );
  @override
  void play() => on = true;
  @override
  void pause() => on = false;
  @override
  void seek(int ms) {
    seeks++;
    pos = ms.toDouble();
    busyUntil = time() + seekMs;
  }

  @override
  bool speed(double x) {
    if (canSpeed) rate = x;
    return canSpeed;
  }
}

/// الشبكة والموبايلين: وقت حقيقي واحد، وكل موبايل ساعته لحال.
class World {
  World({this.lat = 80, this.jitter = 60, this.loss = 0, this.skew = 987654, this.back = 0, int seed = 7, SimPlayer Function(int Function())? pb})
      : rnd = Random(seed) {
    pa = SimPlayer(() => t);
    this.pb = pb?.call(() => t + skew) ?? SimPlayer(() => t + skew);
    a = WatchSync(isCaller: true, now: () => t, send: (m) => _send(false, m), driver: pa, durationMs: 180000);
    b = WatchSync(isCaller: false, now: () => t + skew, send: (m) => _send(true, m), driver: this.pb, durationMs: 180000);
    a.events.listen(ea.add);
    b.events.listen(eb.add);
  }

  int t = 1000;

  /// [back]: تأخير زيادة باتجاه واحد بس (شبكة مش متساوية). [skew]: فرق الساعتين.
  int lat, jitter, skew, back;
  double loss;
  final Random rnd;
  late final WatchSync a, b;
  late final SimPlayer pa, pb;
  final ea = <WatchEvent>[], eb = <WatchEvent>[];
  final _net = <({int at, bool toA, String m})>[];
  bool up = false;
  int sent = 0;

  bool _send(bool toA, Map<String, dynamic> m) {
    if (!up) return false;
    sent++;
    if (rnd.nextDouble() < loss) return true;
    _net.add((at: t + lat + (toA ? back : 0) + rnd.nextInt(jitter + 1), toA: toA, m: jsonEncode(m)));
    return true;
  }

  void link(bool x) {
    up = x;
    if (!x) _net.clear();
    a.setLink(x);
    b.setLink(x);
  }

  void ready() {
    link(true);
    a.setMyStatus(WatchReady.ready);
    b.setMyStatus(WatchReady.ready);
  }

  void run(int ms, [void Function()? each]) {
    for (var i = 0; i < ms; i += 10) {
      t += 10;
      pa.advance(10);
      pb.advance(10);
      for (final p in _net.where((p) => p.at <= t).toList()) {
        _net.remove(p);
        (p.toA ? a : b).onMessage(jsonDecode(p.m) as Map<String, dynamic>);
      }
      if (t % 100 == 0) a.tick();
      if (t % 100 == 30) b.tick();
      each?.call();
    }
  }

  double get gap => (pa.pos - pb.pos).abs();

  void expectSame({required bool playing, double max = 500}) {
    expect(gap, lessThan(max), reason: 'a=${pa.pos} b=${pb.pos}');
    expect([pa.on, pb.on], [playing, playing]);
    expect([a.wantsPlay, b.wantsPlay], [playing, playing]);
  }
}

void main() {
  RasilConnection.autoStart = false;
  for (final c in [
    (lat: 20, jitter: 10, skew: 0),
    (lat: 80, jitter: 60, skew: 5000000),
    (lat: 300, jitter: 250, skew: 12345678),
    (lat: 150, jitter: 400, skew: 40),
  ]) {
    test('بلّش، وقّف، قدّم: الفرق أقل من نص ثانية (${c.lat}±${c.jitter})', () {
      for (var seed = 0; seed < 12; seed++) {
        final w = World(lat: c.lat, jitter: c.jitter, skew: c.skew, seed: seed)..ready();
        w.run(6000);
        w.expectSame(playing: true);
        var worst = 0.0;
        w.run(20000, () => worst = max(worst, w.gap));
        expect(worst, lessThan(500));
        w.b.pause();
        w.run(3000);
        w.expectSame(playing: false, max: 160);
        w.b.seekTo(90000);
        w.run(3000);
        w.expectSame(playing: false, max: 160);
        expect(w.pa.pos, 90000);
        w.a.play();
        w.run(6000);
        w.expectSame(playing: true);
        w.a.seekTo(30000);
        w.run(6000);
        w.expectSame(playing: true);
        expect(w.pa.pos, inInclusiveRange(30000, 37000));
      }
    });
  }

  test('مين عمل شو بيوصل صح عند التنين', () {
    final w = World()..ready();
    w.run(3000);
    w.b.pause();
    w.run(1000);
    expect(w.ea.last.mine, isFalse);
    expect(w.ea.last.act, WatchAct.pause);
    expect(w.eb.last.mine, isTrue);
  });

  test('التنين كبسوا بنفس اللحظة: صاحب الدعوة بيربح عند التنين، وما في ضياع', () {
    for (var seed = 0; seed < 20; seed++) {
      final w = World(seed: seed)..ready();
      w.run(5000);
      w.a.seekTo(50000);
      w.b.pause();
      w.run(5000);
      w.expectSame(playing: true);
      expect(w.pa.pos, greaterThan(50000));
      expect([w.a.lastActMine, w.b.lastActMine], [true, false]);
    }
  });

  test('ضياع ربع الرسائل: بتتصلّح لحالها', () {
    for (var seed = 0; seed < 10; seed++) {
      final w = World(loss: .25, seed: seed)..ready();
      w.run(9000);
      w.b.seekTo(70000);
      w.run(9000);
      w.expectSame(playing: true);
      expect(w.pa.pos, greaterThan(70000));
    }
  });

  test('واحد عم يحمّل: التنين بيوقفوا، وبيكمّلوا سوا', () {
    final w = World()..ready();
    w.run(6000);
    w.pb.busyUntil = w.pb.time() + 4000;
    w.run(2500);
    expect(w.pa.on, isFalse);
    expect(w.a.wait, WatchWait.peer);
    expect(w.b.wait, WatchWait.me);
    w.run(5000);
    w.expectSame(playing: true);
    expect(w.a.wait, WatchWait.none);
  });

  test('لسا ما نزّله: بينتظر، والتقدّم بيوصل، وأول ما يجهز بيبلّشوا', () {
    final w = World()..link(true);
    w.a.setMyStatus(WatchReady.ready);
    w.pb.open = false;
    w.b.setMyStatus(WatchReady.downloading, progress: 40);
    w.run(2000);
    expect([w.pa.on, w.a.wait, w.a.peerStatus, w.a.peerProgress], [false, WatchWait.peer, WatchReady.downloading, 40]);
    w.pb.open = true;
    w.b.setMyStatus(WatchReady.ready);
    w.run(5000);
    w.expectSame(playing: true);
  });

  test('راح للخلفية ورجع', () {
    final w = World()..ready();
    w.run(5000);
    w.b.setMyStatus(WatchReady.away);
    expect(w.pb.on, isFalse);
    w.run(2000);
    expect(w.pa.on, isFalse);
    expect(w.a.peerOnline, isFalse);
    w.b.setMyStatus(WatchReady.ready);
    w.run(5000);
    w.expectSame(playing: true);
  });

  test('انقطع النت ورجع: التنين وقفوا، وأوامر الانقطاع بتندمج، والساعة نطّت', () {
    final w = World()..ready();
    w.run(6000);
    w.link(false);
    w.run(500);
    expect([w.pa.on, w.pb.on], [false, false]);
    expect(w.a.wait, WatchWait.link);
    w.b.seekTo(100000);
    w.run(3000);
    w.skew -= 9000; // ساعة التاني وقفت ٩ ثواني (الموبايل نام)
    w.link(true);
    w.run(6000);
    w.expectSame(playing: true);
    expect(w.pa.pos, greaterThan(100000));
  });

  test('القناة «مفتوحة» بس ما في شي عم يوصل: بيوقفوا بعد ٦ ثواني', () {
    final w = World()..ready();
    w.run(5000);
    w.loss = 1;
    w.run(8000);
    expect([w.pa.on, w.pb.on], [false, false]);
    w.loss = 0;
    w.run(8000);
    w.expectSame(playing: true);
  });

  test('الشبكة أبطأ باتجاه واحد (٧٠٠ مقابل ١٠٠): لسا تحت نص ثانية', () {
    final w = World(lat: 100, back: 600)..ready();
    w.run(8000);
    var worst = 0.0;
    w.run(20000, () => worst = max(worst, w.gap));
    expect(worst, lessThan(500));
  });

  test('الساعة نطّت والقناة مفتوحة: بيرجعوا سوا', () {
    final w = World()..ready();
    w.run(8000);
    w.skew += 30000;
    w.run(20000);
    w.expectSame(playing: true);
  });

  test('مشغّل أسرع بـ ٢٪: بيتصحّح بالسرعة بلا ولا تقديم', () {
    final w = World(pb: (t) => SimPlayer(t, wobble: 1.02))..ready();
    w.run(6000);
    final s = w.pb.seeks;
    var worst = 0.0;
    w.run(100000, () => worst = max(worst, w.gap));
    expect(worst, lessThan(300));
    expect(w.pb.seeks, s);
  });

  test('فرق كبير: تقديم واحد أو اتنين، وبلا نط رايح جاي (حتى لو التقديم بطيء)', () {
    for (final seekMs in [50, 400, 1100]) {
      final w = World(pb: (t) => SimPlayer(t, seekMs: seekMs))..ready();
      w.run(9000);
      final s = w.pb.seeks;
      w.pb.pos -= 4000;
      w.run(12000);
      expect(w.gap, lessThan(500), reason: 'seekMs=$seekMs');
      expect(w.pb.seeks - s, inInclusiveRange(1, 3));
      final after = w.pb.seeks;
      w.run(30000);
      expect(w.pb.seeks, after);
    }
  });

  test('بلا دعم للسرعة: بيضل تحت نص ثانية تقريباً، والتقديم قليل', () {
    final w = World(pb: (t) => SimPlayer(t, wobble: 1.02, canSpeed: false))..ready();
    w.run(6000);
    final s = w.pb.seeks;
    var worst = 0.0;
    w.run(60000, () => worst = max(worst, w.gap));
    expect(worst, lessThan(750));
    expect(w.pb.seeks - s, lessThan(5));
  });

  test('نهاية الفيديو، وبعدها «من البداية»', () {
    final w = World()..ready();
    w.run(4000);
    w.a.seekTo(176000);
    w.run(9000);
    expect([w.a.ended, w.b.ended, w.a.wantsPlay], [true, true, false]);
    final s = w.pa.seeks + w.pb.seeks;
    w.run(5000);
    expect(w.pa.seeks + w.pb.seeks, s);
    w.b.toggle();
    w.run(4000);
    w.expectSame(playing: true);
    expect(w.pa.pos, lessThan(5000));
  });

  test('سحب الشريط بسرعة: التقديم مجمّع، وآخر موضع هو يلي بيربح', () {
    final w = World()..ready();
    w.run(5000);
    w.a.pause();
    w.run(1000);
    final before = w.eb.length;
    for (var i = 0; i < 100; i++) {
      w.a.seekTo(20000 + i * 500);
      w.run(10);
    }
    w.run(2000);
    expect(w.pb.pos, 69500);
    expect(w.eb.length - before, lessThanOrEqualTo(6));
  });

  test('الرسائل قليلة: أقل من ٥ بالثانية من الطرفين مع بعض', () {
    final w = World()..ready();
    w.run(5000);
    w.sent = 0;
    w.run(60000);
    expect(w.sent, lessThan(60 * 5));
  });

  group('طرف سيّئ النية', () {
    Map<String, dynamic> st([Map<String, dynamic> x = const {}]) => {
          't': 's', 'i': 1000000, 'q': 1, 'b': false, 'p': false, 'a': 1, 'm': 5000, 'o': true, 'v': 4, 'g': 0, 'x': 0, ...x, //
        };

    test('قيم غلط بكل حقل: ولا استثناء وولا تغيير', () {
      final w = World()..ready();
      w.run(5000);
      for (final f in ['t', 'i', 'q', 'b', 'p', 'a', 'm', 'o', 'v', 'g', 'x']) {
        for (final v in [
          null, 'x', -1, -999999999999, double.nan, double.infinity, 1.5, 9007199254740993, 1 << 62, [], {}, //
        ]) {
          w.a.onMessage(st({f: v}));
          w.run(50);
        }
      }
      expect(w.a.lastAct, WatchAct.play);
      expect(w.pa.on, isTrue);
      for (final m in <Map<String, dynamic>>[
        {}, {'t': 'zzz'}, {'t': 'p'}, {'t': 'o', 'n': 5, 'y': 1}, {'t': 'o', 'n': null, 'y': 1}, {'t': 'e', 'k': 99}, //
        {'t': 'e', 'k': double.nan}, {'t': 'p', 'n': double.infinity},
      ]) {
        w.a.onMessage(m);
        w.b.onMessage(m);
      }
      w.run(3000);
      w.expectSame(playing: true);
    });

    test('ما بيقدر يحكي باسمي ولا ينط برقم مجنون', () {
      final w = World()..ready();
      w.run(5000);
      w.a.onMessage(st({'b': true, 'q': 5}));
      w.a.onMessage(st({'q': 1 << 40}));
      expect(w.ea, isEmpty);
      expect(w.a.wantsPlay, isTrue);
    });

    test('موضع أكبر من الفيديو، ووقت انطلاق مجنون: محصورين', () {
      final w = World()..ready();
      w.run(5000);
      w.a.onMessage(st({'m': 86400000}));
      expect(w.a.positionMs, 180000);
      for (final h in [-(1 << 50), 1 << 50]) {
        w.b.onMessage(st({'b': true, 'q': 1, 'i': 2000000 + h.sign, 'p': true, 'r': true, 'h': h}));
        w.b.tick();
        expect(w.b.positionMs, inInclusiveRange(0, 180000));
      }
    });

    test('سيل رسائل: أوامر المشغّل بتضل محدودة', () {
      final w = World()..ready();
      w.run(5000);
      final s = w.pa.seeks;
      final e = w.ea.length;
      for (var i = 0; i < 5000; i++) {
        w.a.onMessage(st({'i': 1000000 + i, 'q': 1 + i, 'p': i.isEven, 'm': (i * 777) % 180000}));
        w.a.onMessage({'t': 'e', 'k': 1});
        if (i % 5 == 0) w.run(10);
      }
      expect(w.pa.seeks - s, lessThan(45)); // ١٠ ثواني × ٤ بالثانية
      expect(w.ea.length - e, lessThan(400));
    });

    test('التفاعلات محدودة بالإرسال والاستقبال', () {
      final w = World()..ready();
      w.run(2000);
      var got = 0;
      w.a.reactions.listen((_) => got++);
      final ok = [for (var i = 0; i < 20; i++) w.b.react(1)].where((x) => x).length;
      expect(ok, 4);
      w.run(1000);
      expect(got, 4);
      expect(w.b.react(-1), isFalse);
      expect(w.b.react(50), isFalse);
      for (var i = 0; i < 50; i++) {
        w.a.onMessage({'t': 'e', 'k': 0});
      }
      expect(got, lessThanOrEqualTo(10));
    });
  });

  test('ساعة نطّت (الموبايل نام): بيكتشفها وبيبلّش قياس جديد', () {
    final c = ClockSync();
    for (var i = 0; i < 5; i++) {
      c.add(i * 1000, i * 1000 + 5050, i * 1000 + 100);
    }
    expect(c.offset, 5000);
    c.add(6000, 6000 + 95100, 6200);
    expect(c.offset, 95000);
  });

  group('الشاشة', () {
    late FakePlayer player;
    late FakeLaila laila;
    late LiveLink mine;

    Future<void> wait(WidgetTester t, int ms) async {
      for (var i = 0; i < ms; i += 50) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> open(WidgetTester t,
        {Map<String, dynamic> info = const {'id': watchId},
        bool canOpen = true,
        Size size = const Size(360, 640),
        bool still = false}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      int now() => t.binding.clock.now().millisecondsSinceEpoch;
      final (a, b) = LiveLink.debugPair(LiveKind.watch, info: info);
      mine = a;
      player = FakePlayer(now, canOpen: canOpen);
      laila = FakeLaila(b, now);
      addTearDown(() {
        laila.timer.cancel();
        LiveLink.debugDeps(null);
      });
      await t.pumpWidget(MaterialApp(
        theme: RasilTheme.light(),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: still),
          child: Directionality(textDirection: TextDirection.rtl, child: w!),
        ),
        home: Builder(
          builder: (c) => Center(
            child: TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
                  builder: (_) => WatchScreen(link: a, info: info, player: player, now: now))),
              child: const Text('افتح'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('افتح'));
      await wait(t, 2500);
    }

    Future<void> end(WidgetTester t) async {
      laila.timer.cancel();
      await t.pumpWidget(const SizedBox());
      await wait(t, 1000);
    }

    testWidgets('بيبلّش لحاله، وإيقاف وتقديم من الطرفين', (t) async {
      FakeVault(t);
      await open(t);
      expect([player.on, laila.player.on], [true, true]);
      expect(find.text('متزامنان'), findsOneWidget);
      expect((player.pos - laila.player.pos).abs(), lessThan(200));
      laila.sync.pause();
      await wait(t, 800);
      expect([player.on, find.textContaining('ليلى: إيقاف الفيديو').evaluate().length], [false, 1]);
      await t.tap(find.byKey(const Key('watch-play')));
      await wait(t, 1500);
      expect([player.on, laila.player.on], [true, true]);
      expect(find.text('أنت: تشغيل الفيديو'), findsOneWidget);
      await t.tap(find.byKey(const Key('watch-seek')));
      await wait(t, 1500);
      expect(find.text('أنت: انتقال إلى 0:30'), findsOneWidget);
      expect(laila.player.pos, greaterThan(29000));
      await end(t);
    });

    testWidgets('ليلى لسا ما نزّلته، بعدين عم تنزّل، بعدين جاهزة', (t) async {
      FakeVault(t);
      await open(t);
      laila.sync.setMyStatus(WatchReady.missing);
      await wait(t, 500);
      expect(find.textContaining('بانتظار ليلى…'), findsOneWidget);
      expect(player.on, isFalse);
      laila.sync.setMyStatus(WatchReady.downloading, progress: 40);
      await wait(t, 500);
      expect(find.textContaining('40%'), findsOneWidget);
      laila.sync.setMyStatus(WatchReady.ready);
      await wait(t, 1500);
      expect(find.textContaining('بانتظار'), findsNothing);
      expect(player.on, isTrue);
      await end(t);
    });

    testWidgets('أنا ما نزّلته: زر تنزيل، وما بينفتح المشغّل', (t) async {
      FakeVault(t, state: 0);
      await open(t);
      expect(find.textContaining('تنزيل · 12.3 ميغا'), findsOneWidget);
      expect(find.text('1:00'), findsOneWidget);
      expect(find.text('إيقاف'), findsNothing);
      expect(player.opened, isNull);
      expect(laila.player.on, isFalse);
      await end(t);
    });

    testWidgets('انحذفت الرسالة (أو خلصت مدتها) بالنص: بيوقف وبينمسح الملف', (t) async {
      final v = FakeVault(t);
      await open(t);
      expect(player.on, isTrue);
      v.row = null;
      Messenger.instance.revision.value++;
      await wait(t, 500);
      expect(player.closed, isTrue);
      expect(find.text('لم يعد هذا الفيديو متوفراً لديك.'), findsOneWidget);
      expect(laila.player.on, isFalse);
      await end(t);
    });

    testWidgets('دعوة برقم رسالة غلط، أو من محادثة تانية، أو مش فيديو', (t) async {
      final v = FakeVault(t);
      for (final info in <Map<String, dynamic>>[
        {}, {'id': 5}, {'id': ''}, {'id': '../x'}, {'id': 'a' * 65}, {'id': 'غير موجود'}, {'id': 'other'}, //
      ]) {
        expect(await watchMessage(watchPeer, info), isNull, reason: '$info');
      }
      expect(await watchMessage(watchPeer, {'id': watchId}), isNotNull);
      expect(await watchMessage('g-1', {'id': watchId}), isNull);
      v.peer = 'someone-else';
      expect(await watchMessage(watchPeer, {'id': watchId}), isNull);
      v.peer = watchPeer;
      v.row!['mkind'] = 'image';
      expect(await watchMessage(watchPeer, {'id': watchId}), isNull);
      v.row!['mkind'] = 'video';
      v.row!['deleted'] = true;
      expect(await watchMessage(watchPeer, {'id': watchId}), isNull);
      await open(t);
      expect(player.opened, isNull);
      expect(find.text('لم يعد هذا الفيديو متوفراً لديك.'), findsOneWidget);
      await end(t);
    });

    testWidgets('الخلفية: بيوقف عند التنين وبيكمّل لما يرجع', (t) async {
      FakeVault(t);
      await open(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await wait(t, 300);
      expect(player.on, isTrue); // شريط الإشعارات مش طلعة
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(player.on, isFalse);
      await Future<void>.value();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(t, 2000);
      expect([player.on, laila.player.on], [true, true]);
      await end(t);
    });

    testWidgets('التفاعلات: بتطير عندي وعندها، ومحدودة، وبتختفي (وبلا حركة كمان)', (t) async {
      FakeVault(t);
      for (final still in [false, true]) {
        await open(t, still: still);
        final got = <int>[];
        laila.sync.reactions.listen(got.add);
        for (var i = 0; i < 10; i++) {
          await t.tap(find.byKey(const Key('watch-react-0')));
        }
        laila.sync.react(4);
        await t.pump(const Duration(milliseconds: 50));
        expect(got, [0, 0, 0, 0]);
        expect(find.text('❤️'), findsNWidgets(1 + 4));
        expect(find.text('🔥'), findsNWidgets(1 + 1));
        await wait(t, 2000);
        expect(find.text('❤️'), findsOneWidget);
        await end(t);
      }
    });

    testWidgets('الطلعة بتأكيد، وبتسكّر عند الطرف التاني، والمشغّل بينمسح', (t) async {
      FakeVault(t);
      await open(t);
      await t.tap(find.byTooltip('رجوع'));
      await wait(t, 500);
      await t.tap(find.text('متابعة المشاهدة'));
      await wait(t, 500);
      expect(mine.state.value, LiveState.open);
      await t.tap(find.byTooltip('رجوع'));
      await wait(t, 500);
      await t.tap(find.text('إنهاء'));
      await wait(t, 1000);
      expect(find.text('افتح'), findsOneWidget);
      expect(player.closed, isTrue);
      expect([mine.state.value, laila.link.state.value], [LiveState.closed, LiveState.closed]);
      expect(LiveLink.current.value, isNull);
      await end(t);
    });

    testWidgets('هي سكّرت: شاشة «انتهت» ورجوع بلا سؤال', (t) async {
      FakeVault(t);
      await open(t);
      await laila.link.close();
      await wait(t, 500);
      expect(find.text('انتهت المشاهدة'), findsOneWidget);
      expect(player.closed, isTrue);
      await t.tap(find.text('رجوع إلى المحادثة'));
      await wait(t, 600);
      expect(find.text('افتح'), findsOneWidget);
      await end(t);
    });

    testWidgets('انقطع الخط ورجع', (t) async {
      FakeVault(t);
      await open(t);
      mine.debugLine(LineState.down);
      laila.link.debugLine(LineState.down);
      await wait(t, 300);
      expect(find.textContaining('إعادة الربط'), findsOneWidget);
      expect(player.on, isFalse);
      mine.debugLine(LineState.up);
      laila.link.debugLine(LineState.up);
      await wait(t, 2500);
      expect([player.on, laila.player.on], [true, true]);
      await end(t);
    });

    testWidgets('ملء الشاشة والعرض: الأزرار بتختفي وبترجع باللمس، والرجوع بيطلع منه أول', (t) async {
      FakeVault(t);
      await open(t, size: const Size(640, 360));
      expect(find.byTooltip('إنهاء ملء الشاشة'), findsOneWidget);
      t.view.physicalSize = const Size(360, 640);
      await wait(t, 200);
      await t.tap(find.byTooltip('ملء الشاشة'));
      await wait(t, 5000);
      expect(find.byKey(const Key('watch-play')), findsNothing);
      await t.tapAt(const Offset(180, 320));
      await wait(t, 100);
      expect(find.byKey(const Key('watch-play')), findsOneWidget);
      await t.tap(find.byTooltip('رجوع'));
      await wait(t, 500);
      expect(find.text('تشاهدان معاً'), findsOneWidget);
      expect(find.text('إنهاء المشاهدة؟'), findsNothing);
      await end(t);
    });

    testWidgets('خط كبير وشاشة صغيرة: ما في طفح', (t) async {
      FakeVault(t);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, size: const Size(320, 560));
      t.view.physicalSize = const Size(560, 320);
      await wait(t, 300);
      await end(t);
    });
  });

  testWidgets('المحادثة: «مشاهدة معاً» عالفيديو بس، ومش بالمجموعات', (t) async {
    final v = FakeVault(t);
    Future<bool> has(String peer) async {
      v.peer = peer;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: ChatScreen(key: UniqueKey(), peer: peer, title: 'ليلى')));
      await t.pump(const Duration(milliseconds: 500));
      await t.longPress(find.textContaining('12.3 ميغا').first);
      await t.pump(const Duration(milliseconds: 500));
      return find.text('مشاهدة معاً').evaluate().isNotEmpty;
    }

    expect(await has(watchPeer), isTrue);
    expect(await has('g-11111111'), isFalse);
    v.row!['mstate'] = -2;
    v.peer = watchPeer;
    expect(canWatch((await watchMessage(watchPeer, {'id': watchId}))!, watchPeer), isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('المشغّل الحقيقي: قراءة قديمة ما بتغلب أمر أجدد، والتسكير بيمسح', (t) async {
    const ch = MethodChannel('app.rasil/watch');
    final log = <String>[];
    var playing = false;
    Object? slow;
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(ch, (c) async {
      log.add(c.method);
      if (c.method == 'play') playing = true;
      if (c.method == 'pause') playing = false;
      final r = {
        'tex': 3, 'ready': true, 'ended': false, 'playing': playing, 'pos': 1000, 'dur': 60000, 'speed': 1.0, //
        'w': 720, 'h': 1280, 'rot': 90, 'failed': false,
      };
      if (c.method == 'state' && slow == null) {
        slow = 1;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return r;
    });
    addTearDown(() => m.setMockMethodCallHandler(ch, null));
    final p = NativeWatchPlayer(() => t.binding.clock.now().millisecondsSinceEpoch);
    expect(await p.open(watchId), isTrue);
    expect([p.snap.open, p.aspect, p.view()], [true, 720 / 1280, isA<RotatedBox>()]);
    await t.pump(const Duration(milliseconds: 210)); // قراءة بطيئة طلعت
    p.play();
    expect(p.snap.playing, isTrue);
    await t.pump(const Duration(milliseconds: 150)); // ووصلت بعد الأمر
    expect(p.snap.playing, isTrue);
    p.seek(5000);
    expect([p.snap.buffering, p.snap.posMs], [true, 5000]);
    await t.pump(const Duration(milliseconds: 50));
    expect(p.snap.buffering, isFalse);
    await p.close();
    expect([log.last, p.snap.open, p.view()], ['close', false, null]);
    p.dispose();
  });
}

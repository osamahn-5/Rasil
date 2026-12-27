// موبايل ليلى الوهمي ومشغّل وهمي (لفحص شاشة المشاهدة ولصورها).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/live/watch_player.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/services/watch_sync.dart';

const watchPeer = '22222222-2222-4222-8222-222222222222';
const watchId = 'vid-1';

class FakePlayer extends WatchPlayer {
  FakePlayer(this.now, {this.canOpen = true, this.shape = 16 / 9, this.durMs = 60000});

  final int Function() now;
  final bool canOpen;
  final double shape;
  final int durMs;
  final calls = <String>[];
  String? opened;
  bool closed = false;
  double _pos = 0;
  int _at = 0;
  bool _on = false;

  int get pos {
    final t = now();
    if (_on) _pos = (_pos + t - _at).clamp(0, durMs).toDouble();
    _at = t;
    return _pos.round();
  }

  bool get on => _on;

  @override
  Future<bool> open(String id) async {
    calls.add('open');
    if (!canOpen) return false;
    opened = id;
    notifyListeners();
    return true;
  }

  @override
  PlayerSnap get snap => PlayerSnap(
      open: opened != null && !closed, playing: _on, ended: pos >= durMs, posMs: pos, durMs: durMs, at: now());
  @override
  double get aspect => opened == null ? 0 : shape;
  @override
  bool get failed => false;
  @override
  void play() {
    pos;
    _on = true;
  }

  @override
  void pause() {
    pos;
    _on = false;
  }

  @override
  void seek(int ms) {
    pos;
    _pos = ms.toDouble();
  }

  @override
  bool speed(double x) => true;
  @override
  Widget? view() => opened == null || closed ? null : const CustomPaint(painter: SeaPainter(), size: Size.infinite);
  @override
  Future<void> close() async {
    _on = false;
    closed = true;
  }
}

/// بحر وغروب وقارب، متل المعاينة المعتمدة.
class SeaPainter extends CustomPainter {
  const SeaPainter();

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3B69BB), Color(0xFFF3C487)],
        ).createShader(Offset.zero & s),
    );
    c.drawCircle(Offset(s.width * .7, s.height * .36), s.height * .09, Paint()..color = const Color(0xFFFFF1C4));
    c.drawRect(Rect.fromLTRB(0, s.height * .63, s.width, s.height), Paint()..color = const Color(0xFF2A6CAF));
    final x = s.width * .4, y = s.height * .7, u = s.height * .1;
    c.drawPath(Path()..addPolygon([Offset(x, y - u * 2.5), Offset(x + u * 1.25, y), Offset(x, y)], true),
        Paint()..color = const Color(0xFFFFFDF6));
    c.drawPath(
        Path()
          ..addPolygon(
              [Offset(x - u * 1.3, y), Offset(x + u * 1.5, y), Offset(x + u, y + u * .6), Offset(x - u, y + u * .6)], true),
        Paint()..color = const Color(0xFF8D3B2C));
    c.drawRect(Rect.fromLTRB(0, s.height * .78, s.width, s.height), Paint()..color = const Color(0xFF1C5086));
  }

  @override
  bool shouldRepaint(SeaPainter o) => false;
}

/// خزنة وهمية: رسالة فيديو وحدة. [row] بينبدّل من الفحص (null = ما في).
class FakeVault {
  FakeVault(WidgetTester t, {int state = 2, int w = 1280, int h = 720}) {
    row = {
      'id': watchId, 'peer': watchPeer, 'dir': 0, 'body': '', 'ts': 1766900000000, 'status': 1, 'pos': 1.0, //
      'mkind': 'video', 'mid': 'x', 'msize': 12900000, 'mw': w, 'mh': h, 'mdur': 60000, 'mstate': state,
    };
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), (c) async {
      final a = c.arguments as Map<Object?, Object?>?;
      return switch (c.method) {
        'messages' => [
            if (row != null && a!['peer'] == peer && (a['ids'] == null || (a['ids']! as List).contains(row!['id']))) row,
          ],
        'contact' => {'peer': a!['peer'], 'phone': '+963944000000', 'name': 'ليلى', 'verified': true, 'state': 1},
        _ => null,
      };
    });
    addTearDown(() => m.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
  }

  String peer = watchPeer;
  Map<String, Object?>? row;
}

/// ليلى: نفس محرّك المزامنة، عالطرف التاني من الخط.
class FakeLaila {
  FakeLaila(this.link, int Function() now) : player = FakePlayer(now) {
    player.opened = watchId;
    sync = WatchSync(isCaller: link.isCaller, now: now, send: link.send, driver: player, durationMs: 60000);
    link.messages.listen(sync.onMessage);
    link.state.addListener(() => sync.setLink(link.state.value == LiveState.open));
    sync
      ..setMyStatus(WatchReady.ready)
      ..setLink(true);
    timer = Timer.periodic(const Duration(milliseconds: 100), (_) => sync.tick());
  }

  final LiveLink link;
  final FakePlayer player;
  late final WatchSync sync;
  late final Timer timer;
}

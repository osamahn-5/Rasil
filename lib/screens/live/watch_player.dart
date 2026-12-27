import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/watch_sync.dart';

/// مشغّل شاشة المشاهدة. الحقيقي [NativeWatchPlayer]، وبالفحص واحد وهمي.
abstract class WatchPlayer extends ChangeNotifier implements WatchDriver {
  /// بيفتح فيديو الرسالة. false = ما انفتح.
  Future<bool> open(String id);

  /// الصورة نفسها (null = لسا).
  Widget? view();

  /// العرض على الطول (٠ = لسا ما منعرف).
  double get aspect;

  /// خطأ بالتشغيل.
  bool get failed;

  /// بيوقف وبيمسح النسخة المفكوكة.
  Future<void> close();
}

/// Media3 (WatchPlayer.kt) بيرسم على Texture.
class NativeWatchPlayer extends WatchPlayer {
  NativeWatchPlayer(this.now);

  static const _ch = MethodChannel('app.rasil/watch');

  final int Function() now;
  Timer? _poll;
  bool _asking = false;
  bool _gone = false;

  /// كل أمر إلو رقم: قراءة طلعت قبل الأمر ووصلت بعده بتكون قديمة، فمنكبّها.
  int _cmd = 0;
  int _seeking = 0;
  int? _tex;
  double _aspect = 0;
  int _turns = 0;
  bool _failed = false;
  bool _seen = false;
  PlayerSnap _s = const PlayerSnap();

  @override
  PlayerSnap get snap => _s;
  @override
  double get aspect => _aspect;
  @override
  bool get failed => _failed;

  Future<Map<Object?, Object?>?> _call(String m, [Map<String, Object?>? a]) async {
    try {
      return await _ch.invokeMethod<Map<Object?, Object?>>(m, a);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> open(String id) async {
    final m = await _call('open', {'id': id});
    // تسكّر وقت الفتح: «close» راحت أصلاً (gen بـ Kotlin)، وتانية ممكن تسكّر الجلسة يلي بعدها
    if (_gone || m == null) return false;
    _read(m, now(), now());
    _poll = Timer.periodic(const Duration(milliseconds: 200), (_) => _ask());
    return true;
  }

  Future<void> _ask() async {
    if (_asking || _gone) return;
    _asking = true;
    final c = _cmd, t = now();
    final m = await _call('state');
    _asking = false;
    if (m != null && c == _cmd && !_gone) _read(m, t, now());
  }

  Future<void> _do(String name, [Map<String, Object?>? a]) async {
    if (_gone) return;
    final c = ++_cmd, t = now();
    final m = await _call(name, a);
    if (name == 'seek') _seeking--;
    if (m != null && c == _cmd && !_gone) _read(m, t, now());
  }

  void _read(Map<Object?, Object?> m, int from, int to) {
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    final ready = m['ready'] == true;
    _seen = _seen || ready;
    _failed = m['failed'] == true;
    _tex = (m['tex'] as num?)?.toInt();
    final w = i('w'), h = i('h');
    if (w > 0 && h > 0) _aspect = w / h;
    _turns = (i('rot') ~/ 90) % 4;
    _s = PlayerSnap(
      open: _seen && !_failed,
      buffering: !ready || _seeking > 0,
      playing: m['playing'] == true,
      ended: m['ended'] == true,
      posMs: i('pos'),
      durMs: i('dur'),
      speed: (m['speed'] as num?)?.toDouble() ?? 1,
      at: (from + to) ~/ 2,
    );
    notifyListeners();
  }

  /// التغيير بيبيّن فوراً، قبل ما يرجع جواب أندرويد.
  void _now({bool? playing, bool? buffering, int? posMs, bool? ended}) {
    final t = now();
    final s = _s;
    _s = PlayerSnap(
      open: s.open,
      buffering: buffering ?? s.buffering,
      playing: playing ?? s.playing,
      ended: ended ?? s.ended,
      posMs: posMs ?? (s.playing && !s.buffering ? s.posMs + ((t - s.at) * s.speed).round() : s.posMs),
      durMs: s.durMs,
      speed: s.speed,
      at: t,
    );
  }

  @override
  void play() {
    _now(playing: true);
    _do('play');
  }

  @override
  void pause() {
    if (!_s.open) return;
    _now(playing: false);
    _do('pause');
  }

  @override
  void seek(int ms) {
    _seeking++;
    _now(buffering: true, posMs: ms, ended: false);
    _do('seek', {'ms': ms});
  }

  @override
  bool speed(double x) {
    _do('speed', {'x': x});
    return true;
  }

  @override
  Widget? view() {
    final t = _tex;
    if (t == null || !_seen) return null;
    final v = Texture(textureId: t);
    return _turns == 0 ? v : RotatedBox(quarterTurns: _turns, child: v);
  }

  @override
  Future<void> close() async {
    if (_gone) return;
    _gone = true;
    _poll?.cancel();
    _tex = null;
    _s = const PlayerSnap();
    await _call('close');
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

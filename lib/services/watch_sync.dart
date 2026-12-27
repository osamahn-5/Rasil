import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// المرحلة ٧.٤: مزامنة «مشاهدة معاً». منطق صافي (بلا شاشة ولا قناة ولا مشغّل)، والساعة بتنحقن.
///
/// - **الأمر** (شغّل/وقّف/روح لدقيقة): آخر واحد بيربح (رقم تسلسل)، وإذا تساووا بيربح يلي عمل الدعوة.
/// - **الانطلاق**: يلي عمل الدعوة بس بيقول «منبلّش من الثانية كذا بالوقت كذا»، ولما يكونوا
///   التنين جاهزين. هيك أمر المستخدم ما بيضيع أبداً بسبب توقيف مؤقت للتحميل.
/// - كل رسالة فيها **الحالة كلها**، فإذا ضاعت وحدة أو انقطع النت، الجاية بتصلّح لحالها.
/// - كل شي جاي من الطرف التاني غير موثوق: شكل وحدود ومعدّل، وولا استثناء.

/// جهوزية طرف. الترتيب بينبعت بالرسالة: ما ينغيّر.
enum WatchReady { opening, missing, downloading, gone, ready, away }

enum WatchAct { play, pause, seek }

/// ليش الفيديو واقف (للعرض).
enum WatchWait { none, link, me, peer }

/// شو صار ومين عمله.
class WatchEvent {
  const WatchEvent(this.mine, this.act, this.posMs);

  final bool mine;
  final WatchAct act;
  final int posMs;
}

/// حالة المشغّل المحلي. [at] = الوقت (بنفس ساعة المحرّك) يلي انقرا فيه [posMs].
class PlayerSnap {
  const PlayerSnap({
    this.open = false,
    this.buffering = false,
    this.playing = false,
    this.ended = false,
    this.posMs = 0,
    this.durMs = 0,
    this.speed = 1,
    this.at = 0,
  });

  final bool open, buffering, playing, ended;
  final int posMs, durMs, at;
  final double speed;
}

/// يلي بيشغّل الفيديو فعلياً.
abstract interface class WatchDriver {
  PlayerSnap get snap;
  void play();
  void pause();
  void seek(int ms);

  /// false = ما بيعرف يغيّر السرعة (وقتها منصحّح بالتقديم بس).
  bool speed(double x);
}

/// فرق الساعة مع الطرف التاني (متل NTP): منسأل «كم الساعة؟» ومناخد أسرع جواب.
class ClockSync {
  final List<({int rtt, double off})> _s = [];

  bool get ready => _s.isNotEmpty;
  ({int rtt, double off}) get _best => _s.reduce((a, b) => b.rtt < a.rtt ? b : a);

  /// ساعته ناقص ساعتي.
  double get offset => ready ? _best.off : 0;
  int get rtt => ready ? _best.rtt : 300;

  void add(int sent, int remote, int got) {
    final rtt = got - sent;
    if (rtt < 0 || rtt > 10000) return;
    final off = remote - (sent + got) / 2;
    // الفرق الحقيقي دايماً ضمن ±نص الرحلة. إذا تناقضوا: وحدة من الساعتين نطّت (الموبايل نام)
    if (ready && (off - _best.off).abs() > (rtt + _best.rtt) / 2 + 30) _s.clear();
    _s.add((rtt: rtt, off: off));
    if (_s.length > 12) _s.removeAt(0);
  }

  void clear() => _s.clear();
}

/// حد للمعدّل: [burst] دفعة وحدة، و[perSec] بالثانية.
class RateGate {
  RateGate(this.burst, this.perSec) : _left = burst.toDouble();

  final int burst, perSec;
  double _left;
  int? _at;

  bool take(int now) {
    _left = math.min(burst.toDouble(), _left + math.max(0, now - (_at ?? now)) * perSec / 1000);
    _at = now;
    if (_left < 1) return false;
    _left--;
    return true;
  }
}

const _maxPos = 24 * 3600 * 1000;
const _maxClock = 1 << 50;

int? _int(Object? v, int lo, int hi) => v is int && v >= lo && v <= hi ? v : null;

class WatchSync extends ChangeNotifier {
  WatchSync({
    required this.isCaller,
    required this.now,
    required this.send,
    required this.driver,
    int durationMs = 0,
  }) : _dur = durationMs.clamp(0, _maxPos);

  /// أنا يلي عملت الدعوة (بيربح بالتعادل، وهو يلي بيعطي إشارة الانطلاق).
  final bool isCaller;

  /// ملي ثانية من ساعة ما بترجع لورا (مش ساعة الموبايل).
  final int Function() now;
  final bool Function(Map<String, dynamic>) send;
  final WatchDriver driver;

  static const reactionCount = 5;
  static const freshMs = 6000;
  static const maxDriftMs = 500;

  final clock = ClockSync();
  final _events = StreamController<WatchEvent>.broadcast(sync: true);
  final _reactions = StreamController<int>.broadcast(sync: true);
  Stream<WatchEvent> get events => _events.stream;

  /// تفاعلات الطرف التاني (رقم الرمز).
  Stream<int> get reactions => _reactions.stream;

  int _dur;

  // الأمر الحالي: بيبلّش «شغّل من الأول» عند التنين
  int _q = 0;
  bool _byCaller = true;
  bool _play = true;
  WatchAct _act = WatchAct.play;

  // الانطلاق: _on = ماشي من _sm بالوقت _at (ساعة صاحب الدعوة)، وإلا واقف عند _sm
  bool _on = false;
  int _sm = 0;
  int _at = 0;
  int _runChanged = -1000;

  // أنا
  WatchReady _me = WatchReady.opening;
  int _myProgress = 0;
  bool _ok = false;
  int? _bufSince;
  int _seekTries = 0;
  int _seekTarget = -1;
  int _lastSeek = -1000;

  // تصحيح الفرق
  int _corrAfter = 0;
  int _corrAt = -100000;
  int _corrGap = 2000;
  int _lat = 150;
  bool _measuring = false;
  double _speed = 1;

  // الطرف التاني
  bool _link = false;
  int _heard = -100000;
  int _peerI = 0;
  int _peerQ = -1;
  bool _peerBy = true;
  bool _peerOkFlag = false;
  int _peerPos = 0;
  WatchReady _peer = WatchReady.opening;
  int _peerProgress = 0;

  // الإرسال
  int _i = 0;
  bool _dirty = true;
  int _lastSend = -100000;
  final Map<int, int> _pings = {};
  int _pingId = 0;
  int _pingBurst = 0;
  int _nextPing = 0;
  int? _pendingSeek;
  int _lastUserSeek = -1000;
  int? _waitSince;
  final _in = RateGate(60, 30);
  final _reactIn = RateGate(6, 3);
  final _reactOut = RateGate(4, 2);
  bool _closed = false;

  // ───────────── للعرض ─────────────

  int get durationMs => _dur;

  /// المدة المكتوبة بالرسالة، لحتى المشغّل يفتح ويعطي الحقيقية.
  void hintDuration(int ms) {
    if (_dur == 0) _dur = ms.clamp(0, _maxPos);
  }

  /// المستخدم بدّه إياه يمشي (حتى لو ناطرين حدا).
  bool get wantsPlay => _play && !ended;
  bool get ended => _dur > 0 && _pendingSeek == null && _line(now()) >= _dur;

  /// ماشي فعلاً عند التنين.
  bool get running => _on && _connected(now()) && !ended;
  int get positionMs => _pendingSeek ?? _line(now());
  WatchReady get peerStatus => _peer;
  int get peerProgress => _peerProgress;
  bool get peerOnline => _connected(now()) && _peer != WatchReady.away;
  WatchAct get lastAct => _act;
  bool get lastActMine => _byCaller == isCaller;
  bool get touched => _q > 0;

  WatchWait get wait {
    final t = now();
    if (!_connected(t)) return WatchWait.link;
    if (_me != WatchReady.ready) return WatchWait.me;
    if (_peer != WatchReady.ready) return WatchWait.peer;
    // وقفات الانطلاق العادية (أقل من نص ثانية) ما منكتب عنها شي
    if (_waitSince == null || t - _waitSince! < 500) return WatchWait.none;
    return _ok ? WatchWait.peer : WatchWait.me;
  }

  // ───────────── أوامر المستخدم ─────────────

  void toggle() => _play && !ended ? pause() : play();

  void play() {
    final p = ended ? 0 : positionMs;
    _mine(true, p, WatchAct.play);
  }

  void pause() => _mine(false, positionMs, WatchAct.pause);

  /// التقديم مجمّع: إذا إجا سيل، بينبعت آخر واحد بس (كل ٣٠٠ ملي ثانية بالكتير).
  void seekTo(int ms) {
    _pendingSeek = ms.clamp(0, _dur > 0 ? _dur : _maxPos);
    _flushSeek(now());
    _changed();
  }

  /// بيرجّع false إذا كتّرنا بسرعة أو القناة مسكّرة.
  bool react(int k) {
    final t = now();
    if (k < 0 || k >= reactionCount || !_connected(t) || !_reactOut.take(t)) return false;
    return send({'t': 'e', 'k': k});
  }

  void setMyStatus(WatchReady s, {int progress = 0}) {
    progress = progress.clamp(0, 100);
    if (s == _me && progress == _myProgress) return;
    if (s != _me) _seekTries = 0;
    _me = s;
    _myProgress = progress;
    // انتقلت للخلفية: ما بيضل عم يحكي لحاله
    if (s != WatchReady.ready) driver.pause();
    _dirty = true;
    tick();
  }

  /// القناة مفتوحة أو مقطوعة.
  void setLink(bool open) {
    if (open == _link) return;
    final t = now();
    if (!open) _freeze(t);
    _link = open;
    _heard = -100000;
    _pings.clear();
    if (open) {
      // يمكن الموبايل نام: منقيس الساعة من جديد
      clock.clear();
      _pingBurst = 6;
      _nextPing = 0;
      _dirty = true;
      _lastSend = -100000;
    }
    tick();
  }

  // ───────────── النبضة (كل ١٠٠ ملي ثانية) ─────────────

  void tick() {
    if (_closed) return;
    final t = now();
    final s = driver.snap;
    if (s.open && s.durMs > 0) _dur = s.durMs.clamp(0, _maxPos);
    _flushSeek(t);
    _updateOk(t, s);
    if (isCaller) {
      _lead(t);
    } else if (!_connected(t)) {
      _freeze(t); // ما عم نسمع شي: ما منضل ماشيين لحالنا
    }
    _drive(t, s);
    final waiting = wantsPlay && !_on;
    _waitSince = waiting ? _waitSince ?? t : null;
    if (_link) {
      if (t >= _nextPing) _ping(t);
      if ((_dirty && t - _lastSend >= 100) || t - _lastSend >= 1000) _flush(t);
    }
    _changed();
  }

  bool _connected(int t) => _link && t - _heard < freshMs;

  int _line(int t) {
    if (!_on) return _sm;
    final int v = _sm + math.max(0, t - _startAt());
    return _dur > 0 ? math.min(v, _dur) : math.min(v, _maxPos);
  }

  /// وقت الانطلاق بساعتي أنا.
  int _startAt() => isCaller ? _at : (_at - clock.offset).round();

  void _freeze(int t) {
    if (!_on) return;
    _sm = _line(t);
    _on = false;
    _runChanged = t;
    _dirty = true;
  }

  void _updateOk(int t, PlayerSnap s) {
    _bufSince = s.open && s.buffering ? _bufSince ?? t : null;
    // وهو ماشي: وقفة صغيرة (أو تقديم للتصحيح) ما بتوقّف الطرف التاني
    final grace = _on ? (t - _corrAt < 1500 ? 1500 : 700) : 0;
    final settled = _on || _seekTries >= 3 || (s.posMs - _sm).abs() <= 150 || (s.ended && _sm >= _dur - 300);
    final ok = _me == WatchReady.ready &&
        s.open &&
        settled &&
        (isCaller || clock.ready) &&
        !(_bufSince != null && t - _bufSince! >= grace);
    if (ok != _ok) {
      _ok = ok;
      _dirty = true;
    }
  }

  /// صاحب الدعوة: متى منمشي ومتى منوقف نستنّى.
  void _lead(int t) {
    final peerOk = _connected(t) && _peerOkFlag && _peerQ == _q && _peerBy == _byCaller;
    if (!_play || t - _runChanged < 250) return;
    if (!_on && _ok && peerOk && !ended) {
      _on = true;
      _at = t + (clock.rtt * 0.75 + 80).round().clamp(120, 800);
      _runChanged = t;
      _dirty = true;
    } else if (_on && !(_ok && peerOk) && !ended) {
      var p = _line(t);
      // منرجع للي وقف قبل (إذا كلامه منطقي)
      if (!_ok) {
        p = math.min(p, math.max(driver.snap.posMs, p - 5000));
      } else if (_connected(t) && _peerPos < p && _peerPos > p - 5000) {
        p = _peerPos;
      }
      _freeze(t);
      _sm = p;
    }
  }

  void _drive(int t, PlayerSnap s) {
    if (!s.open) return;
    final live = _connected(t) && _me == WatchReady.ready && (isCaller || clock.ready);
    final want = live && _on && !s.ended && _startAt() - t <= 50;
    if (!want) {
      if (s.playing) driver.pause();
      _setSpeed(1);
      _measuring = false;
      if (!live || (s.ended && _on)) return;
      // واقفين: منروح لنفس اللقطة بالضبط (٣ محاولات بالكتير لكل موضع)
      final target = _line(t);
      if (target != _seekTarget) {
        _seekTarget = target;
        _seekTries = 0;
      }
      if (!s.buffering &&
          (s.posMs - _seekTarget).abs() > 150 &&
          !(s.ended && _seekTarget >= _dur - 300) &&
          _seekTries < 3 &&
          t - _lastSeek >= 250) {
        _seekTries++;
        _seek(t, _seekTarget);
      }
      return;
    }
    if (!s.playing) driver.play();
    _correct(t, s);
  }

  void _seek(int t, int ms) {
    _lastSeek = t;
    driver.seek(ms.clamp(0, _dur > 0 ? _dur : _maxPos));
  }

  /// فرق كبير: تقديم (مع مهلة بتكبر حتى ما نضل ننط). فرق صغير: سرعة ألطف من أنها تنلاحظ.
  void _correct(int t, PlayerSnap s) {
    if (s.buffering || !s.playing) return;
    final target = _line(t);
    final drift = s.posMs + s.speed * math.max(0, t - s.at) - target;
    final abs = drift.abs();
    if (_measuring) {
      // قديش بياخد التقديم على هالموبايل؟ منتعلّم لنوصل بالضبط المرة الجاية
      _measuring = false;
      _lat = (_lat - drift.round()).clamp(0, 2500);
    }
    if (t - _corrAt > 10000) _corrGap = 2000;
    final last = _dur > 0 && _dur - target < 1000;
    if (abs > (last ? 1000 : maxDriftMs) && t >= _corrAfter) {
      if (t - _corrAt < 10000) _corrGap = math.min(_corrGap * 2, 16000);
      _corrAt = t;
      _corrAfter = t + _corrGap;
      _measuring = true;
      _setSpeed(1);
      _seek(t, target >= _dur && _dur > 0 ? _dur : target + _lat);
      return;
    }
    if (last || abs < 25) {
      _setSpeed(1);
    } else if (abs > 80 || _speed != 1) {
      final k = abs > maxDriftMs ? 0.1 : (abs / 5000).clamp(0.02, 0.05);
      _setSpeed(1 - drift.sign * k);
    }
  }

  void _setSpeed(double x) {
    if (x != 1 && _speed != 1 && (x - _speed).abs() < 0.01) return;
    if (x == _speed) return;
    if (driver.speed(x)) _speed = x;
  }

  // ───────────── الأوامر والدمج ─────────────

  void _mine(bool p, int pos, WatchAct a) {
    _pendingSeek = null;
    _apply(_q + 1, isCaller, p, pos, a);
    tick();
  }

  void _flushSeek(int t) {
    final p = _pendingSeek;
    if (p == null || t - _lastUserSeek < 300) return;
    _pendingSeek = null;
    _lastUserSeek = t;
    _apply(_q + 1, isCaller, _play, p, WatchAct.seek);
  }

  void _apply(int q, bool byCaller, bool p, int pos, WatchAct a) {
    _q = q;
    _byCaller = byCaller;
    _play = p;
    _act = a;
    _on = false;
    _sm = pos.clamp(0, _dur > 0 ? _dur : _maxPos);
    _seekTries = 0;
    _seekTarget = _sm;
    _corrAfter = 0;
    _runChanged = -1000;
    _dirty = true;
    _ok = false;
    if (!_events.isClosed) _events.add(WatchEvent(byCaller == isCaller, a, _sm));
  }

  // ───────────── القناة ─────────────

  void _ping(int t) {
    final id = ++_pingId;
    if (_pings.length >= 16) _pings.remove(_pings.keys.first);
    if (send({'t': 'p', 'n': id})) _pings[id] = t;
    _nextPing = t + (_pingBurst > 0 ? 250 : 2000);
    if (_pingBurst > 0) _pingBurst--;
  }

  void _flush(int t) {
    _lastSend = t;
    final ok = send({
      't': 's', 'i': ++_i, 'q': _q, 'b': _byCaller, 'p': _play, 'a': _act.index, 'm': _sm, //
      'o': _ok, 'v': _me.index, 'g': _myProgress, 'x': driver.snap.posMs.clamp(0, _maxPos),
      if (isCaller) ...{'r': _on, 'h': _at},
    });
    if (ok) _dirty = false;
  }

  /// رسالة من الطرف التاني. أي شي غلط بالشكل أو الحدود: منتجاهله كله.
  void onMessage(Map<String, dynamic> m) {
    if (_closed) return;
    final t = now();
    if (!_in.take(t)) return;
    switch (m['t']) {
      case 'p':
        final n = _int(m['n'], 0, _maxClock);
        if (n != null) send({'t': 'o', 'n': n, 'y': t});
      case 'o':
        final sent = _pings.remove(_int(m['n'], 0, _maxClock));
        final y = _int(m['y'], 0, _maxClock);
        if (sent != null && y != null) clock.add(sent, y, t);
      case 'e':
        final k = _int(m['k'], 0, reactionCount - 1);
        if (k != null && _reactIn.take(t)) _reactions.add(k);
      case 's':
        _onState(m, t);
    }
  }

  void _onState(Map<String, dynamic> m, int t) {
    final i = _int(m['i'], 1, _maxClock);
    final q = _int(m['q'], 0, _maxClock);
    final pos = _int(m['m'], 0, _maxPos);
    final x = _int(m['x'], 0, _maxPos);
    final a = _int(m['a'], 0, WatchAct.values.length - 1);
    final v = _int(m['v'], 0, WatchReady.values.length - 1);
    final g = _int(m['g'], 0, 100);
    final b = m['b'], p = m['p'], o = m['o'];
    if (i == null || q == null || pos == null || x == null || a == null || v == null || g == null) return;
    if (b is! bool || p is! bool || o is! bool) return;
    final r = m['r'], h = _int(m['h'], -_maxClock, _maxClock);
    if (!isCaller && (r is! bool || h == null)) return;
    if (i <= _peerI) return; // قديمة أو مكررة
    final newer = q > _q || (q == _q && b && !_byCaller);
    // أمر جديد لازم يكون منه هو (ما بيقدر يحكي باسمي)، وبلا قفزة مجنونة بالرقم
    if (newer && (b == isCaller || q > _q + 10000)) return;
    _peerI = i;
    _heard = t;
    _peerQ = q;
    _peerBy = b;
    _peer = WatchReady.values[v];
    _peerProgress = g;
    _peerPos = x;
    _peerOkFlag = o && _peer == WatchReady.ready;
    if (newer) {
      _pendingSeek = null;
      _apply(q, b, p, pos, WatchAct.values[a]);
    }
    // إشارة الانطلاق: من صاحب الدعوة بس، ولنفس الأمر بس
    if (!isCaller && q == _q && b == _byCaller) {
      final run = r == true && _play;
      if (run != _on || (run && h != _at) || pos != _sm) _dirty = true;
      _on = run;
      _at = h!;
      _sm = _dur > 0 ? math.min(pos, _dur) : pos;
    }
    _changed();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _events.close();
    _reactions.close();
    super.dispose();
  }
}

/// آخر الأحداث للعرض (محدودة العدد، والمكرر ورا بعضه بينبدل).
class WatchFeed {
  final Queue<WatchEvent> _q = Queue();
  Iterable<WatchEvent> get items => _q;

  void add(WatchEvent e) {
    if (_q.isNotEmpty && _q.last.mine == e.mine && _q.last.act == e.act) _q.removeLast();
    _q.add(e);
    while (_q.length > 3) {
      _q.removeFirst();
    }
  }
}

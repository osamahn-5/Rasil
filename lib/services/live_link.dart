import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/session.dart';
import 'calls.dart';
import 'chat_store.dart';
import 'group_calls.dart';

/// القناة المباشرة (المرحلة ٧.٣ و٧.٤): خط بيانات بين موبايلين للسبورة والمشاهدة.
///
/// الأمان:
/// - الدعوة وعناوين الشبكة ومفاتيح DTLS بتمرق بجلسة سيغنال (نفس ظرف المكالمات)، فالسيرفر
///   ما بيقراها ولا بيبدّلها. والبيانات نفسها DTLS بين الموبايلين.
/// - عنوان الشبكة ما بينبعت إلا بعد القبول: الدعوة فاضية منه.
/// - جهة اتصال مقبولة بس (السيرفر وKotlin بيرفضوا الغريب والمحظور ويلي تغيّر رمزه).
/// - كل شي من الطرف التاني غير موثوق: الحجم والمعدّل محدودين، والـ SDP لازم يكون بيانات بس
///   (بلا صوت ولا صورة، لحتى ما حدا يشغّل صوت عنّا بلا مكالمة).
///
/// الكلفة: دعوة + قبول (فيه العرض) + جواب = ٣ إشارات. TURN بينطلب بس بعد القبول.
///
/// الإشارة: {k:'live', op, sid, …} وما فيها `cid`، فالنسخ القديمة بتتجاهلها بكل الحالات:
/// CallService.onSignal بيرجع لأنو ما في cid، وPush.kt بيرنّ بس إذا k == 'offer'.
///
/// مع المكالمات: وأنا بمكالمة، الدعوة جوابها «مشغول». وإذا رديت على مكالمة (أو اتصلت) والجلسة
/// مفتوحة، المكالمة إلها الأولوية والجلسة بتسكّر.
enum LiveKind { board, watch }

enum LiveState { inviting, ringing, connecting, open, reconnecting, closed }

class LiveInvite {
  LiveInvite({required this.peer, required this.sid, required this.kind, this.info = const {}, DateTime? expires})
      : expires = expires ?? DateTime.now().add(LiveLink.inviteFor);

  final String peer, sid;
  final LiveKind kind;

  /// صغيرة (٥١٢ بايت)، ومن الطرف التاني: لازم تنفحص.
  final Map<String, dynamic> info;
  final DateTime expires;
}

/// حالة الخط يلي تحت (اتصال WebRTC واحد).
enum LineState { up, down, dead }

/// خط بيانات واحد. الحقيقي [_RtcLine]، وبالفحص واحد وهمي.
abstract class LiveLine {
  void Function(LineState s)? onState;
  void Function(String text)? onText;

  Future<String> offer({bool restart = false});
  Future<String> answer(String offer);
  Future<void> accept(String answer);

  /// كم بايت لسا ناطر ينبعت.
  int get buffered;
  void send(String text);
  Future<void> close();
}

/// كل شي برّاني (إشارات، شبكة، مكالمات، حساب). بينبدّل بالفحص.
abstract class LiveDeps {
  Future<bool> signal(String peer, Map<String, Object?> sig, {bool wake = false});
  Future<LiveLine> line();

  /// جهة اتصال مقبولة، ورمز الأمان ما تغيّر؟
  Future<bool> reachable(String peer);

  /// بمكالمة فعلاً (بينسكّر الخط) / بمكالمة أو عم يرنّ (ما منبلّش جديد).
  bool get inCall;
  bool get callBusy;
  Listenable get callChanges;
  String get account;
  DateTime now() => DateTime.now();
}

class LiveLink {
  LiveLink._(this.peer, this.kind, this.sid, this.info, this._caller);

  static const inviteFor = Duration(seconds: 45);
  static const connectFor = Duration(seconds: 35);
  static const reconnectFor = Duration(seconds: 30);
  static const beatEvery = Duration(seconds: 4);
  static const silentFor = Duration(seconds: 13);
  static const maxMessage = 32 * 1024;
  static const maxInfo = 512;
  static const _maxSdp = 24 * 1024;
  static const _maxBuffered = 512 * 1024;

  static LiveDeps _deps = _RealDeps();
  static final _invites = StreamController<LiveInvite>.broadcast();
  static final _current = ValueNotifier<LiveLink?>(null);
  static final _pending = ValueNotifier<LiveInvite?>(null);
  static Timer? _pendingTimer;
  static final Map<String, _Bucket> _inviteRate = {};

  static Stream<LiveInvite> get invites => _invites.stream;

  /// جلسة وحدة بس بنفس الوقت.
  static ValueListenable<LiveLink?> get current => _current;

  /// الدعوة يلي ناطرة جواب (للشريط). بترجع null لما تخلص مدتها أو تنلغى.
  static ValueListenable<LiveInvite?> get pending => _pending;

  final String peer;
  final LiveKind kind;
  final Map<String, dynamic> info;
  String sid;
  bool _caller;

  /// أنا يلي دعيت؟ (ثابتة من أول ما تصير الحالة connecting، وعكسها دايماً عند الطرف التاني)
  bool get isCaller => _caller;

  final _state = ValueNotifier(LiveState.inviting);
  ValueListenable<LiveState> get state => _state;

  String? _why;

  /// declined, busy, no_answer, failed, left
  String? get closeReason => _why;

  LiveLine? _line;
  Timer? _timer; // مهلة الحالة الحالية
  Timer? _beat;
  Timer? _retry;
  int _gen = 0;
  int _seen = 0; // آخر عرض انردّ عليه
  bool _busyOffer = false;
  String _account = '';
  DateTime _heard = DateTime.fromMillisecondsSinceEpoch(0);
  late final _Bucket _inCount = _Bucket(1200, 60), _inBytes = _Bucket(4 << 20, 256 << 10);
  late final _Bucket _outCount = _Bucket(600, 40);
  final List<Map<String, dynamic>> _early = [];

  late final StreamController<Map<String, dynamic>> _messages = StreamController.broadcast(onListen: () {
    // يلي وصل قبل ما الشاشة تسمع
    final e = List.of(_early);
    _early.clear();
    scheduleMicrotask(() {
      for (final m in e) {
        if (!_messages.isClosed) _messages.add(m);
      }
    });
  });

  /// JSON مفحوص الحجم والمعدّل. الشكل نفسه غير موثوق.
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  bool get _closed => _state.value == LiveState.closed;

  // ───────────── دعوة وقبول ─────────────

  /// ما بترمي خطأ أبداً: إذا ما زبطت بترجع مسكّرة ومعها [closeReason].
  static Future<LiveLink> invite(String peer, LiveKind kind, {Map<String, dynamic> info = const {}}) async {
    final p = _pending.value;
    // هو داعيني لنفس الشي أصلاً: منقبل بدل ما ندعي بعض
    if (p != null && p.peer == peer && p.kind == kind && _sameInfo(p.info, info)) return accept(p);
    final l = LiveLink._(peer, kind, _newSid(), info, true);
    if (_current.value != null || _deps.callBusy) return l.._end('busy');
    if (!_uuid.hasMatch(peer) || !_smallInfo(info)) return l.._end('failed');
    l._begin(inviteFor, 'no_answer');
    unawaited(() async {
      final ok = await _deps.reachable(peer) &&
          !l._closed &&
          await l._signal({'op': 'inv', 'kind': kind.name, 'info': info}, wake: true);
      if (l._closed) return;
      if (!ok) {
        l._end('failed');
      } else if (l._state.value == LiveState.inviting) {
        l._state.value = LiveState.ringing;
      }
    }());
    return l;
  }

  static Future<LiveLink> accept(LiveInvite i) async {
    // كبسة تانية على نفس الدعوة: نفس الجلسة، وما منبعت شي
    final same = _current.value;
    if (same != null && same.sid == i.sid) return same;
    _drop(i.sid);
    final l = LiveLink._(i.peer, i.kind, i.sid, i.info, false);
    if (_current.value != null || _deps.callBusy) return l.._end('busy', tell: 'busy');
    if (!_deps.now().isBefore(i.expires)) return l.._end('no_answer');
    l._begin(connectFor, 'failed');
    l._state.value = LiveState.connecting;
    unawaited(l._sendOffer('acc'));
    return l;
  }

  static Future<void> decline(LiveInvite i) async {
    if (_pending.value?.sid != i.sid) return; // انقبلت أو انرفضت أو خلصت
    _drop(i.sid);
    try {
      await _deps.signal(i.peer, {'k': 'live', 'op': 'end', 'sid': i.sid, 'why': 'declined'});
    } catch (_) {}
  }

  /// بترجع false إذا الخط مش مفتوح، أو المخزن مليان، أو الرسالة كبيرة.
  /// (بـ reconnecting بترجع false: ابعت الحالة كاملة لما ترجع open)
  bool send(Map<String, dynamic> m) {
    final line = _line;
    if (_state.value != LiveState.open || line == null || m.containsKey('_')) return false;
    try {
      final s = jsonEncode(m);
      if (s.length > maxMessage || (s.length * 3 > maxMessage && utf8.encode(s).length > maxMessage)) return false;
      if (line.buffered + s.length > _maxBuffered || !_outCount.take(1, _deps.now())) return false;
      line.send(s);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// بيسكّر من الطرفين.
  Future<void> close() async => _end('left', tell: 'left');

  /// انحظر أو انحذف: الجلسة معه بتوقف.
  static void dropPeer(String peer) {
    if (_pending.value?.peer == peer) _drop(_pending.value!.sid);
    final c = _current.value;
    if (c != null && c.peer == peer) c._end('left', tell: 'left');
  }

  /// تبدّل الحساب أو انمسح: كل شي بيوقف.
  static void reset() {
    _setPending(null);
    _inviteRate.clear();
    _current.value?._end('left', tell: 'left');
  }

  // ───────────── إشارات واصلة ─────────────

  /// من CallService (إشارة مفكوكة). [age]: كم صار إلها ناطرة (وصلت بالخلفية).
  static Future<void> onSignal(String from, Map<String, dynamic> sig, {Duration age = Duration.zero}) async {
    try {
      final sid = sig['sid'];
      if (sid is! String || !_sidRe.hasMatch(sid)) return;
      final c = _current.value;
      final mine = c != null && c.sid == sid && c.peer == from ? c : null;
      switch (sig['op']) {
        case 'inv':
          _onInvite(from, sid, sig, age);
        case 'acc':
          final sdp = _sdp(sig['sdp']);
          if (mine == null) {
            // قبول لدعوة خلصت: منخبّره ليسكّر فوراً
            if (_rate(from)) await _deps.signal(from, {'k': 'live', 'op': 'end', 'sid': sid, 'why': 'left'});
          } else if (mine._caller && (mine._state.value == LiveState.ringing || mine._state.value == LiveState.inviting)) {
            if (sdp == null) return mine._end('failed', tell: 'failed');
            mine._arm(connectFor, 'failed');
            mine._state.value = LiveState.connecting;
            await mine._sendAnswer(sdp, 0);
          }
        case 'ans':
          final sdp = _sdp(sig['sdp']);
          if (mine != null && !mine._caller && sdp != null && sig['n'] == mine._gen) await mine._line?.accept(sdp);
        case 're':
          if (mine == null || !mine._live) return;
          final n = sig['n'], sdp = _sdp(sig['sdp']);
          if (!mine._caller) {
            await mine._restart();
          } else if (sdp != null && n is int && n > mine._seen) {
            await mine._sendAnswer(sdp, n);
          }
        case 'end':
          if (_pending.value case final p? when p.sid == sid && p.peer == from) _drop(sid);
          final w = sig['why'];
          mine?._end(const {'declined', 'busy', 'failed'}.contains(w) ? w as String : 'left');
      }
    } catch (_) {
      // ولا شي من الطرف التاني بيوقّع التطبيق
    }
  }

  /// دعوة وصلت والتطبيق مسكّر (Kotlin فكّها وعرض إشعار عادي): منعرضها إذا لسا صالحة.
  static Future<void> pullBackground() async {
    try {
      final m = await const MethodChannel('app.rasil/push').invokeMethod<Map<Object?, Object?>>('pendingLive');
      if (m == null) return;
      final c = jsonDecode(m['live'] as String) as Map<String, dynamic>;
      await onSignal(c['from'] as String, c['sig'] as Map<String, dynamic>,
          age: Duration(milliseconds: (m['age'] as num).toInt()));
    } catch (_) {}
  }

  static void _onInvite(String from, String sid, Map<String, dynamic> sig, Duration age) {
    final kind = LiveKind.values.where((k) => k.name == sig['kind']).firstOrNull;
    final raw = sig['info'];
    if (kind == null || age >= inviteFor || !_rate(from)) return;
    if (raw != null && (raw is! Map<String, dynamic> || !_smallInfo(raw))) return;
    final info = raw == null ? const <String, dynamic>{} : raw as Map<String, dynamic>;
    final c = _current.value;
    if (c != null && c.sid == sid) return;
    if (c != null &&
        c.peer == from &&
        c.kind == kind &&
        _sameInfo(c.info, info) &&
        c._caller &&
        (c._state.value == LiveState.inviting || c._state.value == LiveState.ringing)) {
      // دعينا بعض بنفس اللحظة: الرقم الأصغر بيمشي عند الطرفين
      if (sid.compareTo(c.sid) > 0) return;
      c.sid = sid;
      c._caller = false;
      c._arm(connectFor, 'failed');
      c._state.value = LiveState.connecting;
      unawaited(c._sendOffer('acc'));
      return;
    }
    if (c != null || _deps.callBusy || (_pending.value != null && _pending.value!.peer != from)) {
      unawaited(_deps.signal(from, {'k': 'live', 'op': 'end', 'sid': sid, 'why': 'busy'}).catchError((_) => false));
      return;
    }
    final i = LiveInvite(peer: from, sid: sid, kind: kind, info: info, expires: _deps.now().add(inviteFor - age));
    _setPending(i, inviteFor - age);
    _invites.add(i);
  }

  /// السيرفر رفض الإشارة (مش جهة اتصال، أو طلبات كتير).
  static void onError(String to) {
    final c = _current.value;
    if (c != null && c.peer == to && !c._live) c._end('failed');
  }

  static void _setPending(LiveInvite? i, [Duration? left]) {
    _pendingTimer?.cancel();
    _pendingTimer = i == null ? null : Timer(left!, () => _drop(i.sid));
    _pending.value = i;
  }

  static void _drop(String sid) {
    if (_pending.value?.sid == sid) _setPending(null);
  }

  /// لحد ٨ دعوات بالدقيقة لكل شخص (والباقي بيضيع بلا جواب).
  static bool _rate(String from) {
    if (_inviteRate.length > 50 && !_inviteRate.containsKey(from)) _inviteRate.clear();
    return (_inviteRate[from] ??= _Bucket(8, 8 / 60)).take(1, _deps.now());
  }

  // ───────────── الخط ─────────────

  bool get _live => _state.value == LiveState.open || _state.value == LiveState.reconnecting;

  void _begin(Duration limit, String why) {
    _account = _deps.account;
    _current.value = this;
    _deps.callChanges.addListener(_onCall);
    _arm(limit, why);
  }

  void _arm(Duration d, String why) {
    _timer?.cancel();
    _timer = Timer(d, () => _end(why, tell: why == 'no_answer' ? 'left' : why));
  }

  void _onCall() {
    if (_deps.inCall) _end('busy', tell: 'busy');
  }

  Future<bool> _signal(Map<String, Object?> m, {bool wake = false}) async {
    try {
      return await _deps.signal(peer, {'k': 'live', 'sid': sid, ...m}, wake: wake);
    } catch (_) {
      return false;
    }
  }

  Future<LiveLine?> _openLine() async {
    final old = _line;
    if (old != null) return old;
    final line = await _deps.line();
    if (_closed) {
      await line.close();
      return null;
    }
    line.onState = _onLine;
    line.onText = _onText;
    return _line = line;
  }

  Future<void> _sendOffer(String op, {bool restart = false}) async {
    if (_busyOffer) return;
    _busyOffer = true;
    try {
      final line = await _openLine();
      if (line == null) return;
      final n = restart ? ++_gen : 0;
      final sdp = await line.offer(restart: restart);
      if (_closed) return;
      final ok = await _signal({'op': op, 'n': n, 'sdp': sdp});
      if (!ok && !restart) _end('failed');
    } catch (_) {
      if (!restart) _end('failed', tell: 'failed');
    } finally {
      _busyOffer = false;
    }
  }

  Future<void> _sendAnswer(String offer, int n) async {
    _seen = n;
    try {
      final line = await _openLine();
      if (line == null) return;
      final sdp = await line.answer(offer);
      if (_closed || _seen != n) return;
      final ok = await _signal({'op': 'ans', 'n': n, 'sdp': sdp});
      if (!ok && n == 0) _end('failed');
    } catch (_) {
      if (n == 0) _end('failed', tell: 'failed');
    }
  }

  void _onLine(LineState s) {
    if (_closed) return;
    switch (s) {
      case LineState.up:
        _heard = _deps.now();
        _opened();
      case LineState.down:
        if (_live) _lost();
      case LineState.dead:
        // الطرف التاني سكّر الخط (طلع من الشاشة)
        if (_live) _end('left');
    }
  }

  void _opened() {
    if (_state.value == LiveState.open || _closed) return;
    _timer?.cancel();
    _retry?.cancel();
    _beat ??= Timer.periodic(beatEvery, (_) => _tick());
    _state.value = LiveState.open;
  }

  /// النبض: بيكشف الموبايل يلي طفي أو التطبيق يلي انقتل، والحساب يلي تبدّل.
  void _tick() {
    if (_deps.account != _account) return _end('left', tell: 'left');
    _raw({'_': 'hb'});
    if (_state.value == LiveState.open && _deps.now().difference(_heard) > silentFor) _lost();
  }

  void _raw(Map<String, Object?> m) {
    try {
      final l = _line;
      if (l != null && l.buffered < _maxBuffered) l.send(jsonEncode(m));
    } catch (_) {}
  }

  /// انقطع: مهلة ٣٠ ثانية، وكل ٩ ثواني محاولة. يلي بعت العرض الأول هو يلي بيعيد.
  void _lost() {
    if (_state.value != LiveState.open) return;
    _state.value = LiveState.reconnecting;
    if (_closed) return;
    _arm(reconnectFor, 'failed');
    _retry?.cancel();
    _retry = Timer.periodic(const Duration(seconds: 9), (_) => _again());
    _again();
  }

  void _again() {
    if (_caller) {
      unawaited(_signal({'op': 're'}));
    } else {
      unawaited(_restart());
    }
  }

  DateTime? _restartAt;

  Future<void> _restart() async {
    final now = _deps.now(), last = _restartAt;
    if (last != null && now.difference(last) < const Duration(seconds: 5)) return;
    _restartAt = now;
    await _sendOffer('re', restart: true);
  }

  void _onText(String s) {
    if (_closed) return;
    final now = _deps.now();
    // الصادق ما بيوصل لهون أبداً (أبطأ منها بكتير)، فيلي بيتخطّاها عم يغرّقنا
    if (s.length > maxMessage || !_inCount.take(1, now) || !_inBytes.take(s.length, now)) {
      return _end('failed', tell: 'failed');
    }
    Object? m;
    try {
      m = jsonDecode(s);
    } catch (_) {
      return;
    }
    if (m is! Map<String, dynamic>) return;
    _heard = now;
    if (_state.value == LiveState.reconnecting || _state.value == LiveState.connecting) _opened();
    if (m.containsKey('_')) {
      if (m['_'] == 'bye') _end(m['why'] == 'busy' ? 'busy' : 'left');
      return;
    }
    if (!_live) return;
    if (_messages.hasListener) {
      _messages.add(m);
    } else if (_early.length < 40) {
      _early.add(m);
    }
  }

  void _end(String why, {String? tell}) {
    if (_closed) return;
    final wasOpen = _state.value == LiveState.open;
    _why = why;
    _timer?.cancel();
    _beat?.cancel();
    _retry?.cancel();
    _deps.callChanges.removeListener(_onCall);
    if (tell != null) {
      // الخط مفتوح: كلمة وحدة عليه (بلا سيرفر). وإلا إشارة.
      if (wasOpen) {
        _raw({'_': 'bye', 'why': tell});
      } else {
        unawaited(_signal({'op': 'end', 'why': tell}));
      }
    }
    final line = _line;
    _line = null;
    if (line != null) {
      line.onState = null;
      line.onText = null;
      // شوي وقت لتطلع «سكّرت» قبل ما ينقطع الخط
      Future<void> shut() => line.close().catchError((_) {});
      if (wasOpen && tell != null) {
        Timer(const Duration(milliseconds: 400), shut);
      } else {
        unawaited(shut());
      }
    }
    _early.clear();
    if (identical(_current.value, this)) _current.value = null;
    _state.value = LiveState.closed;
    unawaited(_messages.close());
  }

  // ───────────── أدوات ─────────────

  static final _sidRe = RegExp(r'^[0-9a-f]{32}$');
  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  static String _newSid() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _smallInfo(Map<String, dynamic> m) {
    try {
      return utf8.encode(jsonEncode(m)).length <= maxInfo;
    } catch (_) {
      return false;
    }
  }

  static bool _sameInfo(Map<String, dynamic> a, Map<String, dynamic> b) {
    try {
      return jsonEncode(a) == jsonEncode(b);
    } catch (_) {
      return false;
    }
  }

  /// SDP فيه قسم واحد بس، وهو بيانات. أي صوت أو صورة = مرفوض.
  static String? _sdp(Object? v) {
    if (v is! String || v.length > _maxSdp) return null;
    final m = v.split('\n').where((l) => l.startsWith('m=')).toList();
    return m.length == 1 && m.first.startsWith('m=application ') ? v : null;
  }

  // ───────────── للفحوصات ─────────────

  @visibleForTesting
  static void debugDeps(LiveDeps? d) {
    _setPending(null);
    _current.value?._end('left');
    _inviteRate.clear();
    _deps = d ?? _RealDeps();
  }

  /// طرفين موصولين ببعض بالذاكرة (لفحص الشاشات): الأول هو الداعي، وهو [current].
  /// [drop] بترجع true = ضيّع كل شي (كأنو النت انقطع).
  @visibleForTesting
  static (LiveLink, LiveLink) debugPair(LiveKind kind,
      {String peerA = '11111111-1111-4111-8111-111111111111',
      String peerB = '22222222-2222-4222-8222-222222222222',
      Map<String, dynamic> info = const {},
      bool Function()? drop}) {
    final a = LiveLink._(peerB, kind, _newSid(), info, true);
    final b = LiveLink._(peerA, kind, a.sid, info, false);
    final la = _PairLine(drop), lb = _PairLine(drop);
    la.other = lb;
    lb.other = la;
    for (final (l, x) in [(a, la), (b, lb)]) {
      l._line = x
        ..onText = l._onText
        ..onState = l._onLine;
      l._heard = _deps.now();
      l._account = _deps.account;
      l._state.value = LiveState.open;
    }
    _current.value = a;
    return (a, b);
  }

  /// قطع أو رجوع الخط بالفحص (مع [debugPair]).
  @visibleForTesting
  void debugLine(LineState s) {
    if (s == LineState.down && _state.value == LiveState.open) {
      _state.value = LiveState.reconnecting;
    } else {
      _onLine(s);
    }
  }
}

/// دلو رموز: [cap] دفعة وحدة، وبيتعبّى [perSec] بالثانية.
class _Bucket {
  _Bucket(this.cap, this.perSec) : _left = cap.toDouble();

  final int cap;
  final num perSec;
  double _left;
  DateTime? _at;

  bool take(int n, DateTime now) {
    final at = _at;
    if (at != null) {
      final ms = now.difference(at).inMilliseconds;
      if (ms > 0) _left = min(cap.toDouble(), _left + ms * perSec / 1000);
    }
    _at = now;
    if (_left < n) return false;
    _left -= n;
    return true;
  }
}

class _PairLine extends LiveLine {
  _PairLine(this.drop);

  final bool Function()? drop;
  _PairLine? other;

  @override
  int get buffered => 0;

  @override
  void send(String text) {
    if (drop?.call() ?? false) return;
    scheduleMicrotask(() => other?.onText?.call(text));
  }

  @override
  Future<String> offer({bool restart = false}) async => '';
  @override
  Future<String> answer(String offer) async => '';
  @override
  Future<void> accept(String answer) async {}
  @override
  Future<void> close() async {}
}

/// الحقيقي: نفس إشارات المكالمات (seal + t:'call')، ونفس خوادم TURN.
class _RealDeps extends LiveDeps {
  @override
  Future<bool> signal(String peer, Map<String, Object?> sig, {bool wake = false}) =>
      CallService.instance.sendSignal(peer, sig, ring: wake);

  @override
  Future<LiveLine> line() async => _RtcLine.create(await CallService.instance.iceServers());

  @override
  Future<bool> reachable(String peer) async {
    final c = await ChatStore.contact(peer);
    return c != null && !c.isGroup && c.state == PeerState.ok && c.safety != SafetyState.changed;
  }

  @override
  bool get callBusy {
    final s = CallService.instance.state.value;
    return (s != null && s.phase != CallPhase.ended) || GroupCallService.instance.inCall;
  }

  @override
  bool get inCall =>
      callBusy &&
      CallService.instance.state.value?.phase != CallPhase.incoming &&
      GroupCallService.instance.state.value?.phase != GroupCallPhase.ringing;

  @override
  late final Listenable callChanges = Listenable.merge([CallService.instance.state, GroupCallService.instance.state]);

  @override
  String get account => AppSession.accountId;
}

/// اتصال WebRTC فيه قناة بيانات وحدة، بلا صوت ولا كاميرا (فما في طلب إذن).
class _RtcLine extends LiveLine {
  _RtcLine._(this._pc, this._dc) {
    _pc.onIceGatheringState = (g) {
      if (g == RTCIceGatheringState.RTCIceGatheringStateComplete && !(_gathered?.isCompleted ?? true)) {
        _gathered!.complete();
      }
    };
    _pc.onConnectionState = (c) {
      switch (c) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          if (_dc.state == RTCDataChannelState.RTCDataChannelOpen) onState?.call(LineState.up);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          onState?.call(LineState.down);
        default:
          break;
      }
    };
    _dc.onDataChannelState = (s) {
      if (s == RTCDataChannelState.RTCDataChannelOpen) onState?.call(LineState.up);
      if (s == RTCDataChannelState.RTCDataChannelClosed) onState?.call(LineState.dead);
    };
    _dc.onMessage = (m) {
      if (!m.isBinary) onText?.call(m.text);
    };
    _dc.onBufferedAmountChange = (now, _) => _buffered = now;
  }

  static Future<_RtcLine> create(List<Map<String, dynamic>> ice) async {
    final pc = await createPeerConnection({
      'iceServers': ice,
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    try {
      // متفق عليها من الطرفين (رقم ٠): بتنعمل قبل الـ SDP، فما بتضيع أول رسالة
      final dc = await pc.createDataChannel(
        'rasil-live',
        RTCDataChannelInit()
          ..ordered = true
          ..negotiated = true
          ..id = 0,
      );
      return _RtcLine._(pc, dc);
    } catch (_) {
      await pc.close();
      rethrow;
    }
  }

  final RTCPeerConnection _pc;
  final RTCDataChannel _dc;
  Completer<void>? _gathered;
  int _buffered = 0;
  bool _asking = false;

  @override
  int get buffered => _buffered;

  /// منجمع كل عناوين الشبكة مع الـ SDP (٣ ثواني بالكتير)، متل المكالمات.
  Future<String> _local(RTCSessionDescription d) async {
    final g = _gathered = Completer<void>();
    await _pc.setLocalDescription(d);
    await g.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    return (await _pc.getLocalDescription())?.sdp ?? d.sdp ?? '';
  }

  static const _dataOnly = {
    'mandatory': {'OfferToReceiveAudio': false, 'OfferToReceiveVideo': false},
    'optional': <Object>[],
  };

  @override
  Future<String> offer({bool restart = false}) async {
    if (restart) await _pc.restartIce();
    return _local(await _pc.createOffer(_dataOnly));
  }

  @override
  Future<String> answer(String offer) async {
    await _pc.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    return _local(await _pc.createAnswer(_dataOnly));
  }

  @override
  Future<void> accept(String answer) => _pc.setRemoteDescription(RTCSessionDescription(answer, 'answer'));

  @override
  void send(String text) {
    _buffered += text.length;
    _dc.send(RTCDataChannelMessage(text)).catchError((_) {});
    // العدّاد تبعنا تقديري: إذا كبر منسأل المكتبة عن الرقم الحقيقي
    if (_buffered > 128 * 1024 && !_asking) {
      _asking = true;
      _dc.getBufferedAmount().then((n) => _buffered = n).catchError((_) => 0).whenComplete(() => _asking = false);
    }
  }

  @override
  Future<void> close() async {
    _dc.onMessage = null;
    _dc.onDataChannelState = null;
    _pc.onConnectionState = null;
    try {
      await _dc.close();
    } catch (_) {}
    try {
      await _pc.close();
      await _pc.dispose();
    } catch (_) {}
  }
}

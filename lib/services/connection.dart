import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../data/session.dart';
import 'device.dart' show listenDeviceEvents;
import 'server_check.dart' show kServerUrl;

/// حالة الاتصال بالسيرفر.
enum ConnState {
  /// ما في محاولة (التطبيق بالخلفية، أو لسا ما بلّش).
  idle,

  /// عم نحاول نتصل (أو رجعنا نحاول بعد ما انقطع).
  connecting,

  /// متصلين وجاهزين.
  online,
}

/// الاتصال الدايم بالسيرفر (المرحلة ١.٥).
///
/// - اتصال WebSocket واحد مع صندوق بريد الحساب.
/// - إذا انقطع، بيرجع يتصل لحاله: بعد ١ ثانية، ٢، ٤، ٨… لحد دقيقة كحد أقصى،
///   مع فرق عشوائي صغير حتى ما يرجع كل الناس يتصلوا بنفس اللحظة (حماية السيرفر).
/// - كل ٢٥ ثانية منبعت «ping». إذا ما رجع «pong» خلال ١٠ ثواني، منعتبر الخط ميت
///   ومنرجع نتصل. هيك منعرف بسرعة إذا النت راح بدون ما حدا يخبّرنا.
/// - لما التطبيق يروح عالخلفية منسكّر الاتصال (توفير بطارية وسيرفر)،
///   ولما يرجع منتصل فوراً. الرسائل بالخلفية بتوصل بالإشعارات (١.٧).
class RasilConnection with WidgetsBindingObserver {
  RasilConnection._();

  static final RasilConnection instance = RasilConnection._();

  /// بالفحوصات على الكمبيوتر منطفّيه.
  static bool autoStart = true;

  static const _pingEvery = Duration(seconds: 25);
  // محاولة الاتصال كلها (DNS + TLS + الترقية) لازم تخلص بهالوقت، وإلا منعيد
  static const _connectTimeout = Duration(seconds: 20);
  // بعد ما ينفتح الخط، السيرفر لازم يقول «ready» بهالوقت، وإلا الخط معلّق
  static const _readyWait = Duration(seconds: 15);
  static const _pongWait = Duration(seconds: 10);
  static const _maxBackoffSeconds = 30;

  final ValueNotifier<ConnState> state = ValueNotifier(ConnState.idle);

  /// كل شي بيجي من السيرفر (JSON)، لخدمة الرسائل (١.٦ب).
  /// لما الخط ينقطع بيجي {t: '_down'}.
  final StreamController<Map<String, dynamic>> _frames = StreamController.broadcast();
  Stream<Map<String, dynamic>> get frames => _frames.stream;

  bool get isOnline => (_ws != null || debugSink != null) && state.value == ConnState.online;

  /// إذا التطبيق قدّام المستخدم والاتصال مقطوع، منرجع نتصل فوراً (بدون انتظار).
  void wake() {
    if (!_started || !_wanted || _ws != null || _connecting) return;
    _attempt = 0;
    _retryTimer?.cancel();
    _connect();
  }

  // ───── رجع النت (من أندرويد) ─────

  static const _netUpDebounce = Duration(seconds: 1);
  // محاولة جارية أقدم من هيك على الأغلب عالقة عالشبكة القديمة: منبدّلها
  static const _staleAttempt = Duration(seconds: 3);
  Timer? _netUpTimer;
  DateTime? _inflightSince;

  /// أندرويد قال «في نت» (رجع، أو تغيّرت الشبكة). منستنّى ثانية (بتجي ورا بعض)،
  /// وإذا التطبيق قدّامنا ومش متصلين: منلغي الانتظار ومنتصل فوراً.
  void netUp() {
    _netUpTimer?.cancel();
    _netUpTimer = Timer(_netUpDebounce, _onNetUp);
  }

  void _onNetUp() {
    if (!_started || !_wanted) return;
    final ws = _ws;
    if (ws != null) {
      // متصلين: الشبكة تغيّرت، فممكن الخط القديم مات. «ping» وحدة بتكشفه خلال ١٠ ثواني
      // بدل ما نستنّى دورة الـ ٢٥ ثانية (بس إذا ما في وحدة ناطرة أصلاً).
      if (state.value == ConnState.online && !(_pongTimer?.isActive ?? false)) {
        try {
          ws.add('ping');
          _pongTimer = Timer(_pongWait, () => _lost(ws));
        } catch (_) {
          _lost(ws);
        }
      }
      return;
    }
    if (_connecting) {
      final since = _inflightSince;
      if (since != null && DateTime.now().difference(since) < _staleAttempt) return;
      // محاولة قديمة معلّقة: منتركها (بتتسكّر لحالها لما تخلص) ومنبلّش جديدة
      _generation++;
      _inflight = 0;
    }
    _attempt = 0;
    _retryTimer?.cancel();
    _reconnectNow();
  }

  void _reconnectNow() {
    final hook = debugReconnectHook;
    if (hook != null) {
      hook();
      return;
    }
    _connect();
  }

  // ───── للفحوصات بس ─────

  /// بدل الاتصال الحقيقي بالفحص.
  @visibleForTesting
  void Function()? debugReconnectHook;

  /// كل شي بينبعت بيروح هون بالفحص (والجواب = انبعت؟).
  @visibleForTesting
  bool Function(Map<String, dynamic> msg)? debugSink;

  /// منسمع لأوامر أندرويد (netUp) بدون start().
  @visibleForTesting
  void debugListenDevice() => listenDeviceEvents(onNetUp: netUp);

  /// إطار كأنو جاي من السيرفر.
  @visibleForTesting
  void debugInject(Map<String, dynamic> frame) => _frames.add(frame);

  /// منحط حالة الاتصال بالفحص (بلّش، قدّام المستخدم، متصل أو لا).
  @visibleForTesting
  void debugSetState({required bool started, required bool wanted, ConnState conn = ConnState.connecting}) {
    _started = started;
    _wanted = wanted;
    state.value = conn;
  }

  /// بيبعت للسيرفر. بيرجّع false إذا ما في اتصال جاهز.
  bool send(Map<String, dynamic> msg) {
    final sink = debugSink;
    if (sink != null) return sink(msg);
    final ws = _ws;
    if (ws == null || state.value != ConnState.online) return false;
    try {
      ws.add(jsonEncode(msg));
      return true;
    } catch (_) {
      _lost(ws);
      return false;
    }
  }

  WebSocket? _ws;
  Timer? _retryTimer;
  Timer? _pingTimer;
  Timer? _pongTimer;
  Timer? _readyTimer;
  int _attempt = 0;
  int _generation = 0;
  bool _wanted = false;
  /// رقم المحاولة الجارية هلأ (0 = ما في محاولة).
  int _inflight = 0;
  bool get _connecting => _inflight != 0;
  bool _started = false;
  final _random = Random();

  Uri get _url {
    final base = Uri.parse(kServerUrl);
    return base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws', path: '/v1/ws');
  }

  /// بيبلّش الاتصال (مرة وحدة، من الشاشة الرئيسية).
  void start() {
    if (!autoStart || _started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    listenDeviceEvents(onNetUp: netUp);
    _wanted = true;
    _connect();
  }

  /// تسجيل الخروج / حذف الحساب: منسكّر الاتصال وما منرجع نتصل لحد start() جديدة.
  void stop() {
    _wanted = false;
    _retryTimer?.cancel();
    _netUpTimer?.cancel();
    _drop();
    _inflight = 0;
    state.value = ConnState.idle;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _wanted = true;
      _attempt = 0;
      _retryTimer?.cancel();
      if (_ws == null) {
        if (_inflight != 0) {
          // في محاولة قديمة معلّقة من قبل الخلفية: منلغيها ومنبلّش وحدة جديدة
          _generation++;
          _inflight = 0;
        }
        _connect();
      }
    } else if (s == AppLifecycleState.paused || s == AppLifecycleState.detached) {
      _wanted = false;
      _retryTimer?.cancel();
      _drop();
      state.value = ConnState.idle;
    }
  }

  Future<void> _connect() async {
    if (!_wanted || _ws != null || _connecting) return;
    state.value = ConnState.connecting;
    final gen = ++_generation;
    _inflight = gen;
    _inflightSince = DateTime.now();
    try {
      final creds = await AppSession.credentials();
      if (creds == null) {
        // مو مسجّل: ما في شي نتصل فيه
        state.value = ConnState.idle;
        return;
      }
      final auth = base64Encode(utf8.encode('${creds.accountId}:${creds.secret}'));
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final pending = WebSocket.connect(
        _url.toString(),
        headers: {'authorization': 'Basic $auth'},
        customClient: client,
      );
      final ws = await pending.timeout(_connectTimeout, onTimeout: () {
        // إذا خلص متأخر، منسكّره حتى ما ياخد مكان اتصالنا الجديد بالسيرفر
        pending.then((late) => late.close(1000)).catchError((_) {});
        throw TimeoutException('connect');
      });
      if (gen != _generation || !_wanted) {
        // انلغت هالمحاولة بالنص (التطبيق راح عالخلفية ورجع): منسكّرها،
        // وإذا لسا بدنا اتصال، منبلّش محاولة جديدة (قبل كانت تعلق هون عند «جاري الاتصال»)
        try {
          await ws.close(1000);
        } catch (_) {}
        if (_inflight == gen) _inflight = 0;
        if (_wanted && _ws == null && _inflight == 0) _scheduleRetry(fast: true);
        return;
      }
      _ws = ws;
      _readyTimer?.cancel();
      _readyTimer = Timer(_readyWait, () {
        if (_ws == ws && state.value != ConnState.online) _lost(ws);
      });
      ws.listen(
        (data) => _onData(ws, data),
        onDone: () => _lost(ws),
        onError: (_) => _lost(ws),
        cancelOnError: true,
      );
      _startPing(ws);
    } catch (_) {
      _scheduleRetry();
    } finally {
      if (_inflight == gen) _inflight = 0;
    }
  }

  void _onData(WebSocket ws, dynamic data) {
    if (data == 'pong') {
      _pongTimer?.cancel();
      return;
    }
    if (data is! String) return;
    try {
      final msg = jsonDecode(data);
      if (msg is! Map<String, dynamic>) return;
      if (msg['t'] == 'ready') {
        _readyTimer?.cancel();
        _attempt = 0;
        state.value = ConnState.online;
      }
      _frames.add(msg);
    } catch (_) {}
  }

  void _startPing(WebSocket ws) {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(_pingEvery, (_) {
      if (_ws != ws) return;
      try {
        ws.add('ping');
      } catch (_) {
        _lost(ws);
        return;
      }
      _pongTimer?.cancel();
      _pongTimer = Timer(_pongWait, () => _lost(ws));
    });
  }

  /// الخط انقطع: منسكّر ومنرجع نحاول.
  void _lost(WebSocket ws) {
    if (_ws != ws) return;
    _drop();
    if (_wanted) {
      state.value = ConnState.connecting;
      _scheduleRetry();
    }
  }

  void _drop() {
    if (_ws != null) _frames.add(const {'t': '_down'});
    _pingTimer?.cancel();
    _pongTimer?.cancel();
    _readyTimer?.cancel();
    final ws = _ws;
    _ws = null;
    _generation++;
    if (ws != null) {
      try {
        ws.close(1000);
      } catch (_) {}
    }
  }

  void _scheduleRetry({bool fast = false}) {
    if (!_wanted) return;
    state.value = ConnState.connecting;
    // أول ٣ محاولات سريعة (ثانية، ٢، ٤)، وبعدها لحد ٣٠ ثانية بالكتير.
    // والتطبيق قدّامك: أي رجوع للتطبيق بيعيد المحاولة فوراً (wake).
    final seconds = fast ? 0 : min(_maxBackoffSeconds, 1 << min(_attempt, 5));
    _attempt++;
    final jitter = Duration(milliseconds: _random.nextInt(800));
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: seconds) + jitter, _connect);
  }
}

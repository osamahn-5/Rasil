import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../data/session.dart';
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

  bool get isOnline => _ws != null && state.value == ConnState.online;

  /// إذا التطبيق قدّام المستخدم والاتصال مقطوع، منرجع نتصل فوراً (بدون انتظار).
  void wake() {
    if (!_started || !_wanted || _ws != null || _connecting) return;
    _attempt = 0;
    _retryTimer?.cancel();
    _connect();
  }

  /// بيبعت للسيرفر. بيرجّع false إذا ما في اتصال جاهز.
  bool send(Map<String, dynamic> msg) {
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
    _wanted = true;
    _connect();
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

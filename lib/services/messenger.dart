import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'chat_store.dart';
import 'connection.dart';
import 'push.dart';

/// خدمة الرسائل (المرحلة ١.٦ب): بين الخزنة (Kotlin) والاتصال الدايم.
///
/// - الإرسال: كل شي بيستنّى دوره بجدول «outbox» بالخزنة، وبينبعت واحد ورا التاني
///   (ترتيب مضمون). كل رسالة إلها رقم فريد، فإذا انبعتت مرتين ما بتتكرر.
///   إذا ما في نت، بتضل محفوظة وبتنبعت لحالها لما يرجع الاتصال.
/// - الاستلام: منفك الرسالة ومنحفظها بالخزنة، وبعدين منقول للسيرفر «استلمت» (ack)
///   فبينمسحها. الـ ack بينبعت دفعة وحدة كل ٣٠٠ جزء من الثانية (توفير للسيرفر).
/// - علامات «وصلت / انقرت»: رسائل مشفّرة صغيرة، بتتجمّع لكل شخص (وحدة لكل دفعة).
///
/// القاعدة الذهبية (كلفة كل ضغطة):
/// - رسالة نصية: طلبين لـ Durable Objects (صندوقي وصندوقه). ولا شي بقاعدة D1.
/// - «وصلت» أو «انقرت»: نفس الكلفة، بس لدفعة رسائل كاملة مو لكل رسالة.
/// - أول رسالة لشخص جديد: طلب مفاتيح واحد (HTTP)، وبعدها ما عاد في داعي.
class Messenger with WidgetsBindingObserver {
  Messenger._();

  static final Messenger instance = Messenger._();

  /// بيزيد كل ما تغيّر شي (رسالة جديدة، علامة…). الشاشات بتسمعله وبتعيد القراءة.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// المحادثة المفتوحة هلأ (رسائلها بتنحسب مقروءة فوراً).
  String? openPeer;

  /// التطبيق قدّام المستخدم فعلاً؟ إذا لا (الشاشة مطفية، الإشعارات منزّلة، التطبيق بالخلفية)
  /// الرسائل ما بتنحسب مقروءة حتى لو المحادثة مفتوحة. هيك «انقرت» ما بتنبعت غلط.
  bool _foreground = true;

  /// المحادثة يلي فعلاً قدّام عيون المستخدم هلأ.
  String? get _seenPeer => _foreground ? openPeer : null;

  StreamSubscription<Map<String, dynamic>>? _sub;
  Future<void> _chain = Future.value();

  bool _pumping = false;
  Timer? _pumpTimer;
  String? _waitingId;
  Completer<String>? _waiting;

  final List<String> _acks = [];
  Timer? _ackTimer;

  /// آخر مرة صلّحنا الجلسة مع كل شخص (حتى ما نكرر طلب المفاتيح).
  final Map<String, DateTime> _lastRepair = {};

  static const _sendTimeout = Duration(seconds: 20);
  static const _receiptDelay = Duration(milliseconds: 800);
  static const _retryDelay = Duration(seconds: 8);

  void start() {
    if (_sub != null) return;
    _sub = RasilConnection.instance.frames.listen(_onFrame);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _foreground = true;
      // رجع للتطبيق: ممكن وصلت رسائل بالخلفية (من الإشعار) → منعيد القراءة،
      // وإذا المحادثة مفتوحة، رسائلها صارت مقروءة فعلاً (والمرسل بيشوف الصحّين ذهبي)
      refresh();
    } else {
      _foreground = false;
    }
  }

  /// منجمّع التحديثات: إذا وصلت ٢٠ رسالة أو علامة ورا بعض، الشاشة بتعيد القراءة مرة وحدة.
  Timer? _changeTimer;

  void _changed() {
    _changeTimer ??= Timer(const Duration(milliseconds: 120), () {
      _changeTimer = null;
      revision.value++;
    });
  }

  /// شي تغيّر بالخزنة من برّا (رسائل وصلت بالخلفية عبر الإشعار): منحدّث الشاشات.
  void refresh() {
    _changed();
    RasilConnection.instance.wake();
    final p = _seenPeer;
    if (p != null) markRead(p);
  }

  /// منبعت رمز الإشعارات للسيرفر مع كل اتصال (السيرفر بيكتبه بس إذا تغيّر).
  Future<void> _sendPushToken() async {
    final t = await RasilPush.token();
    if (t != null) RasilConnection.instance.send({'t': 'push', 'token': t});
  }

  // ───────────── الإرسال ─────────────

  /// رسالة جديدة من المستخدم: بتنحفظ فوراً وبتطلع عالشاشة، وبتنبعت بالخلفية.
  Future<ChatMsg?> sendText(String peer, String text) async {
    final m = await ChatStore.queueText(peer, text);
    _changed();
    pump();
    return m;
  }

  /// فتحنا محادثة: رسائلها صارت مقروءة.
  Future<void> markRead(String peer) async {
    try {
      final n = await ChatStore.markRead(peer);
      if (n > 0) {
        _changed();
        _schedulePump(_receiptDelay);
      }
    } catch (_) {}
  }

  void _schedulePump(Duration after) {
    _pumpTimer?.cancel();
    _pumpTimer = Timer(after, pump);
  }

  /// بيبعت كل يلي ناطر، وحدة ورا التانية.
  Future<void> pump() async {
    if (_pumping) return;
    _pumping = true;
    _pumpTimer?.cancel();
    var retryLater = false;
    try {
      while (RasilConnection.instance.isOnline) {
        final row = await ChatStore.nextOutgoing();
        if (row == null) break;
        final id = row['id'] as String;
        final peer = row['peer'] as String;

        if (row['need_session'] == true) {
          // ما في جلسة مع هالشخص: منجيب مفاتيحه برقم حسابه
          try {
            final bundle = await fetchKeyBundle(id: peer);
            if (bundle['account_id'] != peer) {
              await ChatStore.markFailed(id);
            } else {
              await ChatStore.startSession(bundle, '');
            }
          } on ChatError catch (e) {
            if (e.code == 'not_on_rasil') {
              await ChatStore.markFailed(id);
              _changed();
            } else {
              retryLater = true;
              break;
            }
          }
          continue;
        }

        final result = await _sendOne(id, peer, row['body'] as String, row['push'] != false);
        if (result == 'sent') {
          await ChatStore.markSent(id);
          _changed();
        } else if (const {'not_on_rasil', 'bad_to', 'bad_body', 'bad_id'}.contains(result)) {
          await ChatStore.markFailed(id);
          _changed();
        } else {
          // ما في جواب، أو السيرفر قال «جرّب بعدين»: منرجع منحاول
          retryLater = true;
          break;
        }
      }
    } on PlatformException {
      retryLater = true;
    } finally {
      _pumping = false;
    }
    if (retryLater && RasilConnection.instance.isOnline) _schedulePump(_retryDelay);
  }

  Future<String> _sendOne(String id, String peer, String body, bool push) async {
    final done = Completer<String>();
    _waitingId = id;
    _waiting = done;
    // push: false للعلامات (وصلت/انقرت)، حتى ما نصحّي موبايل الطرف التاني عالفاضي
    final msg = {'t': 'send', 'id': id, 'to': peer, 'body': body, if (!push) 'push': false};
    if (!RasilConnection.instance.send(msg)) {
      _waiting = null;
      return 'offline';
    }
    try {
      return await done.future.timeout(_sendTimeout, onTimeout: () => 'timeout');
    } finally {
      _waiting = null;
      _waitingId = null;
    }
  }

  // ───────────── الاستلام ─────────────

  void _onFrame(Map<String, dynamic> f) {
    switch (f['t']) {
      case 'ready':
        pump();
        _sendPushToken();
      case 'sent':
        if (f['id'] == _waitingId && _waiting?.isCompleted == false) _waiting!.complete('sent');
      case 'error':
        if (f['id'] == _waitingId && _waiting?.isCompleted == false) {
          _waiting!.complete((f['error'] ?? 'retry').toString());
        }
      case '_down':
        if (_waiting?.isCompleted == false) _waiting!.complete('offline');
        _ackTimer?.cancel();
        _acks.clear(); // الرسائل يلي ما انعملها ack بترجع توصل مع الاتصال الجاي
      case 'msg':
        // بالترتيب: وحدة ما بتبلّش قبل ما تخلص يلي قبلها
        _chain = _chain.then((_) => _receive(f));
    }
  }

  Future<void> _receive(Map<String, dynamic> f) async {
    final id = f['id'];
    final from = f['from'];
    final body = f['body'];
    if (id is! String || from is! String || body is! String) return;
    Map<Object?, Object?>? r;
    try {
      r = await ChatStore.receive(from: from, id: id, body: body, openPeer: _seenPeer);
    } catch (_) {
      // الخزنة ما قدرت تحفظها: ما منعمل ack، فبترجع توصل بالاتصال الجاي
      return;
    }
    _ack(id);
    switch (r?['kind']) {
      case 'text':
        _changed();
        _schedulePump(_receiptDelay);
      case 'receipt':
        _changed();
      case 'retry':
        pump();
      case 'bad':
        _repair(from);
    }
  }

  void _ack(String id) {
    _acks.add(id);
    if (_acks.length >= 50) {
      _flushAcks();
    } else {
      _ackTimer ??= Timer(const Duration(milliseconds: 300), _flushAcks);
    }
  }

  void _flushAcks() {
    _ackTimer?.cancel();
    _ackTimer = null;
    if (_acks.isEmpty) return;
    final ids = List<String>.of(_acks);
    if (RasilConnection.instance.send({'t': 'ack', 'ids': ids})) _acks.clear();
  }

  /// ما قدرنا نفك رسالة من شخص (هو أو نحنا رجعنا سجّلنا): منعمل جلسة جديدة
  /// من مفاتيحه، والخزنة بتطلب منه يرجع يبعت يلي ضاع. مرة كل ١٠ دقايق بالكتير.
  Future<void> _repair(String peer) async {
    final last = _lastRepair[peer];
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(minutes: 10)) return;
    _lastRepair[peer] = now;
    try {
      final bundle = await fetchKeyBundle(id: peer);
      if (bundle['account_id'] != peer) return;
      await ChatStore.startSession(bundle, '');
      _changed();
      pump();
    } catch (_) {}
  }
}

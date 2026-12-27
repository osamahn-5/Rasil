import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'chat_store.dart';
import 'calls.dart';
import 'connection.dart';
import 'groups.dart';
import 'live_link.dart';
import 'media_service.dart';
import 'push.dart';

/// متصل / آخر ظهور شخص (آخر جواب من السيرفر).
class Presence {
  const Presence({this.online = false, this.seen, this.hidden = false});

  final bool online;
  final DateTime? seen;

  /// مخبّي (إعداده، أو أنا مخبّي تبعي، أو مش بجهات اتصاله).
  final bool hidden;
}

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

  /// الدفعة ١: مين عم يكتبلي هلأ (لحد إمتى). ما بينخزّن.
  final ValueNotifier<Map<String, DateTime>> typing = ValueNotifier(const {});

  /// مين من يلي عم «يكتبوا» عم يسجّلوا رسالة صوتية فعلياً.
  final Set<String> typingVoice = {};

  /// الدفعة ١: متصل / آخر ظهور لكل شخص.
  final ValueNotifier<Map<String, Presence>> presence = ValueNotifier(const {});

  /// مين بيشوف آخر ظهوري (all / contacts / nobody).
  final ValueNotifier<String> seenPolicy = ValueNotifier('contacts');

  Timer? _typingTimer;
  static const _typingShow = Duration(seconds: 6);

  // قائمة جهات الاتصال عند السيرفر: كل تغيير بيزيد الرقم، و«peers_ok» بتأكد آخر إرسال
  int _peersGen = 0;
  int? _peersSentGen;

  /// التطبيق قدّام المستخدم فعلاً؟ إذا لا (الشاشة مطفية، الإشعارات منزّلة، التطبيق بالخلفية)
  /// الرسائل ما بتنحسب مقروءة حتى لو المحادثة مفتوحة. هيك «انقرت» ما بتنبعت غلط.
  bool _foreground = true;

  /// المحادثة يلي فعلاً قدّام عيون المستخدم هلأ.
  String? get _seenPeer => _foreground ? openPeer : null;

  /// التطبيق قدّام المستخدم (للاسلكي: بيشتغل لحاله بس هيك).
  bool get foreground => _foreground;

  /// الدفعة ٦: نفسها للمجموعات (رسائلها بتنحسب مقروءة فوراً).
  String? get seenPeer => _seenPeer;

  /// شي تغيّر بالخزنة (من خدمة المجموعات): الشاشات بتعيد القراءة.
  void notifyChanged() => _changed();

  StreamSubscription<Map<String, dynamic>>? _sub;
  Future<void> _chain = Future.value();

  bool _pumping = false;
  bool _pumpAgain = false;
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
    unawaited(_scheduleExpiry());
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
      _scheduleExpiry();
    });
  }

  /// الدفعة ٤: الرسائل المؤقتة. منضبط منبّه لأقرب رسالة رح تنحذف؛ لما يجي وقتها
  /// منحدّث الشاشات (والخزنة بتمسحها فعلياً وقت القراءة). بلا أي طلب للسيرفر.
  Timer? _expiryTimer;

  Future<void> _scheduleExpiry() async {
    final at = await ChatStore.nextExpiry();
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (at <= 0) return;
    var wait = DateTime.fromMillisecondsSinceEpoch(at).difference(DateTime.now()) + const Duration(seconds: 1);
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    if (wait > const Duration(hours: 1)) wait = const Duration(hours: 1);
    _expiryTimer = Timer(wait, () async {
      _expiryTimer = null;
      await ChatStore.sweep();
      _changed();
    });
  }

  /// الدفعة ٥: إخفاء محادثة أو إظهارها.
  Future<bool> setHidden(String peer, bool hidden) async {
    final ok = await ChatStore.setHidden(peer, hidden);
    _changed();
    return ok;
  }

  /// غيّرت مدة الرسائل المؤقتة بمحادثة (بتنبعت للطرف التاني مشفّرة).
  Future<bool> setDisappearing(String peer, int seconds) async {
    final ok = await ChatStore.setTtl(peer, seconds);
    _changed();
    pump();
    return ok;
  }

  /// شي تغيّر بالخزنة من برّا (رسائل وصلت بالخلفية عبر الإشعار): منحدّث الشاشات.
  void refresh() {
    _changed();
    RasilConnection.instance.wake();
    // الخزنة ممكن تكون جهّزت شي بالخلفية (أدوار أو كشف متخفّي). فاضية = ولا طلب للسيرفر
    unawaited(pump());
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
  /// الرد على طلب مراسلة = قبوله.
  Future<ChatMsg?> sendText(String peer, String text, {String? replyTo, bool ink = false}) async {
    final m = await ChatStore.queueText(peer, text, replyTo: replyTo, ink: ink);
    peersChanged();
    _changed();
    pump();
    return m;
  }

  /// المرحلة ٧.٢: دعوة للعب إكس أو.
  Future<bool> gameStart(String peer) async {
    final id = await ChatStore.gameStart(peer);
    _changed();
    unawaited(pump());
    return id != null;
  }

  /// لعبت بخانة (الخزنة بتتأكد إنو دوري والخانة فاضية).
  Future<bool> gamePlay(String peer, String id, int cell) async {
    final ok = await ChatStore.gamePlay(peer, id, cell);
    if (ok) {
      touch([id]);
      _changed();
      unawaited(pump());
    }
    return ok;
  }

  /// المرحلة ٧.٢ب: لعبة متخفّي جديدة (بيرجّع رقمها).
  Future<String?> mtNew(String peer, {required List<String> cats, required int laps, required bool hint}) async {
    final id = await ChatStore.mtNew(peer, cats: cats, laps: laps, hint: hint);
    _changed();
    unawaited(pump());
    return id;
  }

  /// حركة بلعبة متخفّي (الخزنة بتتأكد إنها مسموحة).
  Future<bool> mtAct(String peer, String id, String act,
      {int? i, String? text, List<int>? nums, String? p, int? k}) async {
    final ok = await ChatStore.mtAct(peer, id, act, i: i, text: text, nums: nums, p: p, k: k);
    if (ok) {
      touch([id]);
      _changed();
      unawaited(pump());
    }
    return ok;
  }

  /// تعديل رسالتي (خلال ٢٤ ساعة).
  Future<bool> edit(String peer, String id, String text) async {
    final ok = await ChatStore.editMessage(peer, id, text);
    touch([id]);
    _changed();
    if (ok) pump();
    return ok;
  }

  /// حذف رسالتي عند الجميع (خلال ٢٤ ساعة).
  /// [unsend]: الرسالة لسا «انبعتت» وما وصلت: منطلب من السيرفر كمان يشيلها من صندوقه
  /// (فما بتوصل أبداً). الحذف المشفّر بينبعت متل العادة (السيرفر القديم بيتجاهل unsend).
  Future<bool> deleteForAll(String peer, String id, {bool unsend = false}) async {
    final ok = await ChatStore.deleteForAll(peer, id);
    // المجموعات: الرسالة بسجل المجموعة (مش بصندوق حدا)، فالحذف المشفّر بيكفي
    if (ok && unsend && !peer.startsWith('g')) RasilConnection.instance.send({'t': 'unsend', 'to': peer, 'id': id});
    touch([id]);
    _changed();
    if (ok) pump();
    return ok;
  }

  /// حذف رسالة من عندي بس.
  Future<void> deleteForMe(String peer, String id) async {
    await ChatStore.deleteForMe(peer, id);
    touch([id]);
    _changed();
  }

  Future<void> accept(String peer) async {
    await ChatStore.accept(peer);
    peersChanged();
    _changed();
  }

  /// تحقّقت من رمز الأمان (أو أكّدت الجديد): الرسائل الموقوفة بترجع تنبعت.
  Future<bool> setSafety(String peer, bool verified) async {
    final ok = await ChatStore.setSafety(peer, verified);
    if (ok) {
      _changed();
      unawaited(pump());
    }
    return ok;
  }

  Future<void> setBlocked(String peer, bool blocked) async {
    if (blocked) LiveLink.dropPeer(peer);
    await ChatStore.setBlocked(peer, blocked);
    peersChanged();
    _changed();
    unawaited(pump()); // متخفّي: ممكن انحط خروج من جولة بالدور
  }

  Future<void> ignore(String peer) async {
    await ChatStore.ignore(peer);
    _changed();
  }

  /// جهات الاتصال أو المحظورين تغيّروا: منبعت القائمة للسيرفر (إذا متصلين).
  void peersChanged() {
    _peersGen++;
    _syncPeers();
  }

  Future<void> _syncPeers() async {
    if (!RasilConnection.instance.isOnline) return;
    try {
      final p = await ChatStore.peersToSync();
      if (p == null) return;
      final gen = _peersGen;
      if (RasilConnection.instance.send({'t': 'peers', 'allow': p['allow'], 'block': p['block']})) {
        _peersSentGen = gen;
      }
    } catch (_) {}
  }

  Future<void> _syncPrivacy() async {
    try {
      seenPolicy.value = await ChatStore.seenPolicy();
    } catch (_) {}
    RasilConnection.instance.send({'t': 'privacy', 'seen': seenPolicy.value});
    await _syncPeers();
  }

  Future<void> setSeenPolicy(String policy) async {
    await ChatStore.setSeenPolicy(policy);
    seenPolicy.value = policy;
    RasilConnection.instance.send({'t': 'privacy', 'seen': policy});
  }

  // «عم يكتب» (توفير للسيرفر): منبعت بس لشخص منعرف إنو متصل هلأ.
  // إذا ما منعرف (أو مخبّي حالته) منبعت مرة كل ١٠ ثواني بالكتير، وإذا منعرف إنو مش متصل ما منبعت.
  static const typingUnknownEvery = Duration(seconds: 10);
  final Map<String, DateTime> _typingSentAt = {};
  final Set<String> _typingActive = {};

  /// «عم يكتب» لشخص (الشاشة بتنظّم كل قديش، وهون منقرّر إذا بيستاهل ينبعت أصلاً).
  /// بيرجّع true إذا انبعت فعلاً.
  bool sendTyping(String peer, bool on, {bool voice = false, DateTime? now}) {
    if (!on) {
      // «وقف»: بس إذا كنا بعتنا «عم يكتب» قبلها
      if (!_typingActive.remove(peer)) return false;
      _typingSentAt.remove(peer);
      return RasilConnection.instance.send({'t': 'typing', 'to': peer, 'on': false});
    }
    final t = now ?? DateTime.now();
    final p = presence.value[peer];
    if (p != null && !p.hidden && !p.online) return false; // مش متصل: ما حدا رح يشوفها
    if (p == null || p.hidden) {
      final last = _typingSentAt[peer];
      if (last != null && t.difference(last) < typingUnknownEvery) return false;
    }
    final ok = RasilConnection.instance.send({'t': 'typing', 'to': peer, 'on': true, if (voice) 'a': 'voice'});
    if (ok) {
      _typingSentAt[peer] = t;
      _typingActive.add(peer);
    }
    return ok;
  }

  // ───── متصل / آخر ظهور: اشتراك (السيرفر الجديد بيدفع التغييرات لحاله) ─────

  /// المحادثة يلي مشتركين بحالتها هلأ (وحدة بس).
  String? _presenceSub;

  /// انبعت الاشتراك على الاتصال الحالي؟ (بيرجع false مع كل انقطاع)
  bool _presenceSubSent = false;

  /// كم جواب لسا ناطرينه (كل طلب إله جواب واحد). أي إطار زيادة = دفعة من السيرفر.
  int _presenceAwaiting = 0;

  /// السيرفر بيدفع التغييرات (شفنا دفعة وحدة على الأقل): ما عاد في داعي نسأل كل شوي.
  bool _presencePushes = false;

  Timer? _presencePoll;

  /// دقايق من آخر طلب اشتراك (العدّاد بيمشي كل دقيقة، محلياً بس).
  int _presenceTicks = 0;

  static const _presenceTick = Duration(minutes: 1);

  /// كل دقيقتين: إذا السيرفر قديم (ما بيدفع)، أو الشخص ظاهر «متصل» (الخط الميت بينكشف متأخر عند السيرفر).
  static const presencePollTicks = 2;

  /// الاشتراك عند السيرفر بيعيش ١٠ دقايق: منجدّده كل ٥.
  static const presenceRenewTicks = 5;

  @visibleForTesting
  String? get presenceSubscribed => _presenceSub;

  @visibleForTesting
  bool get presencePushes => _presencePushes;

  /// للفحوصات: منرجّع حالة الاشتراك و«عم يكتب» لأولها.
  @visibleForTesting
  void debugResetPresence() {
    _presencePoll?.cancel();
    _presencePoll = null;
    _presenceSub = null;
    _presenceSubSent = false;
    _presenceAwaiting = 0;
    _presenceTicks = 0;
    _presencePushes = false;
    _typingSentAt.clear();
    _typingActive.clear();
    presence.value = const {};
  }

  /// فتحنا محادثة (أو رجعنا لها): منشترك بحالة الشخص.
  void subscribePresence(String peer) {
    if (_presenceSub != null && _presenceSub != peer) unsubscribePresence(_presenceSub!);
    if (_presenceSub == peer && _presenceSubSent) return; // مشتركين على هالاتصال
    _presenceSub = peer;
    _sendPresenceSub();
    _presencePoll?.cancel();
    _presencePoll = Timer.periodic(_presenceTick, (_) => _pollPresence());
  }

  /// طلعنا من المحادثة: منلغي الاشتراك.
  void unsubscribePresence(String peer) {
    if (_presenceSub != peer) return;
    _presencePoll?.cancel();
    _presencePoll = null;
    if (_presenceSubSent) RasilConnection.instance.send({'t': 'presence', 'of': peer, 'sub': false});
    _presenceSub = null;
    _presenceSubSent = false;
    _presenceAwaiting = 0;
  }

  void _sendPresenceSub() {
    final peer = _presenceSub;
    if (peer == null) return;
    if (RasilConnection.instance.send({'t': 'presence', 'of': peer, 'sub': true})) {
      _presenceSubSent = true;
      _presenceAwaiting++;
      _presenceTicks = 0;
    }
  }

  void _pollPresence() {
    final peer = _presenceSub;
    if (peer == null || !_foreground) return;
    _presenceTicks++;
    final p = presence.value[peer];
    final shownOnline = p != null && !p.hidden && p.online;
    if (_presenceTicks >= presenceRenewTicks ||
        (_presenceTicks >= presencePollTicks && (!_presencePushes || shownOnline))) {
      _sendPresenceSub();
    }
  }

  /// منسأل السيرفر: متصل؟ آخر ظهور؟ (هلأ = اشتراك؛ السيرفر القديم بيعتبره سؤال عادي)
  void askPresence(String peer) => subscribePresence(peer);

  void _setTyping(String peer, bool on, {bool voice = false}) {
    if (on && voice) {
      typingVoice.add(peer);
    } else {
      typingVoice.remove(peer);
    }
    final m = Map<String, DateTime>.of(typing.value);
    if (on) {
      m[peer] = DateTime.now().add(_typingShow);
    } else {
      m.remove(peer);
    }
    typing.value = m;
    _typingTimer?.cancel();
    if (m.isNotEmpty) {
      _typingTimer = Timer(_typingShow, () {
        final now = DateTime.now();
        final left = Map<String, DateTime>.of(typing.value)..removeWhere((_, until) => until.isBefore(now));
        if (left.length != typing.value.length) typing.value = left;
      });
    }
  }

  void _setPresence(String peer, Presence p) {
    presence.value = {...presence.value, peer: p};
  }

  // ───── رسائل معيّنة تغيّرت (تعديل، حذف، علامات) ─────
  // الشاشة بتحدّث أحدث صفحة بس؛ هيك بتعرف شو لازم تحدّث من الصفحات الأقدم.

  int _touchSeq = 0;
  final Map<String, int> _touched = {};

  /// رقم آخر تغيير.
  int get touchSeq => _touchSeq;

  /// الرسائل يلي تغيّرت بعد [seq].
  Set<String> touchedSince(int seq) => {
        for (final e in _touched.entries)
          if (e.value > seq) e.key,
      };

  void touch(Iterable<String> ids) {
    for (final id in ids) {
      _touched.remove(id);
      _touched[id] = ++_touchSeq;
    }
    // منخلّي آخر ٥٠٠ بس
    while (_touched.length > 500) {
      _touched.remove(_touched.keys.first);
    }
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
    if (_pumping) {
      _pumpAgain = true;
      return;
    }
    _pumping = true;
    _pumpTimer?.cancel();
    var retryLater = false;
    try {
      while (RasilConnection.instance.isOnline) {
        _pumpAgain = false;
        final row = await ChatStore.nextOutgoing();
        // انطلبنا ونحنا عم نسأل: ممكن انضاف شي بعد الجواب، منسأل كمان مرة (محلياً)
        if (row == null && _pumpAgain) continue;
        if (row == null) break;
        final id = row['id'] as String;
        final peer = row['peer'] as String;

        if (row['need_session'] == true) {
          // الدفعة ٦: مفتاح مجموعة لعضو ما في معه جلسة: منجيب مفاتيح كل الناقصين دفعة وحدة
          final g = row['group'];
          if (g is String) {
            if (!await GroupService.instance.ensureSessions(g)) {
              retryLater = true;
              break;
            }
            continue;
          }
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

        final result = await _sendOne(id, peer, row['body'] as String, row['push'] != false, group: row['group'] == true);
        if (result == 'sent') {
          await ChatStore.markSent(id, seq: _sentSeq);
          _changed();
        } else if (const {'not_on_rasil', 'bad_to', 'bad_body', 'bad_id', 'not_member'}.contains(result)) {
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

  /// رقم السيرفر لآخر رسالة مجموعة انبعتت (مكانها الصح بالمحادثة).
  int _sentSeq = 0;

  Future<String> _sendOne(String id, String peer, String body, bool push, {bool group = false}) async {
    final done = Completer<String>();
    _waitingId = id;
    _waiting = done;
    _sentSeq = 0;
    // push: false للعلامات (وصلت/انقرت)، حتى ما نصحّي موبايل الطرف التاني عالفاضي
    final msg = group
        ? {'t': 'gsend', 'id': id, 'g': peer, 'body': body, if (!push) 'push': false}
        : {'t': 'send', 'id': id, 'to': peer, 'body': body, if (!push) 'push': false};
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
        _syncPrivacy();
        // اتصال جديد: السيرفر نسي الاشتراك، منرجع نشترك
        _presenceSubSent = false;
        _presenceAwaiting = 0;
        _sendPresenceSub();
        // الدفعة ٢: ملفات انقطع رفعها
        MediaService.instance.resumeUploads();
      // الدفعة ٣: إشارة مكالمة (مشفّرة) أو رفض من السيرفر
      case 'call':
        {
          final from = f['from'];
          final body = f['body'];
          if (from is String && body is String) CallService.instance.onFrame(from, body);
        }
      case 'call_err':
        {
          final to = f['to'];
          if (to is String) CallService.instance.onError(to, (f['error'] ?? '').toString(), live: f['live'] == true);
        }
      case 'peers_ok':
        if (_peersSentGen == _peersGen) ChatStore.peersSynced().catchError((_) {});
      case 'typing':
        {
          final from = f['from'];
          if (from is String) _setTyping(from, f['on'] == true, voice: f['a'] == 'voice');
        }
      case 'presence':
        {
        final of = f['of'];
        if (of is String) {
          if (of == _presenceSub) {
            // أول إطار = جواب طلبنا؛ أي شي زيادة = السيرفر عم يدفع التغييرات لحاله
            if (_presenceAwaiting > 0) {
              _presenceAwaiting--;
            } else {
              _presencePushes = true;
            }
          }
          final seen = (f['seen'] as num?)?.toInt();
          _setPresence(
            of,
            f['hidden'] == true
                ? const Presence(hidden: true)
                : Presence(
                    online: f['online'] == true,
                    seen: seen == null ? null : DateTime.fromMillisecondsSinceEpoch(seen),
                  ),
          );
        }
        }
      case 'sent':
        if (f['id'] == _waitingId && _waiting?.isCompleted == false) {
          final seq = f['seq'];
          if (seq is num) _sentSeq = seq.toInt();
          _waiting!.complete('sent');
        }
      case 'error':
        if (f['id'] == _waitingId && _waiting?.isCompleted == false) {
          _waiting!.complete((f['error'] ?? 'retry').toString());
        }
      case '_down':
        _presenceSubSent = false;
        _presenceAwaiting = 0;
        _typingActive.clear();
        _typingSentAt.clear();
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
        // وصلت منه رسالة: أكيد ما عاد عم يكتب، وأكيد متصل
        if (typing.value.containsKey(from)) _setTyping(from, false);
        // الدفعة ٢: الصور والصوتيات بتنزل لحالها (الفيديو بكبسة)
        final mk = r?['media'];
        if (r?['walkie'] == true && _foreground) {
          // الدفعة ٥: لاسلكي من جهة اتصال: بيشتغل لحاله والتطبيق مفتوح
          unawaited(MediaService.instance.walkieIncoming(id, from));
        } else if (mk == 'image' || mk == 'voice') {
          MediaService.instance.autoDownloadId(id);
        }
        {
          final old = presence.value[from];
          if (old != null && !old.hidden) _setPresence(from, const Presence(online: true));
        }
        _changed();
        _schedulePump(_receiptDelay);
      case 'turn': // المرحلة ٧.٢: لعب الطرف التاني، أو وصل دور بمتخفّي
        final ids = r?['ids'];
        if (ids is List) touch(ids.whereType<String>());
        _changed();
        // صاحب جولة متخفّي: الخزنة بتجهّز ردود لحالها وقت الاستلام
        unawaited(pump());
      case 'edit':
      case 'delete':
      case 'receipt':
        final ids = r?['ids'];
        if (ids is List) touch(ids.whereType<String>());
        _changed();
      case 'ttl':
        _changed();
      case 'retry':
        pump();
      case 'gkey':
        // الدفعة ٦: مفتاح مرسل بمجموعة وصل (ورسائله الناطرة انفتحت، وممكن بينها حركات لعبة)
        _changed();
        unawaited(pump());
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

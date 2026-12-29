import 'dart:async';

import 'package:flutter/widgets.dart';

import 'chat_store.dart';
import 'connection.dart';
import 'group_calls.dart';
import 'media_service.dart';
import 'messenger.dart';

/// نتيجة طلب إدارة (إنشاء، إضافة، إزالة…).
class GroupResult {
  const GroupResult({required this.ok, this.error, this.g, this.added = const [], this.skipped = const []});

  final bool ok;
  final String? error;
  final String? g;
  final List<String> added;

  /// يلي ما انضافوا (لازم يكون الشخص ضايفك جهة اتصال عنده).
  final List<String> skipped;

  /// نص الخطأ للمستخدم (بالفصحى).
  String get message => switch (error) {
        'not_admin' => 'هذا الإجراء للمشرفين فقط.',
        'full' => 'وصلت المجموعة إلى الحد الأقصى (٢٥٦ عضواً).',
        'too_many_requests' => 'طلبات كثيرة خلال وقت قصير. انتظر قليلاً ثم حاول.',
        'not_member' => 'لم تعد عضواً في هذه المجموعة.',
        'offline' => 'لا يوجد اتصال بالخادم. تأكد من الإنترنت ثم حاول.',
        _ => 'تعذّر تنفيذ الطلب. حاول مجدداً.',
      };
}

/// المجموعات (الدفعة ٦): بين الخزنة (Kotlin) وصندوق المجموعة بالسيرفر.
///
/// - الرسائل بتوصل بالترتيب (رقم السيرفر seq). إذا وصلت وحدة فوراً وكان قبلها شي ناقص،
///   منسحب من آخر رقم عندي (طلب واحد لكل ١٠٠ رسالة).
/// - «ready» بيقول أي مجموعات فيها جديد وأنا مسكّر: منسحبها.
/// - بعد ما نخلص منقول «استلمت لهون» (gack) مرة كل ٣ ثواني بالكتير لكل مجموعة، لحتى
///   السيرفر ينظّف السجل.
///
/// القاعدة الذهبية (كلفة كل ضغطة):
/// - رسالة بمجموعة: طلبين (صندوقي وصندوق المجموعة)، وطلب لكل عضو متصل. العضو المسكّر
///   بيكلّف طلب واحد مهما وصله رسائل، لحتى يفتح ويسحبها بطلب.
/// - أول رسالة مني بمجموعة: كمان رسالة «مفتاح» ثنائية لكل عضو (مرة وحدة).
class GroupService with WidgetsBindingObserver {
  GroupService._();

  static final GroupService instance = GroupService._();

  StreamSubscription<Map<String, dynamic>>? _sub;
  Future<void> _chain = Future.value();
  final Map<String, Completer<Map<String, dynamic>>> _waiting = {};
  final Set<String> _pulling = {};
  final Set<String> _pullAgain = {};
  final Map<String, int> _ackSeq = {};
  final Map<String, Timer> _ackTimers = {};
  int _rid = 0;

  static const _timeout = Duration(seconds: 20);
  static const _ackEvery = Duration(seconds: 3);

  void start() {
    if (_sub != null) return;
    _sub = RasilConnection.instance.frames.listen(_onFrame);
  }

  String _newRid() => 'r${DateTime.now().microsecondsSinceEpoch}-${_rid++}';

  /// طلب وجوابه (gres / ginfo).
  Future<Map<String, dynamic>> _ask(Map<String, dynamic> msg, {String? key}) async {
    final k = key ?? _newRid();
    if (key == null) msg['rid'] = k;
    final c = Completer<Map<String, dynamic>>();
    _waiting[k]?.complete({'ok': false, 'error': 'retry'});
    _waiting[k] = c;
    if (!RasilConnection.instance.send(msg)) {
      _waiting.remove(k);
      return {'ok': false, 'error': 'offline'};
    }
    try {
      return await c.future.timeout(_timeout, onTimeout: () => {'ok': false, 'error': 'timeout'});
    } finally {
      if (_waiting[k] == c) _waiting.remove(k);
    }
  }

  GroupResult _result(Map<String, dynamic> r) => GroupResult(
        ok: r['ok'] == true,
        error: r['error']?.toString(),
        g: r['g'] as String?,
        added: [for (final x in (r['added'] as List? ?? const [])) if (x is String) x],
        skipped: [for (final x in (r['skipped'] as List? ?? const [])) if (x is String) x],
      );

  // ───────────── الإنشاء والإدارة ─────────────

  /// مجموعة جديدة: الاسم مشفّر (بيروح للأعضاء برسالة)، والسيرفر بيعرف الأعضاء بس.
  Future<GroupResult> create(String name, List<String> members) async {
    final r = await _ask({'t': 'gcreate', 'ids': members});
    final res = _result(r);
    if (!res.ok || res.g == null) return res;
    await ChatStore.groupCreated(res.g!, name, res.added);
    Messenger.instance.notifyChanged();
    unawaited(Messenger.instance.pump());
    return res;
  }

  Future<GroupResult> add(String g, List<String> ids) async {
    final res = _result(await _ask({'t': 'gadd', 'g': g, 'ids': ids}));
    if (res.ok) {
      unawaited(_pull(g));
      // الجداد ما وصلهن اسم المجموعة (مشفّر، انبعت قبل ما ينضافوا): منرجّع نبعته
      if (res.added.isNotEmpty && await ChatStore.groupResendName(g)) unawaited(Messenger.instance.pump());
    }
    return res;
  }

  Future<GroupResult> remove(String g, String peer) async {
    final res = _result(await _ask({'t': 'gremove', 'g': g, 'id': peer}));
    if (res.ok) unawaited(_pull(g));
    return res;
  }

  Future<GroupResult> setAdmin(String g, String peer, bool admin) async {
    final res = _result(await _ask({'t': 'grole', 'g': g, 'id': peer, 'role': admin ? 1 : 0}));
    if (res.ok) unawaited(_pull(g));
    return res;
  }

  Future<GroupResult> leave(String g) async {
    final res = _result(await _ask({'t': 'gleave', 'g': g}));
    // مش عضو أصلاً (انطردت وما وصلني): كمان منعتبره طالع
    if (res.ok || res.error == 'not_member') {
      await GroupCallService.instance.leaveIf(g);
      await ChatStore.groupMarkLeft(g);
      Messenger.instance.notifyChanged();
      return const GroupResult(ok: true);
    }
    return res;
  }

  Future<bool> rename(String g, String name) async {
    final ok = await ChatStore.groupRename(g, name);
    Messenger.instance.notifyChanged();
    if (ok) unawaited(Messenger.instance.pump());
    return ok;
  }

  /// قائمة الأعضاء من السيرفر (بعد ما انضفت، أو للتصحيح).
  Future<bool> refreshInfo(String g) async {
    final r = await _ask({'t': 'ginfo', 'g': g}, key: 'info:$g');
    if (r['ok'] != true) {
      if (r['error'] == 'not_member') {
        await ChatStore.groupMarkLeft(g);
        Messenger.instance.notifyChanged();
      }
      return false;
    }
    final ok = await ChatStore.groupSetMembers(g, (r['members'] as List?) ?? const []);
    Messenger.instance.notifyChanged();
    final call = r['call'];
    if (call is Map) GroupCallService.instance.onCallInfo(g, Map<String, dynamic>.from(call));
    return ok;
  }

  /// مفاتيح أعضاء ما في معهن جلسة (لحتى يوصلهن مفتاح المرسل تبعي). بيرجّع false إذا لازم نعيد بعدين.
  Future<bool> ensureSessions(String g) async {
    try {
      final need = await ChatStore.groupNeedSessions(g);
      if (need.isEmpty) return true;
      final bundles = await fetchGroupKeys(g, need);
      final ok = (await ChatStore.groupStartSessions(bundles)).toSet();
      // يلي ما رجعوا (مش على رَسيل، أو طلعوا من المجموعة): منشيل رسائل مفاتيحهن
      final gone = [for (final p in need) if (!ok.contains(p)) p];
      if (gone.isNotEmpty) await ChatStore.groupDropKeys(g, gone);
      return true;
    } on ChatError catch (e) {
      if (e.code == 'not_member') {
        await ChatStore.groupMarkLeft(g);
        Messenger.instance.notifyChanged();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ───────────── الاستلام ─────────────

  void _onFrame(Map<String, dynamic> f) {
    switch (f['t']) {
      case 'ready':
        unawaited(adoptOrphans());
        final gp = f['gp'];
        if (gp is List) {
          for (final g in gp) {
            if (g is String) unawaited(_pull(g));
          }
        }
      case 'gres':
        final rid = f['rid'];
        if (rid is String) _waiting[rid]?.complete(f);
        // ردود المكالمة الجماعية
        if (f['op'] != null) GroupCallService.instance.onResult(f);
      case 'ginfo':
        final g = f['g'];
        if (g is String) _waiting['info:$g']?.complete(f);
      case 'gmsg':
        _chain = _chain.then((_) => _receive(f, pulled: false));
      case 'gmsgs':
        _chain = _chain.then((_) => _receivePulled(f));
      case 'gcall':
        GroupCallService.instance.onFrame(f);
      case '_down':
        for (final c in _waiting.values) {
          if (!c.isCompleted) c.complete({'ok': false, 'error': 'offline'});
        }
        _waiting.clear();
        _pulling.clear();
        _pullAgain.clear();
    }
  }

  /// منسحب رسائل مجموعة من آخر رقم عندي (وحدة بكل مرة لكل مجموعة).
  Future<void> _pull(String g) async {
    if (_pulling.contains(g)) {
      _pullAgain.add(g);
      return;
    }
    _pulling.add(g);
    final after = await ChatStore.groupLast(g);
    if (!RasilConnection.instance.send({'t': 'gpull', 'g': g, 'after': after})) {
      _pulling.remove(g);
    }
  }

  /// سحب يدوي (فتحت المجموعة، أو بعد ما انضفت).
  Future<void> pull(String g) => _pull(g);

  Future<void> _receivePulled(Map<String, dynamic> f) async {
    final g = f['g'];
    if (g is! String) return;
    _pulling.remove(g);
    if (f['ok'] != true) {
      if (f['error'] == 'not_member') {
        await ChatStore.groupMarkLeft(g);
        Messenger.instance.notifyChanged();
      }
      return;
    }
    final msgs = f['msgs'];
    if (msgs is List) {
      for (final m in msgs) {
        if (m is Map<String, dynamic>) await _receive(m, pulled: true);
      }
    }
    if (f['more'] == true || _pullAgain.remove(g)) unawaited(_pull(g));
  }

  Future<void> _receive(Map<String, dynamic> f, {required bool pulled}) async {
    final g = f['g'];
    final seq = f['seq'];
    if (g is! String || seq is! num) return;
    Map<Object?, Object?>? r;
    try {
      r = await ChatStore.groupReceive(f, openPeer: Messenger.instance.seenPeer, pulled: pulled);
    } catch (_) {
      // الخزنة ما قدرت: منسحب بعدين من آخر رقم انحفظ
      unawaited(_pull(g));
      return;
    }
    switch (r?['kind']) {
      case 'gap':
        // في رسائل قبلها ما وصلت (خط ضعيف): منسحب من آخر رقم عندي
        unawaited(_pull(g));
        return;
      case 'dup':
        return;
      case 'unknown':
        // مجموعة أنا فيها عالسيرفر بس مش عندي (رجعت ركّبت التطبيق): مرة وحدة منعملها
        unawaited(_adopt(g));
        return;
      case 'text':
        final mk = r?['media'];
        final id = r?['id'];
        if (id is String && r?['walkie'] == true && Messenger.instance.foreground) {
          // لاسلكي بالمجموعة: بيشتغل لحاله والتطبيق مفتوح (بالدور إذا وصل أكتر من وحدة)
          unawaited(MediaService.instance.walkieIncoming(id, g));
        } else if ((mk == 'image' || mk == 'voice') && id is String) {
          MediaService.instance.autoDownloadId(id);
        }
      case 'joined':
        // انضفت: القائمة الكاملة للأعضاء
        unawaited(refreshInfo(g));
      case 'removed':
        await GroupCallService.instance.leaveIf(g);
      case 'gcall':
        if (r?['mine'] != true) {
          GroupCallService.instance.onRing(
            g,
            cid: (r?['cid'] ?? '').toString(),
            by: r?['by'] as String?,
            video: r?['video'] == true,
            at: (r?['at'] as num?)?.toInt() ?? 0,
          );
        }
      case 'gcallend':
        GroupCallService.instance.onCallEnded(g, (r?['cid'] ?? '').toString());
      case 'turn':
        // المرحلة ٧.٢ب: حركة بمتخفّي. الخزنة ممكن جهّزت أحداث آلية (أدوار، كشف): منبعتها
        final ids = r?['ids'];
        if (ids is List) Messenger.instance.touch(ids.whereType<String>());
        unawaited(Messenger.instance.pump());
      case 'pending':
        // ما عندي مفتاح المرسل لسا: الخزنة طلبته (رسالة ثنائية بالدور)
        unawaited(Messenger.instance.pump());
    }
    Messenger.instance.notifyChanged();
    _ack(g, seq.toInt());
  }

  bool _orphansBusy = false;

  /// مجموعات رجعت محادثاتها من نسخة احتياطية (الدفعة ٨): منسأل السيرفر عن أعضائها هلأ،
  /// ومنسحبها لحتى يرجع يبعتلنا. الكلفة: طلبين لكل مجموعة، مرة وحدة بعد الاستعادة.
  /// بلا نسخة ما في ولا طلب (سؤال محلي بس).
  Future<void> adoptOrphans() async {
    if (_orphansBusy) return;
    _orphansBusy = true;
    try {
      for (final g in await ChatStore.groupOrphans()) {
        final r = await _ask({'t': 'ginfo', 'g': g}, key: 'info:$g');
        if (r['ok'] == true) {
          await ChatStore.groupAdopt(g, (r['members'] as List?) ?? const [], (r['last'] as num?)?.toInt() ?? 0);
          await _pull(g);
        } else if (r['error'] == 'not_member') {
          await ChatStore.groupRestoreLeft(g);
        } else {
          return; // انقطعنا: منكمّل مع الاتصال الجاي
        }
        Messenger.instance.notifyChanged();
      }
    } catch (_) {
      // الخزنة مشغولة: منجرّب مع الاتصال الجاي
    } finally {
      _orphansBusy = false;
    }
  }

  final Set<String> _adopting = {};

  Future<void> _adopt(String g) async {
    if (!_adopting.add(g)) return;
    final r = await _ask({'t': 'ginfo', 'g': g}, key: 'info:$g');
    if (r['ok'] == true) {
      final last = (r['last'] as num?)?.toInt() ?? 0;
      if (await ChatStore.groupAdopt(g, (r['members'] as List?) ?? const [], last)) {
        Messenger.instance.notifyChanged();
      }
    }
  }

  /// «استلمت لهون» (مجمّعة: مرة كل ٣ ثواني بالكتير لكل مجموعة).
  void _ack(String g, int seq) {
    final old = _ackSeq[g] ?? 0;
    if (seq <= old) return;
    _ackSeq[g] = seq;
    _ackTimers[g] ??= Timer(_ackEvery, () {
      _ackTimers.remove(g);
      final s = _ackSeq[g];
      if (s != null) RasilConnection.instance.send({'t': 'gack', 'g': g, 'seq': s});
    });
  }
}

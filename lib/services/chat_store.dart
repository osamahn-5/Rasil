import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/services.dart';

import 'mt_game.dart';
import 'xo_game.dart';

import '../data/session.dart';
import 'server_check.dart' show kServerUrl;

/// حالة رسالة مني.
enum MsgStatus { failed, pending, sent, delivered, read }

MsgStatus _status(int s) => switch (s) {
      -1 => MsgStatus.failed,
      1 => MsgStatus.sent,
      2 => MsgStatus.delivered,
      3 => MsgStatus.read,
      _ => MsgStatus.pending,
    };

/// رسالة بالمحادثة.
class ChatMsg {
  const ChatMsg({
    required this.id,
    required this.mine,
    required this.system,
    required this.text,
    required this.time,
    required this.status,
    this.edited = false,
    this.deleted = false,
    this.reply,
    this.media,
    this.pos = 0,
    this.sender,
    this.senderName,
    this.ink = false,
    this.game,
    this.mt,
  });

  factory ChatMsg.from(Map<Object?, Object?> m) {
    final dir = (m['dir'] as num?)?.toInt() ?? 0;
    final replyTo = m['reply_to'] as String?;
    return ChatMsg(
      id: m['id'] as String,
      mine: dir == 1,
      system: dir == 2,
      text: (m['body'] ?? '') as String,
      time: DateTime.fromMillisecondsSinceEpoch((m['ts'] as num?)?.toInt() ?? 0),
      status: _status((m['status'] as num?)?.toInt() ?? 0),
      edited: m['edited'] == true,
      deleted: m['deleted'] == true,
      media: m['mkind'] == null ? null : MediaInfo.from(m),
      pos: (m['pos'] as num?)?.toDouble() ?? 0,
      sender: m['sender'] as String?,
      senderName: m['sender_name'] as String?,
      ink: m['ink'] == true,
      game: XoGame.parse(m['game']),
      mt: MtGame.parse(m['mt']),
      reply: replyTo == null
          ? null
          : ReplyRef(
              id: replyTo,
              found: m['reply_found'] == true,
              text: (m['reply_body'] ?? '') as String,
              mine: m['reply_mine'] == true,
              deleted: m['reply_deleted'] == true,
              kind: m['reply_kind'] as String?,
              name: m['reply_name'] as String?,
            ),
    );
  }

  /// الدفعة ٦: بالمجموعات، مين بعت الرسالة (رقم حسابه واسمه للعرض).
  final String? sender;
  final String? senderName;

  /// المرحلة ٧: حبر سري (النص مغطّى لحتى ينلمس).
  final bool ink;

  /// المرحلة ٧.٢: لعبة إكس أو (وقتها text = اسمها بس).
  final XoGame? game;

  /// المرحلة ٧.٢ب: لعبة متخفّي بالمجموعة.
  final MtGame? mt;

  bool get isGame => game != null || mt != null;

  final String id;
  final bool mine;
  final bool system;
  final String text;
  final DateTime time;
  final MsgStatus status;

  /// انعدّلت بعد ما انبعتت.
  final bool edited;

  /// انحذفت عند الجميع (النص انمسح فعلياً).
  final bool deleted;

  /// الرسالة يلي عم يرد عليها (إذا في).
  final ReplyRef? reply;

  /// صورة / فيديو / رسالة صوتية (الدفعة ٢). النص (text) وقتها هو التعليق.
  final MediaInfo? media;

  /// مفتاح الترتيب بالخزنة (لطلب الصفحة الأقدم). 0 = مش معروف.
  final double pos;

  /// بعدها ضمن الـ ٢٤ ساعة للتعديل والحذف عند الجميع؟
  bool get editable =>
      mine &&
      !deleted &&
      status != MsgStatus.failed &&
      DateTime.now().difference(time) < const Duration(hours: 24);

  /// التعديل للنصوص بس (الوسائط بتنحذف وبتنبعت من جديد).
  bool get textEditable => editable && media == null && !isGame;
}

/// نوع الوسائط.
enum MediaKind { image, video, voice, file }

/// حالة ملف الوسائط.
/// gone = رجعت من نسخة احتياطية بلا وسائط (الدفعة ٨): الملف مش عندي ولا عالسيرفر.
enum MediaState { remote, sending, ready, failed, gone }

/// وصف ملف وسائط (بدون المفتاح: المفتاح ما بيطلع من الخزنة).
class MediaInfo {
  const MediaInfo({
    required this.kind,
    required this.mid,
    required this.size,
    required this.state,
    this.width = 0,
    this.height = 0,
    this.duration = Duration.zero,
    this.thumb,
    this.name,
    this.mime,
    this.walkie = false,
  });

  factory MediaInfo.from(Map<Object?, Object?> m) {
    final thumb = m['mthumb'] as String?;
    Uint8List? bytes;
    if (thumb != null && thumb.isNotEmpty) {
      try {
        bytes = base64Decode(thumb);
      } catch (_) {}
    }
    return MediaInfo(
      kind: switch (m['mkind']) {
        'video' => MediaKind.video,
        'voice' => MediaKind.voice,
        'file' => MediaKind.file,
        _ => MediaKind.image,
      },
      name: m['mname'] as String?,
      walkie: m['mwalkie'] == true,
      mime: m['mmime'] as String?,
      mid: (m['mid'] ?? '') as String,
      size: (m['msize'] as num?)?.toInt() ?? 0,
      width: (m['mw'] as num?)?.toInt() ?? 0,
      height: (m['mh'] as num?)?.toInt() ?? 0,
      duration: Duration(milliseconds: (m['mdur'] as num?)?.toInt() ?? 0),
      thumb: bytes,
      state: switch ((m['mstate'] as num?)?.toInt() ?? 0) {
        1 => MediaState.sending,
        2 => MediaState.ready,
        -1 => MediaState.failed,
        -2 => MediaState.gone,
        _ => MediaState.remote,
      },
    );
  }

  final MediaKind kind;
  final String mid;
  final int size;
  final int width;
  final int height;
  final Duration duration;
  final Uint8List? thumb;
  final MediaState state;

  /// اسم الملف الأصلي (للملفات والمستندات).
  final String? name;

  /// نوع الملف (MIME) لحتى الموبايل يعرف بأي تطبيق يفتحه.
  final String? mime;

  /// الدفعة ٥: رسالة لاسلكي (صوت بيشتغل لحاله عند المستلم).
  final bool walkie;

  /// امتداد الملف بأحرف كبيرة («PDF»)، أو «ملف».
  String get extLabel {
    final n = name ?? '';
    final i = n.lastIndexOf('.');
    if (i < 0 || i == n.length - 1 || n.length - i > 6) return 'ملف';
    return n.substring(i + 1).toUpperCase();
  }

  /// نسبة العرض للطول (للصور والفيديو).
  double get aspect {
    if (width <= 0 || height <= 0) return kind == MediaKind.video ? 16 / 9 : 1;
    return (width / height).clamp(0.5, 2.0);
  }
}

String mediaLabel(MediaKind? k) => switch (k) {
      MediaKind.image => '📷 صورة',
      MediaKind.video => '🎥 فيديو',
      MediaKind.voice => '🎤 رسالة صوتية',
      MediaKind.file => '📎 ملف',
      null => '',
    };

/// «١٫٢ ميغا» / «٣٤٠ كيلو».
String sizeLabel(int bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} ميغا';
  return '${(bytes / 1024).ceil()} كيلو';
}

/// «1:05».
String durLabel(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// اقتباس الرد: الرسالة الأصلية (من عندي).
class ReplyRef {
  const ReplyRef({
    required this.id,
    required this.found,
    required this.text,
    required this.mine,
    required this.deleted,
    this.kind,
    this.name,
  });

  /// نوع الأصلية إذا كانت وسائط.
  final String? kind;

  /// بالمجموعات: اسم مرسل الأصلية.
  final String? name;

  final String id;

  /// الأصلية لسا موجودة عندي؟
  final bool found;
  final String text;
  final bool mine;
  final bool deleted;
}

/// خيارات الرسائل المؤقتة (ثواني) ونصّها.
const ttlChoices = <int>[0, 86400, 604800, 7776000];

String ttlLabel(int s) => switch (s) {
      86400 => '٢٤ ساعة',
      604800 => '٧ أيام',
      7776000 => '٩٠ يوماً',
      _ => 'إيقاف',
    };

/// حالة الشخص عندي.
enum PeerState { request, ok, blocked }

/// شخص منحكي معه (حسابه على رَسيل).
/// حالة رمز الأمان مع شخص.
enum SafetyState { none, verified, changed }

SafetyState safetyFrom(Object? v) => switch ((v as num?)?.toInt() ?? 0) {
      1 => SafetyState.verified,
      2 => SafetyState.changed,
      _ => SafetyState.none,
    };

/// رمز الأمان: ٦٠ رقم (١٢ مجموعة × ٥)، محسوب محلياً من مفتاحي ومفتاحه.
class SafetyInfo {
  const SafetyInfo(this.digits, this.safety);

  final String digits;
  final SafetyState safety;

  List<String> get groups => [
        for (var i = 0; i + 5 <= digits.length; i += 5) digits.substring(i, i + 5),
      ];
}

class Contact {
  const Contact({
    required this.peer,
    this.phone,
    this.name,
    this.unread = 0,
    this.verified = false,
    this.state = PeerState.ok,
    this.muted = false,
    this.safety = SafetyState.none,
    this.ttl = 0,
    this.hidden = false,
    this.kind = 0,
  });

  factory Contact.from(Map<Object?, Object?> m) => Contact(
        peer: m['peer'] as String,
        phone: m['phone'] as String?,
        name: m['name'] as String?,
        unread: (m['unread'] as num?)?.toInt() ?? 0,
        verified: m['verified'] == true,
        state: switch ((m['state'] as num?)?.toInt() ?? 1) {
          0 => PeerState.request,
          2 => PeerState.blocked,
          _ => PeerState.ok,
        },
        muted: m['muted'] == true,
        safety: safetyFrom(m['safety']),
        ttl: (m['ttl'] as num?)?.toInt() ?? 0,
        hidden: m['hidden'] == true,
        kind: (m['kind'] as num?)?.toInt() ?? ((m['peer'] as String?)?.startsWith('g') == true ? 1 : 0),
      );

  final String peer;
  final String? phone;
  final String? name;
  final int unread;
  final bool verified;
  final PeerState state;

  /// إشعاراته مكتومة (الرسائل بتوصل، بس بلا إشعار).
  final bool muted;

  /// رمز الأمان: ما تحقّقت / تحقّقت / تغيّر بعد التحقق (الإرسال موقوف).
  final SafetyState safety;

  /// الرسائل المؤقتة: بعد كم ثانية بتنحذف الرسائل الجديدة. ٠ = متوقفة.
  final int ttl;

  /// محادثة مخفية (بتنفتح من «المحادثات المخفية» بقفل الموبايل).
  final bool hidden;

  /// الدفعة ٦: 0 = شخص، 1 = مجموعة.
  final int kind;

  bool get isGroup => kind == 1;

  /// الاسم يلي كتبه هو، وإلا رقمه.
  String get title {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) return n;
    return phone ?? 'مستخدم رَسيل';
  }
}

/// سطر بقائمة الدردشات.
class ChatSummary {
  const ChatSummary({
    required this.contact,
    this.last,
    this.time,
    this.lastMine = false,
    this.lastStatus = MsgStatus.pending,
    this.lastDeleted = false,
    this.lastKind,
    this.senderName,
  });

  factory ChatSummary.from(Map<Object?, Object?> m) {
    final ts = (m['ts'] as num?)?.toInt() ?? 0;
    final dir = (m['dir'] as num?)?.toInt() ?? -1;
    return ChatSummary(
      contact: Contact.from(m),
      last: m['last'] as String?,
      time: ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts) : null,
      lastMine: dir == 1,
      lastStatus: _status((m['status'] as num?)?.toInt() ?? 0),
      lastDeleted: m['deleted'] == true,
      senderName: m['sender_name'] as String?,
      lastKind: switch (m['mkind']) {
        'image' => MediaKind.image,
        'video' => MediaKind.video,
        'voice' => MediaKind.voice,
        'file' => MediaKind.file,
        _ => null,
      },
    );
  }

  final Contact contact;
  final String? last;
  final DateTime? time;
  final bool lastMine;
  final MsgStatus lastStatus;
  final bool lastDeleted;
  final MediaKind? lastKind;

  /// بالمجموعات: اسم مرسل آخر رسالة (إذا مش أنا).
  final String? senderName;

  /// نص آخر رسالة للعرض بالقائمة.
  String get preview {
    final who = (senderName != null && !lastMine) ? '$senderName: ' : '';
    if (lastDeleted) return lastMine ? 'حذفتَ هذه الرسالة' : '${who}تم حذف هذه الرسالة';
    if (lastKind != null) {
      final cap = last ?? '';
      return who + (cap.isEmpty ? mediaLabel(lastKind) : '${mediaLabel(lastKind)}: $cap');
    }
    if (last == null) return contact.isGroup ? 'مجموعة جديدة' : 'محادثة جديدة';
    return who + last!;
  }
}

/// خطأ مفهوم للمستخدم (النص بالفصحى).
class ChatError implements Exception {
  const ChatError(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// الخزنة (Kotlin): الجلسات والرسائل كلها مشفّرة على الموبايل.
class ChatStore {
  static const _ch = MethodChannel('app.rasil/chat');

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      // بالفحص على الكمبيوتر ما في خزنة
      return null;
    }
  }

  /// [hidden]: المحادثات المخفية بس (وإلا كلها إلا المخفية).
  static Future<List<ChatSummary>> chats({bool hidden = false}) async {
    final list = await _call<List<Object?>>('chats', hidden ? {'hidden': true} : null) ?? const [];
    return [for (final m in list) ChatSummary.from(m! as Map<Object?, Object?>)];
  }

  /// رسائل المحادثة (الأقدم أول): آخر [limit] رسالة، أو الصفحة يلي قبل [before] (pos)،
  /// أو بس الرسائل [ids] (لتحديث رسائل بصفحة قديمة).
  static Future<List<ChatMsg>> messages(
    String peer, {
    int limit = 300,
    double? before,
    List<String>? ids,
  }) async {
    final list = await _call<List<Object?>>('messages', {
          'peer': peer,
          'limit': ids != null ? ids.length.clamp(1, 1000) : limit,
          if (before != null) 'before': before,
          if (ids != null) 'ids': ids,
        }) ??
        const [];
    return [for (final m in list) ChatMsg.from(m! as Map<Object?, Object?>)];
  }

  static Future<Contact?> contact(String peer) async {
    final m = await _call<Map<Object?, Object?>>('contact', {'peer': peer});
    return m == null ? null : Contact.from(m);
  }

  static Future<Contact?> findByPhone(String phone) async {
    final m = await _call<Map<Object?, Object?>>('findByPhone', {'phone': phone});
    return m == null ? null : Contact.from(m);
  }

  static Future<Contact> startSession(Map<String, dynamic> bundle, String phone) async {
    final m = await _call<Map<Object?, Object?>>('startSession', {'bundle': bundle, 'phone': phone});
    if (m == null) throw const ChatError('keys', 'تعذّر إنشاء جلسة مشفّرة.');
    return Contact.from(m);
  }

  static Future<ChatMsg?> queueText(String peer, String text, {String? replyTo, bool ink = false}) async {
    final m = await _call<Map<Object?, Object?>>(
        'queueText', {'peer': peer, 'text': text, if (replyTo != null) 'replyTo': replyTo, if (ink) 'ink': true});
    return m == null ? null : ChatMsg.from(m);
  }

  // ───── الدفعة ١ ─────

  static Future<bool> editMessage(String peer, String id, String text) async =>
      await _call<bool>('editMessage', {'peer': peer, 'id': id, 'text': text}) ?? false;

  static Future<bool> deleteForAll(String peer, String id) async =>
      await _call<bool>('deleteForAll', {'peer': peer, 'id': id}) ?? false;

  /// المرحلة ٧.٢: لعبة إكس أو جديدة. بيرجّع رقمها (null = ما زبط).
  static Future<String?> gameStart(String peer) => _call<String>('gameStart', {'peer': peer});

  static Future<bool> gamePlay(String peer, String id, int cell) async =>
      await _call<bool>('gamePlay', {'peer': peer, 'id': id, 'cell': cell}) ?? false;

  /// المرحلة ٧.٢ب: لعبة متخفّي جديدة بمجموعة. بيرجّع رقمها، أو بيرمي PlatformException(big_group).
  static Future<String?> mtNew(String peer, {required List<String> cats, required int laps, required bool hint}) =>
      _call<String>('mtNew', {'peer': peer, 'cats': cats, 'laps': laps, 'hint': hint});

  /// حركة بلعبة متخفّي (join, leave, begin, ask, answer, done, openVote, vote, closeVote, guess, closeGuess, kick, end, role).
  static Future<bool> mtAct(String peer, String id, String act,
          {int? i, String? text, List<int>? nums, String? p, int? k}) async =>
      await _call<bool>('mtAct', {
        'peer': peer, 'id': id, 'act': act, //
        if (i != null) 'i': i,
        if (text != null) 'text': text,
        if (nums != null) 'nums': nums,
        if (p != null) 'p': p,
        if (k != null) 'k': k,
      }) ??
      false;

  static Future<bool> deleteForMe(String peer, String id) async =>
      await _call<bool>('deleteForMe', {'peer': peer, 'id': id}) ?? false;

  static Future<bool> accept(String peer) async => await _call<bool>('accept', {'peer': peer}) ?? false;

  static Future<bool> setBlocked(String peer, bool blocked) async =>
      await _call<bool>('setBlocked', {'peer': peer, 'blocked': blocked}) ?? false;

  static Future<bool> ignore(String peer) async => await _call<bool>('ignore', {'peer': peer}) ?? false;

  static Future<Map<Object?, Object?>?> peersToSync() => _call('peersToSync');

  static Future<void> peersSynced() => _call<bool>('peersSynced');

  static Future<String> seenPolicy() async => await _call<String>('seenPolicy') ?? 'contacts';

  static Future<void> setSeenPolicy(String policy) => _call<bool>('setSeenPolicy', {'policy': policy});

  static Future<Map<Object?, Object?>?> nextOutgoing() => _call('nextOutgoing');

  static Future<void> markSent(String id, {int seq = 0}) =>
      _call<bool>('markSent', {'id': id, if (seq > 0) 'seq': seq});

  // ───── الدفعة ٦: المجموعات ─────

  static Future<Contact?> groupCreated(String g, String name, List<String> members) async {
    final m = await _call<Map<Object?, Object?>>('groupCreated', {'g': g, 'name': name, 'members': members});
    return m == null ? null : Contact.from(m);
  }

  /// رسالة أو حدث من المجموعة (بالترتيب). [pulled] = من سحب.
  static Future<Map<Object?, Object?>?> groupReceive(Map<String, dynamic> f, {String? openPeer, required bool pulled}) =>
      _call('groupReceive', {
        'g': f['g'],
        'seq': f['seq'],
        'id': f['id'],
        'from': f['from'],
        'body': f['body'],
        'sys': f['sys'],
        'open': openPeer,
        'pulled': pulled,
      });

  static Future<GroupInfo?> groupInfo(String g) async {
    final m = await _call<Map<Object?, Object?>>('groupInfo', {'g': g});
    return m == null ? null : GroupInfo.from(m);
  }

  static Future<bool> groupSetMembers(String g, List<Object?> members) async =>
      await _call<bool>('groupSetMembers', {'g': g, 'members': members}) ?? false;

  static Future<void> groupMarkLeft(String g) => _call<bool>('groupMarkLeft', {'g': g});

  static Future<bool> groupDelete(String g) async => await _call<bool>('groupDelete', {'g': g}) ?? false;

  static Future<bool> groupRename(String g, String name) async =>
      await _call<bool>('groupRename', {'g': g, 'name': name}) ?? false;

  static Future<int> groupLast(String g) async => await _call<int>('groupLast', {'g': g}) ?? 0;

  static Future<bool> groupResendName(String g) async =>
      await _call<bool>('groupResendName', {'g': g}) ?? false;

  /// محادثات مجموعات رجعت من نسخة احتياطية ولسا ما سألنا السيرفر عنها.
  static Future<List<String>> groupOrphans() async =>
      (await _call<List<Object?>>('groupOrphans') ?? const []).whereType<String>().toList();

  /// مجموعة من النسخة ما عدت عضو فيها: للقراءة بس.
  static Future<void> groupRestoreLeft(String g) => _call<bool>('groupRestoreLeft', {'g': g});

  static Future<bool> groupAdopt(String g, List<Object?> members, int last) async =>
      await _call<bool>('groupAdopt', {'g': g, 'members': members, 'last': last}) ?? false;

  static Future<List<String>> groupNeedSessions(String g) async =>
      (await _call<List<Object?>>('groupNeedSessions', {'g': g}) ?? const []).whereType<String>().toList();

  static Future<List<String>> groupStartSessions(List<Map<String, dynamic>> bundles) async =>
      (await _call<List<Object?>>('groupStartSessions', {'bundles': bundles}) ?? const []).whereType<String>().toList();

  static Future<void> groupDropKeys(String g, List<String> ids) => _call<bool>('groupDropKeys', {'g': g, 'ids': ids});

  static Future<String?> groupSeal(String g, String peer, String json) =>
      _call<String>('groupSeal', {'g': g, 'peer': peer, 'json': json});

  static Future<String?> groupOpen(String g, String from, String body) =>
      _call<String>('groupOpen', {'g': g, 'from': from, 'body': body});

  static Future<List<String>> groupWithoutSession(List<String> ids) async =>
      (await _call<List<Object?>>('groupWithoutSession', {'ids': ids}) ?? const []).whereType<String>().toList();

  static Future<void> markFailed(String id) => _call<bool>('markFailed', {'id': id});

  static Future<Map<Object?, Object?>?> receive({
    required String from,
    required String id,
    required String body,
    String? openPeer,
  }) =>
      _call('receive', {'from': from, 'id': id, 'body': body, 'open': openPeer});

  static Future<int> markRead(String peer) async => await _call<int>('markRead', {'peer': peer}) ?? 0;

  // ───── كتم، عدد الوسائط، سجل المكالمات ─────

  static Future<bool> setMuted(String peer, bool muted) async =>
      await _call<bool>('setMuted', {'peer': peer, 'muted': muted}) ?? false;

  /// رمز الأمان مع شخص (null إذا لسا ما في مفتاح إلو).
  static Future<SafetyInfo?> safetyNumber(String peer) async {
    final m = await _call<Map<Object?, Object?>>('safetyNumber', {'peer': peer});
    if (m == null) return null;
    final digits = m['digits'] as String? ?? '';
    if (digits.length != 60) return null;
    return SafetyInfo(digits, safetyFrom(m['safety']));
  }

  /// «تحقّقت» (أو «أكّدت الرمز الجديد») / إلغاء التحقق.
  static Future<bool> setSafety(String peer, bool verified) async =>
      await _call<bool>('setSafety', {'peer': peer, 'verified': verified}) ?? false;

  static Future<int> mediaCount(String peer) async =>
      await _call<int>('mediaCount', {'peer': peer}) ?? 0;

  static Future<bool> setHidden(String peer, bool hidden) async =>
      await _call<bool>('setHidden', {'peer': peer, 'hidden': hidden}) ?? false;

  // ───── الدفعة ٤: الرسائل المؤقتة ─────

  static Future<bool> setTtl(String peer, int seconds) async =>
      await _call<bool>('setTtl', {'peer': peer, 'ttl': seconds}) ?? false;

  /// بيمسح الرسائل يلي خلصت مدتها، وبيرجّع المحادثات يلي تغيّرت.
  static Future<List<String>> sweep() async =>
      (await _call<List<Object?>>('sweep') ?? const []).whereType<String>().toList();

  /// وقت أقرب رسالة رح تنحذف (ms)، أو ٠.
  static Future<int> nextExpiry() async => await _call<int>('nextExpiry') ?? 0;

  static Future<List<CallEntry>> callHistory({int limit = 200}) async {
    final list = await _call<List<Object?>>('callHistory', {'limit': limit}) ?? const [];
    return [for (final m in list) CallEntry.from(m! as Map<Object?, Object?>)];
  }
}

/// سطر بسجل المكالمات (من سطور المكالمات بالمحادثات).
class CallEntry {
  const CallEntry({
    required this.peer,
    required this.name,
    required this.time,
    required this.text,
    this.state = PeerState.ok,
  });

  factory CallEntry.from(Map<Object?, Object?> m) => CallEntry(
        peer: m['peer'] as String,
        name: (m['name'] ?? 'مستخدم رَسيل') as String,
        time: DateTime.fromMillisecondsSinceEpoch((m['ts'] as num?)?.toInt() ?? 0),
        text: (m['text'] ?? '') as String,
        state: switch ((m['state'] as num?)?.toInt() ?? 1) {
          0 => PeerState.request,
          2 => PeerState.blocked,
          _ => PeerState.ok,
        },
      );

  final String peer;
  final String name;
  final DateTime time;

  /// النص متل ما انكتب بالمحادثة («📞 مكالمة فائتة» / «🎥 مكالمة فيديو · 2:31»).
  final String text;
  final PeerState state;

  /// فيديو؟
  bool get video => text.startsWith('🎥');

  /// فائتة / لم يُرد عليها / مرفوضة.
  bool get missed => text.contains('فائتة') || text.contains('لم يُرد') || text.contains('مرفوضة');

  /// النص بدون الرمز بأوله.
  String get label => text.replaceFirst(RegExp(r'^(📞|🎥)\s*'), '');
}

/// بيجيب مفاتيح شخص العامة من السيرفر برقم هاتفه (مرة وحدة لكل شخص)،
/// أو برقم حسابه (لإصلاح جلسة خربانة). الكلفة: طلب واحد.
Future<Map<String, dynamic>> fetchKeyBundle({String? phone, String? id}) async {
  final creds = await AppSession.credentials();
  if (creds == null) throw const ChatError('auth', 'لم يكتمل تسجيل حسابك بعد.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('$kServerUrl/v1/keys/bundle'));
    req.headers.contentType = ContentType.json;
    req.headers.set(
      'authorization',
      'Basic ${base64Encode(utf8.encode('${creds.accountId}:${creds.secret}'))}',
    );
    req.add(utf8.encode(jsonEncode(id != null ? {'id': id} : {'phone': phone})));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic>) throw const FormatException();
    if (data['ok'] == true) return data;
    throw switch ((data['error'] ?? '').toString()) {
      'not_on_rasil' => const ChatError('not_on_rasil', 'هذا الرقم غير مسجّل في رَسيل.'),
      'bad_phone' => const ChatError('bad_phone', 'رقم الهاتف غير صالح. تأكد من الرقم ورمز الدولة.'),
      'self' => const ChatError('self', 'هذا رقمك أنت.'),
      'too_many_requests' => const ChatError('limit', 'طلبات كثيرة خلال وقت قصير. انتظر دقيقة ثم حاول.'),
      'unauthorized' => const ChatError('auth', 'انتهت صلاحية الجلسة. أعد التسجيل.'),
      _ => const ChatError('unknown', 'حدث خطأ غير متوقع. حاول مجدداً.'),
    };
  } on ChatError {
    rethrow;
  } on SocketException {
    throw const ChatError('network', 'تعذّر الاتصال بالخادم. تأكد من اتصالك بالإنترنت.');
  } on TimeoutException {
    throw const ChatError('network', 'الاتصال بطيء جداً. حاول مجدداً.');
  } catch (_) {
    throw const ChatError('unknown', 'حدث خطأ غير متوقع. حاول مجدداً.');
  } finally {
    client.close(force: true);
  }
}

/// الدفعة ٦: عضو بمجموعة.
class GroupMember {
  const GroupMember({required this.peer, required this.name, this.admin = false, this.me = false, this.contact = false});

  factory GroupMember.from(Map<Object?, Object?> m) => GroupMember(
        peer: m['peer'] as String,
        name: (m['name'] ?? 'عضو') as String,
        admin: (m['role'] as num?)?.toInt() == 1,
        me: m['me'] == true,
        contact: m['contact'] == true,
      );

  final String peer;
  final String name;
  final bool admin;
  final bool me;

  /// من جهات اتصالي.
  final bool contact;
}

/// الدفعة ٦: معلومات مجموعة (من الخزنة).
class GroupInfo {
  const GroupInfo({
    required this.gid,
    required this.name,
    required this.active,
    required this.admin,
    required this.members,
    this.muted = false,
    this.needInfo = false,
  });

  factory GroupInfo.from(Map<Object?, Object?> m) => GroupInfo(
        gid: m['gid'] as String,
        name: (m['name'] ?? 'مجموعة') as String,
        active: m['active'] == true,
        admin: (m['role'] as num?)?.toInt() == 1,
        muted: m['muted'] == true,
        needInfo: m['need_info'] == true,
        members: [
          for (final x in (m['members'] as List<Object?>? ?? const []))
            GroupMember.from(x! as Map<Object?, Object?>),
        ],
      );

  final String gid;
  final String name;

  /// أنا لسا عضو (ما طلعت ولا انطردت).
  final bool active;

  /// أنا مشرف.
  final bool admin;
  final bool muted;
  final bool needInfo;
  final List<GroupMember> members;
}

/// الدفعة ٦: مفاتيح أعضاء مجموعة العامة دفعة وحدة (لحتى يوصلهن مفتاحي).
/// السيرفر بيعطي بس أعضاء المجموعة، وبس لعضو فيها. الكلفة: طلب واحد لكل ٥٠ عضو.
Future<List<Map<String, dynamic>>> fetchGroupKeys(String g, List<String> ids) async {
  final creds = await AppSession.credentials();
  if (creds == null) throw const ChatError('auth', 'لم يكتمل تسجيل حسابك بعد.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('$kServerUrl/v1/groups/keys'));
    req.headers.contentType = ContentType.json;
    req.headers.set(
      'authorization',
      'Basic ${base64Encode(utf8.encode('${creds.accountId}:${creds.secret}'))}',
    );
    req.add(utf8.encode(jsonEncode({'g': g, 'ids': ids})));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic>) throw const FormatException();
    if (data['ok'] != true) {
      throw ChatError((data['error'] ?? 'unknown').toString(), 'تعذّر جلب مفاتيح الأعضاء.');
    }
    return [
      for (final b in (data['bundles'] as List? ?? const []))
        if (b is Map<String, dynamic>) b,
    ];
  } on ChatError {
    rethrow;
  } catch (_) {
    throw const ChatError('network', 'تعذّر الاتصال بالخادم.');
  } finally {
    client.close(force: true);
  }
}

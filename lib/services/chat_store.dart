import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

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
  });

  factory ChatMsg.from(Map<Object?, Object?> m) {
    final dir = (m['dir'] as num?)?.toInt() ?? 0;
    return ChatMsg(
      id: m['id'] as String,
      mine: dir == 1,
      system: dir == 2,
      text: (m['body'] ?? '') as String,
      time: DateTime.fromMillisecondsSinceEpoch((m['ts'] as num?)?.toInt() ?? 0),
      status: _status((m['status'] as num?)?.toInt() ?? 0),
    );
  }

  final String id;
  final bool mine;
  final bool system;
  final String text;
  final DateTime time;
  final MsgStatus status;
}

/// شخص منحكي معه (حسابه على رَسيل).
class Contact {
  const Contact({
    required this.peer,
    this.phone,
    this.name,
    this.unread = 0,
    this.verified = false,
  });

  factory Contact.from(Map<Object?, Object?> m) => Contact(
        peer: m['peer'] as String,
        phone: m['phone'] as String?,
        name: m['name'] as String?,
        unread: (m['unread'] as num?)?.toInt() ?? 0,
        verified: m['verified'] == true,
      );

  final String peer;
  final String? phone;
  final String? name;
  final int unread;
  final bool verified;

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
    );
  }

  final Contact contact;
  final String? last;
  final DateTime? time;
  final bool lastMine;
  final MsgStatus lastStatus;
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

  static Future<List<ChatSummary>> chats() async {
    final list = await _call<List<Object?>>('chats') ?? const [];
    return [for (final m in list) ChatSummary.from(m! as Map<Object?, Object?>)];
  }

  static Future<List<ChatMsg>> messages(String peer, {int limit = 300}) async {
    final list = await _call<List<Object?>>('messages', {'peer': peer, 'limit': limit}) ?? const [];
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

  static Future<ChatMsg?> queueText(String peer, String text) async {
    final m = await _call<Map<Object?, Object?>>('queueText', {'peer': peer, 'text': text});
    return m == null ? null : ChatMsg.from(m);
  }

  static Future<Map<Object?, Object?>?> nextOutgoing() => _call('nextOutgoing');

  static Future<void> markSent(String id) => _call<bool>('markSent', {'id': id});

  static Future<void> markFailed(String id) => _call<bool>('markFailed', {'id': id});

  static Future<Map<Object?, Object?>?> receive({
    required String from,
    required String id,
    required String body,
    String? openPeer,
  }) =>
      _call('receive', {'from': from, 'id': id, 'body': body, 'open': openPeer});

  static Future<int> markRead(String peer) async => await _call<int>('markRead', {'peer': peer}) ?? 0;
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

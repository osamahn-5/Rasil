import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../data/session.dart';
import 'chat_store.dart' show ChatError;
import 'connection.dart';
import 'live_link.dart';
import 'server_check.dart' show kServerUrl;

/// طلب HTTP بحسابي (نفس تعريف /v1/keys/bundle). بيرجّع الجواب إذا ok،
/// وإلا بيرمي ChatError برسالة مفهومة. [unavailable] = الرسالة إذا السيرفر قديم (not_found).
Future<Map<String, dynamic>> _authedPost(String path, Map<String, Object?> body, String unavailable) async {
  final creds = await AppSession.credentials();
  if (creds == null) throw const ChatError('auth', 'لم يكتمل تسجيل حسابك بعد.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('$kServerUrl$path'));
    req.headers.contentType = ContentType.json;
    req.headers.set(
      'authorization',
      'Basic ${base64Encode(utf8.encode('${creds.accountId}:${creds.secret}'))}',
    );
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    Object? data;
    try {
      data = jsonDecode(text);
    } catch (_) {}
    if (data is Map<String, dynamic> && data['ok'] == true) return data;
    final code = data is Map ? (data['error'] ?? '').toString() : '';
    if (code == 'not_found' || res.statusCode == 404) throw ChatError('not_found', unavailable);
    throw switch (code) {
      'too_many_requests' => const ChatError('limit', 'طلبات كثيرة خلال وقت قصير. انتظر دقيقة ثم حاول.'),
      'unauthorized' => const ChatError('auth', 'انتهت صلاحية الجلسة. أعد التسجيل.'),
      _ when res.statusCode == 429 =>
        const ChatError('limit', 'طلبات كثيرة خلال وقت قصير. انتظر دقيقة ثم حاول.'),
      _ => const ChatError('unknown', 'حدث خطأ غير متوقع. حاول مجدداً.'),
    };
  } on ChatError {
    rethrow;
  } on SocketException {
    throw const ChatError('network', 'تعذّر الاتصال بالخادم. تأكد من اتصالك بالإنترنت.');
  } on TimeoutException {
    throw const ChatError('network', 'الاتصال بطيء جداً. حاول مجدداً.');
  } on HandshakeException {
    throw const ChatError('network', 'تعذّر الاتصال الآمن بالخادم.');
  } catch (_) {
    throw const ChatError('unknown', 'حدث خطأ غير متوقع. حاول مجدداً.');
  } finally {
    client.close(force: true);
  }
}

/// خدمات الحساب: الإبلاغ عن مستخدم، حذف الحساب، وتسجيل الخروج.
class AccountApi {
  AccountApi._();

  /// للفحص: بدل الطلبات الحقيقية.
  static Future<Map<String, dynamic>> Function(String path, Map<String, Object?> body, String unavailable) post =
      _authedPost;

  /// الإبلاغ عن مستخدم (برقم حسابه). الكلفة: طلب واحد.
  static Future<void> report(String accountId) =>
      post('/v1/report', {'id': accountId}, 'الإبلاغ غير متاح حالياً. حاول لاحقاً.');

  /// حذف الحساب من السيرفر (الحساب والمفاتيح والرسائل الناطرة).
  static Future<void> deleteAccount() =>
      post('/v1/account/delete', const {}, 'حذف الحساب غير متاح حالياً. حاول لاحقاً.');

  /// بيمسح كل شي من هالموبايل: بيقطع الاتصال (بعد ما يطلب من السيرفر يوقف الإشعارات
  /// إذا متصلين)، وبيمسح الخزنة (المفاتيح والرسائل والوسائط). بيرجّع false إذا الخزنة ما انمسحت.
  static Future<bool> wipeDevice({bool dropPushToken = true}) async {
    final conn = RasilConnection.instance;
    if (dropPushToken && conn.isOnline) conn.send({'t': 'push', 'token': ''});
    LiveLink.reset();
    conn.stop();
    return AppSession.reset();
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'server_check.dart' show kServerUrl;

/// جواب السيرفر بعد طلب التسجيل.
class RegisterStart {
  const RegisterStart({
    required this.sessionId,
    required this.botUrl,
    required this.phone,
    this.codeSent = false,
  });

  final String sessionId;
  final String botUrl;
  final String phone;

  /// الرمز انبعت قبل على تيليغرام ولسا صالح (رجع كتب رقمه بعد ما انسكّر التطبيق).
  final bool codeSent;
}

/// جواب السيرفر بعد ما الرمز طلع صح.
class RegisterVerified {
  const RegisterVerified({required this.phone, required this.ticket});

  final String phone;

  /// تذكرة التسجيل: بتنستعمل بالخطوة ١.٤ لعمل الحساب ورفع المفاتيح.
  final String ticket;
}

/// خطأ مفهوم للمستخدم (النص بالفصحى).
class RegisterError implements Exception {
  const RegisterError(this.code, this.message, {this.attemptsLeft});

  final String code;
  final String message;
  final int? attemptsLeft;

  @override
  String toString() => message;
}

String _minutes(int? seconds) {
  final m = ((seconds ?? 3600) / 60).ceil();
  if (m <= 1) return 'دقيقة واحدة';
  if (m == 2) return 'دقيقتين';
  if (m <= 10) return '$m دقائق';
  return '$m دقيقة';
}

RegisterError _errorFrom(Map<String, dynamic> data) {
  final code = (data['error'] ?? 'unknown').toString();
  final after = (data['retry_after'] as num?)?.toInt();
  final left = (data['attempts_left'] as num?)?.toInt();
  final msg = switch (code) {
    'bad_phone' => 'رقم الهاتف غير صالح. تأكد من الرقم ورمز الدولة.',
    'bad_device' => 'تعذّر التعرّف على الجهاز. أعد تشغيل التطبيق ثم حاول مجدداً.',
    'banned' => 'هذا الرقم موقوف عن استخدام رَسيل.',
    'phone_locked' =>
      'تم إيقاف التحقق لهذا الرقم مؤقتاً بسبب محاولات كثيرة. حاول بعد ${_minutes(after)}.',
    'device_limit' => 'تجاوزت عدد الأرقام المسموح به لهذا الجهاز اليوم. حاول لاحقاً.',
    'phone_limit' => 'طلبت رموزاً كثيرة لهذا الرقم. حاول بعد ${_minutes(after)}.',
    'too_many_requests' => 'طلبات كثيرة خلال وقت قصير. انتظر دقيقة ثم حاول.',
    'bot_not_ready' => 'خدمة التحقق غير متاحة حالياً. حاول بعد قليل.',
    'wrong_code' => 'الرمز غير صحيح.',
    'code_expired' => 'انتهت صلاحية الرمز. اطلب رمزاً جديداً.',
    'session_expired' => 'انتهت صلاحية طلب التحقق. اطلب رمزاً جديداً.',
    'code_not_sent' =>
      'لم يُرسَل الرمز بعد. افتح تيليغرام واضغط «مشاركة رقمي» أولاً.',
    'bad_code' => 'أدخل الرمز المكوّن من 6 أرقام.',
    'ticket_expired' => 'انتهت صلاحية التحقق. أعد إدخال رقمك للتحقق من جديد.',
    'create_limit' => 'تجاوزت عدد مرات إنشاء الحساب لهذا الرقم اليوم. حاول بعد ${_minutes(after)}.',
    'keys' => 'تعذّر إنشاء مفاتيح التشفير على هذا الجهاز.',
    _ => 'حدث خطأ غير متوقع. حاول مجدداً.',
  };
  return RegisterError(code, msg, attemptsLeft: left);
}

Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('$kServerUrl$path'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic>) throw const FormatException();
    if (data['ok'] != true) throw _errorFrom(data);
    return data;
  } on RegisterError {
    rethrow;
  } on SocketException {
    throw const RegisterError('network', 'تعذّر الاتصال بالخادم. تأكد من اتصالك بالإنترنت.');
  } on TimeoutException {
    throw const RegisterError('network', 'الاتصال بطيء جداً. حاول مجدداً.');
  } on HandshakeException {
    throw const RegisterError('network', 'تعذّر الاتصال الآمن بالخادم.');
  } catch (_) {
    throw const RegisterError('unknown', 'حدث خطأ غير متوقع. حاول مجدداً.');
  } finally {
    client.close(force: true);
  }
}

/// بيطلب جلسة تحقق، وبيرجّع رابط البوت.
/// إذا في جلسة لسا صالحة لنفس الرقم من نفس الموبايل، السيرفر بيرجّعها هي (نفس الرمز).
/// resend: true = رمز جديد (زر «إعادة الإرسال» بس).
Future<RegisterStart> startRegistration({
  required String phone,
  required String deviceId,
  bool resend = false,
}) async {
  final d = await _post('/v1/register/start', {
    'phone': phone,
    'device_id': deviceId,
    if (resend) 'resend': true,
  });
  return RegisterStart(
    sessionId: d['session_id'] as String,
    botUrl: d['bot_url'] as String,
    phone: d['phone'] as String,
    codeSent: d['code_sent'] == true,
  );
}

/// بيتأكد من الرمز.
Future<RegisterVerified> verifyCode({
  required String sessionId,
  required String code,
}) async {
  final d = await _post('/v1/register/verify', {'session_id': sessionId, 'code': code});
  return RegisterVerified(phone: d['phone'] as String, ticket: d['ticket'] as String);
}

/// بيعمل الحساب بالسيرفر: بيبعت التذكرة والمفاتيح العامة بس.
/// بيرجّع رقم الحساب.
Future<String> createAccount({
  required String ticket,
  required Map<String, dynamic> keys,
}) async {
  final d = await _post('/v1/account/create', {...keys, 'ticket': ticket});
  return d['account_id'] as String;
}

import 'dart:convert';
import 'dart:io';

import '../services/device.dart';

/// بيانات الجلسة الحالية.
///
/// مؤقتاً (لحد الخطوة ١.٤) منحفظ الرقم والاسم بملف بمجلد التطبيق الخاص،
/// لحتى ما تضطر تسجّل كل ما تفتح التطبيق. بـ ١.٤ بتنتقل لقاعدة مشفّرة (SQLCipher).
class AppSession {
  static String name = '';
  static String countryCode = '+963';
  static String phone = '';

  /// تذكرة التسجيل من السيرفر (بتنستعمل بـ ١.٤ لعمل الحساب).
  static String ticket = '';

  /// الرقم الكامل بعد التحقق (+963...)، أو فاضي.
  static String verifiedPhone = '';

  static bool get isRegistered => verifiedPhone.isNotEmpty && name.isNotEmpty;

  static String get fullPhone {
    if (verifiedPhone.isNotEmpty) return verifiedPhone;
    return phone.isEmpty ? '$countryCode 9XX XXX XXX' : '$countryCode $phone';
  }

  static Future<File?> _file() async {
    final dir = await filesDir();
    return dir == null ? null : File('$dir/session.json');
  }

  /// بيقرا الجلسة المحفوظة (وقت فتح التطبيق).
  static Future<void> load() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return;
      final d = jsonDecode(await f.readAsString());
      if (d is! Map) return;
      verifiedPhone = (d['phone'] ?? '').toString();
      name = (d['name'] ?? '').toString();
      ticket = (d['ticket'] ?? '').toString();
    } catch (_) {
      // ملف خربان: منبلّش من جديد
    }
  }

  /// بيحفظ الجلسة.
  static Future<void> save() async {
    try {
      final f = await _file();
      if (f == null) return;
      await f.writeAsString(jsonEncode({
        'phone': verifiedPhone,
        'name': name,
        'ticket': ticket,
      }));
    } catch (_) {}
  }
}

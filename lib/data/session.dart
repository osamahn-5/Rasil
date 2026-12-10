import 'dart:io';

import 'package:flutter/services.dart';

import '../services/device.dart';

/// بيانات الجلسة الحالية.
///
/// من الخطوة ١.٤: كل شي محفوظ بالخزنة المشفّرة على الموبايل (SQLCipher،
/// ومفتاحها بـ Android Keystore). هون بس نسخة بالذاكرة للشاشات.
class AppSession {
  static const _vault = MethodChannel('app.rasil/vault');

  static String name = '';
  static String countryCode = '+963';
  static String phone = '';

  /// تذكرة التسجيل من السيرفر (لحد ما ينعمل الحساب).
  static String ticket = '';

  /// الرقم الكامل بعد التحقق (+963...)، أو فاضي.
  static String verifiedPhone = '';

  /// رقم الحساب بالسيرفر (بعد ما ينعمل الحساب).
  static String accountId = '';

  /// الخزنة موجودة بس ما انفتحت (عطل مؤقت). ما منعتبر المستخدم مو مسجّل:
  /// منعرض «أعد المحاولة» بدل التسجيل، لأنو التسجيل من جديد بيمحي هويته ورسائله.
  static bool loadFailed = false;

  static bool get isRegistered =>
      accountId.isNotEmpty && verifiedPhone.isNotEmpty && name.isNotEmpty;

  static String get fullPhone {
    if (verifiedPhone.isNotEmpty) return verifiedPhone;
    return phone.isEmpty ? '$countryCode 9XX XXX XXX' : '$countryCode $phone';
  }

  /// بيقرا الجلسة من الخزنة (وقت فتح التطبيق).
  static Future<void> load() async {
    await _removeOldFile();
    try {
      final s = await _vault.invokeMapMethod<String, dynamic>('state');
      loadFailed = false;
      if (s == null) return;
      verifiedPhone = (s['phone'] ?? '').toString();
      name = (s['name'] ?? '').toString();
      ticket = (s['ticket'] ?? '').toString();
      accountId = (s['account_id'] ?? '').toString();
    } on PlatformException {
      // الخزنة موجودة بس فتحها فشل (Keystore مشغول، ...): منطلب إعادة المحاولة
      loadFailed = true;
    } catch (_) {
      // ما في خزنة (مثلاً بالفحص على الكمبيوتر): منبلّش فاضيين
    }
  }

  /// بعد ما الرمز طلع صح: منحفظ الرقم والتذكرة لحد ما ينعمل الحساب.
  static Future<void> setPending(String phone, String newTicket) async {
    verifiedPhone = phone;
    ticket = newTicket;
    accountId = '';
    await _vault.invokeMethod<bool>('setPending', {'phone': phone, 'ticket': newTicket});
  }

  /// بيولّد المفاتيح ويحفظ الخاصة منها بالخزنة. بيرجّع العامة (للسيرفر).
  static Future<Map<String, dynamic>> prepareKeys() async {
    final keys = await _vault.invokeMapMethod<String, dynamic>('prepareKeys');
    if (keys == null) throw StateError('no_keys');
    return keys;
  }

  /// السيرفر عمل الحساب.
  static Future<void> finish(String newAccountId, String newName) async {
    await _vault.invokeMethod<bool>('finish', {'account_id': newAccountId, 'name': newName});
    accountId = newAccountId;
    name = newName;
    ticket = '';
  }

  /// رقم الحساب وكلمة سر الجهاز (للاتصال الدايم). null إذا لسا مو مسجّل.
  /// ما بتنحفظ بالذاكرة: منجيبها من الخزنة وقت الحاجة بس.
  static Future<({String accountId, String secret})?> credentials() async {
    final c = await _vault.invokeMapMethod<String, dynamic>('credentials');
    final id = c?['account_id'] as String?;
    final secret = c?['auth_secret'] as String?;
    if (id == null || secret == null) return null;
    return (accountId: id, secret: secret);
  }

  /// تعديل اسمي (بيوصل للناس مع رسائلي الجاية).
  static Future<void> setName(String newName) async {
    await _vault.invokeMethod<bool>('setName', {'name': newName});
    name = newName;
  }

  /// بيمسح كل شي (لنسجّل من جديد): المفاتيح والرسائل والوسائط.
  /// بيرجّع false إذا الخزنة ما انمسحت (الذاكرة بتنفضى بكل الأحوال).
  static Future<bool> reset() async {
    var ok = true;
    try {
      await _vault.invokeMethod<bool>('reset');
    } on MissingPluginException {
      // بالفحص على الكمبيوتر ما في خزنة
    } catch (_) {
      ok = false;
    }
    name = '';
    ticket = '';
    verifiedPhone = '';
    accountId = '';
    return ok;
  }

  /// ملف الجلسة القديم (قبل ١.٤) كان غير مشفّر: منمسحه.
  static Future<void> _removeOldFile() async {
    try {
      final dir = await filesDir();
      if (dir == null) return;
      final f = File('$dir/session.json');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

import 'package:flutter/services.dart';

/// الإشعارات (المرحلة ١.٧): الجزء يلي بفلاتر صغير، والشغل كله بـ Kotlin (Push.kt).
///
/// - بنطلب من المستخدم يوافق على الإشعارات (أندرويد ١٣ وأحدث، مرة وحدة).
/// - بنجيب رمز FCM لهالموبايل، والرسائل (messenger.dart) بتبعته للسيرفر مع كل اتصال
///   (السيرفر بيكتبه بس إذا تغيّر).
/// - لما توصل رسائل بالخلفية والتطبيق مفتوح، Kotlin بيقلنا «changed» فمنحدّث الشاشة.
/// - الضغط على إشعار بيفتح محادثة المرسل (onOpen).
class RasilPush {
  RasilPush._();

  static const _ch = MethodChannel('app.rasil/push');

  static bool _started = false;

  /// بيبلّش (مرة وحدة، من الشاشة الرئيسية).
  /// onChanged: لتحديث المحادثات. onOpen: فتح محادثة شخص (من إشعار).
  static void start({required void Function() onChanged, required void Function(String peer) onOpen}) {
    if (_started) return;
    _started = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged();
      if (call.method == 'open' && call.arguments is String) onOpen(call.arguments as String);
      return null;
    });
    _ch.invokeMethod('askPermission').catchError((_) => null);
    // التطبيق انفتح من إشعار وهو مسكّر
    _ch.invokeMethod<String>('initialPeer').then((p) {
      if (p != null && p.isNotEmpty) onOpen(p);
    }).catchError((_) {});
  }

  /// رمز FCM لهالموبايل، أو null إذا الإشعارات مطفية بهالنسخة.
  static Future<String?> token() async {
    try {
      final t = await _ch.invokeMethod<String>('token');
      return (t == null || t.isEmpty) ? null : t;
    } catch (_) {
      return null;
    }
  }
}

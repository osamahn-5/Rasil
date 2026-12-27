import 'dart:convert';

import 'package:flutter/services.dart';

import 'calls.dart';
import 'live_link.dart';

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
      if (call.method == 'open' && call.arguments is String) {
        onOpen(call.arguments as String);
        // المرحلة ٧.٣: ممكن الإشعار كان دعوة إلى السبورة أو المشاهدة
        await LiveLink.pullBackground();
      }
      // الدفعة ٣: ضغط على إشعار مكالمة والتطبيق شغّال
      if (call.method == 'call') await _pendingCall();
      // نافذة الفيديو الصغيرة (PiP) فتحت/سكّرت
      if (call.method == 'pip') CallService.instance.pip.value = call.arguments == true;
      // المتصل لغى والتطبيق بالخلفية: Kotlin وقّف الرنين، وفلاتر بتسكّر الشاشة
      if (call.method == 'callSignal' && call.arguments is String) {
        try {
          final c = jsonDecode(call.arguments as String);
          if (c is Map && c['from'] is String && c['sig'] is Map) {
            await CallService.instance.onSignal(c['from'] as String, Map<String, dynamic>.from(c['sig'] as Map));
          }
        } catch (_) {}
      }
      return null;
    });
    // التطبيق انفتح من إشعار مكالمة
    _pendingCall();
    LiveLink.pullBackground();
    _ch.invokeMethod('askPermission').catchError((_) => null);
    // التطبيق انفتح من إشعار وهو مسكّر
    _ch.invokeMethod<String>('initialPeer').then((p) {
      if (p != null && p.isNotEmpty) onOpen(p);
    }).catchError((_) {});
  }

  /// مكالمة وصلت بالخلفية (Kotlin فكّها): منكمّلها هون.
  static Future<void> _pendingCall() async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('pendingCall');
      if (m == null) return;
      final c = jsonDecode(m['call'] as String);
      if (c is! Map) return;
      final from = c['from'];
      final sig = c['sig'];
      if (from is! String || sig is! Map) return;
      await CallService.instance.onSignal(
        from,
        Map<String, dynamic>.from(sig),
        accept: m['action'] == 'accept',
      );
    } catch (_) {}
  }

  /// أندرويد ١٤ وأحدث: هل مسموح للمكالمة تضوّي الشاشة وتفتح فوق القفل؟
  static Future<bool> fullScreenOk() async {
    try {
      return await _ch.invokeMethod<bool>('fullScreenOk') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> openFullScreenSettings() async {
    try {
      await _ch.invokeMethod('fullScreenSettings');
    } catch (_) {}
  }

  /// موبايلات Xiaomi/realme/OPPO/vivo… إلها إذن خاص «العرض على شاشة القفل».
  /// ما في تطبيق بيقدر يفعّله لحاله، فمنفتح صفحته مباشرة (مرة وحدة).
  static Future<bool> lockPermNeeded() async {
    try {
      return await const MethodChannel('app.rasil/media').invokeMethod<bool>('lockPermNeeded') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openLockPermission() async {
    try {
      await const MethodChannel('app.rasil/media').invokeMethod('lockPermSettings');
    } catch (_) {}
  }

  static Future<void> lockPermLater() async {
    try {
      await const MethodChannel('app.rasil/media').invokeMethod('lockPermLater');
    } catch (_) {}
  }

  static Future<void> openAppSettings() async {
    try {
      await const MethodChannel('app.rasil/media').invokeMethod('appSettings');
    } catch (_) {}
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

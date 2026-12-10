import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'connection.dart';

/// حالة التحديث حسب رسالة «ready» من السيرفر: app {min, latest, url}.
class UpdateInfo {
  const UpdateInfo({required this.required, required this.url});

  /// النسخة أقدم من أقل نسخة مسموحة: لازم يحدّث.
  final bool required;
  final String url;
}

/// بيقارن رقم نسخة التطبيق (versionCode من أندرويد) مع اللي بيقوله السيرفر.
/// ما في أي طلب زيادة: المعلومة بتيجي مع رسالة «ready» العادية.
class AppUpdate {
  AppUpdate._();

  static final AppUpdate instance = AppUpdate._();

  static const _device = MethodChannel('app.rasil/device');

  /// null = ما في شي.
  final ValueNotifier<UpdateInfo?> info = ValueNotifier(null);

  /// المستخدم سكّر شريط «يتوفر إصدار أحدث» (لحد ما يرجع يفتح التطبيق).
  final ValueNotifier<bool> dismissed = ValueNotifier(false);

  StreamSubscription<Map<String, dynamic>>? _sub;
  int? _build;

  void start() {
    _sub ??= RasilConnection.instance.frames.listen((f) {
      if (f['t'] == 'ready') onReady(f);
    });
  }

  Future<int?> _appBuild() async {
    if (_build != null) return _build;
    try {
      _build = (await _device.invokeMethod<num>('appBuild'))?.toInt();
    } catch (_) {}
    return _build;
  }

  /// رسالة «ready» وصلت: إذا فيها app منقارن.
  Future<void> onReady(Map<String, dynamic> f) async {
    final app = f['app'];
    if (app is! Map) return;
    final min = (app['min'] as num?)?.toInt();
    final latest = (app['latest'] as num?)?.toInt();
    final url = app['url'] is String ? app['url'] as String : '';
    final build = await _appBuild();
    if (build == null) return;
    if (min != null && build < min) {
      info.value = UpdateInfo(required: true, url: url);
    } else if (latest != null && build < latest) {
      info.value = UpdateInfo(required: false, url: url);
    } else {
      info.value = null;
    }
  }

  /// بيفتح رابط التحديث (https بس).
  Future<bool> open() async {
    final url = info.value?.url ?? '';
    if (!url.startsWith('https://')) return false;
    try {
      return await _device.invokeMethod<bool>('openUpdate', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  void resetForTest() {
    info.value = null;
    dismissed.value = false;
    _build = null;
  }
}

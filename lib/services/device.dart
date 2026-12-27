import 'package:flutter/services.dart';

const _channel = MethodChannel('app.rasil/device');

/// معرّف رَسيل على هالموبايل (لحدود محاولات التسجيل بس).
Future<String> deviceId() async {
  try {
    final id = await _channel.invokeMethod<String>('deviceId') ?? '';
    // السيرفر بيطلب ١٦ حرف على الأقل
    return id.isEmpty ? '' : 'android-$id';
  } catch (_) {
    return '';
  }
}

/// مجلد ملفات التطبيق الخاص (ما حدا غير رَسيل بيقدر يقراه).
Future<String?> filesDir() async {
  try {
    return await _channel.invokeMethod<String>('filesDir');
  } catch (_) {
    return null;
  }
}

/// بيفتح رابط تيليغرام. بيرجّع false إذا تيليغرام أو المتصفح ما انفتح.
Future<bool> openTelegram(String url) async {
  try {
    return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
  } catch (_) {
    return false;
  }
}

/// «منع لقطات الشاشة» (FLAG_SECURE) مشغّل؟
Future<bool> getSecure() async {
  try {
    return await _channel.invokeMethod<bool>('getSecure') ?? false;
  } catch (_) {
    return false;
  }
}

/// بيشغّل/بيطفّي «منع لقطات الشاشة» فوراً، وبينحفظ لكل مرة بينفتح التطبيق.
Future<void> setSecure(bool on) async {
  try {
    await _channel.invokeMethod<bool>('setSecure', {'on': on});
  } catch (_) {}
}

/// أندرويد بيخبّرنا لما يرجع النت (أو تتغيّر الشبكة): «netUp».
/// هاد القناة الوحيد يلي بيجي من Kotlin لفلاتر على app.rasil/device، فإذا بدك
/// أمر تاني من هالجهة زيده هون (ما تعمل setMethodCallHandler تاني عالقناة).
void listenDeviceEvents({required void Function() onNetUp}) {
  _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'netUp':
        onNetUp();
    }
    return null;
  });
}

/// الدفعة ٥: قفل الموبايل (بصمة أو رمز) قبل المحادثات المخفية.
/// بيرجّع ok / none (الموبايل بلا قفل) / fail.
/// [title] عنوان نافذة القفل (الافتراضي «المحادثات المخفية»).
Future<String> deviceAuth({String? title}) async {
  try {
    final r = await _channel.invokeMethod<Object>('deviceAuth', {'title': title});
    if (r == true) return 'ok';
    if (r == 'none') return 'none';
    return 'fail';
  } on MissingPluginException {
    return 'none';
  } catch (_) {
    return 'fail';
  }
}

/// بيفتح صفحة إشعارات رَسيل بإعدادات أندرويد (الصوت، الأهمية، الإيقاف).
Future<void> openNotificationSettings() async {
  try {
    await _channel.invokeMethod<bool>('notifSettings');
  } catch (_) {}
}

/// اسم نسخة التطبيق («0.0.7») ورقمها (7)، من أندرويد. null بالفحص على الكمبيوتر.
Future<({String name, int build})?> appVersion() async {
  try {
    final name = await _channel.invokeMethod<String>('appVersion');
    final build = (await _channel.invokeMethod<num>('appBuild'))?.toInt();
    if (name == null || build == null) return null;
    return (name: name, build: build);
  } catch (_) {
    return null;
  }
}

/// منع لقطة الشاشة مؤقتاً (الدور السري بلعبة متخفّي). ما بيغيّر إعداد المستخدم [setSecure]:
/// Kotlin بيشغّل العلم إذا [on]، وإلا بيرجع لإعداده. إذا الأمر مش موجود ما بيصير شي.
Future<void> secureWindow(bool on) async {
  try {
    await _channel.invokeMethod<bool>('secureWindow', {'on': on});
  } catch (_) {}
}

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

/// بيانات الجلسة الحالية (تجريبية لحد ما نربط السيرفر).
class AppSession {
  static String name = '';
  static String countryCode = '+963';
  static String phone = '';

  static String get fullPhone =>
      phone.isEmpty ? '$countryCode 9XX XXX XXX' : '$countryCode $phone';
}

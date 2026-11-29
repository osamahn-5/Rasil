import 'dart:convert';
import 'dart:io';

/// عنوان سيرفر رَسيل (مو سر).
const String kServerUrl = 'https://rasil-server.rasil-app.workers.dev';

/// بيسأل السيرفر إذا شغّال. ما بيبعت أي معلومات عن المستخدم.
Future<bool> pingServer() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse('$kServerUrl/health'));
    final response =
        await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return false;
    final body = await response.transform(utf8.decoder).join();
    final data = jsonDecode(body);
    return data is Map && data['ok'] == true;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

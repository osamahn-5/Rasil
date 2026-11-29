import 'package:flutter/services.dart';

/// نتيجة فحص التشفير.
class CryptoCheckResult {
  const CryptoCheckResult({
    required this.ok,
    required this.steps,
    required this.ms,
    this.error,
  });

  final bool ok;
  final List<String> steps;
  final int ms;
  final String? error;
}

const _channel = MethodChannel('app.rasil/crypto');

/// بيشغّل فحص libsignal جوّا الموبايل (شخصين وهميين، بدون نت).
Future<CryptoCheckResult> runCryptoSelfTest() async {
  try {
    final raw = await _channel.invokeMapMethod<String, dynamic>('selfTest');
    if (raw == null) {
      return const CryptoCheckResult(ok: false, steps: [], ms: 0, error: 'لا توجد نتيجة');
    }
    return CryptoCheckResult(
      ok: raw['ok'] == true,
      steps: (raw['steps'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      ms: (raw['ms'] as num?)?.toInt() ?? 0,
      error: raw['error'] as String?,
    );
  } on MissingPluginException {
    return const CryptoCheckResult(
        ok: false, steps: [], ms: 0, error: 'الفحص يعمل على أندرويد فقط');
  } catch (e) {
    return CryptoCheckResult(ok: false, steps: const [], ms: 0, error: e.toString());
  }
}

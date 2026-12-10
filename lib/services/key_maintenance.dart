import 'dart:async';

import 'package:flutter/services.dart';

import 'account_api.dart';
import 'chat_store.dart' show ChatError;
import 'connection.dart';

/// صيانة مفاتيح التشفير عالسيرفر (المرحلة ٣)، مرة باليوم بالكتير:
/// - إذا المفاتيح لمرة وحدة قلّت (< [refillBelow])، منولّد [batch] جداد ومنرفعهم.
/// - كل [rotateEvery] منبدّل المفتاح الموقّع (والقديم بيضل محلياً لفترة).
///
/// الكلفة: طلب واحد باليوم (status)، وطلب تاني بس إذا في شي لازم يرتفع.
/// المفاتيح الخاصة ما بتطلع من الموبايل أبداً؛ بيرتفع العام بس.
class KeyMaintenance {
  KeyMaintenance._();
  static final KeyMaintenance instance = KeyMaintenance._();

  static const refillBelow = 10;
  static const batch = 50;
  static const rotateEvery = Duration(days: 30);
  static const checkEvery = Duration(hours: 24);

  static const _vault = MethodChannel('app.rasil/vault');

  /// للفحص: بدل الطلبات الحقيقية.
  static Future<Map<String, dynamic>> Function(String path, Map<String, Object?> body, String unavailable) post =
      (path, body, unavailable) => AccountApi.post(path, body, unavailable);

  bool _running = false;
  bool _watching = false;

  /// منفحص لما يصير الاتصال «online» (مش عند فتح التطبيق فوراً، ولا بلا إنترنت).
  /// «مرة باليوم» محفوظة بالخزنة، فإعادة الاتصال ما بتعمل طلبات زيادة.
  void watch() {
    if (_watching) return;
    _watching = true;
    final s = RasilConnection.instance.state;
    void on() {
      if (s.value == ConnState.online) unawaited(run());
    }

    s.addListener(on);
    on();
  }

  /// بيشتغل بالخلفية وما بيرمي أبداً. [force] بيتخطّى «مرة باليوم» (للفحص).
  Future<void> run({bool force = false}) async {
    if (_running) return;
    _running = true;
    try {
      final due = force ||
          (await _vault.invokeMethod<bool>('keysCheckDue', {'every_ms': checkEvery.inMilliseconds}) ?? false);
      if (!due) return;

      final status = await post('/v1/keys/status', const {}, 'old');
      final oneTime = (status['one_time'] as num?)?.toInt() ?? 0;

      final body = <String, Object?>{};
      if (oneTime < refillBelow) {
        final keys = await _vault.invokeMethod<List<Object?>>('newPreKeys', {'count': batch}) ?? const [];
        if (keys.isNotEmpty) body['one_time_prekeys'] = keys;
      }
      final age = (await _vault.invokeMethod<num>('signedPreKeyAge'))?.toInt() ?? -1;
      if (age < 0 || age >= rotateEvery.inMilliseconds) {
        final signed = await _vault.invokeMethod<Map<Object?, Object?>>('newSignedPreKey');
        if (signed != null) body['signed_prekey'] = signed;
      }
      if (body.isNotEmpty) await post('/v1/keys/upload', body, 'old');
      await _vault.invokeMethod<bool>('keysChecked');
    } on ChatError catch (e) {
      // سيرفر قديم (ما بيعرف هالطلبات): منرجع نجرّب بكرا بدل كل فتحة
      if (e.code == 'not_found') {
        try {
          await _vault.invokeMethod<bool>('keysChecked');
        } catch (_) {}
      }
      // شبكة/حد طلبات: منجرّب بالفتحة الجاية
    } on MissingPluginException {
      // بالفحص على الكمبيوتر ما في خزنة
    } catch (_) {
      // أي شي تاني: منجرّب بالفتحة الجاية (ما منوقّف التطبيق)
    } finally {
      _running = false;
    }
  }
}

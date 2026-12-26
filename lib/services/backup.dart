import 'dart:async';

import 'package:flutter/services.dart';

import 'groups.dart';
import 'messenger.dart';

/// خطأ مفهوم من النسخة الاحتياطية (النص بالفصحى للمستخدم).
class BackupError implements Exception {
  const BackupError(this.code);

  final String code;

  String get message => switch (code) {
        'bad_code' => 'الرمز غير مكتمل أو فيه خطأ. يتكوّن من ٦٤ حرفاً ورقماً.',
        'wrong_code' => 'هذا الرمز لا يفتح هذه النسخة. تأكد منه وحاول مجدداً.',
        'not_backup' => 'هذا الملف ليس نسخة احتياطية من رَسيل.',
        'corrupt' => 'النسخة الاحتياطية تالفة أو غير مكتملة.',
        'newer' => 'أُنشئت هذه النسخة بإصدار أحدث من رَسيل. حدّث التطبيق أولاً.',
        'other_account' => 'هذه النسخة تخص رقم هاتف آخر.',
        'no_space' => 'لا توجد مساحة كافية على الجهاز.',
        'no_app' => 'لا يوجد تطبيق ملفات على هذا الجهاز.',
        'busy' => 'هناك عملية أخرى جارية. انتظر حتى تنتهي.',
        _ => 'تعذّر تنفيذ العملية. حاول مجدداً.',
      };
}

class BackupInfo {
  const BackupInfo({this.ready = false, this.last, this.mediaBytes = 0});

  /// المستخدم حفظ رمز الاستعادة عنده.
  final bool ready;
  final DateTime? last;
  final int mediaBytes;
}

/// النسخة الاحتياطية المشفّرة (الدفعة ٨). كل الشغل بـ Backup.kt على الموبايل:
/// القاعدة الذهبية: ولا طلب للسيرفر للحفظ. بعد الاستعادة بس: قائمة جهات الاتصال (طلب واحد)،
/// وطلبين لكل مجموعة لحتى ترجع تشتغل.
class Backup {
  Backup._();

  static const _channel = MethodChannel('app.rasil/backup');

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw BackupError(e.message ?? 'failed');
    } on MissingPluginException {
      throw const BackupError('failed');
    }
  }

  static Future<BackupInfo> info() async {
    final m = await _call<Map<Object?, Object?>>('info');
    final last = (m?['last'] as num?)?.toInt() ?? 0;
    return BackupInfo(
      ready: m?['ready'] == true,
      last: last > 0 ? DateTime.fromMillisecondsSinceEpoch(last) : null,
      mediaBytes: (m?['media'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<String> code() async => await _call<String>('code') ?? (throw const BackupError('failed'));

  static Future<void> confirmCode() => _call<bool>('confirmCode');

  static Future<void> copyCode(String text) => _call<bool>('copyCode', {'text': text});

  /// بيفتح «وين بدك تحفظها» وبعدها بيكتب الملف. بيرجّع عدد الرسائل، أو null إذا ألغى.
  static Future<int?> create({required bool media}) async {
    final m = await _call<Map<Object?, Object?>>('create', {'media': media});
    return m == null ? null : (m['messages'] as num?)?.toInt() ?? 0;
  }

  /// بيختار ملف نسخة. false = ألغى.
  static Future<bool> pick() async => await _call<Map<Object?, Object?>>('pick') != null;

  static Future<void> drop() async {
    try {
      await _call<bool>('drop');
    } catch (_) {}
  }

  /// بيستعيد الملف المختار. بيرجّع عدد الرسائل يلي رجعت.
  static Future<int> restore(String code) async {
    final m = await _call<Map<Object?, Object?>>('restore', {'code': code});
    Messenger.instance.refresh();
    unawaited(Messenger.instance.pump());
    unawaited(GroupService.instance.adoptOrphans());
    return (m?['messages'] as num?)?.toInt() ?? 0;
  }

  /// من ٠ لـ ١، أو null إذا لسا مش معروف.
  static Future<double?> progress() async {
    try {
      final m = await _call<Map<Object?, Object?>>('progress');
      final total = (m?['total'] as num?)?.toDouble() ?? 0;
      if (total <= 0) return null;
      return ((m?['done'] as num?)?.toDouble() ?? 0).clamp(0, total) / total;
    } catch (_) {
      return null;
    }
  }
}

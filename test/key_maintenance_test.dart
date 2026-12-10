// صيانة المفاتيح: مرة باليوم، تعبئة لما تقل، تدوير الموقّع كل ٣٠ يوم، وما بترمي أبداً.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/services/chat_store.dart' show ChatError;
import 'package:rasil/services/key_maintenance.dart';

const _vault = MethodChannel('app.rasil/vault');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> vaultCalls;
  late List<(String, Map<String, Object?>)> posts;
  late bool due;
  late int signedAge;
  late Map<String, dynamic> Function() status;
  late Object? uploadError;

  setUp(() {
    vaultCalls = [];
    posts = [];
    due = true;
    signedAge = 1000;
    uploadError = null;
    status = () => {'ok': true, 'one_time': 50, 'kyber_one_time': 0, 'signed_id': 1};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_vault, (call) async {
      vaultCalls.add(call.method);
      switch (call.method) {
        case 'keysCheckDue':
          return due;
        case 'keysChecked':
          return true;
        case 'newPreKeys':
          final n = (call.arguments as Map)['count'] as int;
          return [
            for (var i = 0; i < n; i++) {'id': 100 + i, 'public_key': 'k$i'},
          ];
        case 'signedPreKeyAge':
          return signedAge;
        case 'newSignedPreKey':
          return {'id': 9, 'public_key': 'sp', 'signature': 'sig'};
      }
      return null;
    });
    KeyMaintenance.post = (path, body, unavailable) async {
      posts.add((path, body));
      if (path == '/v1/keys/status') return status();
      if (uploadError != null) throw uploadError!;
      return {'ok': true};
    };
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_vault, null);
  });

  test('مش مستحق: ولا طلب للسيرفر', () async {
    due = false;
    await KeyMaintenance.instance.run();
    expect(posts, isEmpty);
    expect(vaultCalls, ['keysCheckDue']);
  });

  test('كل شي تمام: طلب status واحد بس، وبيتسجّل إنو انفحص', () async {
    await KeyMaintenance.instance.run();
    expect(posts.map((p) => p.$1), ['/v1/keys/status']);
    expect(vaultCalls, isNot(contains('newPreKeys')));
    expect(vaultCalls, isNot(contains('newSignedPreKey')));
    expect(vaultCalls.last, 'keysChecked');
  });

  test('المفاتيح قلّت: ٥٠ جداد بطلب رفع واحد', () async {
    status = () => {'ok': true, 'one_time': 3, 'kyber_one_time': 0, 'signed_id': 1};
    await KeyMaintenance.instance.run();
    expect(posts.map((p) => p.$1), ['/v1/keys/status', '/v1/keys/upload']);
    final up = posts.last.$2;
    expect((up['one_time_prekeys']! as List).length, KeyMaintenance.batch);
    expect(up.containsKey('signed_prekey'), isFalse);
    expect(vaultCalls.last, 'keysChecked');
  });

  test('الموقّع عمره ٣٠ يوم: بيتبدّل', () async {
    signedAge = const Duration(days: 31).inMilliseconds;
    await KeyMaintenance.instance.run();
    final up = posts.last.$2;
    expect(posts.last.$1, '/v1/keys/upload');
    expect(up['signed_prekey'], {'id': 9, 'public_key': 'sp', 'signature': 'sig'});
    expect(up.containsKey('one_time_prekeys'), isFalse);
  });

  test('فشل الرفع (شبكة): ما بيرمي، وما بيتسجّل «انفحص» فبيرجع يجرّب', () async {
    status = () => {'ok': true, 'one_time': 0, 'kyber_one_time': 0, 'signed_id': 1};
    uploadError = const ChatError('network', 'x');
    await KeyMaintenance.instance.run();
    expect(vaultCalls, isNot(contains('keysChecked')));
  });

  test('سيرفر قديم (not_found): منأجّل لبكرا بدل كل فتحة', () async {
    status = () => throw const ChatError('not_found', 'x');
    await KeyMaintenance.instance.run();
    expect(vaultCalls.last, 'keysChecked');
  });
}

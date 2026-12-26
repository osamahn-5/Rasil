// اللاسلكي: راديو برّا المحادثة، صافي جوّاها، وبالدور. قناة Kotlin وهمية (الصوت مفحوص بـ RadioFxTest.kt).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/media_service.dart';
import 'package:rasil/services/messenger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  RasilConnection.autoStart = false;
  const ch = MethodChannel('app.rasil/media');
  final m = MediaService.instance;
  final calls = <MethodCall>[];
  String? now;

  List<MethodCall> of(String name) => calls.where((c) => c.method == name).toList();
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 600));

  setUp(() async {
    calls.clear();
    now = null;
    Messenger.instance.openPeer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      calls.add(c);
      switch (c.method) {
        case 'playVoice':
          now = (c.arguments as Map)['id'] as String;
          return true;
        case 'stop':
          now = null;
          return true;
        case 'playState':
          return {'id': now, 'pos': 0, 'dur': 1000, 'playing': now != null};
        case 'recordStart':
          return 'ok';
      }
      return null;
    });
  });
  tearDown(() async {
    now = null;
    await m.stopVoice();
    Messenger.instance.openPeer = null;
  });

  test('برّا المحادثة راديو، ولما تنفتح بيصفى، ولما يطلع بيرجع راديو وما بينقطع', () async {
    await m.walkieIncoming('a', 'sam');
    expect(of('playVoice').single.arguments, {'id': 'a', 'walkie': true, 'clear': false});
    Messenger.instance.openPeer = 'sam';
    await m.walkieFocus();
    expect(of('walkieClear').last.arguments, {'clear': true});
    Messenger.instance.openPeer = null;
    await m.leaveChat();
    expect(of('walkieClear').last.arguments, {'clear': false});
    expect(of('stop'), isEmpty);
  });

  test('محادثته مفتوحة: صافي من الأول. محادثة غيره: راديو', () async {
    Messenger.instance.openPeer = 'sam';
    await m.walkieIncoming('a', 'sam');
    expect((of('playVoice').single.arguments as Map)['clear'], true);
    now = null;
    await settle();
    await m.walkieIncoming('b', 'lina');
    expect((of('playVoice').last.arguments as Map)['clear'], false);
  });

  test('وصلوا تنين سوا: بالدور، ولا وحدة بتقطع التانية', () async {
    await Future.wait([m.walkieIncoming('a', 'sam'), m.walkieIncoming('b', 'sam')]);
    expect(of('playVoice').length, 1);
    now = null;
    await settle();
    expect(of('playVoice').map((c) => (c.arguments as Map)['id']), ['a', 'b']);
  });

  test('وأنا عم احكي: الواصل بيستنّى لحتى اترك الزر', () async {
    await m.recordStart();
    await m.walkieIncoming('a', 'sam');
    expect(of('playVoice'), isEmpty);
    await m.recordStop();
    await settle();
    expect(of('playVoice').length, 1);
  });

  test('رسالة صوتية عادية: بلا مؤثرات، وبتوقف لما نطلع من المحادثة', () async {
    await m.toggleVoice('v');
    expect(of('playVoice').single.arguments, {'id': 'v'});
    await m.leaveChat();
    expect(of('stop').length, 1);
  });
}

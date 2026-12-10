import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/services/chat_store.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/messenger.dart';

// الأداء وكلفة السيرفر: صفحات المحادثة، الاشتراك بالحالة، «عم يكتب»، ورجوع النت.

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ChatMsg _m(int pos, {String? text}) => ChatMsg.from({
      'id': 'id$pos',
      'peer': 'p',
      'dir': 0,
      'body': text ?? 'm$pos',
      'ts': DateTime(2026, 1, 1, 10).millisecondsSinceEpoch + pos * 1000,
      'status': 1,
      'pos': pos.toDouble(),
    });

/// قائمة الرسائل (أول Scrollable: خانة الكتابة إلها واحد كمان).
Finder _list() => find.byType(Scrollable).first;

List<ChatMsg> _range(int from, int to) => [for (var i = from; i <= to; i++) _m(i)];

/// سيرفر وهمي: كل الإطارات يلي بتنبعت بتنحفظ هون.
List<Map<String, dynamic>> _fakeOnline() {
  final sent = <Map<String, dynamic>>[];
  final c = RasilConnection.instance;
  c.debugSink = (m) {
    sent.add(m);
    return true;
  };
  c.debugSetState(started: false, wanted: false, conn: ConnState.online);
  Messenger.instance.start();
  Messenger.instance.debugResetPresence();
  addTearDown(() {
    c.debugSink = null;
    c.debugSetState(started: false, wanted: false, conn: ConnState.idle);
    Messenger.instance.debugResetPresence();
  });
  return sent;
}

Iterable<Map<String, dynamic>> _presenceFrames(List<Map<String, dynamic>> sent) =>
    sent.where((f) => f['t'] == 'presence');

void main() {
  RasilConnection.autoStart = false;
  TestWidgetsFlutterBinding.ensureInitialized();

  group('دمج الصفحات', () {
    test('صفحة ناقصة = كل المحادثة', () {
      final r = mergeNewestPage(_range(1, 100), _range(1, 10), 60);
      expect(r.messages.length, 10);
      expect(r.hasOlder, isFalse);
    });

    test('رسالة جديدة: الصفحات الأقدم بتضل، بلا تكرار', () {
      final current = _range(1, 120); // صفحتين محمّلين
      final page = _range(62, 121); // أحدث صفحة بعد رسالة جديدة
      final r = mergeNewestPage(current, page, 60);
      expect(r.messages.map((m) => m.pos), [for (var i = 1; i <= 121; i++) i.toDouble()]);
      expect(r.messages.map((m) => m.id).toSet().length, 121);
      expect(r.hasOlder, isNull); // متل ما كان
    });

    test('فجوة (أكتر من صفحة جديدة): منرجع لأحدث صفحة بس', () {
      final r = mergeNewestPage(_range(1, 60), _range(200, 259), 60);
      expect(r.messages.first.pos, 200);
      expect(r.messages.length, 60);
      expect(r.hasOlder, isTrue);
    });

    test('رسالة قديمة تغيّرت بتتحدّث، والمحذوفة من عندي بتختفي', () {
      final current = _range(1, 120);
      final page = _range(61, 120);
      final r = mergeNewestPage(
        current,
        page,
        60,
        refreshed: {'id5': _m(5, text: 'معدّلة')},
        refreshedIds: ['id5', 'id7'],
      );
      expect(r.messages.firstWhere((m) => m.id == 'id5').text, 'معدّلة');
      expect(r.messages.any((m) => m.id == 'id7'), isFalse);
      expect(r.messages.length, 119);
    });

    test('الصفحة الأقدم بتنزاد فوق بلا تكرار', () {
      final out = prependOlderPage(_range(61, 120), _range(1, 61));
      expect(out.length, 120);
      expect(out.first.pos, 1);
      expect(out.map((m) => m.id).toSet().length, 120);
    });
  });

  testWidgets('المحادثة: أول صفحة ٦٠، السحب لفوق بيجيب الأقدم، والتحديث بيحافظ عليها', (tester) async {
    _phone(tester);
    const peer = '77777777-7777-4777-8777-777777777777';
    final base = DateTime(2026, 1, 1, 10).millisecondsSinceEpoch;
    final store = <Map<String, Object?>>[
      for (var i = 1; i <= 150; i++)
        {'id': 'id$i', 'peer': peer, 'dir': i.isEven ? 1 : 0, 'body': 'رسالة $i', 'ts': base + i * 60000,
          'status': 1, 'pos': i.toDouble()},
    ];
    final calls = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async {
        switch (call.method) {
          case 'messages':
            final a = Map<Object?, Object?>.from(call.arguments as Map);
            calls.add(a);
            final ids = (a['ids'] as List?)?.cast<String>();
            if (ids != null) return store.where((m) => ids.contains(m['id'])).toList();
            final before = (a['before'] as num?)?.toDouble();
            final limit = a['limit'] as int;
            final rows = store.where((m) => before == null || (m['pos'] as double) < before).toList();
            return rows.sublist(rows.length > limit ? rows.length - limit : 0);
          case 'contact':
            return {'peer': peer, 'phone': '+963944000009', 'name': 'سلمى', 'unread': 0, 'verified': true, 'state': 1};
          case 'markRead':
            return 0;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));

    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'سلمى')));
    await tester.pumpAndSettle();
    expect(calls.first['limit'], 60);
    expect(calls.first.containsKey('before'), isFalse);
    expect(find.text('رسالة 150'), findsOneWidget);
    // القائمة كسولة: الرسائل البعيدة ما انبنت
    expect(find.text('رسالة 95', skipOffstage: false), findsNothing);

    // منسحب لفوق لحد أول رسالة
    await tester.scrollUntilVisible(find.text('رسالة 1'), 600,
        scrollable: _list(), maxScrolls: 200);
    await tester.pumpAndSettle();
    final befores = calls.where((c) => c['before'] != null).map((c) => c['before']).toList();
    expect(befores, [91.0, 31.0]);
    expect(find.text('رسالة 1'), findsOneWidget);
    // وصلنا لأول المحادثة: الملاحظة عن التشفير فوق
    await tester.scrollUntilVisible(find.textContaining('مشفّرة من طرف لطرف. لا أحد'), 300,
        scrollable: _list());
    expect(find.textContaining('مشفّرة من طرف لطرف. لا أحد'), findsOneWidget);

    // رسالة جديدة + تعديل لرسالة قديمة: بنقرا أحدث صفحة + الرسالة القديمة بس
    store.add({'id': 'id151', 'peer': peer, 'dir': 0, 'body': 'رسالة 151', 'ts': base + 151 * 60000,
      'status': 1, 'pos': 151.0});
    store[1] = {...store[1], 'body': 'رسالة 2 بعد التعديل', 'edited': true};
    calls.clear();
    Messenger.instance.touch(['id2']);
    Messenger.instance.revision.value++;
    await tester.pumpAndSettle();
    expect(calls.where((c) => c['before'] == null && c['ids'] == null).single['limit'], 60);
    expect(calls.where((c) => c['ids'] != null).single['ids'], ['id2']);
    // الصفحات القديمة لسا محمّلة (ما انطلبت من جديد) والتعديل بيّن
    expect(calls.where((c) => c['before'] != null), isEmpty);
    expect(find.text('رسالة 2 بعد التعديل'), findsOneWidget);
    expect(find.text('رسالة 1'), findsOneWidget);
    // ولا رسالة مكررة
    await tester.scrollUntilVisible(find.text('رسالة 151'), -600,
        scrollable: _list(), maxScrolls: 200);
    expect(find.text('رسالة 151'), findsOneWidget);
    expect(find.text('رسالة 150'), findsOneWidget);
  });

  group('الاشتراك بالحالة', () {
    testWidgets('سيرفر قديم: سؤال كل دقيقتين، ورجوع الاشتراك بعد كل اتصال', (tester) async {
      final sent = _fakeOnline();
      const p = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      Messenger.instance.subscribePresence(p);
      expect(_presenceFrames(sent).single, {'t': 'presence', 'of': p, 'sub': true});
      // فتح تاني لنفس المحادثة على نفس الاتصال: ما في طلب زيادة
      Messenger.instance.subscribePresence(p);
      expect(_presenceFrames(sent).length, 1);
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': false, 'seen': 1000});
      await tester.pump();
      expect(Messenger.instance.presencePushes, isFalse);
      expect(Messenger.instance.presence.value[p]?.online, isFalse);

      // قبل الدقيقتين ما في شي
      await tester.pump(const Duration(seconds: 60));
      expect(_presenceFrames(sent).length, 1);
      await tester.pump(const Duration(seconds: 61));
      expect(_presenceFrames(sent).length, 2);
      // جواب السؤال (مش دفعة)
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': true});
      await tester.pump();
      expect(Messenger.instance.presencePushes, isFalse);

      // انقطع ورجع: منرجع نشترك
      RasilConnection.instance.debugInject({'t': '_down'});
      RasilConnection.instance.debugInject({'t': 'ready'});
      await tester.pump();
      expect(_presenceFrames(sent).length, 3);
      expect(_presenceFrames(sent).last, {'t': 'presence', 'of': p, 'sub': true});

      Messenger.instance.unsubscribePresence(p);
      expect(_presenceFrames(sent).last, {'t': 'presence', 'of': p, 'sub': false});
      await tester.pump(const Duration(seconds: 300));
      expect(_presenceFrames(sent).length, 4);
    });

    testWidgets('سيرفر جديد: بعد أول دفعة ما عاد في أسئلة', (tester) async {
      final sent = _fakeOnline();
      const p = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
      Messenger.instance.subscribePresence(p);
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': false, 'seen': 1000});
      await tester.pump();
      // دفعة: صار متصل
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': true, 'seen': 2000});
      await tester.pump();
      expect(Messenger.instance.presencePushes, isTrue);
      expect(Messenger.instance.presence.value[p]?.online, isTrue);
      // ظاهر «متصل»: منتأكد كل دقيقتين (الخط الميت بينكشف متأخر عند السيرفر)
      await tester.pump(const Duration(seconds: 121));
      expect(_presenceFrames(sent).length, 2);
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': true, 'seen': 2000}); // الجواب
      // دفعة: طلع (آخر ظهور): بعدها بس تجديد كل ٥ دقايق
      RasilConnection.instance.debugInject({'t': 'presence', 'of': p, 'online': false, 'seen': 3000});
      await tester.pump();
      expect(Messenger.instance.presence.value[p]?.online, isFalse);
      await tester.pump(const Duration(seconds: 240));
      expect(_presenceFrames(sent).length, 2);
      await tester.pump(const Duration(seconds: 60));
      expect(_presenceFrames(sent).length, 3); // ٥ دقايق من آخر طلب
      Messenger.instance.unsubscribePresence(p);
      expect(_presenceFrames(sent).last, {'t': 'presence', 'of': p, 'sub': false});
    });

    testWidgets('شاشة المحادثة: اشتراك وقت الفتح وإلغاؤه وقت الطلعة', (tester) async {
      _phone(tester);
      final sent = _fakeOnline();
      const peer = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app.rasil/chat'),
        (call) async => switch (call.method) {
          'messages' => <Object?>[],
          'contact' => {'peer': peer, 'phone': '+963944000010', 'name': 'نور', 'unread': 0, 'verified': true, 'state': 1},
          'markRead' => 0,
          _ => null,
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
      await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'نور')));
      await tester.pumpAndSettle();
      expect(_presenceFrames(sent).toList(), [
        {'t': 'presence', 'of': peer, 'sub': true},
      ]);
      // ما في سؤال كل ٣٠ ثانية بعد اليوم
      await tester.pump(const Duration(seconds: 90));
      expect(_presenceFrames(sent).length, 1);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpAndSettle();
      expect(_presenceFrames(sent).last, {'t': 'presence', 'of': peer, 'sub': false});
    });
  });

  testWidgets('حذف عند الجميع لرسالة ما وصلت: unsend كمان', (tester) async {
    final sent = _fakeOnline();
    const p = '34343434-3434-4343-8343-343434343434';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.rasil/chat'),
      (call) async => call.method == 'deleteForAll' ? true : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
    await Messenger.instance.deleteForAll(p, 'msg-1', unsend: true);
    await Messenger.instance.deleteForAll(p, 'msg-2');
    expect(sent.where((f) => f['t'] == 'unsend').toList(), [
      {'t': 'unsend', 'to': p, 'id': 'msg-1'},
    ]);
    // جواب السيرفر الجديد ما بيخرّب شي
    RasilConnection.instance.debugInject({'t': 'unsent', 'id': 'msg-1', 'removed': 1});
    await tester.pump(const Duration(seconds: 1));
  });

  group('«عم يكتب»', () {
    testWidgets('مش معروف: مرة كل ١٠ ثواني؛ متصل: عادي؛ مش متصل: ولا شي', (tester) async {
      final sent = _fakeOnline();
      Iterable<Map<String, dynamic>> typing() => sent.where((f) => f['t'] == 'typing');
      const p = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
      final t0 = DateTime(2026, 1, 1, 12);
      final m = Messenger.instance;

      // حالته مش معروفة
      expect(m.sendTyping(p, true, now: t0), isTrue);
      expect(m.sendTyping(p, true, now: t0.add(const Duration(seconds: 4))), isFalse);
      expect(m.sendTyping(p, true, now: t0.add(const Duration(seconds: 8))), isFalse);
      expect(m.sendTyping(p, true, now: t0.add(const Duration(seconds: 10))), isTrue);
      expect(typing().length, 2);
      // «وقف» بتنبعت لأنو بعتنا «عم يكتب»، ومرة وحدة بس
      expect(m.sendTyping(p, false), isTrue);
      expect(m.sendTyping(p, false), isFalse);

      // مخبّي حالته: نفس قاعدة الـ ١٠ ثواني
      const h = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
      RasilConnection.instance.debugInject({'t': 'presence', 'of': h, 'hidden': true});
      await tester.pump();
      expect(m.sendTyping(h, true, now: t0), isTrue);
      expect(m.sendTyping(h, true, now: t0.add(const Duration(seconds: 5))), isFalse);

      // متصل: كل مرة الشاشة بتطلب (هي بتنظّم كل ٤ ثواني)
      const o = 'ffffffff-ffff-4fff-8fff-ffffffffffff';
      RasilConnection.instance.debugInject({'t': 'presence', 'of': o, 'online': true});
      await tester.pump();
      expect(m.sendTyping(o, true, now: t0), isTrue);
      expect(m.sendTyping(o, true, now: t0.add(const Duration(seconds: 4))), isTrue);

      // مش متصل (ومش مخبّي): ما منبعت أبداً، ولا «وقف»
      const off = '12121212-1212-4121-8121-121212121212';
      RasilConnection.instance.debugInject({'t': 'presence', 'of': off, 'online': false, 'seen': 1});
      await tester.pump();
      final before = typing().length;
      expect(m.sendTyping(off, true, now: t0), isFalse);
      expect(m.sendTyping(off, true, now: t0.add(const Duration(seconds: 30))), isFalse);
      expect(m.sendTyping(off, false), isFalse);
      expect(typing().length, before);
    });
  });

  group('رجوع النت', () {
    testWidgets('netUp: إعادة اتصال فورية (مرة وحدة لكل دفعة)', (tester) async {
      final c = RasilConnection.instance;
      var reconnects = 0;
      c.debugReconnectHook = () => reconnects++;
      c.debugSetState(started: true, wanted: true, conn: ConnState.connecting);
      addTearDown(() {
        c.debugReconnectHook = null;
        c.debugSetState(started: false, wanted: false, conn: ConnState.idle);
      });
      c.netUp();
      c.netUp();
      await tester.pump(const Duration(milliseconds: 500));
      c.netUp();
      expect(reconnects, 0); // ناطرين ثانية
      await tester.pump(const Duration(seconds: 1));
      expect(reconnects, 1);
    });

    testWidgets('netUp بالخلفية ما بيعمل شي', (tester) async {
      final c = RasilConnection.instance;
      var reconnects = 0;
      c.debugReconnectHook = () => reconnects++;
      c.debugSetState(started: true, wanted: false, conn: ConnState.idle);
      addTearDown(() {
        c.debugReconnectHook = null;
        c.debugSetState(started: false, wanted: false, conn: ConnState.idle);
      });
      c.netUp();
      await tester.pump(const Duration(seconds: 2));
      expect(reconnects, 0);
    });

    testWidgets('أندرويد بيبعت netUp على قناة app.rasil/device', (tester) async {
      final c = RasilConnection.instance;
      var reconnects = 0;
      c.debugReconnectHook = () => reconnects++;
      c.debugSetState(started: true, wanted: true, conn: ConnState.connecting);
      addTearDown(() {
        c.debugReconnectHook = null;
        c.debugSetState(started: false, wanted: false, conn: ConnState.idle);
      });
      c.debugListenDevice();
      const codec = StandardMethodCodec();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'app.rasil/device',
        codec.encodeMethodCall(const MethodCall('netUp')),
        (_) {},
      );
      await tester.pump(const Duration(seconds: 2));
      expect(reconnects, 1);
    });
  });
}

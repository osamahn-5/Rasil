// المرحلة ٧.٣: القناة المباشرة. هون الدعوة والحالات بشبكة وهمية (الـ WebRTC الحقيقي بدو موبايلين).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/services/calls.dart';
import 'package:rasil/services/live_link.dart';

const _peer = '22222222-2222-4222-8222-222222222222';
const _other = '33333333-3333-4333-8333-333333333333';
const _sdp = 'v=0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=x';
String _sid(int n) => n.toRadixString(16).padLeft(32, '0');

class _Line extends LiveLine {
  final sent = <String>[];
  int offers = 0, restarts = 0;
  String? remote;
  bool closed = false;

  @override
  int buffered = 0;
  @override
  Future<String> offer({bool restart = false}) async {
    restart ? restarts++ : offers++;
    return _sdp;
  }

  @override
  Future<String> answer(String offer) async {
    remote = offer;
    return _sdp;
  }

  @override
  Future<void> accept(String answer) async => remote = answer;
  @override
  void send(String text) => sent.add(text);
  @override
  Future<void> close() async => closed = true;
}

class _Deps extends LiveDeps {
  final signals = <(String, Map<String, Object?>, bool)>[];
  final lines = <_Line>[];
  bool contact = true, online = true;
  int phase = 0; // ٠ بلا مكالمة، ١ عم يرن، ٢ بمكالمة
  final calls = ValueNotifier(0);
  DateTime clock = DateTime(2026);

  @override
  String account = 'me';

  @override
  Future<bool> signal(String peer, Map<String, Object?> sig, {bool wake = false}) async {
    signals.add((peer, sig, wake));
    return online;
  }

  @override
  Future<LiveLine> line() async {
    lines.add(_Line());
    return lines.last;
  }

  @override
  Future<bool> reachable(String peer) async => contact;
  @override
  bool get inCall => phase == 2;
  @override
  bool get callBusy => phase > 0;
  @override
  Listenable get callChanges => calls;
  @override
  DateTime now() => clock;

  List<Object?> get ops => [for (final s in signals) s.$2['op']];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Deps d;
  setUp(() => LiveLink.debugDeps(d = _Deps()));
  tearDown(() => LiveLink.debugDeps(null));

  Future<void> pass(WidgetTester t, int s) async {
    for (var i = 0; i < s; i++) {
      d.clock = d.clock.add(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
    }
  }

  Future<void> sig(String op, String sid, {String from = _peer, Map<String, dynamic> more = const {}}) =>
      LiveLink.onSignal(from, {'k': 'live', 'op': op, 'sid': sid, ...more});
  Future<void> inv(String sid, {String from = _peer, String kind = 'board', Object? info}) =>
      sig('inv', sid, from: from, more: {'kind': kind, 'info': info});

  Future<LiveLink> opened(WidgetTester t, {bool caller = true}) async {
    late LiveLink l;
    if (caller) {
      l = await LiveLink.invite(_peer, LiveKind.board);
      await t.pump();
      await sig('acc', l.sid, more: {'sdp': _sdp});
    } else {
      await inv(_sid(7));
      l = await LiveLink.accept(LiveLink.pending.value!);
      await t.pump();
      await sig('ans', l.sid, more: {'n': 0, 'sdp': _sdp});
    }
    await t.pump();
    d.lines.last.onState!(LineState.up);
    expect(l.state.value, LiveState.open);
    return l;
  }

  testWidgets('الداعي: دعوة بلا عنوان شبكة، والخط بس بعد القبول', (t) async {
    final states = <LiveState>[];
    final l = await LiveLink.invite(_peer, LiveKind.watch, info: {'v': 'x'});
    l.state.addListener(() => states.add(l.state.value));
    await t.pump();
    expect(d.lines, isEmpty);
    final (to, m, wake) = d.signals.single;
    expect([to, m['k'], m['op'], m['kind'], wake], [_peer, 'live', 'inv', 'watch', true]);
    expect(m.containsKey('cid') || m.containsKey('sdp'), isFalse); // النسخ القديمة بتتجاهلها
    await sig('acc', l.sid, from: _other, more: {'sdp': _sdp}); // حدا تاني
    expect(d.lines, isEmpty);
    expect(d.signals.removeLast().$1, _other); // جوابه «خلصت»، ودعوتي متل ما هي
    await sig('acc', l.sid, more: {'sdp': _sdp});
    d.lines.single.onState!(LineState.up);
    expect(states, [LiveState.ringing, LiveState.connecting, LiveState.open]);
    expect(d.ops, ['inv', 'ans']);
    expect(l.isCaller, isTrue);
    final got = <Object?>[];
    l.messages.listen(got.add);
    d.lines.single.onText!('{"a":1}');
    d.lines.single.onText!('{"_":"hb"}');
    d.lines.single.onText!('مش json');
    d.lines.single.onText!('[1]');
    await t.pump();
    expect(got, [
      {'a': 1}
    ]);
    expect(l.send({'b': 2}), isTrue);
    expect(l.send({'b': 'x' * 40000}), isFalse);
    expect(l.send({'_': 'bye'}), isFalse);
    expect(l.send({'b': Object()}), isFalse);
    d.lines.single.buffered = 1 << 20;
    expect(l.send({'b': 2}), isFalse);
    d.lines.single.buffered = 0;
    await l.close();
    expect(d.lines.single.sent.last, contains('bye'));
    expect(d.ops, ['inv', 'ans']); // السكّرة عالخط نفسه، بلا سيرفر
    await t.pump(const Duration(seconds: 1));
    expect(d.lines.single.closed, isTrue);
    expect(LiveLink.current.value, isNull);
    expect(l.send({'b': 2}), isFalse);
    await l.close();
  });

  testWidgets('المدعو: قبول، ورسائل قبل ما الشاشة تسمع ما بتضيع', (t) async {
    final seen = <LiveInvite>[];
    final sub = LiveLink.invites.listen(seen.add);
    final l = await opened(t, caller: false);
    await t.pump();
    expect(seen.single.kind, LiveKind.board);
    expect(LiveLink.pending.value, isNull);
    expect(l.isCaller, isFalse);
    expect(d.ops, ['acc']);
    d.lines.single.onText!('{"a":1}');
    final got = <Object?>[];
    l.messages.listen(got.add);
    await t.pump();
    expect(got, hasLength(1));
    d.lines.single.onText!('{"_":"bye"}');
    expect(l.closeReason, 'left');
    unawaited(sub.cancel());
  });

  testWidgets('ما ردّ: بتخلص بعد ٤٥ ثانية عند الطرفين', (t) async {
    final l = await LiveLink.invite(_peer, LiveKind.board);
    await pass(t, 46);
    expect(l.closeReason, 'no_answer');
    expect(d.ops, ['inv', 'end']);
    await inv(_sid(1));
    final i = LiveLink.pending.value!;
    await pass(t, 46);
    expect(LiveLink.pending.value, isNull);
    expect((await LiveLink.accept(i)).closeReason, 'no_answer');
    // وصلت بالخلفية من زمان
    await LiveLink.onSignal(_peer, {'op': 'inv', 'sid': _sid(2), 'kind': 'board'}, age: const Duration(seconds: 50));
    expect(LiveLink.pending.value, isNull);
  });

  testWidgets('رفض، انشغال، إلغاء', (t) async {
    var l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    await sig('end', l.sid, more: {'why': 'declined'});
    expect(l.closeReason, 'declined');
    l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    expect((await LiveLink.invite(_other, LiveKind.board)).closeReason, 'busy'); // جلسة وحدة
    expect(LiveLink.current.value, l);
    await inv(_sid(3), from: _other);
    expect(d.signals.last.$2['why'], 'busy');
    await sig('end', l.sid, more: {'why': 'busy'});
    expect(l.closeReason, 'busy');
    await inv(_sid(4));
    await sig('end', _sid(4)); // لغى الدعوة
    expect(LiveLink.pending.value, isNull);
    await inv(_sid(5));
    await LiveLink.decline(LiveLink.pending.value!);
    expect(d.signals.last.$2['why'], 'declined');
  });

  testWidgets('جهة اتصال مقبولة بس، وما في مجموعات، والسيرفر رفض', (t) async {
    d.contact = false;
    var l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    expect(l.closeReason, 'failed');
    expect(d.signals, isEmpty);
    d.contact = true;
    expect((await LiveLink.invite('g$_peer', LiveKind.board)).closeReason, 'failed');
    expect((await LiveLink.invite(_peer, LiveKind.watch, info: {'x': 'y' * 600})).closeReason, 'failed');
    l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    LiveLink.onError(_peer);
    expect(l.closeReason, 'failed');
    d.online = false;
    l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    expect(l.closeReason, 'failed');
  });

  testWidgets('المكالمة أهم: ما في دعوات وأنا بمكالمة، والرد عليها بيسكّر الجلسة', (t) async {
    d.phase = 1;
    expect((await LiveLink.invite(_peer, LiveKind.board)).closeReason, 'busy');
    await inv(_sid(1));
    expect(LiveLink.pending.value, isNull);
    expect(d.signals.last.$2['why'], 'busy');
    d.phase = 0;
    final l = await opened(t);
    d.phase = 1; // عم يرن: الجلسة بتضل
    d.calls.value++;
    expect(l.state.value, LiveState.open);
    d.phase = 2;
    d.calls.value++;
    expect(l.closeReason, 'busy');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('دعينا بعض بنفس اللحظة: جلسة وحدة', (t) async {
    final l = await LiveLink.invite(_peer, LiveKind.board);
    await t.pump();
    await inv('f' * 32); // رقمه أكبر: دعوتي بتمشي
    expect(l.isCaller, isTrue);
    expect(l.state.value, LiveState.ringing);
    await inv(_sid(0)); // أصغر: منقبلها
    await t.pump();
    expect(l.isCaller, isFalse);
    expect(l.sid, _sid(0));
    expect(d.ops.last, 'acc');
    await l.close();
  });

  testWidgets('كبستين على «قبول»، أو «رفض» بعدها: الجلسة بتضل', (t) async {
    await inv(_sid(8));
    final i = LiveLink.pending.value!;
    final l = await LiveLink.accept(i);
    expect(await LiveLink.accept(i), same(l));
    await LiveLink.decline(i);
    await t.pump();
    expect(d.ops, ['acc']);
    expect(l.state.value, LiveState.connecting);
    await l.close();
  });

  testWidgets('انقطاع ورجوع، وإعادة الاتصال من طرف واحد', (t) async {
    var l = await opened(t, caller: false);
    d.lines.last.onState!(LineState.down);
    await t.pump();
    expect(l.state.value, LiveState.reconnecting);
    expect(l.send({'a': 1}), isFalse);
    expect(d.lines.last.restarts, 1);
    expect(d.signals.last.$2['n'], 1);
    await sig('ans', l.sid, more: {'n': 0, 'sdp': _sdp}); // جواب قديم
    d.lines.last.onState!(LineState.up);
    expect(l.state.value, LiveState.open);
    await pass(t, 3);
    d.lines.last.onState!(LineState.down);
    await pass(t, 31);
    expect(l.closeReason, 'failed');
    // الداعي بيطلب من التاني يعيد، وبيجاوب على عرضه
    l = await opened(t);
    d.lines.last.onState!(LineState.down);
    await t.pump();
    expect(d.signals.last.$2, containsPair('op', 're'));
    expect(d.lines.last.restarts, 0);
    await sig('re', l.sid, more: {'n': 1, 'sdp': _sdp});
    expect(d.ops.last, 'ans');
    d.lines.last.onText!('{"_":"hb"}');
    expect(l.state.value, LiveState.open);
    await l.close();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('انقتل التطبيق عنده: النبض بيكشفه', (t) async {
    final l = await opened(t);
    for (var i = 0; i < 10; i++) {
      await pass(t, 4);
      d.lines.last.onText!('{"_":"hb"}');
    }
    expect(l.state.value, LiveState.open);
    await pass(t, 18);
    expect(l.state.value, LiveState.reconnecting);
    await pass(t, 31);
    expect(l.closeReason, 'failed');
    expect(d.lines.last.closed, isTrue);
  });

  testWidgets('الحساب تبدّل أو انحظر: بيسكّر', (t) async {
    var l = await opened(t);
    d.account = 'غيره';
    await pass(t, 5);
    expect(l.state.value, LiveState.closed);
    l = await opened(t);
    LiveLink.dropPeer(_other);
    expect(l.state.value, LiveState.open);
    LiveLink.dropPeer(_peer);
    expect(l.state.value, LiveState.closed);
    l = await opened(t);
    LiveLink.reset();
    expect(l.state.value, LiveState.closed);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('إشارات مؤذية: ولا استثناء، ولا خط صوت، وحد للدعوات', (t) async {
    for (final m in <Map<String, dynamic>>[
      {},
      {'op': 'inv'},
      {'op': 'inv', 'sid': 5},
      {'op': 'inv', 'sid': 'zz'},
      {'op': 'inv', 'sid': _sid(1)},
      {'op': 'inv', 'sid': _sid(1), 'kind': 'صوت'},
      {'op': 'inv', 'sid': _sid(1), 'kind': 'board', 'info': 5},
      {'op': 'inv', 'sid': _sid(1), 'kind': 'board', 'info': {'x': 'y' * 9999}},
      {'op': 'ans', 'sid': _sid(1), 'sdp': 4},
      {'op': 're', 'sid': _sid(1)},
      {'op': [], 'sid': _sid(1)},
      {'op': 'end', 'sid': _sid(1), 'why': 4},
    ]) {
      await LiveLink.onSignal(_peer, m);
    }
    expect(LiveLink.pending.value, isNull);
    d.signals.clear();
    d.clock = d.clock.add(const Duration(minutes: 5));
    for (final bad in ['$_sdp\r\nm=audio 9 x', 'm=audio 9 x', '', _sdp + 'a' * 30000]) {
      final l = await LiveLink.invite(_peer, LiveKind.board);
      await t.pump();
      await sig('acc', l.sid, more: {'sdp': bad});
      expect(l.closeReason, 'failed', reason: bad.length.toString());
    }
    expect(d.lines, isEmpty);
    await LiveLink.invite(_other, LiveKind.board);
    await t.pump();
    d.signals.clear();
    for (var i = 0; i < 100; i++) {
      await inv(_sid(i));
    }
    expect(d.signals.length, lessThanOrEqualTo(8));
    LiveLink.reset();
  });

  testWidgets('إغراق عالخط: بيسكّر', (t) async {
    var l = await opened(t);
    d.lines.last.onText!('{"a":"${'x' * 40000}"}');
    expect(l.closeReason, 'failed');
    l = await opened(t);
    var n = 0;
    l.messages.listen((_) => n++);
    for (var i = 0; i < 5000 && l.state.value == LiveState.open; i++) {
      d.lines.last.onText!('{"a":1}');
    }
    expect(l.closeReason, 'failed');
    await t.pump();
    expect(n, lessThanOrEqualTo(1200));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('عبر CallService: ما بترن، ودعوة الخلفية بتنسحب من Kotlin', (t) async {
    final native = <String>[];
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('app.rasil/media'), (c) async {
      native.add(c.method);
      return null;
    });
    m.setMockMethodCallHandler(
        const MethodChannel('app.rasil/push'),
        (c) async => c.method == 'pendingLive'
            ? {
                'live': jsonEncode({
                  'from': _peer,
                  'sig': {'k': 'live', 'op': 'inv', 'sid': _sid(9), 'kind': 'watch', 'info': {'v': 1}},
                }),
                'age': 5000,
              }
            : null);
    addTearDown(() {
      m.setMockMethodCallHandler(const MethodChannel('app.rasil/media'), null);
      m.setMockMethodCallHandler(const MethodChannel('app.rasil/push'), null);
    });
    await CallService.instance.onSignal(_peer, {'k': 'live', 'op': 'inv', 'sid': _sid(8), 'kind': 'board'});
    expect(LiveLink.pending.value?.sid, _sid(8));
    expect(CallService.instance.state.value, isNull);
    expect(native, isEmpty);
    LiveLink.reset();
    await LiveLink.pullBackground();
    expect(LiveLink.pending.value?.info, {'v': 1});
    LiveLink.reset();
  });
}

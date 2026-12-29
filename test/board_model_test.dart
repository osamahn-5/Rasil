// المرحلة ٧.٣: السبورة. الأهم: الطرفين بيطلعوا بنفس الرسمة مهما صار، والطرف المؤذي ما بيقدر يعمل شي.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/services/board_model.dart';
import 'package:rasil/services/live_link.dart';

/// طرفين، وبينهم طابور بالترتيب لكل جهة (متل القناة الحقيقية).
class _Net {
  _Net() {
    a = BoardModel(first: true, emit: (m) => _send(m, toB));
    b = BoardModel(first: false, emit: (m) => _send(m, toA));
  }

  late final BoardModel a, b;
  final toA = <String>[], toB = <String>[];
  bool up = false, full = false;
  int sent = 0, biggest = 0;

  bool _send(Map<String, dynamic> m, List<String> q) {
    if (!up || full) return false;
    final s = jsonEncode(m);
    biggest = max(biggest, utf8.encode(s).length);
    q.add(s);
    sent++;
    return true;
  }

  void deliver([int n = 1 << 20]) {
    for (var i = 0; i < n && (toA.isNotEmpty || toB.isNotEmpty); i++) {
      if (toB.isNotEmpty) b.receive(jsonDecode(toB.removeAt(0)) as Map<String, dynamic>);
      if (toA.isNotEmpty) a.receive(jsonDecode(toA.removeAt(0)) as Map<String, dynamic>);
    }
  }

  void link(bool on) {
    up = on;
    if (!on) {
      // يلي بالطريق بيضيع
      toA.clear();
      toB.clear();
    }
    a.online = on;
    b.online = on;
  }
}

void main() {
  Future<void> settle(WidgetTester t, _Net n) async {
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 260));
      n.deliver();
    }
  }

  void done(_Net n) {
    n.a.dispose();
    n.b.dispose();
  }

  testWidgets('عشوائي مع انقطاع: الطرفين نفس الرسمة', (t) async {
    for (var seed = 0; seed < 12; seed++) {
      final r = Random(seed);
      final n = _Net();
      n.link(true);
      for (var i = 0; i < 900; i++) {
        final m = r.nextBool() ? n.a : n.b;
        switch (r.nextInt(40)) {
          case < 6:
            m.begin(r.nextInt(7), r.nextInt(3), r.nextInt(4001), r.nextInt(4801));
          case < 28:
            m.extend(r.nextInt(4001), r.nextInt(4801));
          case < 33:
            m.end();
          case 33 || 34:
            m.undo();
          case 35 when r.nextInt(4) == 0:
            m.clear();
          case 36 when r.nextInt(3) == 0:
            n.link(!n.up);
          case 37:
            n.full = !n.full;
          default:
            await t.pump(const Duration(milliseconds: 60));
            n.deliver(r.nextInt(3));
        }
      }
      n.full = false;
      if (!n.up) n.link(true);
      n.a.end();
      n.b.end();
      await settle(t, n);
      expect(n.a.debugState, n.b.debugState, reason: 'seed $seed');
      expect(n.biggest, lessThanOrEqualTo(LiveLink.maxMessage));
      done(n);
    }
  });

  testWidgets('مسح وواحد عم يرسم: نفس النتيجة، والإصبع بيكمّل بخط جديد', (t) async {
    final n = _Net()..link(true);
    n.a.begin(0, 0, 100, 100);
    n.a.extend(500, 500);
    await settle(t, n);
    expect(n.b.strokes.single.length, 2);
    expect(n.b.peerPen, (500, 500));
    n.b.clear();
    n.a.extend(900, 900); // بنفس اللحظة
    await settle(t, n);
    expect(n.a.isEmpty && n.b.isEmpty, isTrue);
    expect(n.a.clearedByPeer.value, 1);
    expect(n.b.clearedByPeer.value, 0);
    n.a.extend(1500, 1500);
    n.a.end();
    await settle(t, n);
    expect(n.b.strokes.single.pts, [1500, 1500]);
    expect(n.a.debugState, n.b.debugState);
    done(n);
  });

  testWidgets('التراجع عن خطوطي بس', (t) async {
    final n = _Net()..link(true);
    n.a.begin(1, 1, 10, 10);
    n.a.end();
    n.b.begin(2, 1, 20, 20);
    n.b.end();
    await settle(t, n);
    expect(n.a.strokes, hasLength(2));
    n.a.undo();
    n.a.undo();
    await settle(t, n);
    expect(n.b.strokes.single.mine, isTrue);
    expect(n.a.canUndo, isFalse);
    expect(n.a.debugState, n.b.debugState);
    done(n);
  });

  testWidgets('٢٠ رسالة بالثانية بالكتير، حتى مع نقاط كتير ونسخة كاملة', (t) async {
    final n = _Net()..link(true);
    n.a.begin(0, 0, 0, 0);
    for (var i = 0; i < 1000; i++) {
      n.a.extend((i * 37) % 4000, (i * 91) % 4800);
      if (i % 4 == 0) await t.pump(const Duration(milliseconds: 4));
    }
    expect(n.sent, lessThanOrEqualTo(21)); // ثانية وحدة
    n.a.end();
    // لوح مليان ثم انقطاع
    for (var k = 0; k < 60; k++) {
      n.a.begin(0, 0, 5, 5);
      for (var i = 0; i < 500; i++) {
        n.a.extend(i.isEven ? 0 : 4000, i.isEven ? 0 : 4800);
      }
      n.a.end();
    }
    n.link(false);
    n.sent = 0;
    n.link(true);
    await t.pump(const Duration(milliseconds: 500));
    expect(n.sent, lessThanOrEqualTo(20)); // الطرفين
    await settle(t, n);
    expect(n.a.debugState, n.b.debugState);
    expect(n.biggest, lessThanOrEqualTo(LiveLink.maxMessage));
    done(n);
  });

  testWidgets('حدودي: عدد الخطوط والنقاط', (t) async {
    final m = BoardModel(first: true, emit: (_) => true);
    for (var i = 0; i < BoardModel.maxStrokes; i++) {
      expect(m.begin(0, 0, 1, 1), isTrue);
    }
    expect(m.begin(0, 0, 1, 1), isFalse);
    m.clear();
    expect(m.begin(0, 0, 0, 0), isTrue);
    var ok = true;
    for (var i = 0; i < BoardModel.maxPoints + 100 && ok; i++) {
      ok = m.extend(i.isOdd ? 0 : 4000, 0);
    }
    expect(ok, isFalse);
    expect(m.strokes.every((s) => s.length <= BoardModel.maxStrokePoints), isTrue);
    expect(m.strokes.fold(0, (a, s) => a + s.length), lessThanOrEqualTo(BoardModel.maxPoints));
    m.dispose();
  });

  testWidgets('طرف مؤذي: ولا استثناء، والذاكرة محدودة، وخطوطي ما بتنلمس', (t) async {
    final m = BoardModel(first: true, emit: (_) => true)..online = true;
    m.begin(0, 0, 7, 7);
    m.end();
    Map<String, dynamic> s(Object? i, Object? p, {Object? t = 5, Object? c = 0, Object? w = 0, Object? o = 0}) =>
        {'i': i, 't': t, 'c': c, 'w': w, 'o': o, 'p': p};
    final bad = <Object?>[
      null, 'x', 5, [], {}, [null], ['x'], [s(null, [1, 1])], [s(1, null)], [s(1, 'x')], [s(1, [1])], //
      [s(-1, [1, 1])], [s(1, [1.5, 1])], [s(1, [1, double.infinity])], [s(1, [9999, 0])], [s(1, [1, 1], t: 1 << 50)],
      [s(1, [1, 1], t: -4)], [s(1, [1, 1], c: 99)], [s(1, [1, 1], w: -1)], [s(1, [1, 1], o: -1)], [s(1, [1, 1], o: 9)],
      [{'x': 'لا'}], [{'x': 1 << 60}], [{'x': -1}], [{'u': 'x'}], [{'u': null}], List.filled(5000, {'u': 1}), //
    ];
    for (final o in bad) {
      m.receive({'k': 'd', 'o': o});
      m.receive({'k': 'y', 'a': 1, 'z': 1, 's': o, 'x': o, 'q': o});
    }
    for (final k in [null, 1, 'zz', [], {}]) {
      m.receive({'k': k});
    }
    expect(m.strokes, hasLength(1));
    // يحاول يتراجع عن خطّي برقمه
    m.receive({'k': 'd', 'o': [{'u': 1}]});
    expect(m.strokes.single.mine, isTrue);
    // إغراق
    final long = [for (var i = 0; i < 1500; i++) ...[i.isEven ? 100 : -100, 0]]..[0] = 200;
    for (var i = 1; i < 3000; i++) {
      m.receive({'k': 'd', 'o': [s(i, long, t: i + 5)]});
    }
    expect(m.strokes.length, lessThanOrEqualTo(BoardModel.maxStrokes + 1));
    expect(m.strokes.fold(0, (a, s) => a + s.length), lessThanOrEqualTo(BoardModel.maxPoints + 1));
    // ولسا بقدر أرسم وأمسح
    expect(m.begin(0, 0, 9, 9), isTrue);
    m.clear();
    expect(m.isEmpty, isTrue);
    m.dispose();
  });
}

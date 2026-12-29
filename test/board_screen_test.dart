// المرحلة ٧.٣: شاشة السبورة وشريط الدعوة والدخول من المحادثة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/live/board_painter.dart';
import 'package:rasil/screens/live/board_screen.dart';
import 'package:rasil/screens/live/live_invite_host.dart';
import 'package:rasil/services/board_model.dart';
import 'package:rasil/services/calls.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/live_link.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _peer = '22222222-2222-4222-8222-222222222222';
const _media = MethodChannel('app.rasil/media');

void main() {
  RasilConnection.autoStart = false;
  tearDown(() => LiveLink.debugDeps(null));

  void screen(WidgetTester t, [Size s = const Size(1080, 1920)]) {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  void chat(WidgetTester t) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app.rasil/chat'),
        (c) async => switch (c.method) {
              'messages' => <Object>[],
              'contact' => {'peer': (c.arguments as Map)['peer'], 'phone': '+963944000000', 'name': 'ليلى', 'state': 1},
              'markRead' => 0,
              _ => null,
            });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), null));
  }

  Future<void> frames(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Widget app(Widget w) => MaterialApp(
        theme: RasilTheme.light(),
        navigatorKey: rasilNavigatorKey,
        builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: LiveInviteHost(child: c!)),
        home: w,
      );

  /// شاشتي، والطرف التاني نموذج بلا شاشة.
  Future<(LiveLink, LiveLink, BoardModel)> open(WidgetTester t, {bool Function()? drop}) async {
    final (a, b) = LiveLink.debugPair(LiveKind.board, drop: drop);
    final him = BoardModel(first: b.isCaller, emit: b.send)..online = true;
    b.messages.listen(him.receive);
    addTearDown(him.dispose);
    await t.pumpWidget(app(const Scaffold(body: Text('المحادثة'))));
    rasilNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => BoardScreen(link: a, title: 'ليلى')));
    await frames(t);
    return (a, b, him);
  }

  testWidgets('الاتنين بيرسموا سوا، وممحاة وتراجع ومسح بتأكيد', (t) async {
    screen(t);
    final (_, _, him) = await open(t);
    final board = find.byKey(const Key('board'));
    await t.tap(find.byKey(const Key('color-2')));
    await t.tap(find.byKey(const Key('width-2')));
    final g = await t.startGesture(t.getCenter(board));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(8, 5));
      await t.pump(const Duration(milliseconds: 16));
    }
    await frames(t, 3);
    // قبل ما شيل إصبعي بيشوفه
    expect(him.strokes.single.length, greaterThan(5));
    expect([him.strokes.single.color, him.strokes.single.width], [2, 2]);
    final p = him.strokes.single.pts;
    expect((p[0] - 2000).abs() < 20 && (p[1] - 2400).abs() < 20, isTrue);
    // وهو بيرسم وأنا عم ارسم
    him.begin(1, 0, 100, 100);
    him.extend(800, 800);
    await frames(t, 3);
    expect(find.text('يرسم الآن…'), findsOneWidget);
    await g.up();
    him.end();
    await frames(t);
    expect(find.text('متصل الآن'), findsOneWidget);
    await t.tap(find.byKey(const Key('eraser')));
    await t.tapAt(t.getCenter(board));
    await frames(t);
    expect(him.strokes.last.color, BoardModel.eraser);
    await t.tap(find.byKey(const Key('undo')));
    await frames(t);
    expect(him.strokes, hasLength(2));
    await t.tap(find.byKey(const Key('clear')));
    await frames(t);
    await t.tap(find.text('إلغاء'));
    await frames(t);
    expect(him.strokes, hasLength(2));
    await t.tap(find.byKey(const Key('clear')));
    await frames(t);
    await t.tap(find.text('مسح').last);
    await frames(t);
    expect(him.isEmpty, isTrue);
    him.begin(0, 0, 5, 5);
    him.end();
    await frames(t);
    him.clear();
    await frames(t);
    expect(find.text('مُسحت السبورة من جهة ليلى'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('الرجوع بيسأل، وبيسكّر عند الطرف التاني، والحفظ بيبعت صورة', (t) async {
    screen(t);
    Uint8List? png;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_media, (c) async {
      if (c.method == 'prepPng') {
        png = (c.arguments as Map)['png'] as Uint8List;
        return {'kind': 'image', 'path': '/x', 'size': 1};
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_media, null));
    final (a, b, him) = await open(t);
    him.begin(1, 1, 500, 500);
    him.extend(3000, 3000);
    him.end();
    await frames(t);
    await t.runAsync(() async {
      await t.tap(find.text('حفظ في المحادثة'));
      for (var i = 0; i < 60 && png == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await frames(t);
    expect(png!.sublist(1, 4), 'PNG'.codeUnits);
    await t.binding.handlePopRoute();
    await frames(t);
    expect(find.text('مغادرة السبورة؟'), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await frames(t);
    expect(a.state.value, LiveState.open);
    await t.binding.handlePopRoute();
    await frames(t);
    await t.tap(find.text('مغادرة'));
    await frames(t);
    expect(find.text('المحادثة'), findsOneWidget);
    expect(a.state.value, LiveState.closed);
    expect(b.closeReason, 'left');
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('انقطع ورجع: بيكمّلوا بنفس الرسمة. وسكّر: الرسمة بتضل للحفظ', (t) async {
    screen(t);
    var drop = false;
    final (a, b, him) = await open(t, drop: () => drop);
    drop = true;
    for (final l in [a, b]) {
      l.debugLine(LineState.down);
    }
    him.online = false;
    await frames(t);
    expect(find.text('انقطع الاتصال، جارٍ إعادته…'), findsOneWidget);
    final board = find.byKey(const Key('board'));
    await t.dragFrom(t.getCenter(board), const Offset(60, 60)); // بيرسم وهو مقطوع
    him.begin(4, 1, 10, 10);
    him.end();
    await frames(t);
    expect(him.strokes, hasLength(1));
    drop = false;
    for (final l in [a, b]) {
      l.debugLine(LineState.up);
    }
    him.online = true;
    await frames(t);
    expect(him.strokes, hasLength(2));
    await b.close();
    await frames(t);
    expect(find.text('انتهت الجلسة.'), findsOneWidget);
    await t.dragFrom(t.getCenter(board), const Offset(60, 60));
    await frames(t);
    expect(him.strokes, hasLength(2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('الصورة المخبّاية: خط جديد ما بيعيد الرسم، وختم أقدم بيعيده مرة', (t) async {
    final m = BoardModel(first: true, emit: (_) => true);
    final r = BoardRaster(m)..resize(const Size(100, 120));
    r.update();
    expect(r.rebuilds, 1);
    for (var i = 0; i < 50; i++) {
      m.begin(0, 0, i, i);
      m.extend(i + 100, i);
      m.end();
      expect(r.update(), isNull);
    }
    expect(r.rebuilds, 1);
    m.receive({'k': 'd', 'o': [{'i': 1, 't': 3, 'c': 0, 'w': 0, 'o': 0, 'p': [5, 5], 'f': 1}]});
    final wait = r.update();
    if (wait != null) await t.runAsync(() => Future<void>.delayed(wait));
    expect(r.update(), isNull);
    expect(r.rebuilds, 2);
    r.dispose();
    m.dispose();
  });

  testWidgets('شريط الدعوة: رفض وقبول', (t) async {
    screen(t);
    chat(t);
    await t.pumpWidget(app(const Scaffold(body: Text('المحادثة'))));
    Future<void> inv(int n) => LiveLink.onSignal(
        _peer, {'k': 'live', 'op': 'inv', 'sid': '$n'.padLeft(32, '0'), 'kind': 'board', 'info': <String, dynamic>{}});
    await inv(1);
    await frames(t);
    expect(find.text('دعوة إلى السبورة المشتركة'), findsOneWidget);
    await t.tap(find.text('رفض'));
    await frames(t);
    expect(find.text('دعوة إلى السبورة المشتركة'), findsNothing);
    await inv(2);
    await frames(t);
    await t.tap(find.text('قبول'));
    await frames(t);
    expect(find.byType(BoardScreen), findsOneWidget);
    expect(LiveLink.current.value?.isCaller, isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
    expect(LiveLink.current.value, isNull);
  });

  testWidgets('من المحادثة: «سبورة مشتركة» لشخص بس', (t) async {
    screen(t);
    chat(t);
    await t.pumpWidget(app(const ChatScreen(peer: 'g$_peer', title: 'مجموعة')));
    await frames(t);
    await t.tap(find.byIcon(Icons.attach_file_rounded));
    await frames(t);
    expect(find.text('سبورة مشتركة'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(const ChatScreen(peer: _peer, title: 'ليلى')));
    await frames(t);
    await t.tap(find.byIcon(Icons.attach_file_rounded));
    await frames(t);
    await t.ensureVisible(find.text('سبورة مشتركة'));
    await t.tap(find.text('سبورة مشتركة'));
    await frames(t);
    expect(find.byType(BoardScreen), findsOneWidget);
    expect(find.text('سبورة مع ليلى'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
  });
}

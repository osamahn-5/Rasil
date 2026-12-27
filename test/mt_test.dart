// المرحلة ٧.٢ب: متخفّي. القوانين الملزمة بـ MtRulesTest.kt، وهون العرض واللمس والإرسال.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/games/mt_card.dart';
import 'package:rasil/screens/games/mt_common.dart';
import 'package:rasil/screens/games/mt_reveal.dart';
import 'package:rasil/screens/games/mt_screen.dart';
import 'package:rasil/screens/games/mt_setup.dart';
import 'package:rasil/services/chat_store.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/groups.dart';
import 'package:rasil/services/messenger.dart';
import 'package:rasil/services/mt_game.dart';
import 'package:rasil/theme/rasil_theme.dart';

const _g = 'g0123456789abcdef0123456789abcdef';
const _word = 'كنافة';
const _names = ['أحمد', 'خالد', 'سمير', 'فتحي', 'ليلى', 'رنا'];
final _op = [_word, for (var i = 1; i < 10; i++) 'كلمة$i'];

Map<String, Object?> _view(String ph, {int n = 5, int me = 1, String? role = 'c', Map<String, Object?> more = const {}}) => {
      'g': 'mt', 'ph': ph, 'host': 'p0', 'me': me, 'cats': ['food'], 'cat': 'food', 'laps': 2, 'hint': true, 'k': 1, 'max': n ~/ 3, //
      'pl': [for (var i = 0; i < n; i++) {'id': 'p$i', 'name': _names[i], 'pts': i, 'left': false, 'me': i == me}],
      'role': me < 0 || ph == 'lobby' ? null : role, 'word': me >= 0 && role == 'c' && ph != 'lobby' ? _word : null, //
      'tip': role == 'i' ? 'حلويات' : null,
      'turns': [for (var i = 0; i < n * 2; i++) {'f': i % n, 't': (i + 1) % n, 'q': null, 'a': null, 's': 0}],
      'turn': ph == 'ask' ? 0 : -1, 'voted': <int>[], 'myVote': <int>[], 'votes': <Object>[], 'imps': <int>[], 'accused': <int>[], //
      'caught': <int>[], 'op': <String>[], 'guessed': <int>[], 'myGuess': -1, 'guess': <Object>[], 'gain': <int>[], 'win': null,
      'last': DateTime.now().millisecondsSinceEpoch, 'idle': 180000, ...more,
    };

const _open = {
  'imps': [2], 'accused': [2], 'caught': [2], 'voted': [0, 1, 2, 3, 4], //
  'votes': [[0, [2]], [1, [2]], [2, [3]], [3, [2]], [4, [3]]],
};

void main() {
  RasilConnection.autoStart = false;
  const ch = MethodChannel('app.rasil/chat');
  TestWidgetsFlutterBinding.ensureInitialized();
  // بيتأسّسوا برّا الوقت الوهمي (الدور تبعهن بيعيش بين الفحوصات)
  final services = (Messenger.instance, GroupService.instance);

  late Map<String, Object?> view;
  late List<Map<Object?, Object?>> acts;
  late bool answer;
  Object? Function()? mtNew;
  var games = 0;
  var id = 'm0';

  // الخط الحقيقي: قياسات متل الموبايل
  setUpAll(() async {
    final taj = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      taj.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync())));
    }
    await taj.load();
  });

  setUp(() {
    acts = [];
    answer = true;
    mtNew = null;
    id = 'm${games++}'; // «شفت دوري» بتنحفظ لكل جولة
  });

  Map<String, Object?> msg(String id, Map<String, Object?> v, {double pos = 1, bool deleted = false}) => {
        'id': id, 'peer': _g, 'dir': 0, 'body': '🎭 لعبة متخفّي', 'ts': 1, 'status': 1, 'pos': pos, 'sender': 'p0', //
        'sender_name': 'أحمد', 'deleted': deleted, 'mt': jsonEncode(v),
      };

  void mock(WidgetTester t, {List<Map<String, Object?>> Function()? list, int members = 5}) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      final a = c.arguments as Map<Object?, Object?>?;
      switch (c.method) {
        case 'messages':
          final all = list?.call() ?? [msg(id, view)];
          final ids = a?['ids'] as List?;
          return [for (final m in all) if (ids == null || ids.contains(m['id'])) m];
        case 'mtAct':
          acts.add(a!);
          return answer;
        case 'mtNew':
          acts.add({...a!, 'act': 'new'});
          return mtNew == null ? 'new1' : mtNew!();
        case 'contact':
          return {'peer': _g, 'name': 'السهرة', 'state': 1, 'kind': 1};
        case 'groupInfo':
          return {'gid': _g, 'name': 'السهرة', 'active': true, 'members': [for (var i = 0; i < members; i++) {'peer': 'p$i', 'name': 'x'}]};
        case 'markRead':
          return 0;
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
  }

  Future<void> tick(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpApp(WidgetTester t, Widget home, {Size size = const Size(360, 640), double scale = 1, bool calm = false}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: RasilTheme.light(),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: calm),
        child: Directionality(textDirection: TextDirection.rtl, child: w!),
      ),
      home: home,
    ));
    await tick(t);
  }

  Future<void> show(WidgetTester t, Map<String, Object?> v,
      {Size size = const Size(360, 640), double scale = 1, bool calm = false}) async {
    view = v;
    mock(t);
    await pumpApp(t, MtScreen(peer: _g, id: id), size: size, scale: scale, calm: calm);
  }

  Future<void> change(WidgetTester t, Map<String, Object?> v) async {
    view = v;
    Messenger.instance.revision.value++;
    await tick(t);
  }

  /// بيشوف دوره وبيدخل للجولة.
  Future<void> enter(WidgetTester t) async {
    final h = await t.startGesture(t.getCenter(find.byKey(const Key('mt-secret'))));
    await tick(t, 3);
    await h.up();
    await tick(t, 1);
    await t.tap(find.byKey(const Key('mt-role-go')));
    await tick(t, 2);
  }

  Future<void> tapKey(WidgetTester t, String k) async {
    await t.tap(find.byKey(Key(k)));
    await tick(t, 4);
  }

  group('القراءة', () {
    test('كلام خربان = null وما بيرمي خطأ', () {
      Map<String, Object?> v(Map<String, Object?> more) => _view('ask', more: more);
      for (final bad in <Object?>[
        null, 1, '', 'كلام', '[]', '{}', '{"g":"xo"}', '{"g":"mt"}', '{"g":"mt","ph":"??","pl":[]}', '{"g":"mt","ph":"ask","pl":3}', //
        '${'[' * 20000}', v({'pl': [1, 2]}), v({'me': 99}), v({'pl': List.filled(65, {'id': 'x'})}),
        v({'turns': [{'f': 0, 't': 44}]}), v({'turns': [{'f': -3, 't': 1}]}),
      ]) {
        expect(MtGame.parse(bad), isNull, reason: '$bad'.substring(0, '$bad'.length.clamp(0, 60)));
      }
    });

    test('قيم غريبة بتنشال والباقي بيضل', () {
      final g = MtGame.parse(_view('guess', more: {
        'cats': [1, 'food', null], 'laps': 'x', 'k': 99999, 'max': -4, 'turn': 500, 'voted': [0, 77, 'a', -1, double.nan], //
        'accused': 'لا', 'votes': [[0, [1, 88]], 7, [1], [99, [0]]], 'op': ['أ', 5], 'last': double.infinity, 'idle': -5, 'tip': {},
        'imps': [2, 99], 'myGuess': 'z', 'gain': [9],
      }))!;
      expect(g.cats, ['food']);
      expect([g.laps, g.max, g.turn, g.last, g.myGuess], [2, 1, -1, 0, -1]);
      expect(g.voted, [0]);
      expect(g.votes.single.$2, [1]);
      expect(g.imps, [2]);
      expect(g.options.length, 2);
      expect(g.gains, isEmpty); // قبل النهاية
      final n = MtGame.parse(_view('ask', more: {
        'pl': [{'id': 'p0', 'name': 'أ\u202Eب\nج'}, {'id': 'p1', 'name': '  '}, {'id': 'p2', 'name': '+963944000000'}, {}, {}], //
      }))!;
      expect(n.players[0].name, 'أ ب ج');
      expect(n.players[1].name, 'لاعب 2');
      expect(n.players[2].name, '\u2066+963944000000\u2069');
    });

    test('السر ما بيبيّن بكير حتى لو وصل', () {
      final leak = {..._open, 'op': _op, 'guess': [[2, 0]], 'gain': [1], 'win': 'c', 'word': _word};
      for (final ph in ['lobby', 'ask', 'vote', 'count']) {
        final g = MtGame.parse(_view(ph, role: 'i', more: leak))!;
        expect([g.imps, g.accused, g.caught, g.votes, g.options, g.guesses, g.gains], everyElement(isEmpty), reason: ph);
        expect([g.word, g.civiliansWon], [null, null]);
      }
      expect(MtGame.parse(_view('guess', role: 'i', more: leak))!.word, isNull);
      expect(MtGame.parse(_view('done', role: 'i', more: leak))!.word, _word);
    });

    test('مين دوره، والترتيب، وعدد الأصوات', () {
      MtGame g(String ph, {int me = 1, Map<String, Object?> more = const {}}) => MtGame.parse(_view(ph, me: me, more: more))!;
      expect(g('ask', me: 0).move, MtMove.ask);
      expect(g('ask').move, isNull);
      final asked = {'turns': [{'f': 0, 't': 1, 'q': 'سؤال', 's': 0}]};
      expect(g('ask', more: asked).move, MtMove.answer);
      expect(g('ask', me: 0, more: asked).move, isNull);
      expect(g('ask', me: -1).move, isNull);
      expect(g('vote').move, MtMove.vote);
      expect(g('vote', more: {'voted': [1]}).move, isNull);
      expect(g('guess', me: 2, more: _open).move, MtMove.guess);
      expect(g('guess', more: _open).move, isNull);
      expect(g('guess', me: 2, more: {..._open, 'myGuess': 3}).move, isNull);
      expect(g('done', more: {'gain': [0, 0, 5, 0, 0]}).ranking, [2, 4, 3, 1, 0]);
      final v = MtGame.parse(_view('vote', more: {
        'k': 4, 'pl': [for (var i = 0; i < 5; i++) {'id': 'p$i', 'left': i > 2}], //
      }))!;
      expect(v.voteSize, 2);
      expect(g('vote', me: 0, more: {'voted': [2, 3]}).canCloseVote, isFalse);
      expect(g('vote', me: 0, more: {'voted': [2, 3, 4]}).canCloseVote, isTrue);
      expect(g('vote', more: {'voted': [2, 3, 4]}).canCloseVote, isFalse);
    });

    test('العدد والمعدود', () {
      expect([1, 2, 3, 10, 11, 16].map(mtPlayers), ['لاعب واحد', 'لاعبان', '٣ لاعبين', '١٠ لاعبين', '١١ لاعباً', '١٦ لاعباً']);
      expect([0, 1, 2, 5, 25, 103].map(mtPoints), ['بلا نقاط', 'نقطة واحدة', 'نقطتان', '٥ نقاط', '٢٥ نقطة', '١٠٣ نقاط']);
    });

    test('الرسالة: ما بتتعدّل', () {
      final m = ChatMsg.from({'id': 'a', 'dir': 1, 'ts': DateTime.now().millisecondsSinceEpoch, 'mt': jsonEncode(_view('ask'))});
      expect(m.mt, isNotNull);
      expect(m.editable, isTrue);
      expect(m.textEditable, isFalse);
    });
  });

  group('الدور السري', () {
    for (final (who, role, secret) in [('بريء', 'c', _word), ('متخفّي', 'i', 'أنت المتخفّي')]) {
      testWidgets('$who: مخفي، وبيبيّن بالضغط بس', (t) async {
        await show(t, _view('ask', role: role));
        final card = find.byKey(const Key('mt-secret'));
        expect(find.text(secret), findsNothing);
        final size = t.getSize(card);

        await t.tap(card); // لمسة سريعة ما بتكشف
        await tick(t, 3);
        expect(find.text(secret), findsNothing);
        expect(find.text('اضغط على البطاقة أولاً'), findsOneWidget);

        var h = await t.startGesture(t.getCenter(card));
        await tick(t, 3);
        expect(find.text(secret), findsOneWidget);
        expect(t.getSize(card), size);
        await h.up();
        await t.pump();
        expect(find.text(secret), findsNothing);

        // طلع الإصبع من البطاقة
        h = await t.startGesture(t.getCenter(card));
        await tick(t, 3);
        await h.moveTo(const Offset(20, 620));
        await t.pump();
        expect(find.text(secret), findsNothing);
        await h.up();

        // التطبيق راح للخلفية
        h = await t.startGesture(t.getCenter(card));
        await tick(t, 3);
        expect(find.text(secret), findsOneWidget);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        expect(find.text(secret), findsNothing);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await h.up();

        await tapKey(t, 'mt-role-go');
        expect(card, findsNothing);
        await tapKey(t, 'mt-role');
        expect(card, findsOneWidget);
        expect(find.text(secret), findsNothing);
      });
    }

    testWidgets('نفس الشكل للاثنين وقت الكشف', (t) async {
      final looks = <String>[];
      for (final role in ['c', 'i']) {
        id = 'same-$role';
        await show(t, _view('ask', role: role));
        final h = await t.startGesture(t.getCenter(find.byKey(const Key('mt-secret'))));
        await tick(t, 3);
        looks.add([
          for (final e in find.descendant(of: find.byKey(const Key('mt-secret')), matching: find.byType(Text)).evaluate())
            '${(e.widget as Text).style}',
        ].join('\n'));
        await h.up();
      }
      expect(looks[0], looks[1]);
    });

    testWidgets('قارئ الشاشة: ساكت لحتى ينطلب', (t) async {
      final s = t.ensureSemantics();
      await show(t, _view('ask', role: 'i'));
      expect(find.semantics.byLabel(RegExp('أنت المتخفّي')), findsNothing);
      t.semantics.performAction(find.semantics.byLabel(RegExp('^دورك السري مخفي')), SemanticsAction.tap);
      await t.pump();
      expect(find.semantics.byLabel(RegExp('أنت المتخفّي')), findsOne);
      expect(find.text('أنت المتخفّي'), findsNothing);
      await t.pump(const Duration(seconds: 13));
      expect(find.semantics.byLabel(RegExp('أنت المتخفّي')), findsNothing);
      s.dispose();
    });

    testWidgets('ما وصل الدور: بعد شوي بينطلب', (t) async {
      await show(t, _view('ask', role: null));
      expect(find.text('جارٍ استلام دورك…'), findsOneWidget);
      expect(find.text('اطلبه من جديد'), findsNothing);
      await t.pump(const Duration(seconds: 17));
      await t.tap(find.text('اطلبه من جديد'));
      await tick(t);
      expect(acts.single['act'], 'role');
      expect(find.text('اطلبه من جديد'), findsNothing);
      await change(t, _view('ask'));
      expect(find.byKey(const Key('mt-secret')), findsOneWidget);
    });
  });

  group('المراحل', () {
    testWidgets('اللوبي: انضمام مرة وحدة، والصاحب من ٣ وفوق', (t) async {
      await show(t, _view('lobby', n: 2, me: -1));
      expect(find.text('ينقصنا لاعب واحد لنبدأ.'), findsOneWidget);
      await t.tap(find.byKey(const Key('mt-join')));
      await t.tap(find.byKey(const Key('mt-join')), warnIfMissed: false);
      await tick(t);
      await t.tap(find.byKey(const Key('mt-join')), warnIfMissed: false);
      await tick(t);
      expect(acts.map((a) => a['act']), ['join']);
      await change(t, _view('lobby', n: 3, me: 2));
      expect(find.byKey(const Key('mt-leave')), findsOneWidget);

      await show(t, _view('lobby', n: 2, me: 0));
      await tapKey(t, 'mt-begin');
      expect(acts.length, 1);
      await change(t, _view('lobby', n: 6, me: 0));
      await tapKey(t, 'mt-minus'); // ما في أقل من ١
      await tapKey(t, 'mt-plus');
      await tapKey(t, 'mt-plus'); // ولا أكتر من الحد
      await tapKey(t, 'mt-begin');
      expect([acts.last['act'], acts.last['k'], acts.last['id'], acts.last['peer']], ['begin', 2, id, _g]);
    });

    testWidgets('سؤال، جواب، وصوت', (t) async {
      await show(t, _view('ask', me: 0));
      await enter(t);
      expect(find.text('اسأل خالد'), findsOneWidget);
      await tapKey(t, 'mt-send'); // فاضي
      expect(acts, isEmpty);
      await t.enterText(find.byKey(const Key('mt-text')), '  هل نأكله؟ ');
      await t.pump();
      await t.tap(find.byKey(const Key('mt-send')));
      await t.tap(find.byKey(const Key('mt-send')), warnIfMissed: false);
      await tick(t);
      expect(acts.single, {'peer': _g, 'id': id, 'act': 'ask', 'i': 0, 'text': 'هل نأكله؟'});
      final asked = [{'f': 0, 't': 1, 'q': 'هل نأكله؟', 's': 0}, {'f': 1, 't': 2, 's': 0}];
      await change(t, _view('ask', me: 0, more: {'turns': asked}));
      expect(find.text('انتظر جواب خالد'), findsOneWidget);
      expect(find.byKey(const Key('mt-text')), findsNothing);

      id = 'ask-b';
      await show(t, _view('ask', more: {'turns': asked}));
      await enter(t);
      expect(find.text('أجب أحمد'), findsOneWidget);
      await tapKey(t, 'mt-oral');
      expect([acts.last['act'], acts.last['i']], ['done', 0]);

      id = 'ask-c';
      await show(t, _view('ask', me: 3, more: {'turns': asked}));
      await enter(t);
      expect(find.text('أحمد، اسأل خالد'), findsOneWidget);
      expect(find.byKey(const Key('mt-oral')), findsNothing);
    });

    testWidgets('حركة انرفضت: رسالة، والنص بيضل', (t) async {
      await show(t, _view('ask', me: 0));
      await enter(t);
      answer = false;
      await t.enterText(find.byKey(const Key('mt-text')), 'سؤالي');
      await t.pump();
      await tapKey(t, 'mt-send');
      expect(find.textContaining('تعذّر تنفيذ ذلك'), findsOneWidget);
      expect(find.text('سؤالي'), findsOneWidget);
    });

    testWidgets('الصاحب: تخطّي، إزالة، إنهاء (كلها بتأكيد)', (t) async {
      await show(t, _view('ask', me: 0));
      await enter(t);
      await tapKey(t, 'mt-menu');
      await t.tap(find.text('إزالة لاعب'));
      await tick(t);
      await t.tap(find.descendant(of: find.byType(SimpleDialog), matching: find.text('سمير')));
      await tick(t);
      expect(acts, isEmpty);
      await t.tap(find.text('إزالة'));
      await tick(t);
      expect([acts.single['act'], acts.single['p']], ['kick', 'p2']);
      await change(t, _view('ask', me: 0, more: {'turn': 2}));
      await tapKey(t, 'mt-menu');
      await t.tap(find.text('تخطّي هذا الدور'));
      await tick(t);
      await t.tap(find.text('إلغاء'));
      await tick(t);
      expect(acts.length, 1);
      await show(t, _view('ask', me: 1));
      await tapKey(t, 'mt-menu');
      expect(find.text('إزالة لاعب'), findsNothing);
      expect(find.text('مغادرة الجولة'), findsOneWidget);
    });

    testWidgets('التصويت: العدد بالظبط، ومرة وحدة', (t) async {
      final v = _view('vote', n: 6, more: {'k': 2});
      await show(t, v);
      expect(find.byKey(const Key('mt-pick-1')), findsNothing); // مش حالي
      await tapKey(t, 'mt-pick-3');
      await tapKey(t, 'mt-vote');
      expect(acts, isEmpty);
      expect(find.text('اخترت ١ من ٢'), findsOneWidget);
      await tapKey(t, 'mt-pick-0');
      await tapKey(t, 'mt-pick-4'); // زيادة: ما بتنحسب
      await t.tap(find.byKey(const Key('mt-vote')));
      await t.tap(find.byKey(const Key('mt-vote')), warnIfMissed: false);
      await tick(t);
      expect(acts.single['act'], 'vote');
      expect(acts.single['nums'], [0, 3]);
      await change(t, {...v, 'voted': [1, 2], 'myVote': [0, 3]});
      expect(find.text('وصل صوتك'), findsOneWidget);
      expect(find.text('صوّت'), findsNWidgets(2));
    });

    testWidgets('التخمين: ١٠ كلمات وتأكيد، والباقي بيتفرّج', (t) async {
      await show(t, _view('guess', me: 2, role: 'i', more: {..._open, 'op': _op}));
      expect(find.byKey(const Key('mt-word-9')).hitTestable(), findsOneWidget);
      await tapKey(t, 'mt-word-4');
      expect(acts, isEmpty);
      await t.tap(find.text('نعم، هذه هي'));
      await tick(t);
      expect([acts.single['act'], acts.single['i']], ['guess', 4]);
      await show(t, _view('guess', more: {..._open, 'op': _op}));
      await tapKey(t, 'mt-word-4');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('يحاول سمير'), findsOneWidget);
      expect(acts.length, 1);
      await show(t, _view('guess', me: 0, more: {..._open, 'op': _op}));
      expect(find.byKey(const Key('mt-close-guess')), findsOneWidget);
    });

    testWidgets('السر ما بيبيّن على الشاشة قبل وقته', (t) async {
      final leak = {'imps': [2], 'accused': [2], 'caught': [2], 'op': _op};
      for (final ph in ['vote', 'count']) {
        for (final me in [-1, 1, 2]) {
          await show(t, _view(ph, me: me, role: me == 2 ? 'i' : 'c', more: leak));
          expect(find.textContaining(_word, findRichText: true), findsNothing, reason: '$ph $me');
          expect(find.textContaining('حلويات', findRichText: true), findsNothing);
          expect(find.byType(MtSuspects), findsNothing);
        }
      }
    });

    testWidgets('الكشف: تشويق مرة، وبلا حركة إذا المستخدم مطفّيها', (t) async {
      await show(t, _view('count'));
      await change(t, _view('guess', more: {..._open, 'op': _op}));
      expect(find.byType(MtSuspense), findsOneWidget);
      expect(find.text('متخفّي'), findsOneWidget); // العنوان بس
      expect(find.byKey(const Key('mt-word-0')), findsNothing);
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(find.byType(MtSuspense), findsNothing);
      expect(find.byKey(const Key('mt-word-0')), findsOneWidget);
      await show(t, _view('count'), calm: true);
      await change(t, _view('guess', more: {..._open, 'op': _op}));
      expect(find.byType(MtSuspense), findsNothing);
    });

    testWidgets('النتيجة، وجولة جديدة بنفس الإعداد', (t) async {
      final v = _view('done', more: {..._open, 'op': _op, 'win': 'c', 'gain': [2, 2, 0, 2, 1], 'guess': [[2, 3]]});
      await show(t, v, size: const Size(360, 1200));
      expect(find.text('فاز الأبرياء'), findsOneWidget);
      expect(find.text('سمير: انكشف واختار «كلمة3» خطأً'), findsOneWidget);
      expect(find.byType(MtSuspense), findsNothing); // فتحها بعد ما خلصت
      await tapKey(t, 'mt-again');
      expect(acts.single, {'peer': _g, 'act': 'new', 'cats': ['food'], 'laps': 2, 'hint': true});
      // غيري فتح جولة: مندخل عليها بدل ما نفتح وحدة تانية
      acts.clear();
      final old = id;
      mock(t, list: () => [msg(old, v), msg('next', _view('lobby', n: 3, me: -1), pos: 2)]);
      await pumpApp(t, MtScreen(peer: _g, id: old));
      await tapKey(t, 'mt-next');
      expect(find.byKey(const Key('mt-join')), findsOneWidget);
      expect(acts, isEmpty);
    });

    testWidgets('سكون: «إنهاء الجولة» لأي لاعب، مش للمتفرّج', (t) async {
      final old = {'last': DateTime.now().millisecondsSinceEpoch - 200000};
      await show(t, _view('vote', more: old));
      await tapKey(t, 'mt-idle-end');
      expect(acts, isEmpty);
      await t.tap(find.text('إنهاء'));
      await tick(t);
      expect(acts.single['act'], 'end');
      await show(t, _view('vote', me: -1, more: old));
      expect(find.byKey(const Key('mt-idle-end')), findsNothing);
      await show(t, _view('vote'));
      expect(find.byKey(const Key('mt-idle-end')), findsNothing);
    });

    testWidgets('انتهت أو انحذفت', (t) async {
      await show(t, _view('closed'));
      expect(find.text('انتهت الجولة قبل اكتمالها'), findsOneWidget);
      mock(t, list: () => []);
      Messenger.instance.revision.value++;
      await tick(t);
      expect(find.text('لم تعد هذه الجولة موجودة'), findsOneWidget);
    });

    testWidgets('٣٢٠ عرض وخط ١٫٥ وكيبورد: كلشي ظاهر بلا تجاوز', (t) async {
      final all = {
        for (final me in [-1, 0, 1, 2])
          for (final ph in ['lobby', 'ask', 'vote', 'count', 'guess', 'reveal', 'done', 'closed'])
            '$ph$me': _view(ph, n: 6, me: me, role: me == 2 ? 'i' : 'c', more: {
              ..._open, 'op': _op, 'win': 'i', 'gain': [1, 1, 2, 1, 0, 0], 'last': 5, //
              'pl': [for (var i = 0; i < 6; i++) {'id': 'p$i', 'name': 'عبد الرحمن بن محمد الدمشقي $i', 'pts': 1234}],
            }),
      };
      for (final e in all.entries) {
        id = 'fit-${e.key}';
        await show(t, e.value, size: const Size(320, 568), scale: 1.5);
        expect(t.takeException(), isNull, reason: e.key);
        if (find.byKey(const Key('mt-secret')).evaluate().isNotEmpty) await enter(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 230);
        await tick(t, 2);
        expect(t.takeException(), isNull, reason: '${e.key} مع كيبورد');
        t.view.viewInsets = FakeViewPadding.zero;
      }
    });
  });

  group('المحادثة', () {
    testWidgets('بطاقة: انضمام، وشريط دورك', (t) async {
      var v = _view('lobby', n: 3, me: -1);
      mock(t, list: () => [msg('c1', v)]);
      await pumpApp(t, const ChatScreen(peer: _g, title: 'السهرة'));
      expect(find.text('بانتظار أحمد ليبدأ'), findsOneWidget);
      expect(find.byType(MtTurnBar), findsNothing);
      await tapKey(t, 'mt-card');
      expect(acts.single['act'], 'join');
      expect(find.byType(MtScreen), findsOneWidget);
      v = _view('vote');
      await pumpApp(t, const ChatScreen(peer: _g, title: 'السهرة'));
      await t.tap(find.byType(MtTurnBar));
      await tick(t);
      expect(find.byType(MtScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('إعداد من قائمة الإرفاق، والأخطاء', (t) async {
      mock(t, list: () => []);
      await pumpApp(t, const ChatScreen(peer: _g, title: 'السهرة'));
      Future<void> open() async {
        await t.tap(find.byTooltip('إرفاق'));
        await tick(t);
        expect(find.text('لعبة إكس أو'), findsNothing);
        await t.tap(find.text('لعبة متخفّي'));
        await tick(t);
      }

      await open();
      for (final (k, _, _) in mtCats) {
        await tapKey(t, 'mt-cat-$k');
      }
      await tapKey(t, 'mt-open'); // ولا فئة
      expect(acts, isEmpty);
      await tapKey(t, 'mt-cat-food');
      await tapKey(t, 'mt-cat-job');
      await tapKey(t, 'mt-lap-3');
      mtNew = () => throw PlatformException(code: 'chat', message: 'IllegalStateException', details: 'big_group');
      await tapKey(t, 'mt-open');
      expect(find.text(mtBigGroup), findsOneWidget);
      mtNew = null;
      await tapKey(t, 'mt-open');
      expect(acts.last, {'peer': _g, 'act': 'new', 'cats': ['job', 'food'], 'laps': 3, 'hint': true});
      expect(find.byType(MtScreen), findsOneWidget);
    });

    testWidgets('مجموعة أكبر من ٥٠: ما منفتح الإعداد أصلاً', (t) async {
      mock(t, list: () => [], members: 51);
      await pumpApp(t, const ChatScreen(peer: _g, title: 'السهرة'));
      await t.tap(find.byTooltip('إرفاق'));
      await tick(t);
      await t.tap(find.text('لعبة متخفّي'));
      await tick(t);
      expect(find.text(mtBigGroup), findsOneWidget);
      expect(find.byType(MtSetupSheet), findsNothing);
    });
  });

  test('بعد استلام حركة: يلي جهّزته الخزنة بينبعت، والفاضي ولا طلب', () async {
    // وقت حقيقي: الدور تبع الخدمات بيعيش برّا الوقت الوهمي
    final wire = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<void> later() => Future<void>.delayed(const Duration(milliseconds: 60));
    final sent = <Map<String, dynamic>>[];
    final c = RasilConnection.instance;
    c.debugSink = (m) {
      sent.add(m);
      if (m['t'] == 'gsend') scheduleMicrotask(() => c.debugInject({'t': 'sent', 'id': m['id'], 'seq': 9}));
      return true;
    };
    c.debugSetState(started: false, wanted: false, conn: ConnState.online);
    addTearDown(() {
      c.debugSink = null;
      c.debugSetState(started: false, wanted: false, conn: ConnState.idle);
    });
    final outbox = <Map<String, Object?>>[];
    var auto = false;
    wire.setMockMethodCallHandler(ch, (call) async {
      switch (call.method) {
        case 'groupReceive' || 'receive':
          if (auto) outbox.add({'id': 'o1', 'peer': _g, 'body': 'x', 'group': true});
          return {'kind': 'turn', 'peer': _g, 'ids': ['m'], 'text': null};
        case 'nextOutgoing':
          return outbox.firstOrNull;
        case 'markSent':
          outbox.clear();
        case 'nextExpiry':
          return 0;
      }
      return null;
    });
    addTearDown(() => wire.setMockMethodCallHandler(ch, null));
    services.$1.start();
    services.$2.start();
    int sends() => sent.where((m) => m['t'] == 'gsend').length;
    final seq = Messenger.instance.touchSeq;

    c.debugInject({'t': 'gmsg', 'g': _g, 'seq': 1, 'id': 'e1', 'from': 'x', 'body': 'b'});
    await later();
    expect(sends(), 0);
    expect(Messenger.instance.touchedSince(seq), {'m'});
    auto = true;
    c.debugInject({'t': 'gmsg', 'g': _g, 'seq': 2, 'id': 'e2', 'from': 'x', 'body': 'b'});
    await later();
    expect(sends(), 1);
    c.debugInject({'t': 'msg', 'id': 'e3', 'from': 'x', 'body': 'b'});
    await later();
    expect(sends(), 2);
    // وصلت بالخلفية (إشعار)
    outbox.add({'id': 'o2', 'peer': _g, 'body': 'x', 'group': true});
    Messenger.instance.refresh();
    await later();
    expect(sends(), 3);
  });
}

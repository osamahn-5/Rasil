// صور «متخفّي» للمراجعة: flutter test test_shots/mt_shots_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/games/mt_reveal.dart';
import 'package:rasil/screens/games/mt_screen.dart';
import 'package:rasil/screens/games/mt_setup.dart';
import 'package:rasil/services/connection.dart';
import 'package:rasil/services/messenger.dart';
import 'package:rasil/theme/rasil_theme.dart';
import 'package:rasil/theme/rasil_widgets.dart';

const _g = 'g1111111-1111-4111-8111-111111111111';
const _names = [
  'أحمد', 'خالد', 'سمير', 'ليلى', 'فتحي', 'نور الهدى', 'رنا', 'يوسف', 'عبد الرحمن الشامي', 'مها', 'زياد', 'هالة', //
];
const _words = ['كنافة', 'بقلاوة', 'قطايف', 'هريسة', 'لقيمات', 'أم علي', 'معمول', 'شاورما', 'مقلوبة', 'فتوش'];

Map<String, Object?> _view(String ph, {int n = 5, int me = 1, Map<String, Object?> more = const {}}) => {
      'g': 'mt', 'ph': ph, 'host': 'p0', 'me': me, //
      'cats': ['object', 'country', 'plant', 'job', 'history', 'famous', 'food', 'animal'],
      'cat': ph == 'lobby' ? null : 'food',
      'laps': 2, 'hint': true, 'k': n >= 6 ? 2 : 1, 'max': (n ~/ 3).clamp(1, 4),
      'pl': [
        for (var i = 0; i < n; i++) {'id': 'p$i', 'name': _names[i], 'pts': const [4, 11, 2, 1, 0, 3, 7][i % 7], 'left': false, 'me': i == me},
      ],
      'role': ph == 'lobby' || me < 0 ? null : 'c', 'word': me < 0 ? null : 'كنافة', 'tip': null,
      'turns': [
        for (var i = 0; i < n * 2 && ph != 'lobby'; i++) {'f': i % n, 't': (i + 1 + i ~/ n) % n, 'q': null, 'a': null, 's': 0},
      ],
      'turn': ph == 'ask' ? 0 : -1, 'voted': <int>[], 'myVote': <int>[], 'votes': <Object>[], 'imps': <int>[], //
      'accused': <int>[], 'caught': <int>[], 'op': <String>[], 'guessed': <int>[], 'myGuess': -1, 'guess': <Object>[],
      'gain': <int>[], 'win': null, 'last': DateTime.now().millisecondsSinceEpoch, 'idle': 180000,
      ...more,
    };

List<Map<String, Object?>> _turns(int turn, {String? q}) => [
      for (var i = 0; i < 10; i++)
        {
          'f': i % 5, 't': (i + 1 + i ~/ 5) % 5, 's': i < turn ? (i == 2 ? 2 : 1) : 0, //
          'q': i == 0 ? 'هل نأكله ساخناً أم بارداً؟' : (i == turn ? q : null),
          'a': i == 0 ? 'يؤكل ساخناً عادةً، والجميع يحبه في المناسبات.' : null,
        },
    ];

const _reveal = {
  'voted': [0, 1, 2, 3, 4], 'myVote': [2], 'imps': [2], 'accused': [2], 'caught': [2], 'op': _words, //
  'votes': [
    [0, [2]], [1, [2]], [2, [3]], [3, [2]], [4, [3]], //
  ],
};

void main() {
  RasilConnection.autoStart = false;
  Map<String, Object?> view = {};
  List<Map<String, Object?>>? chat;

  setUpAll(() async {
    final taj = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      taj.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync())));
    }
    await taj.load();
    final f = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  });

  Future<void> wait(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester t, Widget home, {Size size = const Size(360, 640), double scale = 1}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('app.rasil/chat'), (c) async => switch (c.method) {
          'messages' => chat ??
              [
                {'id': 'm1', 'dir': 0, 'body': '', 'ts': 1798370000000, 'status': 1, 'pos': 1.0, 'mt': jsonEncode(view)},
              ],
          'contact' => {'peer': _g, 'name': 'سهرة الخميس', 'unread': 0, 'kind': 1},
          'groupInfo' => {'gid': _g, 'name': 'سهرة الخميس', 'active': true, 'role': 0, 'members': <Object>[]},
          'mtAct' => true,
          'markRead' => 0,
          _ => null,
        });
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: RasilTheme.light(),
      builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
      home: home,
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await wait(t);
  }

  Future<void> snap(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/mt_$name.png'));

  Future<void> hold(WidgetTester t, Future<void> Function() during) async {
    final h = await t.startGesture(t.getCenter(find.byKey(const Key('mt-secret'))));
    await wait(t, 3);
    await during();
    await h.up();
    await t.pump();
  }

  var n = 0;
  Widget screen() => MtScreen(peer: _g, id: 'm1', key: ValueKey(n++));

  /// بعد ما ينشاف الدور مرة، الجولة بتفتح دغري.
  Future<void> pass(WidgetTester t) async {
    if (find.byKey(const Key('mt-secret')).evaluate().isEmpty) return;
    await hold(t, () async {});
    await t.tap(find.byKey(const Key('mt-role-go')));
    await wait(t, 3);
  }

  testWidgets('إعداد', (t) async {
    await show(t, const RasilPage(body: SizedBox()));
    showMtSetup(t.element(find.byType(RasilPage)), _g);
    await wait(t);
    await snap('01_setup');
    await t.tap(find.text('كيف نلعب؟'));
    await t.tap(find.byKey(const Key('mt-cat-plant')));
    await t.tap(find.byKey(const Key('mt-cat-job')));
    await wait(t);
    await snap('02_setup_how');
  });

  testWidgets('محادثة', (t) async {
    Map<String, Object?> msg(int i, Map<String, Object?>? v, {int dir = 0, String body = ''}) => {
          'id': 'm$i', 'dir': dir, 'body': body, 'ts': 1798370000000 + i * 60000, 'status': 1, 'pos': i.toDouble(), //
          'sender': 'p0', 'sender_name': dir == 1 ? null : 'أحمد', if (v != null) 'mt': jsonEncode(v),
        };
    chat = [
      msg(1, _view('done', more: {..._reveal, 'win': 'c', 'gain': [2, 2, 0, 2, 1], 'guess': [[2, 1]]})),
      msg(2, _view('lobby', n: 7, me: -1)),
      msg(3, _view('vote', me: 0, more: {'voted': [2, 3]}), dir: 1),
      msg(4, null, body: 'من يكون يا ترى؟'),
    ];
    await show(t, const ChatScreen(peer: _g, title: 'سهرة الخميس'), size: const Size(393, 851));
    await snap('03_chat');
    await show(t, const ChatScreen(peer: _g, title: 'سهرة الخميس'));
    await t.tap(find.byTooltip('إرفاق'));
    await wait(t);
    await snap('30_attach');
    chat = null;
  });

  testWidgets('المراحل', (t) async {
    view = _view('lobby', n: 5, me: 0);
    await show(t, screen());
    await snap('04_lobby_host');
    view = _view('lobby', n: 7, me: 0);
    await show(t, screen(), size: const Size(320, 568), scale: 1.5);
    await snap('05_lobby_host_big_text');
    view = _view('lobby', n: 1, me: -1);
    await show(t, screen());
    await snap('06_lobby_join');

    view = _view('ask', more: {'role': null, 'word': null});
    await show(t, screen());
    await snap('07_role_waiting');
    view = _view('ask', more: {'turns': _turns(1), 'turn': 1});
    await show(t, screen());
    await snap('08_role_hidden');
    await hold(t, () => snap('09_role_civilian'));
    view = _view('ask', more: {'role': 'i', 'word': null, 'tip': 'حلويات', 'turns': _turns(1), 'turn': 1});
    Messenger.instance.revision.value++;
    await wait(t);
    await hold(t, () => snap('10_role_imposter'));
    await pass(t);
    await snap('11_ask_mine');
    view = _view('ask', me: 4, more: {'turns': _turns(3, q: 'هل تحضّره جدتك في البيت أم تشتريه جاهزاً؟'), 'turn': 3});
    await show(t, screen());
    await snap('12_ask_answer');
    await show(t, screen(), size: const Size(320, 568), scale: 1.5);
    await snap('13_ask_answer_big_text');
    view = _view('ask', me: 0, more: {'turns': _turns(3), 'turn': 3, 'last': 1000});
    await show(t, screen());
    await snap('14_ask_watch_idle');
    await t.tap(find.byKey(const Key('mt-menu')));
    await wait(t);
    await snap('15_host_menu');

    view = _view('vote');
    await show(t, screen());
    await t.tap(find.byKey(const Key('mt-pick-2')));
    await wait(t, 3);
    await snap('16_vote');
    view = _view('vote', n: 12, me: 0, more: {'k': 3, 'voted': [1, 2, 3, 4, 5, 6]});
    await show(t, screen());
    for (final i in [2, 5]) {
      await t.tap(find.byKey(Key('mt-pick-$i')));
    }
    await wait(t, 3);
    await snap('17_vote_many_host');
    view = _view('vote', me: 0, more: {'voted': [0, 2, 3], 'myVote': [2]});
    await show(t, screen());
    await snap('18_voted');

    view = _view('count');
    await show(t, screen());
    await snap('19_count');
    view = _view('guess', more: _reveal);
    Messenger.instance.revision.value++;
    await wait(t, 9);
    expect(find.byType(MtSuspense), findsOneWidget);
    await snap('20_suspense');
    await wait(t, 14);
    await snap('21_unmasked');
    await wait(t, 20);
    await snap('22_guess_others');
    view = _view('guess', me: 2, more: {..._reveal, 'role': 'i', 'word': null});
    await show(t, screen());
    await snap('23_guess_mine');
    await t.tap(find.byKey(const Key('mt-word-1')));
    await wait(t);
    await snap('24_guess_confirm');

    view = _view('reveal', n: 6, more: {..._reveal, 'imps': [2, 4], 'accused': [2, 3], 'guessed': [2]});
    await show(t, screen());
    await snap('25_reveal');
    view = _view('done', more: {..._reveal, 'win': 'c', 'gain': [2, 2, 0, 2, 1], 'guess': [[2, 1]]});
    await show(t, screen());
    await snap('26_result_civilians');
    view = _view('done', n: 7, more: {
      ..._reveal, 'win': 'i', 'imps': [2, 4], 'gain': [1, 1, 2, 1, 3, 0, 0], 'guess': [[2, 0]], //
      'votes': [[0, [2, 3]], [1, [2, 5]], [2, [3, 1]], [3, [2, 0]], [4, [3, 0]], [5, [1, 3]]],
    });
    await show(t, screen(), size: const Size(393, 1000));
    await snap('27_result_imposters');
    view = _view('done', more: {..._reveal, 'win': 'c', 'gain': [2, 2, 0, 2, 1], 'guess': <Object>[]});
    await show(t, screen(), size: const Size(320, 568), scale: 1.5);
    await snap('28_result_big_text');
    view = _view('closed');
    await show(t, screen());
    await snap('29_closed');
    await t.pumpWidget(const SizedBox());
    await wait(t);
  });
}

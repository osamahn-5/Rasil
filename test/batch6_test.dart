// الدفعة ٦: المجموعات. قنوات Kotlin وهمية هون.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/group/group_info_screen.dart';
import 'package:rasil/screens/group/new_group_screen.dart';
import 'package:rasil/services/chat_store.dart';

const _chat = MethodChannel('app.rasil/chat');
const _g = 'g0123456789abcdef0123456789abcdef';
const _me = '11111111-1111-4111-8111-111111111111';
const _ali = '22222222-2222-4222-8222-222222222222';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _mock(WidgetTester tester, MethodChannel ch, Future<Object?>? Function(MethodCall call) h) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, h);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
}

Map<String, Object?> _info({bool active = true, bool admin = true}) => {
      'gid': _g,
      'name': 'العائلة',
      'active': active,
      'role': admin ? 1 : 0,
      'muted': false,
      'need_info': false,
      'members': [
        {'peer': _me, 'role': 1, 'name': 'أنت', 'me': true, 'contact': false},
        {'peer': _ali, 'role': 0, 'name': 'علي', 'me': false, 'contact': true},
      ],
    };

void main() {
  test('وصف المجموعة والمرسل من الخزنة', () {
    final c = Contact.from({'peer': _g, 'kind': 1, 'name': 'العائلة'});
    expect(c.isGroup, isTrue);
    expect(Contact.from({'peer': _ali}).isGroup, isFalse);
    final m = ChatMsg.from({
      'id': 'x',
      'dir': 0,
      'body': 'مرحبا',
      'ts': 0,
      'status': 1,
      'sender': _ali,
      'sender_name': 'علي',
    });
    expect(m.senderName, 'علي');
    final s = ChatSummary.from({'peer': _g, 'kind': 1, 'last': 'أهلاً', 'dir': 0, 'sender_name': 'علي', 'ts': 1});
    expect(s.preview, 'علي: أهلاً');
    final info = GroupInfo.from(_info());
    expect(info.members.length, 2);
    expect(info.admin, isTrue);
    expect(info.members.first.me, isTrue);
  });

  testWidgets('محادثة مجموعة: اسم المرسل فوق رسالته، وعدد الأعضاء', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'messages' => [
              {'id': 'a', 'peer': _g, 'dir': 0, 'body': 'مرحبا يا جماعة', 'ts': 1, 'status': 1, 'sender': _ali, 'sender_name': 'علي', 'pos': 2.0},
              {'id': 'b', 'peer': _g, 'dir': 2, 'body': 'علي أضاف سارة.', 'ts': 1, 'status': 0, 'pos': 3.0},
            ],
          'contact' => {'peer': _g, 'name': 'العائلة', 'state': 1, 'kind': 1},
          'groupInfo' => _info(),
          'markRead' => 0,
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _g, title: 'العائلة')));
    await tester.pumpAndSettle();
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('مرحبا يا جماعة'), findsOneWidget);
    expect(find.text('علي أضاف سارة.'), findsOneWidget);
    expect(find.text('2 أعضاء'), findsOneWidget);
    expect(find.byTooltip('المزيد'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('لاسلكي المجموعة: من القائمة، وزر كبير بدل الكتابة', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'messages' => <Object?>[],
          'contact' => {'peer': _g, 'name': 'العائلة', 'state': 1, 'kind': 1},
          'groupInfo' => _info(),
          'markRead' => 0,
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _g, title: 'العائلة')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المزيد'));
    await tester.pumpAndSettle();
    expect(find.text('معلومات المجموعة'), findsOneWidget);
    await tester.tap(find.text('وضع اللاسلكي'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('walkie-button')), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('أعضاء المجموعة'), findsOneWidget);
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العودة إلى الكتابة'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('مجموعة طلعت منها: ما في خيار لاسلكي', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'messages' => <Object?>[],
          'contact' => {'peer': _g, 'name': 'العائلة', 'state': 1, 'kind': 1},
          'groupInfo' => _info(active: false),
          'markRead' => 0,
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _g, title: 'العائلة')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المزيد'));
    await tester.pumpAndSettle();
    expect(find.text('معلومات المجموعة'), findsOneWidget);
    expect(find.text('وضع اللاسلكي'), findsNothing);
  });

  testWidgets('طلعت من المجموعة: ما في كتابة', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'messages' => <Object?>[],
          'contact' => {'peer': _g, 'name': 'العائلة', 'state': 1, 'kind': 1},
          'groupInfo' => _info(active: false),
          'markRead' => 0,
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: _g, title: 'العائلة')));
    await tester.pumpAndSettle();
    expect(find.text('لم تعد عضواً في هذه المجموعة.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('معلومات المجموعة: الأعضاء والمشرف وزر الإضافة', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'groupInfo' => _info(),
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: GroupInfoScreen(group: _g, title: 'العائلة')));
    await tester.pumpAndSettle();
    expect(find.text('العائلة'), findsOneWidget);
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('مشرف'), findsOneWidget);
    expect(find.text('إضافة أعضاء'), findsOneWidget);
    expect(find.text('مغادرة المجموعة'), findsOneWidget);
  });

  testWidgets('مجموعة جديدة: بس جهات الاتصال (مش المجموعات ولا الطلبات)', (tester) async {
    _phone(tester);
    _mock(tester, _chat, (c) async => switch (c.method) {
          'chats' => [
              {'peer': _ali, 'name': 'علي', 'state': 1, 'kind': 0},
              {'peer': '33333333-3333-4333-8333-333333333333', 'name': 'غريب', 'state': 0, 'kind': 0},
              {'peer': _g, 'name': 'العائلة', 'state': 1, 'kind': 1},
            ],
          _ => null,
        });
    await tester.pumpWidget(const MaterialApp(home: NewGroupScreen()));
    await tester.pumpAndSettle();
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('غريب'), findsNothing);
    expect(find.text('العائلة'), findsNothing);
    await tester.tap(find.text('علي'));
    await tester.pumpAndSettle();
    expect(find.text('تم اختيار 1'), findsOneWidget);
  });
}

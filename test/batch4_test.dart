// الدفعة ٤: الملفات والمستندات، والرسائل المؤقتة. قنوات Kotlin وهمية هون.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/screens/chat/chat_screen.dart';
import 'package:rasil/screens/chat/media_widgets.dart';
import 'package:rasil/services/chat_store.dart';

const _chat = MethodChannel('app.rasil/chat');
const _media = MethodChannel('app.rasil/media');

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

void main() {
  test('وصف الملف: النوع، الاسم، والامتداد', () {
    final m = ChatMsg.from({
      'id': 'f1',
      'dir': 0,
      'body': '',
      'ts': 0,
      'status': 1,
      'mkind': 'file',
      'mid': 'x',
      'msize': 2048,
      'mstate': 0,
      'mname': 'تقرير الشهر.pdf',
      'mmime': 'application/pdf',
    });
    expect(m.media!.kind, MediaKind.file);
    expect(m.media!.name, 'تقرير الشهر.pdf');
    expect(m.media!.mime, 'application/pdf');
    expect(m.media!.extLabel, 'PDF');
    expect(mediaLabel(MediaKind.file), '📎 ملف');
    expect(const MediaInfo(kind: MediaKind.file, mid: '', size: 1, state: MediaState.ready, name: 'README').extLabel,
        'ملف');
  });

  test('الرسائل المؤقتة: الخيارات ونصّها ومدة جهة الاتصال', () {
    expect(ttlChoices, [0, 86400, 604800, 7776000]);
    expect(ttlLabel(0), 'إيقاف');
    expect(ttlLabel(604800), '٧ أيام');
    expect(Contact.from({'peer': 'p', 'ttl': 86400}).ttl, 86400);
    expect(Contact.from({'peer': 'p'}).ttl, 0);
  });

  testWidgets('فقاعة ملف: الاسم والحجم، والكبسة بتفتحه', (tester) async {
    _phone(tester);
    final calls = <MethodCall>[];
    _mock(tester, _media, (c) async {
      calls.add(c);
      return c.method == 'openFile' ? 'ok' : null;
    });
    final m = ChatMsg.from({
      'id': 'f2',
      'dir': 0,
      'body': '',
      'ts': 0,
      'status': 1,
      'mkind': 'file',
      'mid': 'x',
      'msize': 3 * 1024 * 1024,
      'mstate': 2,
      'mname': 'عقد.docx',
      'mmime': 'application/msword',
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: FileTile(m: m, md: m.media!, progress: null))),
    ));
    expect(find.text('عقد.docx'), findsOneWidget);
    expect(find.textContaining('DOCX · 3.0 ميغا'), findsOneWidget);
    await tester.tap(find.text('عقد.docx'));
    await tester.pumpAndSettle();
    final open = calls.where((c) => c.method == 'openFile').single;
    expect(open.arguments, {'id': 'f2', 'name': 'عقد.docx', 'mime': 'application/msword'});
  });

  testWidgets('المحادثة: اختيار مدة الرسائل المؤقتة بينبعت للخزنة', (tester) async {
    _phone(tester);
    const peer = '55555555-5555-4555-8555-555555555555';
    final calls = <MethodCall>[];
    _mock(tester, _chat, (c) async {
      calls.add(c);
      return switch (c.method) {
        'messages' => <Object?>[],
        'contact' => {'peer': peer, 'phone': '+963944000005', 'name': 'سلمى', 'state': 1, 'ttl': 0},
        'markRead' => 0,
        'setTtl' => true,
        _ => null,
      };
    });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(peer: peer, title: 'سلمى')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('المزيد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرسائل المؤقتة'));
    await tester.pumpAndSettle();
    expect(find.text('٢٤ ساعة'), findsOneWidget);
    await tester.tap(find.text('٧ أيام'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'setTtl').single.arguments, {'peer': peer, 'ttl': 604800});
    await tester.pump(const Duration(seconds: 1));
  });
}

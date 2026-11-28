import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/main.dart';

void main() {
  testWidgets('شاشة البداية بتعرض اسم رَسيل', (tester) async {
    await tester.pumpWidget(const RasilApp());
    expect(find.text('رَسيل'), findsOneWidget);
  });
}

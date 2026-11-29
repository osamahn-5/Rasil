import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/theme/rasil_theme.dart';

void main() {
  test('كل أنماط النص بخط تجوال', () {
    final t = RasilTheme.light().textTheme;
    final styles = {
      'displayLarge': t.displayLarge,
      'displayMedium': t.displayMedium,
      'displaySmall': t.displaySmall,
      'headlineLarge': t.headlineLarge,
      'headlineMedium': t.headlineMedium,
      'headlineSmall': t.headlineSmall,
      'titleLarge': t.titleLarge,
      'titleMedium': t.titleMedium,
      'titleSmall': t.titleSmall,
      'bodyLarge': t.bodyLarge,
      'bodyMedium': t.bodyMedium,
      'bodySmall': t.bodySmall,
      'labelLarge': t.labelLarge,
      'labelMedium': t.labelMedium,
      'labelSmall': t.labelSmall,
    };
    for (final e in styles.entries) {
      expect(e.value?.fontFamily, 'Tajawal', reason: e.key);
    }
  });

  test('خط واحد بس معرّف بالمشروع', () {
    final text = File('pubspec.yaml').readAsStringSync();
    final count = RegExp(r'^\s*-?\s*family:', multiline: true)
        .allMatches(text)
        .length;
    expect(count, 1);
  });
}

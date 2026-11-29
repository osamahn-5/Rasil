import 'package:flutter/material.dart';

import 'rasil_palette.dart';

/// ثيم رَسيل. الخط الوحيد بالتطبيق: تجوال (Tajawal).
/// الأوزان المتوفرة بس: 400 و500 و700 و800. ما تستعمل w600 ولا غيره.
abstract final class RasilTheme {
  static const fontFamily = 'Tajawal';

  static const w400 = FontWeight.w400;
  static const w500 = FontWeight.w500;
  static const w700 = FontWeight.w700;
  static const w800 = FontWeight.w800;

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: RasilPalette.blue,
      brightness: Brightness.light,
    ).copyWith(
      primary: RasilPalette.blueDeep,
      onPrimary: Colors.white,
      secondary: RasilPalette.gold,
      surface: RasilPalette.creamTop,
      onSurface: RasilPalette.navy,
      error: RasilPalette.danger,
    );

    final base = ThemeData(brightness: Brightness.light, useMaterial3: true);
    final text = base.textTheme
        .apply(
          fontFamily: fontFamily,
          bodyColor: RasilPalette.navy,
          displayColor: RasilPalette.navy,
        )
        .copyWith(
          // سلّم الخطوط الموحّد لكل التطبيق:
          headlineLarge: _s(28, w800), // عناوين شاشات الدخول
          headlineMedium: _s(24, w800), // عنوان أي شاشة
          titleLarge: _s(20, w800), // اسم كبير (صفحة جهة الاتصال)
          titleMedium: _s(16, w700), // عنوان عنصر بقائمة أو بطاقة
          titleSmall: _s(15, w700), // تسمية حقل أو عنوان قسم
          bodyLarge: _s(16, w500), // النص العادي والشرح
          bodyMedium: _s(14, w500, RasilPalette.textSecondary), // نص ثانوي
          bodySmall: _s(12, w500, RasilPalette.textSecondary), // الوقت والتفاصيل
          labelLarge: _s(17, w800), // نص الأزرار
          labelMedium: _s(14, w700), // التبويبات والشارات
          labelSmall: _s(11, w700), // تسميات الشريط السفلي
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: RasilPalette.creamTop,
      textTheme: text,
      primaryTextTheme: text,
      dividerTheme: DividerThemeData(
        color: RasilPalette.gold.withValues(alpha: 0.22),
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        foregroundColor: RasilPalette.navy,
        titleTextStyle: text.titleLarge,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.85),
        contentPadding:
            const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 15),
        hintStyle: _s(16, w500, RasilPalette.textSecondary),
        border: _pill(RasilPalette.cardBorder, 1),
        enabledBorder: _pill(RasilPalette.cardBorder, 1),
        focusedBorder: _pill(RasilPalette.blueLight, 1.5),
        errorBorder: _pill(RasilPalette.dangerBorder, 1.5),
        focusedErrorBorder: _pill(RasilPalette.dangerBorder, 1.5),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: RasilPalette.navy,
        contentTextStyle: _s(15, w500, Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static TextStyle _s(double size, FontWeight weight, [Color? color]) {
    return TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      color: color ?? RasilPalette.navy,
      height: 1.4,
    );
  }

  static OutlineInputBorder _pill(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}

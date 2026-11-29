import 'package:flutter/material.dart';

/// ألوان وأشكال رَسيل للتصميم الفاتح، مأخوذة من تصاميم المستخدم.
/// القاعدة: ما حدا بيكتب لون أو ظل بالشاشات. كلشي بينعمل من هون.
abstract final class RasilPalette {
  // النص
  static const navy = Color(0xFF0B2350); // العناوين والنص الأساسي
  static const textSecondary = Color(0xFF6B6A78); // الوقت والتفاصيل

  // الأزرق (الأساسي)
  static const blue = Color(0xFF2F7BFF); // أزرق رَسيل (هوية)
  static const blueLight = Color(0xFF5A93EE);
  static const blueDeep = Color(0xFF2C5BBB);

  // الذهبي (المساعد)
  static const gold = Color(0xFFC9974A); // خطوط وحدود
  static const goldLight = Color(0xFFF6CE7C);
  static const goldDeep = Color(0xFFDDA040);
  static const goldText = Color(0xFF3A2600); // نص فوق الزر الذهبي

  // الخلفية الكريمية
  static const creamTop = Color(0xFFFFFDF9);
  static const creamMid = Color(0xFFFDF3E6);
  static const creamBottom = Color(0xFFFBE6CF);

  // البطاقات الزجاجية
  static const cardFill = Color(0xC7FFFFFF); // أبيض 78%
  static const cardBorder = Color(0x4DC9974A); // ذهبي 30%
  static const cardShadow = Color(0x1A785A32);

  // الفقاعات
  static const sentTop = Color(0xFF1F5A8C);
  static const sentBottom = Color(0xFF143F6E);
  static const received = Color(0xFFF1E6D6);

  // الحالات
  static const danger = Color(0xFFC0392B);
  static const dangerBorder = Color(0xFFD9534F);
  static const ok = Color(0xFF2FBF71);

  // التدرجات
  static const background = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [creamTop, creamMid, creamBottom],
    stops: [0.0, 0.58, 1.0],
  );

  static const blueGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [blueLight, blueDeep],
  );

  static const goldGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [goldLight, goldDeep],
  );

  static const sentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [sentTop, sentBottom],
  );

  // الظلال: توهج أزرق مع لمسة ذهبية للعناصر النشطة
  static const blueGlow = [
    BoxShadow(color: Color(0x735B8EE8), blurRadius: 28, offset: Offset(0, 10)),
    BoxShadow(color: Color(0x4DF5A93B), blurRadius: 26),
  ];

  static const softShadow = [
    BoxShadow(color: cardShadow, blurRadius: 28, offset: Offset(0, 10)),
  ];
}

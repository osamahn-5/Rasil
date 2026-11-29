import 'package:flutter/material.dart';

import '../theme/rasil_palette.dart';
import '../theme/rasil_widgets.dart';

enum AvatarRing { white, gold, none }

/// الصورة الشخصية الدائرية. بدون صورة = دائرة ذهبية بأيقونة.
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    this.asset,
    required this.size,
    this.ring = AvatarRing.white,
    this.online = false,
    this.icon = Icons.work_rounded,
  });

  final String? asset;
  final double size;
  final AvatarRing ring;
  final bool online;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final double ringWidth = switch (ring) {
      AvatarRing.white => 3,
      AvatarRing.gold => 2.5,
      AvatarRing.none => 0,
    };
    final Color ringColor =
        ring == AvatarRing.gold ? RasilPalette.gold : Colors.white;
    final inner = size - ringWidth * 2;

    final Widget face = asset != null
        ? Image.asset(asset!, width: inner, height: inner, fit: BoxFit.cover)
        : Container(
            width: inner,
            height: inner,
            decoration: const BoxDecoration(
              gradient: RasilPalette.goldGradient,
            ),
            child: Icon(icon, color: const Color(0xFF5A3A00), size: size * 0.46),
          );

    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: ring == AvatarRing.none
            ? null
            : Border.all(color: ringColor, width: ringWidth),
        boxShadow: const [
          BoxShadow(
            color: Color(0x385A4628),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipOval(child: face),
    );

    if (!online) return avatar;
    final dot = size * 0.26;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            bottom: size * 0.02,
            right: size * 0.02,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: RasilPalette.ok,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// شعار رَسيل: الطير + الاسم.
class WordmarkLogo extends StatelessWidget {
  const WordmarkLogo({super.key, this.markSize = 62, this.wordWidth = 112});

  final double markSize;
  final double wordWidth;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/brand/rasil-mark.png',
          width: markSize,
          height: markSize,
          fit: BoxFit.contain,
        ),
        const SizedBox(width: 4),
        Image.asset('assets/images/wordmark.png', width: wordWidth),
      ],
    );
  }
}

/// زر الرجوع الزجاجي (السهم باتجاه اليمين لأن التطبيق من اليمين لليسار).
class BackCircle extends StatelessWidget {
  const BackCircle({super.key, this.glassOnDark = false});

  final bool glassOnDark;

  @override
  Widget build(BuildContext context) {
    return RoundIconButton(
      icon: Icons.chevron_right_rounded,
      glassOnDark: glassOnDark,
      tooltip: 'رجوع',
      onTap: () => Navigator.of(context).maybePop(),
    );
  }
}

/// عنوان قسم باللون الذهبي (مثل: جهات الاتصال على رَسيل).
class GoldSectionTitle extends StatelessWidget {
  const GoldSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: const Color(0xFFB8741A),
          ),
    );
  }
}

/// مفتاح التشغيل بشكل رَسيل.
class RasilSwitch extends StatelessWidget {
  const RasilSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? RasilPalette.blueDeep
            : const Color(0xFFD8D2C8),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    );
  }
}

/// شريط التنقل العائم السفلي: إرسال جديد / الدردشات / المكالمات (من اليمين لليسار).
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({super.key, required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const _items = [
    ('إرسال جديد', 'assets/images/nav_new.png'),
    ('الدردشات', 'assets/images/nav_chats.png'),
    ('المكالمات', 'assets/images/nav_calls.png'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Container(
        height: 78,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(39),
          border: Border.all(color: RasilPalette.cardBorder),
          boxShadow: RasilPalette.softShadow,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      color: i == index
                          ? RasilPalette.gold.withValues(alpha: 0.16)
                          : Colors.transparent,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(_items[i].$2, height: 30),
                        const SizedBox(height: 2),
                        Text(
                          _items[i].$1,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: RasilPalette.navy,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

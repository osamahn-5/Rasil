import 'package:flutter/material.dart';

import '../theme/rasil_palette.dart';

/// الصورة الشخصية: حلقة ذهبية رفيعة + فراغ أبيض، مثل التصاميم.
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    this.asset,
    required this.size,
    this.online = false,
    this.icon,
    this.letter,
  });

  final String? asset;
  final double size;
  final bool online;
  final IconData? icon;
  final String? letter;

  @override
  Widget build(BuildContext context) {
    final ring = size >= 90 ? 3.0 : 2.0;
    final gap = size >= 90 ? 3.0 : 2.0;
    Widget face;
    if (asset != null) {
      face = Image.asset(asset!, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else if (letter != null) {
      face = DecoratedBox(
        decoration: const BoxDecoration(gradient: RasilPalette.blueGradient),
        child: Center(
          child: Text(
            letter!,
            style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.42,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
        ),
      );
    } else {
      face = DecoratedBox(
        decoration: const BoxDecoration(gradient: RasilPalette.goldGradient),
        child: Icon(icon ?? Icons.work_rounded,
            color: const Color(0xFF6A4300), size: size * 0.44),
      );
    }
    final circle = Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF3D08A), Color(0xFFB98538), Color(0xFFF0C978)],
        ),
        boxShadow: [
          BoxShadow(color: Color(0x2E5A4628), blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      child: Container(
        padding: EdgeInsets.all(gap),
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
        child: ClipOval(child: SizedBox.expand(child: face)),
      ),
    );
    if (!online) return circle;
    final dot = size * 0.24;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          PositionedDirectional(
            bottom: 0,
            end: 0,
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

/// كلمة «رَسيل» بخط تجوال (واضحة بأي حجم).
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF1C3F86), Color(0xFF0B2350)],
      ).createShader(r),
      child: Text(
        'رَسيل',
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1.15,
        ),
      ),
    );
  }
}

/// الطير + الكلمة جنب بعض (رأس الدردشات).
class LogoRow extends StatelessWidget {
  const LogoRow({super.key, this.mark = 42, this.text = 28});

  final double mark;
  final double text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/brand/rasil-mark.png',
            width: mark, height: mark, filterQuality: FilterQuality.medium),
        const SizedBox(width: 6),
        Wordmark(size: text),
      ],
    );
  }
}

/// عنوان قسم ذهبي.
class GoldSectionTitle extends StatelessWidget {
  const GoldSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .titleSmall
            ?.copyWith(color: const Color(0xFFAE7426)),
      ),
    );
  }
}

/// شارة رقم صغيرة.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.gold = false});

  final int count;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: gold
            ? const LinearGradient(colors: [Color(0xFFE0A85A), Color(0xFFC9853A)])
            : RasilPalette.blueGradient,
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }
}

/// صف داخل بطاقة: أيقونة + عنوان + نهاية (سهم/مفتاح/نص).
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.danger = false,
    this.chevron = false,
    this.subtitle,
  });

  final IconData icon;
  final String title;

  /// سطر شرح صغير تحت العنوان (اختياري).
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool danger;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFA9443D) : RasilPalette.navy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: RasilPalette.cardFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: RasilPalette.cardBorder),
          boxShadow: RasilPalette.softShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            onLongPress: onLongPress,
            child: ConstrainedBox(
              // بدون شرح: نفس الارتفاع الثابت؛ مع شرح: بيكبر حسب النص
              constraints: subtitle == null
                  ? const BoxConstraints.tightFor(height: 58)
                  : const BoxConstraints(minHeight: 58),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: subtitle == null ? 0 : 10),
                child: Row(
                  children: [
                    Icon(icon, color: color, size: 22),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(color: color),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null) trailing!,
                    if (chevron)
                      const Icon(Icons.chevron_right_rounded,
                          color: RasilPalette.navy, size: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// الشريط السفلي الثابت: إرسال جديد / الدردشات / المكالمات (من اليمين لليسار).
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({super.key, required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const _items = [
    ('إرسال جديد', Icons.rate_review_outlined),
    ('الدردشات', Icons.forum_outlined),
    ('المكالمات', Icons.phone_in_talk_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelSmall;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(24, 0, 24, 10),
      child: Container(
        height: 62,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(31),
          border: Border.all(color: RasilPalette.cardBorder),
          boxShadow: const [
            BoxShadow(color: Color(0x26785A32), blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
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
                      borderRadius: BorderRadius.circular(26),
                      color: i == index
                          ? const Color(0xFFF6E6CC)
                          : Colors.transparent,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _items[i].$2,
                          size: 22,
                          color: i == index
                              ? RasilPalette.blueDeep
                              : RasilPalette.navy,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _items[i].$1,
                          style: label?.copyWith(
                            color: i == index
                                ? RasilPalette.blueDeep
                                : RasilPalette.navy,
                            height: 1.2,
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

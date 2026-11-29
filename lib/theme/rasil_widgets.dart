import 'package:flutter/material.dart';

import 'rasil_palette.dart';

/// الخلفية الكريمية المتدرجة اللي بكل شاشات التطبيق الفاتحة.
class RasilBackground extends StatelessWidget {
  const RasilBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: RasilPalette.background),
      child: SizedBox.expand(child: child),
    );
  }
}

/// البطاقة الزجاجية: أبيض شبه شفاف، حد ذهبي رفيع، ظل ناعم.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsetsDirectional.symmetric(
      horizontal: 16,
      vertical: 12,
    ),
    this.radius = 24,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: RasilPalette.cardFill,
        borderRadius: shape,
        border: Border.all(color: RasilPalette.cardBorder),
        boxShadow: RasilPalette.softShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

enum RasilButtonKind { blue, gold, ghost }

/// زر رَسيل: حبة بتدرج أزرق مضيء، أو ذهبي، أو شفاف بحد ذهبي.
class RasilButton extends StatelessWidget {
  const RasilButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = RasilButtonKind.blue,
    this.height = 58,
  });

  final String label;
  final VoidCallback? onPressed;
  final RasilButtonKind kind;
  final double height;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(height / 2);
    final (Gradient? gradient, Color fg, List<BoxShadow>? shadow, Border? border) =
        switch (kind) {
      RasilButtonKind.blue => (
          RasilPalette.blueGradient,
          Colors.white,
          RasilPalette.blueGlow,
          null,
        ),
      RasilButtonKind.gold => (
          RasilPalette.goldGradient,
          RasilPalette.goldText,
          const [
            BoxShadow(
              color: Color(0x66DDA040),
              blurRadius: 22,
              offset: Offset(0, 8),
            ),
          ],
          null,
        ),
      RasilButtonKind.ghost => (
          null,
          RasilPalette.navy,
          null,
          Border.all(color: RasilPalette.gold.withValues(alpha: 0.5), width: 1.5),
        ),
    };

    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          color: gradient == null ? Colors.white.withValues(alpha: 0.85) : null,
          borderRadius: shape,
          border: border,
          boxShadow: shadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: shape,
            onTap: onPressed,
            child: SizedBox(
              height: height,
              child: Center(
                child: Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: fg),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

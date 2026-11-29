import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rasil_palette.dart';

/// رسالة قصيرة تحت الشاشة.
void showRasilSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(content: Text(message, textAlign: TextAlign.center)),
  );
}

/// الخلفية الكريمية المتدرجة مع الزخرفة، لكل شاشات التطبيق الفاتحة.
class RasilBackground extends StatelessWidget {
  const RasilBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: RasilPalette.background),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -10,
            right: -20,
            width: 210,
            child: Opacity(
              opacity: 0.55,
              child: Image.asset('assets/images/pattern.png'),
            ),
          ),
          Positioned(
            bottom: -30,
            left: -50,
            width: 210,
            child: Opacity(
              opacity: 0.4,
              child: Transform.scale(
                scaleX: -1,
                scaleY: -1,
                child: Image.asset('assets/images/pattern.png'),
              ),
            ),
          ),
          const Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _SwooshPainter())),
          ),
          child,
        ],
      ),
    );
  }
}

class _SwooshPainter extends CustomPainter {
  const _SwooshPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0x66C9974A);
    for (var i = 0; i < 2; i++) {
      final dy = i * 10.0;
      final path = Path()
        ..moveTo(0, size.height * 0.13 + dy)
        ..cubicTo(
          size.width * 0.25,
          size.height * 0.14 + dy,
          size.width * 0.45,
          size.height * 0.06 + dy,
          size.width * 0.62,
          0,
        );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// خلفية الدخول الليلية: توهج كريمي بالنص، كحلي حواليه، وشبكة نقاط مضيئة.
class RasilNetworkBackground extends StatelessWidget {
  const RasilNetworkBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.28),
          radius: 1.05,
          colors: [
            Color(0xFFEBD5B0),
            Color(0xFFD3B98F),
            Color(0xFF6F80A4),
            Color(0xFF1D3C7C),
          ],
          stops: [0.0, 0.4, 0.72, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(
            child: CustomPaint(painter: _NetworkPainter()),
          ),
          child,
        ],
      ),
    );
  }
}

class _NetworkPainter extends CustomPainter {
  const _NetworkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(11);
    final points = List<Offset>.generate(
      70,
      (_) => Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
    );
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final order = List<int>.generate(points.length, (j) => j)
        ..sort(
          (x, y) => (points[x] - a)
              .distanceSquared
              .compareTo((points[y] - a).distanceSquared),
        );
      final gold = (a.dx / size.width + (1 - a.dy / size.height)) > 1.0;
      final color =
          gold ? const Color(0x8CF5C26B) : const Color(0x8C6FD3FF);
      final line = Paint()
        ..color = color
        ..strokeWidth = 1;
      for (var k = 1; k <= 3; k++) {
        canvas.drawLine(a, points[order[k]], line);
      }
      canvas.drawCircle(a, 7, Paint()..color = color.withValues(alpha: 0.18));
      canvas.drawCircle(a, 2.6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// البطاقة الزجاجية: أبيض شبه شفاف، حد ذهبي رفيع، ظل ناعم.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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

enum RasilButtonKind { blue, gold, ghost, night, nightGold }

class _ButtonLook {
  const _ButtonLook({
    this.gradient,
    required this.foreground,
    this.shadow,
    this.border,
    this.fill,
  });

  final Gradient? gradient;
  final Color foreground;
  final List<BoxShadow>? shadow;
  final BoxBorder? border;
  final Color? fill;
}

/// زر رَسيل: حبة بتدرج أزرق مضيء، أو ذهبي، أو شفاف بحد ذهبي، أو كحلي (للدخول).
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

  _ButtonLook _look() {
    switch (kind) {
      case RasilButtonKind.blue:
        return const _ButtonLook(
          gradient: RasilPalette.blueGradient,
          foreground: Colors.white,
          shadow: RasilPalette.blueGlow,
        );
      case RasilButtonKind.gold:
        return const _ButtonLook(
          gradient: RasilPalette.goldGradient,
          foreground: RasilPalette.goldText,
          shadow: [
            BoxShadow(
              color: Color(0x66DDA040),
              blurRadius: 22,
              offset: Offset(0, 8),
            ),
          ],
        );
      case RasilButtonKind.ghost:
        return _ButtonLook(
          foreground: RasilPalette.navy,
          fill: Colors.white.withValues(alpha: 0.7),
          border: Border.all(
            color: RasilPalette.gold.withValues(alpha: 0.5),
            width: 1.5,
          ),
        );
      case RasilButtonKind.night:
        return _ButtonLook(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2E58AA), Color(0xFF16356F)],
          ),
          foreground: Colors.white,
          shadow: const [
            BoxShadow(color: Color(0x8C5B8EE8), blurRadius: 26),
          ],
          border: Border.all(color: const Color(0xBF8FBEFF), width: 1.5),
        );
      case RasilButtonKind.nightGold:
        return _ButtonLook(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2E58AA), Color(0xFF16356F)],
          ),
          foreground: Colors.white,
          shadow: const [
            BoxShadow(color: Color(0x8C5B8EE8), blurRadius: 26),
          ],
          border: Border.all(color: const Color(0xFFE0B65E), width: 2),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = _look();
    final shape = BorderRadius.circular(height / 2);
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: look.gradient,
          color: look.fill,
          borderRadius: shape,
          border: look.border,
          boxShadow: look.shadow,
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
                      ?.copyWith(color: look.foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// دائرة زجاجية بأيقونة (زر الرجوع وغيره).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 48,
    this.glassOnDark = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final bool glassOnDark;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final fill = glassOnDark
        ? Colors.white.withValues(alpha: 0.38)
        : RasilPalette.cardFill;
    final border = glassOnDark
        ? Colors.white.withValues(alpha: 0.6)
        : RasilPalette.cardBorder;
    return Tooltip(
      message: tooltip ?? '',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: Border.all(color: border),
          boxShadow: glassOnDark ? null : RasilPalette.softShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, color: RasilPalette.navy, size: size * 0.5),
            ),
          ),
        ),
      ),
    );
  }
}

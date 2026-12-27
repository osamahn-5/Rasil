import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'rasil_palette.dart';

/// رسالة قصيرة تحت الشاشة.
void showRasilSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(content: Text(message, textAlign: TextAlign.center)),
  );
}

/// نوعين خلفية بس بكل التطبيق: الكريمية (كل الشاشات) والليلية (شاشات الدخول).
enum Backdrop { cream, night }

/// هيكل كل شاشة: نفس الخلفية بالضبط، والمحتوى فوقها.
class RasilPage extends StatelessWidget {
  const RasilPage({
    super.key,
    required this.body,
    this.backdrop = Backdrop.cream,
    this.bottomBar,
    this.safeBottom = true,
  });

  final Widget body;
  final Backdrop backdrop;
  final Widget? bottomBar;
  final bool safeBottom;

  @override
  Widget build(BuildContext context) {
    final night = backdrop == Backdrop.night;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: night ? Brightness.light : Brightness.dark,
        statusBarBrightness: night ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: night
            ? const Color(0xFF12306A)
            : const Color(0xFFF8E0CD),
        systemNavigationBarIconBrightness:
            night ? Brightness.light : Brightness.dark,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            night ? 'assets/bg/bg_night.jpg' : 'assets/bg/bg_cream.jpg',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
          Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: SafeArea(bottom: safeBottom && bottomBar == null, child: body),
            bottomNavigationBar: bottomBar,
          ),
        ],
      ),
    );
  }
}

/// البطاقة الزجاجية: أبيض شبه شفاف، حد ذهبي رفيع، ظل ناعم.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.radius = 22,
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

enum RasilButtonKind { navy, navyGold, blue, slate, danger, ghost }

/// زر رَسيل الموحّد.
class RasilButton extends StatelessWidget {
  const RasilButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = RasilButtonKind.navy,
    this.height = 56,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final RasilButtonKind kind;
  final double height;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    Gradient? gradient;
    Color? fill;
    Color fg = Colors.white;
    BoxBorder? border;
    List<BoxShadow>? shadow;
    switch (kind) {
      case RasilButtonKind.navy:
      case RasilButtonKind.navyGold:
        gradient = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3463B8), Color(0xFF1A3C7E), Color(0xFF102C63)],
          stops: [0.0, 0.55, 1.0],
        );
        border = Border.all(
          color: kind == RasilButtonKind.navyGold
              ? const Color(0xFFE3BC6A)
              : const Color(0x998FB6F2),
          width: kind == RasilButtonKind.navyGold ? 2 : 1.2,
        );
        shadow = const [
          BoxShadow(color: Color(0x663B6FD0), blurRadius: 24, offset: Offset(0, 8)),
        ];
      case RasilButtonKind.blue:
        gradient = RasilPalette.blueGradient;
        shadow = RasilPalette.blueGlow;
      case RasilButtonKind.slate:
        fill = const Color(0xFF545E78);
      case RasilButtonKind.danger:
        fill = const Color(0xFFA9443D);
      case RasilButtonKind.ghost:
        fill = Colors.white.withValues(alpha: 0.75);
        fg = RasilPalette.navy;
        border = Border.all(color: RasilPalette.cardBorder, width: 1.2);
    }
    final shape = BorderRadius.circular(height / 2);
    final text = Theme.of(context).textTheme.labelLarge?.copyWith(
          color: fg,
          fontSize: height < 50 ? 15 : 17,
        );
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          color: fill,
          borderRadius: shape,
          border: border,
          boxShadow: onPressed == null ? null : shadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: shape,
            onTap: onPressed,
            child: SizedBox(
              height: height,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: fg, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    // خط الموبايل كبير أو الشاشة ضيقة: النص بيصغر بدل ما ينقص
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: text, maxLines: 1)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// دائرة زجاجية بأيقونة.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.onDark = false,
    this.tooltip,
    this.color,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final bool onDark;
  final String? tooltip;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final button = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: onDark
            ? Colors.white.withValues(alpha: 0.32)
            : Colors.white.withValues(alpha: 0.82),
        border: Border.all(
          color: onDark
              ? Colors.white.withValues(alpha: 0.65)
              : RasilPalette.cardBorder,
        ),
        boxShadow: onDark ? null : RasilPalette.softShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: color ?? RasilPalette.navy, size: size * 0.5),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// زر الرجوع: سهم لليمين لأن التطبيق من اليمين لليسار.
class BackCircle extends StatelessWidget {
  const BackCircle({super.key, this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return RoundIconButton(
      // chevron_left بينقلب تلقائياً بالعربي فبيطلع «>».
      icon: Icons.chevron_left_rounded,
      onDark: onDark,
      tooltip: 'رجوع',
      onTap: () => Navigator.of(context).maybePop(),
    );
  }
}

/// رأس موحّد لكل شاشة: زر رجوع (اختياري) + العنوان + عناصر إضافية.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.back = true,
    this.trailing = const [],
  });

  final String title;
  final bool back;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            if (back) ...[const BackCircle(), const SizedBox(width: 12)],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            ...trailing,
          ],
        ),
      ),
    );
  }
}

/// مبدّل بشكل حبة (الكل / غير مقروءة / مجموعات ...).
class RasilSegmented extends StatelessWidget {
  const RasilSegmented({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
    this.expand = true,
    this.height = 40,
  });

  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium;
    Widget item(int i) {
      final on = i == index;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: height - 8,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height),
            gradient: on ? RasilPalette.blueGradient : null,
            boxShadow: on
                ? const [
                    BoxShadow(
                      color: Color(0x4D2C5BBB),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Text(
            options[i],
            style: style?.copyWith(
              color: on ? Colors.white : RasilPalette.navy,
            ),
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(height),
        border: Border.all(color: RasilPalette.cardBorder),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++)
            expand ? Expanded(child: item(i)) : item(i),
        ],
      ),
    );
  }
}

/// حقل إدخال موحّد.
class RasilField extends StatelessWidget {
  const RasilField({
    super.key,
    this.controller,
    this.hint,
    this.keyboardType,
    this.ltr = false,
    this.inputFormatters,
    this.onSubmitted,
    this.onChanged,
    this.prefixIcon,
    this.autofocus = false,
    this.textInputAction,
  });

  final TextEditingController? controller;
  final String? hint;
  final TextInputType? keyboardType;
  final bool ltr;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final IconData? prefixIcon;
  final bool autofocus;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      autofocus: autofocus,
      textInputAction: textInputAction,
      textDirection: ltr ? TextDirection.ltr : null,
      textAlign: ltr ? TextAlign.left : TextAlign.start,
      inputFormatters: inputFormatters,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: InputDecoration(
        hintText: hint,
        hintTextDirection: ltr ? TextDirection.ltr : null,
        prefixIcon: prefixIcon == null
            ? null
            : Icon(prefixIcon, color: RasilPalette.navy, size: 22),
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
    return Transform.scale(
      scale: 0.9,
      child: Switch(
        value: value,
        onChanged: onChanged,
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? RasilPalette.blueDeep
              : const Color(0xFFD9D2C7),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}

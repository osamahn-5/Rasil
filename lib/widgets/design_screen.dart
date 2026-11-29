import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// عنصر موضوع فوق صورة التصميم. الإحداثيات بالبكسل الأصلي للصورة.
class Placed {
  const Placed(this.rect, this.builder);

  final Rect rect;
  final Widget Function(BuildContext context, double scale) builder;
}

/// منطقة قابلة للضغط فوق التصميم.
Placed hot(Rect rect, VoidCallback onTap, {double radius = 24}) {
  return Placed(rect, (context, s) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius * s),
        onTap: onTap,
        child: const SizedBox.expand(),
      ),
    );
  });
}

Rect box(double l, double t, double r, double b) => Rect.fromLTRB(l, t, r, b);

/// شاشة مبنية من صورة التصميم الأصلية بكامل تفاصيلها، مع مناطق تفاعلية فوقها.
class DesignScreen extends StatelessWidget {
  const DesignScreen({
    super.key,
    required this.asset,
    required this.size,
    this.placed = const [],
    this.darkIcons = true,
    this.onSkip,
    this.background = const Color(0xFFFBE6CF),
  });

  final String asset;
  final Size size;
  final List<Placed> placed;
  final bool darkIcons;
  final VoidCallback? onSkip;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: darkIcons ? Brightness.dark : Brightness.light,
        statusBarBrightness: darkIcons ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            darkIcons ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: background,
        body: LayoutBuilder(
          builder: (context, c) {
            final sc = (c.maxWidth / size.width) > (c.maxHeight / size.height)
                ? c.maxWidth / size.width
                : c.maxHeight / size.height;
            final dx = (c.maxWidth - size.width * sc) / 2;
            final dy = (c.maxHeight - size.height * sc) / 2;
            return Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  asset,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                ),
                for (final p in placed)
                  Positioned(
                    left: dx + p.rect.left * sc,
                    top: dy + p.rect.top * sc,
                    width: p.rect.width * sc,
                    height: p.rect.height * sc,
                    child: p.builder(context, sc),
                  ),
                if (onSkip != null)
                  Positioned(
                    left: 14,
                    top: topPad + 8,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.35),
                      shape: const StadiumBorder(
                        side: BorderSide(color: Color(0x88FFFFFF)),
                      ),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: onSkip,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 7,
                          ),
                          child: Text(
                            'تخطي',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

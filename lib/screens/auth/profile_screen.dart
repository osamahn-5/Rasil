import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'auth_layout.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      showRasilSnack(context, 'اكتب اسمك أولاً');
      return;
    }
    AppSession.name = n;
    await AppSession.save();
    if (!mounted) return;
    goHome(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AuthLayout(
      back: false,
      children: [
        const SizedBox(height: 18),
        const AuthTitle(
          'أنشئ ملفك الشخصي',
          'أضف اسمك وصورتك ليتعرّف عليك أصدقاؤك.',
        ),
        const SizedBox(height: 26),
        Center(
          child: GestureDetector(
            onTap: () => showRasilSnack(context, 'اختيار الصورة قريباً'),
            child: SizedBox(
              width: 170,
              height: 170,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const CustomPaint(size: Size(170, 170), painter: _DashedRing()),
                  Container(
                    width: 142,
                    height: 142,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.55),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
                      boxShadow: const [
                        BoxShadow(color: Color(0x40FFFFFF), blurRadius: 24),
                      ],
                    ),
                    child: const Icon(Icons.photo_camera_outlined,
                        size: 46, color: Color(0xFFB07A2C)),
                  ),
                  PositionedDirectional(
                    bottom: 22,
                    end: 14,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RasilPalette.blueGradient,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: RasilPalette.blueGlow,
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        Text('الاسم', style: t.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _done(),
          style: t.bodyLarge?.copyWith(fontSize: 18),
          decoration: authFieldDecoration(context, 'اكتب اسمك'),
        ),
        const SizedBox(height: 8),
        Text('يظهر هذا الاسم لجهات اتصالك.',
            style: t.bodyMedium?.copyWith(color: RasilPalette.navy)),
        const Spacer(),
        const SizedBox(height: 20),
        RasilButton(label: 'ابدأ', onPressed: _done),
        const LockNote('رسائلك مشفّرة ولا يراها أحد غيرك.'),
      ],
    );
  }
}

class _DashedRing extends CustomPainter {
  const _DashedRing();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFC9974A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final r = size.width / 2 - 1;
    final c = size.center(Offset.zero);
    const n = 60;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a, math.pi / n, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

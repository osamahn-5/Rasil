import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import 'splash_screen.dart';
import 'verify_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _phone = TextEditingController();

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _next() {
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) {
      showRasilSnack(context, 'أدخل رقم هاتفك');
      return;
    }
    AppSession.countryCode = '+963';
    AppSession.phone = _phone.text.trim();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VerifyScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DesignScreen(
      asset: 'assets/screens/register.jpg',
      size: const Size(953, 2072),
      darkIcons: false,
      background: const Color(0xFF1D3C7C),
      onSkip: () => goHome(context),
      placed: [
        hot(box(805, 120, 910, 225), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(124, 1010, 305, 1143),
            () => showRasilSnack(context, 'الدول الأخرى قريباً'),
            radius: 60),
        Placed(box(380, 1010, 890, 1143), (context, s) {
          return TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))],
            style: TextStyle(
              fontSize: 46 * s,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF0B2350),
            ),
            decoration: InputDecoration(
              hintText: '9XX XXX XXX',
              hintStyle: TextStyle(
                fontSize: 46 * s,
                color: const Color(0xFF0B2350).withValues(alpha: 0.55),
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 40 * s),
            ),
          );
        }),
        hot(box(110, 1679, 869, 1845), _next, radius: 80),
      ],
    );
  }
}

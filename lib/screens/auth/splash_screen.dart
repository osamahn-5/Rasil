import 'package:flutter/material.dart';

import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'auth_scaffold.dart';
import 'register_screen.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AuthScaffold(
      showBack: false,
      children: [
        const Spacer(flex: 3),
        Center(
          child: Image.asset(
            'assets/brand/rasil-mark.png',
            width: 230,
            height: 230,
          ),
        ),
        const SizedBox(height: 6),
        Center(child: Image.asset('assets/images/wordmark.png', width: 230)),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(width: 34, height: 1.5, color: RasilPalette.gold),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'تواصلٌ أسهل، وأقرب إليك',
                textAlign: TextAlign.center,
                style: text.titleMedium?.copyWith(fontSize: 20),
              ),
            ),
            const SizedBox(width: 10),
            Container(width: 34, height: 1.5, color: RasilPalette.gold),
          ],
        ),
        const Spacer(flex: 4),
        RasilButton(
          label: 'ابدأ تجربة التواصل',
          kind: RasilButtonKind.nightGold,
          height: 64,
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RegisterScreen()),
            );
          },
        ),
        const SizedBox(height: 18),
        const LockNote(
          'رسائل مشفّرة من طرف إلى طرف',
          color: Colors.white,
        ),
        const SizedBox(height: 22),
      ],
    );
  }
}

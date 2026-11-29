import 'package:flutter/material.dart';

import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'auth_layout.dart';
import 'register_screen.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AuthLayout(
      back: false,
      children: [
        const Spacer(flex: 3),
        Center(
          child: Image.asset(
            'assets/brand/rasil-mark.png',
            width: 190,
            height: 190,
            filterQuality: FilterQuality.medium,
          ),
        ),
        const Center(child: Wordmark(size: 64)),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const _Bracket(),
            const SizedBox(width: 10),
            Flexible(
              child: Text('«تواصلٌ أسهل، وأقرب إليك»',
                  textAlign: TextAlign.center,
                  style: t.titleMedium?.copyWith(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            const _Bracket(flip: true),
          ],
        ),
        const Spacer(flex: 4),
        RasilButton(
          label: 'ابدأ تجربة التواصل',
          kind: RasilButtonKind.navyGold,
          height: 60,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RegisterScreen()),
          ),
        ),
        const LockNote('رسائل مشفّرة من طرف إلى طرف'),
      ],
    );
  }
}

class _Bracket extends StatelessWidget {
  const _Bracket({this.flip = false});

  final bool flip;

  @override
  Widget build(BuildContext context) {
    return Transform.flip(
      flipX: flip,
      child: Container(
        width: 10,
        height: 34,
        decoration: const BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: RasilPalette.gold, width: 1.5),
            top: BorderSide(color: RasilPalette.gold, width: 1.5),
            bottom: BorderSide(color: RasilPalette.gold, width: 1.5),
          ),
        ),
      ),
    );
  }
}

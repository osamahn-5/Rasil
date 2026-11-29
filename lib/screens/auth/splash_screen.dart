import 'package:flutter/material.dart';

import '../../widgets/design_screen.dart';
import '../home/home_shell.dart';
import 'register_screen.dart';

void goHome(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const HomeShell()),
    (route) => false,
  );
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DesignScreen(
      asset: 'assets/screens/splash.jpg',
      size: const Size(953, 2072),
      darkIcons: false,
      background: const Color(0xFF1D3C7C),
      onSkip: () => goHome(context),
      placed: [
        hot(box(100, 1665, 870, 1860), () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RegisterScreen()),
          );
        }, radius: 80),
      ],
    );
  }
}

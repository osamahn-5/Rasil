import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';

class WalkieScreen extends StatelessWidget {
  const WalkieScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DesignScreen(
      asset: 'assets/screens/walkie.jpg',
      size: const Size(1038, 2360),
      darkIcons: false,
      background: const Color(0xFF0F2A22),
      placed: [
        hot(box(850, 120, 980, 250), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(300, 900, 730, 1340),
            () => showRasilSnack(context, 'البث الصوتي المباشر قريباً'),
            radius: 215),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';

class RequestsScreen extends StatelessWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void say(String m) => showRasilSnack(context, m);
    return DesignScreen(
      asset: 'assets/screens/requests.jpg',
      size: const Size(944, 2009),
      placed: [
        hot(box(810, 160, 930, 280), () => Navigator.of(context).maybePop(),
            radius: 60),
        for (final y in const [(1019.0, 1124.0), (1560.0, 1667.0)]) ...[
          hot(box(640, y.$1, 890, y.$2), () => say('تم قبول الطلب'), radius: 60),
          hot(box(362, y.$1, 612, y.$2), () => say('تم تجاهل الطلب'), radius: 60),
          hot(box(86, y.$1, 336, y.$2), () => say('تم الحظر'), radius: 60),
        ],
      ],
    );
  }
}

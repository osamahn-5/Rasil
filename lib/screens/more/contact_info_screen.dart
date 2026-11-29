import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';

class ContactInfoScreen extends StatelessWidget {
  const ContactInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void say(String m) => showRasilSnack(context, m);
    return DesignScreen(
      asset: 'assets/screens/contact.jpg',
      size: const Size(944, 2004),
      placed: [
        hot(box(790, 160, 915, 290), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(631, 810, 900, 988), () => say('المكالمات الصوتية قريباً')),
        hot(box(338, 810, 602, 988), () => say('مكالمات الفيديو قريباً')),
        hot(box(40, 810, 310, 988), () => say('البحث في المحادثة قريباً')),
        hot(box(40, 1029, 900, 1171), () => say('كتم الإشعارات قريباً')),
        hot(box(40, 1202, 900, 1345), () => say('الوسائط قريباً')),
        hot(box(40, 1376, 900, 1519), () => say('تم الحظر')),
        hot(box(40, 1552, 900, 1695), () => say('الإبلاغ قريباً')),
      ],
    );
  }
}

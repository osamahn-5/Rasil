import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import '../chat/chat_screen.dart';
import '../more/requests_screen.dart';
import '../more/settings_screen.dart';
import '../more/walkie_screen.dart';
import '../more/contact_info_screen.dart';
import '../auth/splash_screen.dart';

/// 0 = إرسال جديد، 1 = الدردشات، 2 = المكالمات (من اليمين لليسار).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 1;

  void _go(int i) => setState(() => _index = i);

  void _push(Widget w) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

  void _soon(String m) => showRasilSnack(context, m);

  void _menu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFFFFFDF9),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        Widget item(String t, IconData i, Widget page) => ListTile(
              leading: Icon(i, color: const Color(0xFF2C5BBB)),
              title: Text(t),
              onTap: () {
                Navigator.of(ctx).pop();
                _push(page);
              },
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              item('طلبات المراسلة', Icons.mark_chat_unread_rounded,
                  const RequestsScreen()),
              item('الإعدادات', Icons.settings_rounded, const SettingsScreen()),
              item('اللاسلكي', Icons.mic_rounded, const WalkieScreen()),
              item('معلومات جهة اتصال', Icons.person_rounded,
                  const ContactInfoScreen()),
              item('شاشة البداية', Icons.home_rounded, const SplashScreen()),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_index) {
      case 0:
        return DesignScreen(
          key: const ValueKey('newchat'),
          asset: 'assets/screens/newchat.jpg',
          size: const Size(944, 2004),
          placed: [
            hot(box(43, 321, 893, 429), () => _soon('البحث قريباً'), radius: 60),
            hot(box(43, 507, 893, 612), () => _soon('المجموعات قريباً')),
            hot(box(43, 643, 893, 774), () => _soon('دعوة الأصدقاء قريباً')),
            hot(box(43, 798, 893, 917), () => _push(const RequestsScreen())),
            for (final r in const [
              (1071.0, 1190.0),
              (1214.0, 1333.0),
              (1357.0, 1476.0),
              (1500.0, 1619.0),
            ])
              hot(box(43, r.$1, 893, r.$2), () => _push(const ChatScreen())),
            ..._nav(0, 1740, 1960),
          ],
        );
      case 2:
        return DesignScreen(
          key: const ValueKey('calls'),
          asset: 'assets/screens/calls.jpg',
          size: const Size(944, 2004),
          placed: [
            hot(box(488, 321, 698, 424), () => _soon('تصفية الفائتة قريباً'),
                radius: 50),
            hot(box(714, 321, 900, 424), () {}, radius: 50),
            for (final r in const [
              (476.0, 607.0),
              (667.0, 786.0),
              (845.0, 964.0),
              (1024.0, 1155.0),
              (1214.0, 1345.0),
            ])
              hot(box(36, r.$1, 905, r.$2),
                  () => _soon('المكالمات الصوتية قريباً')),
            ..._nav(2, 1740, 1960),
          ],
        );
      default:
        return DesignScreen(
          key: const ValueKey('chats'),
          asset: 'assets/screens/chats.jpg',
          size: const Size(1049, 2318),
          placed: [
            hot(box(50, 170, 160, 290), _menu, radius: 60),
            hot(box(880, 180, 1000, 290), () => _soon('البحث قريباً'),
                radius: 60),
            for (final cx in const [112.0, 281.0, 445.0, 612.0, 779.0, 945.0])
              hot(box(cx - 65, 340, cx + 65, 500), () => _push(const ChatScreen()),
                  radius: 70),
            for (final r in const [
              (726.0, 905.0),
              (929.0, 1095.0),
              (1131.0, 1298.0),
              (1305.0, 1476.0),
              (1500.0, 1667.0),
              (1702.0, 1857.0),
              (1893.0, 2024.0),
            ])
              hot(box(36, r.$1, 1019, r.$2), () => _push(const ChatScreen())),
            ..._nav(1, 2060, 2290, wide: true),
          ],
        );
    }
  }

  List<Placed> _nav(int current, double top, double bottom, {bool wide = false}) {
    final lefts = wide ? [57.0, 374.0, 688.0] : [60.0, 345.0, 625.0];
    final w = wide ? 300.0 : 260.0;
    // الترتيب البصري من اليسار: المكالمات، الدردشات، إرسال جديد.
    const targets = [2, 1, 0];
    return [
      for (var i = 0; i < 3; i++)
        if (targets[i] != current)
          hot(box(lefts[i], top, lefts[i] + w, bottom), () => _go(targets[i]),
              radius: 50),
    ];
  }
}

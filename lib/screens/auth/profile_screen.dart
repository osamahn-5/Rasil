import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import 'splash_screen.dart';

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

  void _done() {
    final n = _name.text.trim();
    if (n.isEmpty) {
      showRasilSnack(context, 'اكتب اسمك أولاً');
      return;
    }
    AppSession.name = n;
    goHome(context);
  }

  @override
  Widget build(BuildContext context) {
    return DesignScreen(
      asset: 'assets/screens/profile.jpg',
      size: const Size(1001, 2181),
      darkIcons: false,
      background: const Color(0xFF1D3C7C),
      onSkip: () => goHome(context),
      placed: [
        hot(box(840, 95, 955, 190), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(274, 583, 726, 1036),
            () => showRasilSnack(context, 'اختيار الصورة قريباً'),
            radius: 220),
        Placed(box(80, 1180, 920, 1305), (context, s) {
          return TextField(
            controller: _name,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            style: TextStyle(
              fontSize: 48 * s,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF0B2350),
            ),
            decoration: InputDecoration(
              hintText: 'اكتب اسمك',
              hintStyle: TextStyle(
                fontSize: 48 * s,
                color: const Color(0xFF6B6A78).withValues(alpha: 0.7),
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
        hot(box(114, 1798, 886, 1957), _done, radius: 80),
      ],
    );
  }
}

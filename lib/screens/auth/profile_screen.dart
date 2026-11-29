import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../home/home_shell.dart';
import 'auth_scaffold.dart';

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
    final name = _name.text.trim();
    if (name.isEmpty) {
      showRasilSnack(context, 'اكتب اسمك أولاً');
      return;
    }
    AppSession.name = name;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const HomeShell()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AuthScaffold(
      children: [
        const SizedBox(height: 30),
        Text(
          'ملفك الشخصي',
          textAlign: TextAlign.center,
          style: text.headlineMedium?.copyWith(fontSize: 30),
        ),
        const SizedBox(height: 10),
        Text(
          'اختر اسماً يراه أصدقاؤك.',
          textAlign: TextAlign.center,
          style: text.bodyLarge,
        ),
        const SizedBox(height: 30),
        Center(
          child: GestureDetector(
            onTap: () => showRasilSnack(context, 'اختيار الصورة قريباً'),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Avatar(
                  size: 124,
                  ring: AvatarRing.gold,
                  icon: Icons.person_rounded,
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RasilPalette.blueGradient,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 30),
        Text('الاسم', style: text.titleSmall),
        const SizedBox(height: 10),
        TextField(
          controller: _name,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _done(),
          style: text.bodyLarge?.copyWith(fontSize: 20),
          decoration: const InputDecoration(hintText: 'اسمك'),
        ),
        const Spacer(),
        RasilButton(
          label: 'ابدأ',
          kind: RasilButtonKind.night,
          height: 62,
          onPressed: _done,
        ),
        const SizedBox(height: 14),
        const LockNote('رسائلك مشفّرة ولا يراها أحد غيرك.'),
        const SizedBox(height: 20),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../theme/rasil_widgets.dart';
import '../home/home_shell.dart';
import 'auth_layout.dart';
import 'splash_screen.dart';

/// الخزنة المشفّرة ما انفتحت (عطل مؤقت). ما منبعت المستخدم عالتسجيل، لأنو
/// التسجيل من جديد بيعمل هوية جديدة وبيضيّع الرسائل: منخليه يعيد المحاولة.
class VaultErrorScreen extends StatefulWidget {
  const VaultErrorScreen({super.key});

  @override
  State<VaultErrorScreen> createState() => _VaultErrorScreenState();
}

class _VaultErrorScreenState extends State<VaultErrorScreen> {
  bool _busy = false;

  Future<void> _retry() async {
    if (_busy) return;
    setState(() => _busy = true);
    await AppSession.load();
    if (!mounted) return;
    if (AppSession.loadFailed) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر فتح البيانات المحفوظة. أعد المحاولة.')),
      );
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => AppSession.isRegistered ? const HomeShell() : const SplashScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      back: false,
      children: [
        const Spacer(flex: 3),
        const AuthTitle(
          'تعذّر فتح البيانات المحفوظة',
          'لم تُحذف بياناتك، لكن تعذّر فتحها الآن. أعد المحاولة.',
        ),
        const Spacer(flex: 4),
        RasilButton(
          label: _busy ? 'جارٍ المحاولة…' : 'إعادة المحاولة',
          kind: RasilButtonKind.navyGold,
          height: 60,
          onPressed: _busy ? null : _retry,
        ),
        const LockNote('بياناتك محفوظة ومشفّرة على هذا الجهاز'),
      ],
    );
  }
}

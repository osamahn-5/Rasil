import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import '../auth/splash_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل تريد تسجيل الخروج من رَسيل؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('خروج'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    void soon(String m) => showRasilSnack(context, m);
    return DesignScreen(
      asset: 'assets/screens/settings.jpg',
      size: const Size(1075, 2261),
      placed: [
        hot(box(905, 175, 1030, 300), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(52, 329, 1021, 595), () => soon('تعديل الملف الشخصي قريباً')),
        hot(box(52, 631, 1021, 781), () => soon('المظهر الداكن قريباً')),
        hot(box(52, 845, 1021, 1005), () => soon('الإشعارات قريباً')),
        hot(box(52, 1043, 1021, 1202), () => soon('الخصوصية والأمان قريباً')),
        hot(box(52, 1238, 1021, 1400), () => soon('المستخدمون المحظورون قريباً')),
        hot(box(52, 1440, 1021, 1600), () => soon('توفير البيانات قريباً')),
        hot(box(52, 1638, 1021, 1798), () => soon('رَسيل — الإصدار التجريبي')),
        hot(box(52, 1829, 1021, 1988), () => _logout(context)),
      ],
    );
  }
}

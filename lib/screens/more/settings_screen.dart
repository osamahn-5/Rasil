import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../auth/splash_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifications = true;
  bool _readReceipts = true;

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل تريد تسجيل الخروج من رَسيل؟'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('خروج')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget row(IconData icon, String label, {Widget? trailing, VoidCallback? onTap}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassCard(
            onTap: onTap,
            child: Row(
              children: [
                Icon(icon, color: RasilPalette.blueDeep),
                const SizedBox(width: 14),
                Expanded(child: Text(label, style: text.titleSmall)),
                if (trailing != null) trailing,
              ],
            ),
          ),
        );
    return Scaffold(
      body: RasilBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const BackCircle(),
                  const SizedBox(width: 14),
                  Text('الإعدادات', style: text.headlineMedium),
                ],
              ),
              const SizedBox(height: 16),
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Avatar(size: 64, ring: AvatarRing.gold, icon: Icons.person_rounded),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppSession.name.isEmpty ? 'مستخدم رَسيل' : AppSession.name,
                            style: text.titleMedium,
                          ),
                          Text(AppSession.fullPhone, textDirection: TextDirection.ltr, style: text.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              row(
                Icons.notifications_rounded,
                'الإشعارات',
                trailing: RasilSwitch(
                  value: _notifications,
                  onChanged: (v) => setState(() => _notifications = v),
                ),
              ),
              row(
                Icons.done_all_rounded,
                'إشعارات القراءة',
                trailing: RasilSwitch(
                  value: _readReceipts,
                  onChanged: (v) => setState(() => _readReceipts = v),
                ),
              ),
              row(
                Icons.dark_mode_rounded,
                'المظهر الداكن',
                trailing: Text('قريباً', style: text.bodySmall),
                onTap: () => showRasilSnack(context, 'المظهر الداكن قريباً'),
              ),
              row(
                Icons.logout_rounded,
                'تسجيل الخروج',
                onTap: _logout,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../services/app_update.dart';
import '../theme/rasil_palette.dart';
import '../theme/rasil_widgets.dart';

/// فوق كل التطبيق: إذا النسخة أقدم من أقل نسخة بيقبلها السيرفر، شاشة كاملة «يجب التحديث».
class UpdateGate extends StatelessWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UpdateInfo?>(
      valueListenable: AppUpdate.instance.info,
      builder: (context, info, _) {
        if (info == null || !info.required) return child;
        return Stack(children: [child, const Positioned.fill(child: _MustUpdate())]);
      },
    );
  }
}

class _MustUpdate extends StatelessWidget {
  const _MustUpdate();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: RasilPalette.creamTop,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.system_update_rounded, size: 72, color: RasilPalette.navy),
              const SizedBox(height: 18),
              Text('يجب تحديث رَسيل', textAlign: TextAlign.center, style: t.titleLarge),
              const SizedBox(height: 10),
              Text(
                'هذا الإصدار قديم ولم يعد مدعوماً. حدّث التطبيق لتتابع المراسلة بأمان.',
                textAlign: TextAlign.center,
                style: t.bodyLarge,
              ),
              const SizedBox(height: 24),
              RasilButton(
                label: 'تحديث الآن',
                icon: Icons.download_rounded,
                onPressed: () async {
                  final ok = await AppUpdate.instance.open();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.maybeOf(context)
                        ?.showSnackBar(const SnackBar(content: Text('تعذّر فتح رابط التحديث.')));
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// شريط صغير بقائمة الدردشات: «يتوفر إصدار أحدث» (بيتسكّر).
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final u = AppUpdate.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([u.info, u.dismissed]),
      builder: (context, _) {
        final info = u.info.value;
        if (info == null || info.required || u.dismissed.value) return const SizedBox.shrink();
        final t = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Material(
            color: RasilPalette.navy.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: u.open,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                child: Row(
                  children: [
                    const Icon(Icons.system_update_rounded, color: RasilPalette.navy, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('يتوفر إصدار أحدث من رَسيل',
                          style: t.bodyMedium?.copyWith(color: RasilPalette.navy)),
                    ),
                    IconButton(
                      tooltip: 'إغلاق',
                      icon: const Icon(Icons.close_rounded, size: 18, color: RasilPalette.navy),
                      onPressed: () => u.dismissed.value = true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

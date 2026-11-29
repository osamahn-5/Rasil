import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class ContactInfoScreen extends StatelessWidget {
  const ContactInfoScreen({super.key, required this.person});

  final Person person;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget action(IconData icon, String label, String msg) => Expanded(
          child: GlassCard(
            onTap: () => showRasilSnack(context, msg),
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: RasilPalette.blueDeep),
                const SizedBox(height: 4),
                Text(label, style: text.labelMedium),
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
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: BackCircle(),
              ),
              const SizedBox(height: 10),
              Center(
                child: Avatar(
                  asset: person.avatar,
                  size: 130,
                  ring: AvatarRing.gold,
                  online: person.online,
                ),
              ),
              const SizedBox(height: 14),
              Text(person.name, textAlign: TextAlign.center, style: text.headlineMedium),
              Text(person.status, textAlign: TextAlign.center, style: text.bodyMedium),
              const SizedBox(height: 20),
              Row(
                children: [
                  action(Icons.chat_bubble_rounded, 'رسالة', 'افتح الدردشة من القائمة'),
                  const SizedBox(width: 10),
                  action(Icons.call_rounded, 'صوتي', 'المكالمات الصوتية قريباً'),
                  const SizedBox(width: 10),
                  action(Icons.videocam_rounded, 'فيديو', 'مكالمات الفيديو قريباً'),
                ],
              ),
              const SizedBox(height: 16),
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.phone_rounded, color: RasilPalette.gold),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('رقم الهاتف', style: text.bodySmall),
                          Text(person.phone, textDirection: TextDirection.ltr, style: text.titleSmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              RasilButton(
                label: 'حظر',
                kind: RasilButtonKind.ghost,
                onPressed: () => showRasilSnack(context, 'تم الحظر'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

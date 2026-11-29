import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import '../more/contact_info_screen.dart';

class NewChatScreen extends StatelessWidget {
  const NewChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
      children: [
        Text('إرسال جديد', style: text.headlineMedium),
        const SizedBox(height: 16),
        GlassCard(
          onTap: () => showRasilSnack(context, 'المجموعات قريباً'),
          child: Row(
            children: [
              const Avatar(size: 52, ring: AvatarRing.none, icon: Icons.group_rounded),
              const SizedBox(width: 14),
              Text('مجموعة جديدة', style: text.titleMedium),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const GoldSectionTitle('جهات الاتصال على رَسيل'),
        const SizedBox(height: 12),
        for (final p in kContacts)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ChatScreen(
                    chat: ChatPreview(
                      name: p.name,
                      message: '',
                      time: '',
                      avatar: p.avatar,
                    ),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Avatar(asset: p.avatar, size: 56, online: p.online),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: text.titleMedium),
                        Text(
                          p.status,
                          style: text.bodySmall?.copyWith(
                            color: RasilPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'معلومات',
                    icon: const Icon(Icons.info_outline_rounded),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ContactInfoScreen(person: p),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

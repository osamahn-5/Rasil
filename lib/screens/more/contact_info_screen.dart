import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class ContactInfoScreen extends StatefulWidget {
  const ContactInfoScreen({super.key, this.person = kOmar});

  final Person person;

  @override
  State<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends State<ContactInfoScreen> {
  bool _muted = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = widget.person;
    void soon(String m) => showRasilSnack(context, m);
    Widget action(IconData icon, String label, String msg) => Expanded(
          child: GlassCard(
            onTap: () => soon(msg),
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: RasilPalette.navy, size: 24),
                const SizedBox(height: 4),
                Text(label, style: t.labelMedium),
              ],
            ),
          ),
        );
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: ''),
          Center(child: Avatar(asset: p.bigAvatar ?? p.avatar, size: 124)),
          const SizedBox(height: 12),
          Text(p.name, textAlign: TextAlign.center, style: t.titleLarge),
          Text(p.phone,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: t.bodyMedium),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: Column(
              children: [
                Row(
                  children: [
                    action(Icons.call_outlined, 'صوتية', 'المكالمات الصوتية قريباً'),
                    const SizedBox(width: 10),
                    action(Icons.videocam_outlined, 'فيديو', 'مكالمات الفيديو قريباً'),
                    const SizedBox(width: 10),
                    action(Icons.search_rounded, 'بحث', 'البحث في المحادثة قريباً'),
                  ],
                ),
                const SizedBox(height: 16),
                SettingRow(
                  icon: Icons.notifications_off_outlined,
                  title: 'كتم الإشعارات',
                  trailing: RasilSwitch(
                    value: _muted,
                    onChanged: (v) => setState(() => _muted = v),
                  ),
                  onTap: () => setState(() => _muted = !_muted),
                ),
                SettingRow(
                  icon: Icons.photo_library_outlined,
                  title: 'الوسائط والملفات',
                  trailing: Text('24', style: t.bodyMedium),
                  chevron: true,
                  onTap: () => soon('الوسائط قريباً'),
                ),
                SettingRow(
                  icon: Icons.block_rounded,
                  title: 'حظر ${p.name}',
                  danger: true,
                  onTap: () => soon('تم الحظر'),
                ),
                SettingRow(
                  icon: Icons.flag_outlined,
                  title: 'الإبلاغ عن مستخدم',
                  danger: true,
                  onTap: () => soon('تم إرسال البلاغ'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

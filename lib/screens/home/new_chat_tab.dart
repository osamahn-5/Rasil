import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import '../more/requests_screen.dart';
import 'home_shell.dart';

class NewChatTab extends StatefulWidget {
  const NewChatTab({super.key});

  @override
  State<NewChatTab> createState() => _NewChatTabState();
}

class _NewChatTabState extends State<NewChatTab> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final people = _q.isEmpty
        ? kContacts
        : kContacts.where((p) => p.name.contains(_q)).toList();
    void push(Widget w) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    Widget action(IconData icon, String title, VoidCallback onTap, {int? badge}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(
            onTap: onTap,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(icon, color: RasilPalette.navy, size: 24),
                const SizedBox(width: 14),
                Expanded(child: Text(title, style: t.titleMedium)),
                if (badge != null) CountBadge(badge, gold: true),
              ],
            ),
          ),
        );
    return ListView(
      padding: const EdgeInsets.only(bottom: kNavSpace),
      children: [
        const PageHeader(title: 'مراسلة جديدة', back: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RasilField(
                hint: 'ابحث بالاسم أو الرقم',
                prefixIcon: Icons.search_rounded,
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
              const SizedBox(height: 14),
              action(Icons.groups_outlined, 'مجموعة جديدة',
                  () => showRasilSnack(context, 'المجموعات قريباً')),
              action(Icons.person_add_alt_outlined, 'دعوة صديق إلى رَسيل',
                  () => showRasilSnack(context, 'الدعوات قريباً')),
              action(Icons.mark_chat_unread_outlined, 'طلبات المراسلة',
                  () => push(const RequestsScreen()),
                  badge: kRequests.length),
              const GoldSectionTitle('جهات الاتصال على رَسيل'),
              GlassCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < people.length; i++) ...[
                      if (i > 0) const Divider(indent: 16, endIndent: 16),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                        leading: Avatar(asset: people[i].avatar, size: 46, online: people[i].online),
                        title: Text(people[i].name, style: t.titleMedium),
                        subtitle: Text(people[i].status, style: t.bodySmall),
                        onTap: () => push(ChatScreen.forPerson(people[i])),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

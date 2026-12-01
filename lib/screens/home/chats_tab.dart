import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../services/connection.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import '../more/requests_screen.dart';
import '../more/search_screen.dart';
import '../more/settings_screen.dart';
import '../more/walkie_screen.dart';
import 'home_shell.dart';

class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key});

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  int _tab = 0;

  List<ChatPreview> get _visible => switch (_tab) {
        1 => kChats.where((c) => c.unread > 0).toList(),
        2 => kChats.where((c) => c.isGroup).toList(),
        _ => kChats,
      };

  void _push(Widget w) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

  void _menu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RasilPalette.creamTop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        Widget item(String t, IconData i, Widget page) => ListTile(
              leading: Icon(i, color: RasilPalette.navy),
              title: Text(t, style: Theme.of(ctx).textTheme.titleMedium),
              onTap: () {
                Navigator.of(ctx).pop();
                _push(page);
              },
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item('طلبات المراسلة', Icons.mark_chat_unread_outlined,
                    const RequestsScreen()),
                item('اللاسلكي', Icons.settings_voice_outlined, const WalkieScreen()),
                item('الإعدادات', Icons.settings_outlined, const SettingsScreen()),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: kNavSpace),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                RoundIconButton(
                  icon: Icons.search_rounded,
                  tooltip: 'بحث',
                  onTap: () => _push(const SearchScreen()),
                ),
                const Expanded(child: Center(child: LogoRow())),
                RoundIconButton(
                  icon: Icons.more_vert_rounded,
                  tooltip: 'المزيد',
                  onTap: _menu,
                ),
              ],
            ),
          ),
        ),
        const ConnectionBadge(),
        SizedBox(
          height: 90,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            children: [
              for (final s in kStories)
                _Story(
                  story: s,
                  onTap: s.person == null
                      ? () => showRasilSnack(context, 'إضافة جهة اتصال قريباً')
                      : () => _push(ChatScreen.forPerson(s.person!)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: RasilSegmented(
            options: const ['الكل', 'غير مقروءة', 'مجموعات'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        for (final c in _visible)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ChatTile(
              chat: c,
              onTap: () => _push(ChatScreen.fromPreview(c)),
            ),
          ),
      ],
    );
  }
}

/// علامة صغيرة تحت الشعار لما ما في اتصال بالسيرفر (١.٥).
/// لما الاتصال تمام ما بتبيّن أبداً.
class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ConnState>(
      valueListenable: RasilConnection.instance.state,
      builder: (context, s, _) {
        final show = s == ConnState.connecting;
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: !show
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: RasilPalette.navy.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: RasilPalette.navy,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'جارٍ الاتصال…',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: RasilPalette.navy),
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

class _Story extends StatelessWidget {
  const _Story({required this.story, required this.onTap});

  final Story story;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final add = story.person == null && story.icon == null;
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: SizedBox(
          width: 56,
          child: Column(
            children: [
              if (add)
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RasilPalette.blueGradient,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: RasilPalette.blueGlow,
                  ),
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
                )
              else
                Avatar(
                  asset: story.person?.avatar,
                  icon: story.icon,
                  size: 50,
                  online: story.person?.online ?? false,
                ),
              const SizedBox(height: 4),
              Text(
                story.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: RasilPalette.navy, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بطاقة محادثة بالقائمة (مستعملة كمان بالبحث).
class ChatTile extends StatelessWidget {
  const ChatTile({super.key, required this.chat, required this.onTap});

  final ChatPreview chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      child: Row(
        children: [
          Avatar(asset: chat.avatar, size: 52, icon: Icons.work_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(chat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.titleMedium),
                    ),
                    if (chat.emoji != null) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.favorite_rounded,
                          color: Color(0xFFD63C3C), size: 16),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(chat.message,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(chat.time, style: t.bodySmall),
              const SizedBox(height: 6),
              if (chat.unread > 0)
                CountBadge(chat.unread)
              else if (chat.delivered)
                const Icon(Icons.check_circle_rounded, color: RasilPalette.ok, size: 20)
              else
                const SizedBox(height: 22),
            ],
          ),
        ],
      ),
    );
  }
}

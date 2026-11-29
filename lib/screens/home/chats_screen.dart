import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/chat_tile.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import '../more/requests_screen.dart';
import '../more/search_screen.dart';
import '../more/settings_screen.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  int _tab = 0;

  List<ChatPreview> get _visible => switch (_tab) {
        1 => kChats.where((c) => c.unread > 0).toList(),
        2 => kChats.where((c) => c.isGroup).toList(),
        _ => kChats,
      };

  void _open(ChatPreview c) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ChatScreen(chat: c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const tabs = ['الكل', 'غير مقروءة', 'مجموعات'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              RoundIconButton(
                icon: Icons.search_rounded,
                tooltip: 'بحث',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
                ),
              ),
              const Expanded(child: Center(child: WordmarkLogo())),
              PopupMenuButton<int>(
                color: RasilPalette.creamTop,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                onSelected: (v) {
                  final page = v == 0
                      ? const RequestsScreen()
                      : const SettingsScreen();
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => page));
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0, child: Text('طلبات المراسلة')),
                  PopupMenuItem(value: 1, child: Text('الإعدادات')),
                ],
                child: const IgnorePointer(
                  child: RoundIconButton(
                    icon: Icons.more_vert_rounded,
                    onTap: null,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 100,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            children: [
              for (final p in kContacts)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 14),
                  child: Avatar(
                    asset: p.avatar,
                    size: 66,
                    ring: AvatarRing.gold,
                    online: p.online,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: i == _tab ? RasilPalette.blueGradient : null,
                        color: i == _tab ? null : RasilPalette.cardFill,
                        border: Border.all(
                          color: i == _tab
                              ? Colors.transparent
                              : RasilPalette.cardBorder,
                        ),
                      ),
                      child: Text(
                        tabs[i],
                        style: text.labelMedium?.copyWith(
                          color: i == _tab ? Colors.white : RasilPalette.navy,
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            children: [
              for (final c in _visible)
                ChatTile(chat: c, onTap: () => _open(c)),
            ],
          ),
        ),
      ],
    );
  }
}

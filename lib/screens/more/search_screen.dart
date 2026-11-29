import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_widgets.dart';
import '../chat/chat_screen.dart';
import '../home/chats_tab.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final results = _q.isEmpty
        ? <ChatPreview>[]
        : kChats.where((c) => c.name.contains(_q) || c.message.contains(_q)).toList();
    return RasilPage(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: Row(
              children: [
                const BackCircle(),
                const SizedBox(width: 12),
                Expanded(
                  child: RasilField(
                    hint: 'ابحث في الدردشات',
                    prefixIcon: Icons.search_rounded,
                    autofocus: true,
                    onChanged: (v) => setState(() => _q = v.trim()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
              children: [
                for (final c in results)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ChatTile(
                      chat: c,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => ChatScreen.fromPreview(c)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

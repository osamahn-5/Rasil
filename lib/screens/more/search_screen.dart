import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/chat_tile.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';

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
    return Scaffold(
      body: RasilBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    const BackCircle(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        autofocus: true,
                        onChanged: (v) => setState(() => _q = v.trim()),
                        decoration: const InputDecoration(
                          hintText: 'ابحث في الدردشات',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView(
                    children: [
                      for (final c in results)
                        ChatTile(
                          chat: c,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => ChatScreen(chat: c)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../theme/rasil_widgets.dart';
import '../chat/chat_screen.dart';
import '../home/chats_tab.dart';

/// البحث بالدردشات (بالاسم أو الرقم أو آخر رسالة). كله على الموبايل، بدون سيرفر.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _q = '';
  List<ChatSummary> _all = const [];

  @override
  void initState() {
    super.initState();
    ChatStore.chats().then((list) {
      if (mounted) setState(() => _all = list);
    }).catchError((Object _) {});
  }

  bool _match(ChatSummary c) =>
      c.contact.title.contains(_q) ||
      (c.contact.phone ?? '').contains(_q) ||
      (c.last ?? '').contains(_q);

  @override
  Widget build(BuildContext context) {
    final results = _q.isEmpty ? const <ChatSummary>[] : _all.where(_match).toList();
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
                    child: RealChatTile(
                      chat: c,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChatScreen(peer: c.contact.peer, title: c.contact.title),
                        ),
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

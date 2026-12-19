import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/device.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_widgets.dart';
import '../chat/chat_screen.dart';
import '../home/chats_tab.dart' show RealChatTile;

/// الدفعة ٥: بيطلب قفل الموبايل (بصمة أو رمز) وبعدها بيفتح المحادثات المخفية.
/// إذا الموبايل ما عليه قفل: بيفتح، بس بينبّه إنو الإخفاء وقتها ضعيف.
Future<void> openHiddenChats(BuildContext context) async {
  final r = await deviceAuth();
  if (!context.mounted) return;
  if (r == 'fail') {
    showRasilSnack(context, 'لم يتم التحقق.');
    return;
  }
  if (r == 'none') {
    showRasilSnack(context, 'لا يوجد قفل شاشة على هذا الجهاز. فعّل قفل الشاشة لحماية المحادثات المخفية.');
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HiddenChatsScreen()));
}

/// قائمة يدوية: إخفاء/إظهار محادثة (ضغطة مطوّلة بقائمة الدردشات أو المخفية).
Future<void> askHideChat(BuildContext context, Contact c) async {
  final hide = !c.hidden;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(hide ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              title: Text(hide ? 'إخفاء المحادثة' : 'إظهار المحادثة'),
              subtitle: hide
                  ? const Text('تنتقل إلى «المحادثات المخفية»، وتصل إشعاراتها دون اسم أو نص.')
                  : null,
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final done = await Messenger.instance.setHidden(c.peer, hide);
  if (!context.mounted) return;
  showRasilSnack(
    context,
    !done ? 'تعذّر تنفيذ الطلب.' : (hide ? 'تم إخفاء المحادثة' : 'تم إظهار المحادثة'),
  );
}

class HiddenChatsScreen extends StatefulWidget {
  const HiddenChatsScreen({super.key});

  @override
  State<HiddenChatsScreen> createState() => _HiddenChatsScreenState();
}

class _HiddenChatsScreenState extends State<HiddenChatsScreen> {
  List<ChatSummary> _items = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Messenger.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Messenger.instance.revision.removeListener(_load);
    super.dispose();
  }

  int _seq = 0;

  Future<void> _load() async {
    final seq = ++_seq;
    try {
      final list = await ChatStore.chats(hidden: true);
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = list;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: Column(
        children: [
          const PageHeader(title: 'المحادثات المخفية'),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'لا توجد محادثات مخفية.\nلإخفاء محادثة، اضغط عليها مطولاً في قائمة الدردشات.',
                            textAlign: TextAlign.center,
                            style: t.bodyMedium,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(top: 8, bottom: 24),
                        itemCount: _items.length,
                        itemBuilder: (context, i) {
                          final c = _items[i];
                          return Padding(
                            key: ValueKey(c.contact.peer),
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: GestureDetector(
                              onLongPress: () => askHideChat(context, c.contact),
                              child: RealChatTile(
                                chat: c,
                                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => ChatScreen(peer: c.contact.peer, title: c.contact.title),
                                )),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

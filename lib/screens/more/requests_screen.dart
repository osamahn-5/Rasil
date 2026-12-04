import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';

/// طلبات المراسلة (الدفعة ١): ناس مش بجهات اتصالي بعتولي.
/// ما بيعرفوا إني قريت، ولا بيشوفوا آخر ظهوري ولا إني عم اكتب، لحد ما اقبل.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  List<ChatSummary> _items = const [];
  bool _loaded = false;
  bool _busy = false;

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
      final all = await ChatStore.chats();
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = all.where((c) => c.contact.state == PeerState.request).toList();
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _act(ChatSummary r, String what) async {
    if (_busy) return;
    final peer = r.contact.peer;
    if (what == 'block') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('حظر ${r.contact.title}؟'),
          content: const Text('لن تصلك رسائله، ولن يُبلَّغ بالحظر.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حظر')),
          ],
        ),
      );
      if (ok != true) return;
    }
    _busy = true;
    try {
      switch (what) {
        case 'accept':
          await Messenger.instance.accept(peer);
        case 'ignore':
          await Messenger.instance.ignore(peer);
        case 'block':
          await Messenger.instance.setBlocked(peer, true);
      }
      if (!mounted) return;
      showRasilSnack(context, switch (what) {
        'accept' => 'تم قبول الطلب',
        'ignore' => 'تم تجاهل الطلب',
        _ => 'تم حظر المستخدم',
      });
      if (what == 'accept') {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ChatScreen(peer: peer, title: r.contact.title),
        ));
      }
    } catch (_) {
      if (mounted) showRasilSnack(context, 'حدث خطأ. حاول مجدداً.');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: 'طلبات المراسلة'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
            child: Text(
              'أشخاص ليسوا في جهات اتصالك يريدون مراسلتك. لن يعرفوا أنك قرأت رسائلهم قبل أن تقبل.',
              style: t.bodyLarge,
            ),
          ),
          if (_loaded && _items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(child: Text('لا توجد طلبات جديدة', style: t.bodyLarge)),
            ),
          for (final r in _items)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ChatScreen(peer: r.contact.peer, title: r.contact.title),
                )),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Avatar(size: 50, letter: _letter(r.contact.title)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.contact.name?.trim().isNotEmpty == true ? r.contact.name! : 'مستخدم جديد',
                                  style: t.titleMedium),
                              if (r.contact.phone != null)
                                Text(r.contact.phone!, textDirection: TextDirection.ltr, style: t.bodySmall),
                            ],
                          ),
                        ),
                        if (r.contact.unread > 0) CountBadge(r.contact.unread),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3EADC),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(r.preview, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.bodyLarge),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: RasilButton(
                            label: 'قبول',
                            kind: RasilButtonKind.blue,
                            height: 44,
                            onPressed: () => _act(r, 'accept'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RasilButton(
                            label: 'تجاهل',
                            kind: RasilButtonKind.slate,
                            height: 44,
                            onPressed: () => _act(r, 'ignore'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RasilButton(
                            label: 'حظر',
                            kind: RasilButtonKind.danger,
                            height: 44,
                            onPressed: () => _act(r, 'block'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _letter(String name) {
  final s = name.replaceAll(RegExp(r'[+\s]'), '');
  return s.isEmpty ? 'ر' : s.characters.first;
}

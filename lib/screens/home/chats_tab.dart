import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/connection.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/update_widgets.dart';
import '../chat/chat_screen.dart';
import '../group/new_group_screen.dart';
import '../more/hidden_chats_screen.dart';
import '../more/requests_screen.dart';
import '../more/search_screen.dart';
import '../more/settings_screen.dart';
import 'home_shell.dart';

/// قائمة الدردشات الحقيقية (١.٦ب): من الخزنة، وبتتحدّث لحالها مع كل رسالة.
class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key, this.onNewChat});

  /// زر «ابدأ مراسلة» لما القائمة فاضية (بيفتح تبويب «إرسال جديد»).
  final VoidCallback? onNewChat;

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  int _tab = 0;
  List<ChatSummary> _chats = const [];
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

  int _loadSeq = 0;

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final list = await ChatStore.chats();
      // قراءة أحدث بلّشت بعدنا: نتيجتنا قديمة
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _chats = list;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  // طلبات المراسلة ما بتطلع بالقائمة: إلها بطاقة لحالها فوق
  List<ChatSummary> get _main => _chats.where((c) => c.contact.state != PeerState.request).toList();

  List<ChatSummary> get _requests => _chats.where((c) => c.contact.state == PeerState.request).toList();

  List<ChatSummary> get _visible => switch (_tab) {
        1 => _main.where((c) => c.contact.unread > 0).toList(),
        _ => _main,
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
                item('مجموعة جديدة', Icons.group_add_rounded, const NewGroupScreen()),
                item('طلبات المراسلة', Icons.mark_chat_unread_outlined,
                    const RequestsScreen()),
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded, color: RasilPalette.navy),
                  title: Text('المحادثات المخفية', style: Theme.of(ctx).textTheme.titleMedium),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    openHiddenChats(context);
                  },
                ),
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
    final t = Theme.of(context).textTheme;
    final visible = _visible;
    final requests = _requests;
    // الراس (بحث، الحالة، الأقسام…) قليل؛ المحادثات (لحد ٥٠٠) بتنبنى بس لما تبيّن
    final header = <Widget>[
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
        const UpdateBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: RasilSegmented(
            options: const ['الكل', 'غير مقروءة'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        if (requests.isNotEmpty && _tab == 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: GlassCard(
              onTap: () => _push(const RequestsScreen()),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  const Icon(Icons.mark_chat_unread_outlined, color: RasilPalette.navy),
                  const SizedBox(width: 12),
                  Expanded(child: Text('طلبات المراسلة', style: t.titleMedium)),
                  CountBadge(requests.length),
                ],
              ),
            ),
          ),
        if (_loaded && visible.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
            child: Column(
              children: [
                const Icon(Icons.forum_outlined, size: 54, color: RasilPalette.navy),
                const SizedBox(height: 12),
                Text(
                  switch (_tab) {
                    1 => 'لا توجد رسائل غير مقروءة.',
                    _ => 'لا توجد محادثات بعد.',
                  },
                  textAlign: TextAlign.center,
                  style: t.titleMedium,
                ),
                if (_tab == 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    'ابدأ مراسلة جديدة برقم هاتف صديقك المسجّل في رَسيل.',
                    textAlign: TextAlign.center,
                    style: t.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  RasilButton(label: 'مراسلة جديدة', onPressed: widget.onNewChat),
                ],
              ],
            ),
          ),
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: kNavSpace),
      itemCount: header.length + visible.length,
      itemBuilder: (context, i) {
        if (i < header.length) return header[i];
        final c = visible[i - header.length];
        return Padding(
          key: ValueKey(c.contact.peer),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: GestureDetector(
            onLongPress: () => askHideChat(context, c.contact),
            child: RealChatTile(
              chat: c,
              onTap: () => _push(ChatScreen(peer: c.contact.peer, title: c.contact.title)),
            ),
          ),
        );
      },
    );
  }
}

/// بطاقة محادثة حقيقية: الاسم، آخر رسالة، الوقت، والعدد أو علامة الحالة.
class RealChatTile extends StatelessWidget {
  const RealChatTile({super.key, required this.chat, required this.onTap});

  final ChatSummary chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final title = chat.contact.title;
    final time = chat.time;
    final letter = title.replaceAll(RegExp(r'[+\s]'), '');
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      child: Row(
        children: [
          chat.contact.isGroup
              ? const Avatar(size: 52, icon: Icons.groups_rounded)
              : Avatar(size: 52, letter: letter.isEmpty ? 'ر' : letter.characters.first),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (chat.lastMine && !chat.lastDeleted) ...[
                      StatusTick(chat.lastStatus),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(chat.preview,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (chat.contact.muted) ...[
                    const Icon(Icons.notifications_off_outlined,
                        size: 14, color: RasilPalette.textSecondary, semanticLabel: 'مكتومة'),
                    const SizedBox(width: 4),
                  ],
                  Text(time == null ? '' : _when(time), style: t.bodySmall),
                ],
              ),
              const SizedBox(height: 6),
              if (chat.contact.unread > 0)
                CountBadge(chat.contact.unread)
              else
                const SizedBox(height: 22),
            ],
          ),
        ],
      ),
    );
  }

  static String _when(DateTime time) {
    final d = DateUtils.dateOnly(time);
    if (d == DateUtils.dateOnly(DateTime.now())) return hhmm(time);
    return dayLabel(d);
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

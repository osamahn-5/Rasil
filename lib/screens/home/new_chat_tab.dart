import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../auth/register_screen.dart' show kCountries;
import '../chat/chat_screen.dart';
import '../group/new_group_screen.dart';
import '../more/requests_screen.dart';
import 'chats_tab.dart' show RealChatTile;
import 'home_shell.dart';

/// «مراسلة جديدة» (١.٦ب): بتكتب رقم صديقك، وإذا عنده رَسيل بتنفتح محادثة مشفّرة.
///
/// الكلفة: إذا في جلسة قديمة مع هالرقم ما في ولا طلب. وإلا طلب مفاتيح واحد
/// (السيرفر بيحدّه ٣٠ بالدقيقة)، والزر بينقفل وقت الانتظار.
class NewChatTab extends StatefulWidget {
  const NewChatTab({super.key});

  @override
  State<NewChatTab> createState() => _NewChatTabState();
}

class _NewChatTabState extends State<NewChatTab> {
  final _phone = TextEditingController();
  late String _code = _myCode();
  bool _busy = false;
  List<ChatSummary> _chats = const [];

  @override
  void initState() {
    super.initState();
    Messenger.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Messenger.instance.revision.removeListener(_load);
    _phone.dispose();
    super.dispose();
  }

  /// رمز دولتي (من رقمي المسجّل)، وإلا سوريا.
  static String _myCode() {
    final mine = AppSession.verifiedPhone;
    for (final c in kCountries) {
      if (mine.startsWith(c.$2)) return c.$2;
    }
    return '+963';
  }

  Future<void> _load() async {
    try {
      final list = await ChatStore.chats();
      if (mounted) setState(() => _chats = list);
    } catch (_) {}
  }

  /// الرقم الكامل بصيغة دولية (+963...)، أو null إذا مو صالح.
  String? _fullPhone() {
    final raw = _phone.text.trim();
    String digits;
    if (raw.startsWith('+') || raw.startsWith('00')) {
      digits = raw.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^00'), '');
      digits = '+$digits';
    } else {
      final local = raw.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
      digits = '$_code$local';
    }
    return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(digits) ? digits : null;
  }

  Future<void> _start() async {
    if (_busy) return;
    final phone = _fullPhone();
    if (phone == null) {
      showRasilSnack(context, 'أدخل رقم هاتف صحيحاً.');
      return;
    }
    if (phone == AppSession.verifiedPhone) {
      showRasilSnack(context, 'هذا رقمك أنت.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      // إذا حكينا معه قبل، ما في داعي نسأل السيرفر
      var contact = await ChatStore.findByPhone(phone);
      if (contact == null) {
        final bundle = await fetchKeyBundle(phone: phone);
        contact = await ChatStore.startSession(bundle, phone);
      }
      if (!mounted) return;
      _phone.clear();
      final c = contact;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChatScreen(peer: c.peer, title: c.title)),
      );
    } on ChatError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    } on PlatformException {
      if (mounted) showRasilSnack(context, 'تعذّر إنشاء جلسة مشفّرة. حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RasilPalette.creamTop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final c in kCountries)
              ListTile(
                title: Text(c.$1, style: Theme.of(ctx).textTheme.titleMedium),
                trailing: Text(c.$2,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(ctx).textTheme.bodyLarge),
                onTap: () => Navigator.of(ctx).pop(c.$2),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _code = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    void push(Widget w) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    // طلبات المراسلة الحقيقية (يلي لسا ما انقبلت)
    final requests = _chats.where((c) => c.contact.state == PeerState.request).length;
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
              GlassCard(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('راسل برقم الهاتف', style: t.titleMedium),
                    const SizedBox(height: 10),
                    Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        Material(
                          color: Colors.white.withValues(alpha: 0.9),
                          shape: const StadiumBorder(
                            side: BorderSide(color: RasilPalette.cardBorder),
                          ),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: _busy ? null : _pickCountry,
                            child: SizedBox(
                              height: 50,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Row(
                                  textDirection: TextDirection.ltr,
                                  children: [
                                    Text(_code,
                                        textDirection: TextDirection.ltr, style: t.titleMedium),
                                    const Icon(Icons.keyboard_arrow_down_rounded,
                                        color: RasilPalette.navy, size: 20),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RasilField(
                            controller: _phone,
                            hint: '9XX XXX XXX',
                            ltr: true,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.go,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9 +]')),
                            ],
                            onSubmitted: (_) => _start(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    RasilButton(
                      label: _busy ? 'جارٍ البحث…' : 'ابدأ المحادثة',
                      icon: Icons.lock_rounded,
                      height: 50,
                      onPressed: _busy ? null : _start,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // الدفعة ٦: مجموعة جديدة (لحد ٢٥٦ عضو)
              action(Icons.group_add_rounded, 'مجموعة جديدة', () => push(const NewGroupScreen())),
              action(Icons.mark_chat_unread_outlined, 'طلبات المراسلة',
                  () => push(const RequestsScreen()),
                  badge: requests > 0 ? requests : null),
              if (_chats.isNotEmpty) ...[
                const GoldSectionTitle('جهات الاتصال على رَسيل'),
                for (final c in _chats)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RealChatTile(
                      chat: c,
                      onTap: () => push(ChatScreen(peer: c.contact.peer, title: c.contact.title)),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

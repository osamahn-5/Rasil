import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/groups.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';

/// الدفعة ٦: مجموعة جديدة (أو إضافة أعضاء لمجموعة موجودة إذا [group] موجود).
///
/// منختار من جهات الاتصال بس: السيرفر بيضيف بس يلي ضايفيني عندهم كجهة اتصال
/// (ما حدا بيقدر يحشرك بمجموعة إزعاج). يلي ما انضافوا منقول أساميهم.
///
/// الكلفة: طلب واحد للإنشاء (والسيرفر بيسأل صندوق كل عضو مرة)، وبعدها رسالة الاسم المشفّرة.
class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key, this.group, this.existing = const {}});

  /// إضافة أعضاء لهالمجموعة (بدل إنشاء وحدة جديدة).
  final String? group;

  /// الأعضاء الموجودين (ما بيطلعوا بالقائمة).
  final Set<String> existing;

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  static const _max = 255; // غيري

  final _name = TextEditingController();
  final _search = TextEditingController();
  List<Contact> _contacts = const [];
  final Set<String> _picked = {};
  bool _busy = false;
  bool _loaded = false;

  bool get _adding => widget.group != null;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await ChatStore.chats();
      if (!mounted) return;
      setState(() {
        _contacts = [
          for (final c in list)
            if (!c.contact.isGroup && c.contact.state == PeerState.ok && !widget.existing.contains(c.contact.peer))
              c.contact,
        ];
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  List<Contact> get _visible {
    final q = _search.text.trim();
    if (q.isEmpty) return _contacts;
    return [
      for (final c in _contacts)
        if (c.title.contains(q) || (c.phone ?? '').contains(q)) c,
    ];
  }

  String _nameOf(String peer) {
    for (final c in _contacts) {
      if (c.peer == peer) return c.title;
    }
    return 'عضو';
  }

  Future<void> _go() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (!_adding && name.isEmpty) {
      showRasilSnack(context, 'اكتب اسماً للمجموعة.');
      return;
    }
    if (_picked.isEmpty) {
      showRasilSnack(context, 'اختر عضواً واحداً على الأقل.');
      return;
    }
    setState(() => _busy = true);
    final ids = _picked.toList();
    final r = _adding
        ? await GroupService.instance.add(widget.group!, ids)
        : await GroupService.instance.create(name, ids);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      showRasilSnack(context, r.message);
      return;
    }
    if (r.skipped.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('لم تتم إضافة بعض الأشخاص'),
          content: Text(
            '${r.skipped.map(_nameOf).join('، ')}\n\n'
            'لا يمكن إضافة شخص إلى مجموعة إلا إذا كنت من جهات اتصاله (راسلك أو قبل مراسلتك). '
            'اطلب منه مراسلتك أولاً ثم أضفه.',
          ),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('حسناً'))],
        ),
      );
      if (!mounted) return;
    }
    if (_adding) {
      Navigator.of(context).pop(true);
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => ChatScreen(peer: r.g!, title: name)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final visible = _visible;
    return RasilPage(
      body: Column(
        children: [
          PageHeader(title: _adding ? 'إضافة أعضاء' : 'مجموعة جديدة'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_adding) ...[
                  RasilField(
                    controller: _name,
                    hint: 'اسم المجموعة',
                    prefixIcon: Icons.groups_rounded,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 10),
                ],
                RasilField(controller: _search, hint: 'بحث في جهات الاتصال', prefixIcon: Icons.search_rounded),
                const SizedBox(height: 8),
                Text(
                  _picked.isEmpty
                      ? 'اختر الأعضاء من جهات اتصالك (حتى ٢٥٦ عضواً مع حسابك).'
                      : 'تم اختيار ${_picked.length}',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _contacts.isEmpty
                              ? 'لا توجد جهات اتصال بعد. راسل أصدقاءك أولاً، ثم أنشئ مجموعة.'
                              : 'لا توجد نتائج.',
                          textAlign: TextAlign.center,
                          style: t.titleMedium,
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: visible.length,
                        itemBuilder: (_, i) {
                          final c = visible[i];
                          final on = _picked.contains(c.peer);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GlassCard(
                              onTap: () => setState(() {
                                if (on) {
                                  _picked.remove(c.peer);
                                } else if (_picked.length < _max) {
                                  _picked.add(c.peer);
                                }
                              }),
                              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                              child: Row(
                                children: [
                                  Avatar(size: 42, letter: _letter(c.title)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(c.title,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                                  ),
                                  Icon(
                                    on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                    color: on ? const Color(0xFF2F7BFF) : RasilPalette.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: RasilButton(
                label: _busy
                    ? 'جارٍ…'
                    : _adding
                        ? 'إضافة (${_picked.length})'
                        : 'إنشاء المجموعة',
                icon: Icons.group_add_rounded,
                onPressed: _busy ? null : _go,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _letter(String name) {
    final s = name.replaceAll(RegExp(r'[+\s]'), '');
    return s.isEmpty ? 'ر' : s.characters.first;
  }
}

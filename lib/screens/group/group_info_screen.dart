import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/groups.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import 'new_group_screen.dart';

/// الدفعة ٦: معلومات المجموعة: الاسم، الأعضاء، الإشراف، الكتم، الخروج.
///
/// الكلفة: القراءة من الخزنة بس. الإضافة/الإزالة/الإشراف: طلب واحد لكل ضغطة
/// (السيرفر بيتأكد إنك مشرف قبل أي شي).
class GroupInfoScreen extends StatefulWidget {
  const GroupInfoScreen({super.key, required this.group, this.title});

  final String group;
  final String? title;

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  GroupInfo? _info;
  bool _busy = false;
  bool _refreshed = false;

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
      final i = await ChatStore.groupInfo(widget.group);
      if (!mounted || seq != _seq) return;
      setState(() => _info = i ?? _info);
      // انضفت جديد (أو أول مرة بفتحها): القائمة الكاملة من السيرفر، مرة وحدة
      if (i != null && i.active && i.needInfo && !_refreshed) {
        _refreshed = true;
        await GroupService.instance.refreshInfo(widget.group);
      }
    } catch (_) {}
  }

  Future<void> _run(Future<GroupResult> Function() f, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await f();
    if (!mounted) return;
    setState(() => _busy = false);
    showRasilSnack(context, r.ok ? done : r.message);
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _info?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم المجموعة'),
        content: TextField(controller: c, maxLength: 60, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final ok = await GroupService.instance.rename(widget.group, name);
    if (mounted) showRasilSnack(context, ok ? 'تم تغيير الاسم' : 'تعذّر تغيير الاسم');
  }

  Future<void> _member(GroupMember m) async {
    final info = _info;
    if (info == null || m.me) return;
    final admin = info.admin && info.active;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        Widget item(String key, String label, IconData icon, {Color? color}) => ListTile(
              leading: Icon(icon, color: color ?? RasilPalette.navy),
              title: Text(label, style: Theme.of(ctx).textTheme.titleMedium?.copyWith(color: color)),
              onTap: () => Navigator.of(ctx).pop(key),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(m.name, style: Theme.of(ctx).textTheme.titleLarge),
                ),
                if (m.contact) item('chat', 'مراسلة', Icons.chat_bubble_outline_rounded),
                if (admin && !m.admin) item('admin', 'تعيينه مشرفاً', Icons.shield_outlined),
                if (admin && m.admin) item('unadmin', 'إزالة الإشراف', Icons.remove_moderator_outlined),
                if (admin)
                  item('remove', 'إزالته من المجموعة', Icons.person_remove_outlined, color: const Color(0xFFB3423A)),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'chat':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ChatScreen(peer: m.peer, title: m.name)),
        );
      case 'admin':
        await _run(() => GroupService.instance.setAdmin(widget.group, m.peer, true), 'أصبح ${m.name} مشرفاً');
      case 'unadmin':
        await _run(() => GroupService.instance.setAdmin(widget.group, m.peer, false), 'تمت إزالة الإشراف');
      case 'remove':
        final ok = await _confirm('إزالة ${m.name}؟', 'لن تصله رسائل المجموعة الجديدة.', 'إزالة');
        if (ok) await _run(() => GroupService.instance.remove(widget.group, m.peer), 'تمت الإزالة');
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(action, style: const TextStyle(color: Color(0xFFB3423A))),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _leave() async {
    final ok = await _confirm(
      'مغادرة المجموعة؟',
      'لن تصلك رسائلها بعد الآن. تبقى الرسائل القديمة لديك حتى تحذف المجموعة.',
      'مغادرة',
    );
    if (!ok || !mounted) return;
    await _run(() => GroupService.instance.leave(widget.group), 'غادرتَ المجموعة');
  }

  Future<void> _delete() async {
    final ok = await _confirm('حذف المجموعة؟', 'ستُحذف رسائلها وملفاتها من جهازك.', 'حذف');
    if (!ok || !mounted) return;
    await ChatStore.groupDelete(widget.group);
    Messenger.instance.notifyChanged();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _add() async {
    final info = _info;
    if (info == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NewGroupScreen(group: widget.group, existing: {for (final m in info.members) m.peer}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final info = _info;
    final name = info?.name ?? widget.title ?? 'مجموعة';
    final members = info?.members ?? const <GroupMember>[];
    final canAdmin = info != null && info.admin && info.active;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(title: 'معلومات المجموعة'),
          const SizedBox(height: 8),
          const Center(child: Avatar(size: 96, icon: Icons.groups_rounded)),
          const SizedBox(height: 12),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(name, textAlign: TextAlign.center, style: t.headlineSmall),
                  ),
                  if (canAdmin)
                    IconButton(
                      tooltip: 'تغيير الاسم',
                      onPressed: _rename,
                      icon: const Icon(Icons.edit_outlined, color: RasilPalette.navy, size: 20),
                    ),
                ],
              ),
            ),
          ),
          Center(
            child: Text(
              info == null
                  ? ''
                  : info.active
                      ? 'مجموعة · ${members.length} ${members.length == 1 ? 'عضو' : 'أعضاء'}'
                      : 'لم تعد عضواً في هذه المجموعة',
              style: t.bodyMedium,
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_rounded, size: 14, color: RasilPalette.textSecondary),
                const SizedBox(width: 4),
                Flexible(child: Text('الرسائل والمكالمات مشفّرة من طرف لطرف', style: t.bodySmall)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (info != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: SwitchListTile(
                  value: info.muted,
                  title: Text('كتم الإشعارات', style: t.titleMedium),
                  onChanged: (v) async {
                    await ChatStore.setMuted(widget.group, v);
                    Messenger.instance.notifyChanged();
                  },
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: GoldSectionTitle('الأعضاء')),
          if (canAdmin && members.length < 256)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: GlassCard(
                onTap: _busy ? null : _add,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(Icons.person_add_alt_1_rounded, color: Color(0xFF2F7BFF)),
                    const SizedBox(width: 12),
                    Text('إضافة أعضاء', style: t.titleMedium?.copyWith(color: const Color(0xFF2F7BFF))),
                  ],
                ),
              ),
            ),
          for (final m in members)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: GlassCard(
                onTap: m.me ? null : () => _member(m),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Avatar(size: 40, letter: _letter(m.name)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(m.me ? 'أنت' : m.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                    ),
                    if (m.admin)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1C66E).withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('مشرف', style: t.bodySmall?.copyWith(color: const Color(0xFF8A5A00))),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (info != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: info.active
                  ? RasilButton(
                      label: 'مغادرة المجموعة',
                      icon: Icons.logout_rounded,
                      kind: RasilButtonKind.danger,
                      onPressed: _busy ? null : _leave,
                    )
                  : RasilButton(
                      label: 'حذف المجموعة',
                      icon: Icons.delete_outline_rounded,
                      kind: RasilButtonKind.danger,
                      onPressed: _delete,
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

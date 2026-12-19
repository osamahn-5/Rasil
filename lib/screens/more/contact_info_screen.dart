import 'package:flutter/material.dart';

import '../../services/account_api.dart';
import '../../services/calls.dart';
import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/disappearing.dart';
import 'hidden_chats_screen.dart';
import 'safety_number_screen.dart';

/// معلومات الشخص الحقيقية (من الخزنة): الاسم، الرقم، الكتم، الحظر، الإبلاغ.
class ContactInfoScreen extends StatefulWidget {
  const ContactInfoScreen({super.key, required this.peer, this.title});

  /// رقم حساب الطرف التاني.
  final String peer;

  /// عنوان مبدئي لحد ما تنقرا بياناته.
  final String? title;

  @override
  State<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends State<ContactInfoScreen> {
  Contact? _contact;
  int? _media;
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
      final c = await ChatStore.contact(widget.peer);
      final n = await ChatStore.mediaCount(widget.peer);
      if (!mounted || seq != _seq) return;
      setState(() {
        _contact = c ?? _contact;
        _media = n;
      });
    } catch (_) {}
  }

  String get _title => _contact?.title ?? widget.title ?? 'مستخدم رَسيل';

  bool get _blocked => _contact?.state == PeerState.blocked;

  void _call(bool video) {
    final c = _contact;
    if (c == null) return;
    if (c.state == PeerState.request) {
      showRasilSnack(context, 'اقبل طلب المراسلة أولاً');
      return;
    }
    if (c.state == PeerState.blocked) {
      showRasilSnack(context, 'ألغِ الحظر أولاً');
      return;
    }
    if (c.safety == SafetyState.changed) {
      showRasilSnack(context, 'تغيّر رمز الأمان. راجعه وأكّده أولاً');
      return;
    }
    CallService.instance.start(widget.peer, _title, video: video);
  }

  Future<void> _setMuted(bool on) async {
    if (_contact == null || _busy) return;
    _busy = true;
    try {
      final ok = await ChatStore.setMuted(widget.peer, on);
      if (!ok) throw StateError('mute');
      await _load();
      Messenger.instance.refresh();
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر الحفظ. حاول مجدداً.');
    } finally {
      _busy = false;
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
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
    );
    return ok == true;
  }

  Future<void> _block(bool on) async {
    if (_contact == null || _busy) return;
    if (on &&
        !await _confirm(
          'حظر $_title؟',
          'لن تصلك رسائله ولا مكالماته، ولن يرى آخر ظهورك ولا أنك تكتب. لن يُبلَّغ بالحظر.',
          'حظر',
        )) {
      return;
    }
    _busy = true;
    try {
      await Messenger.instance.setBlocked(widget.peer, on);
      await _load();
      if (mounted) showRasilSnack(context, on ? 'تم الحظر' : 'تم إلغاء الحظر');
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر تنفيذ العملية. حاول مجدداً.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _report() async {
    if (_contact == null || _busy) return;
    if (!await _confirm(
      'الإبلاغ عن $_title؟',
      'سيُرسَل إلى رَسيل رقم حسابه فقط، دون أي من رسائلك (فهي مشفّرة ولا يمكننا قراءتها).',
      'إبلاغ',
    )) {
      return;
    }
    _busy = true;
    try {
      await AccountApi.report(widget.peer);
    } on ChatError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
      return;
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    showRasilSnack(context, 'تم إرسال البلاغ');
    if (_blocked) return;
    final alsoBlock = await _confirm(
      'هل تريد حظره أيضاً؟',
      'لن تصلك رسائله ولا مكالماته بعد الآن.',
      'حظر',
    );
    if (!alsoBlock || !mounted) return;
    _busy = true;
    try {
      await Messenger.instance.setBlocked(widget.peer, true);
      await _load();
      if (mounted) showRasilSnack(context, 'تم الحظر');
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر تنفيذ العملية. حاول مجدداً.');
    } finally {
      _busy = false;
    }
  }

  static String _letter(String title) {
    final l = title.replaceAll(RegExp(r'[+\s]'), '');
    return l.isEmpty ? 'ر' : l.characters.first;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = _contact;
    final phone = c?.phone;
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: GlassCard(
            onTap: onTap,
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: RasilPalette.navy, size: 24),
                const SizedBox(height: 4),
                Text(label, style: t.labelMedium),
              ],
            ),
          ),
        );
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: ''),
          Center(child: Avatar(letter: _letter(_title), size: 124)),
          const SizedBox(height: 12),
          Text(_title, textAlign: TextAlign.center, style: t.titleLarge),
          if (phone != null && phone.isNotEmpty && phone != _title)
            Text(phone, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: t.bodyMedium),
          if (c != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    c.verified ? Icons.verified_rounded : Icons.info_outline_rounded,
                    size: 16,
                    color: c.verified ? RasilPalette.blueDeep : RasilPalette.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      c.verified ? 'رقم موثّق من رَسيل' : 'الرقم غير موثّق (كتبه المرسل)',
                      style: t.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (c != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      action(Icons.call_outlined, 'صوتية', () => _call(false)),
                      const SizedBox(width: 10),
                      action(Icons.videocam_outlined, 'فيديو', () => _call(true)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SettingRow(
                    key: const Key('safety-row'),
                    icon: c.safety == SafetyState.changed
                        ? Icons.gpp_maybe_outlined
                        : Icons.verified_user_outlined,
                    title: 'رمز الأمان',
                    subtitle: switch (c.safety) {
                      SafetyState.verified => 'تم التحقق',
                      SafetyState.changed => 'تغيّر الرمز، راجعه',
                      SafetyState.none => 'تحقّق من تشفير المحادثة',
                    },
                    danger: c.safety == SafetyState.changed,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => SafetyNumberScreen(peer: widget.peer, title: _title),
                    )),
                  ),
                  if (!_blocked)
                    SettingRow(
                      key: const Key('ttl-row'),
                      icon: Icons.timer_outlined,
                      title: 'الرسائل المؤقتة',
                      subtitle: c.ttl > 0 ? 'تُحذف بعد ${ttlLabel(c.ttl)}' : 'متوقفة',
                      chevron: true,
                      onTap: () => chooseDisappearing(context, c),
                    ),
                  SettingRow(
                    icon: c.hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    title: c.hidden ? 'إظهار المحادثة' : 'إخفاء المحادثة',
                    onTap: () => askHideChat(context, c),
                  ),
                  SettingRow(
                    icon: Icons.notifications_off_outlined,
                    title: 'كتم الإشعارات',
                    trailing: RasilSwitch(value: c.muted, onChanged: _setMuted),
                    onTap: () => _setMuted(!c.muted),
                  ),
                  if (_media != null)
                    SettingRow(
                      icon: Icons.photo_library_outlined,
                      title: 'الوسائط في المحادثة',
                      trailing: Text('${_media!}', style: t.bodyMedium),
                    ),
                  SettingRow(
                    icon: Icons.block_rounded,
                    title: _blocked ? 'إلغاء حظر $_title' : 'حظر $_title',
                    danger: !_blocked,
                    onTap: () => _block(!_blocked),
                  ),
                  SettingRow(
                    icon: Icons.flag_outlined,
                    title: 'الإبلاغ عن مستخدم',
                    danger: true,
                    onTap: _report,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

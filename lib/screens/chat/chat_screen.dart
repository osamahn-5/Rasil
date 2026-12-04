import 'package:flutter/material.dart';

import '../../data/demo_data.dart' show Person;
import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../more/contact_info_screen.dart';

/// المحادثة الحقيقية (١.٦ب): الرسائل من الخزنة المشفّرة، والإرسال عبر Messenger.
/// الرسالة بتطلع فوراً (ساعة صغيرة)، وبعدين ✓ انبعتت، ✓✓ وصلت، ✓✓ ذهبي انقرت.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.peer, this.title});

  /// رقم حساب الطرف التاني.
  final String peer;

  /// عنوان مبدئي لحد ما تنقرا بيانات الشخص.
  final String? title;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  List<ChatMsg> _messages = const [];
  Contact? _contact;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    Messenger.instance.openPeer = widget.peer;
    Messenger.instance.revision.addListener(_load);
    _load();
    Messenger.instance.markRead(widget.peer);
  }

  @override
  void dispose() {
    Messenger.instance.revision.removeListener(_load);
    if (Messenger.instance.openPeer == widget.peer) Messenger.instance.openPeer = null;
    _input.dispose();
    super.dispose();
  }

  int _loadSeq = 0;

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final msgs = await ChatStore.messages(widget.peer);
      final c = await ChatStore.contact(widget.peer);
      // قراءة أحدث بلّشت بعدنا: نتيجتنا قديمة
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _messages = msgs;
        _contact = c ?? _contact;
      });
    } catch (_) {}
  }

  Future<void> _send() async {
    final t = _input.text.trim();
    if (t.isEmpty || _sending) return;
    _sending = true;
    _input.clear();
    try {
      await Messenger.instance.sendText(widget.peer, t);
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر حفظ الرسالة. حاول مجدداً.');
    } finally {
      _sending = false;
    }
  }

  void _soon(String m) => showRasilSnack(context, m);

  String get _title => _contact?.title ?? widget.title ?? 'مستخدم رَسيل';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hasText = _input.text.trim().isNotEmpty;
    final phone = _contact?.phone;
    final subtitle = (phone != null && phone != _title) ? phone : 'مشفّرة من طرف لطرف';
    // الأحدث تحت: منقلب القائمة (reverse) فبتبلّش من تحت لحالها
    final items = _buildItems();
    return RasilPage(
      body: Column(
        children: [
          // الرأس
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: RasilPalette.cardBorder),
              boxShadow: RasilPalette.softShadow,
            ),
            child: Row(
              children: [
                const BackCircle(),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ContactInfoScreen(
                          person: Person(
                            name: _title,
                            status: 'مشفّرة من طرف لطرف',
                            phone: phone ?? '',
                          ),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Avatar(size: 42, letter: _letter(_title)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.titleMedium),
                              Text(subtitle,
                                  maxLines: 1,
                                  textDirection: phone == subtitle ? TextDirection.ltr : null,
                                  style: t.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'فيديو',
                  onPressed: () => _soon('مكالمات الفيديو قريباً'),
                  icon: const Icon(Icons.videocam_outlined, color: RasilPalette.navy),
                ),
                IconButton(
                  tooltip: 'اتصال',
                  onPressed: () => _soon('المكالمات الصوتية قريباً'),
                  icon: const Icon(Icons.call_outlined, color: RasilPalette.navy),
                ),
              ],
            ),
          ),
          // الرسائل
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              itemCount: items.length,
              itemBuilder: (context, i) => items[items.length - 1 - i],
            ),
          ),
          // شريط الكتابة
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: RasilPalette.cardBorder),
                      boxShadow: RasilPalette.softShadow,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'رموز تعبيرية',
                          onPressed: () => _soon('الرموز التعبيرية قريباً'),
                          icon: const Icon(Icons.sentiment_satisfied_alt_outlined,
                              color: RasilPalette.navy),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 4000,
                            textInputAction: TextInputAction.newline,
                            style: t.bodyLarge,
                            decoration: const InputDecoration(
                              hintText: 'اكتب رسالة...',
                              filled: false,
                              counterText: '',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'إرفاق',
                          onPressed: () => _soon('الإرفاق قريباً'),
                          icon: const Icon(Icons.attach_file_rounded, color: RasilPalette.navy),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RasilPalette.blueGradient,
                    boxShadow: RasilPalette.blueGlow,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: hasText ? _send : () => _soon('الرسائل الصوتية قريباً'),
                      child: Icon(
                        hasText ? Icons.send_rounded : Icons.mic_none_rounded,
                        color: Colors.white,
                        size: 24,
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

  /// الرسائل مع فواصل الأيام، والملاحظة عن التشفير بالأول.
  List<Widget> _buildItems() {
    final out = <Widget>[
      const _Chip(text: 'الرسائل في هذه المحادثة مشفّرة من طرف لطرف. لا أحد غيركما يستطيع قراءتها.', lock: true),
    ];
    DateTime? day;
    for (final m in _messages) {
      final d = DateUtils.dateOnly(m.time);
      if (day == null || d != day) {
        day = d;
        out.add(_Chip(text: dayLabel(d)));
      }
      out.add(m.system ? _Chip(text: m.text, lock: true) : _Bubble(m: m));
    }
    return out;
  }
}

String _letter(String name) {
  final s = name.replaceAll(RegExp(r'[+\s]'), '');
  return s.isEmpty ? 'ر' : s.characters.first;
}

/// «اليوم» / «أمس» / التاريخ.
String dayLabel(DateTime d) {
  final today = DateUtils.dateOnly(DateTime.now());
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  return '${d.year}/${d.month}/${d.day}';
}

String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _Chip extends StatelessWidget {
  const _Chip({required this.text, this.lock = false});

  final String text;
  final bool lock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: RasilPalette.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (lock) ...[
                const Icon(Icons.lock_rounded, size: 13, color: Color(0xFFC9A16A)),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: t.bodySmall?.copyWith(color: RasilPalette.navy),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m});

  final ChatMsg m;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fg = m.mine ? Colors.white : RasilPalette.navy;
    final meta = t.bodySmall?.copyWith(
      color: m.mine ? Colors.white70 : RasilPalette.textSecondary,
      fontSize: 11,
    );
    return Align(
      alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
        decoration: BoxDecoration(
          gradient: m.mine ? RasilPalette.sentGradient : null,
          color: m.mine ? null : const Color(0xF2F1E6D6),
          borderRadius: BorderRadiusDirectional.only(
            topStart: const Radius.circular(20),
            topEnd: const Radius.circular(20),
            bottomStart: Radius.circular(m.mine ? 6 : 20),
            bottomEnd: Radius.circular(m.mine ? 20 : 6),
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(m.text, style: t.bodyLarge?.copyWith(color: fg)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(hhmm(m.time), style: meta),
                if (m.mine) ...[
                  const SizedBox(width: 4),
                  StatusTick(m.status, light: true),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// علامة حالة رسالتي: ساعة (ناطرة)، ✓ انبعتت، ✓✓ وصلت، ✓✓ ذهبي انقرت، ! ما انبعتت.
class StatusTick extends StatelessWidget {
  const StatusTick(this.status, {super.key, this.light = false});

  final MsgStatus status;

  /// على فقاعة غامقة (أبيض) أو على خلفية فاتحة.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final base = light ? Colors.white70 : RasilPalette.textSecondary;
    return switch (status) {
      MsgStatus.pending => Icon(Icons.schedule_rounded, size: 14, color: base),
      MsgStatus.sent => Icon(Icons.done_rounded, size: 15, color: base),
      MsgStatus.delivered => Icon(Icons.done_all_rounded, size: 15, color: base),
      MsgStatus.read => const Icon(Icons.done_all_rounded, size: 15, color: Color(0xFFF1C66E)),
      MsgStatus.failed => const Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFFE57373)),
    };
  }
}

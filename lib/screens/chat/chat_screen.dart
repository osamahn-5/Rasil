import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../more/contact_info_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.person, this.group = false});

  ChatScreen.forPerson(Person p, {Key? key}) : this(key: key, person: p);

  ChatScreen.fromPreview(ChatPreview c, {Key? key})
      : this(
          key: key,
          group: c.isGroup,
          person: c.name == 'عمر'
              ? kOmar
              : Person(name: c.name, status: 'متصل الآن', avatar: c.avatar, online: !c.isGroup),
        );

  final Person person;
  final bool group;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final List<ChatMessage> _messages = [...kOmarMessages];

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    final now = TimeOfDay.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _messages.add(ChatMessage(text: t, mine: true, time: time));
      _input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  void _soon(String m) => showRasilSnack(context, m);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = widget.person;
    final hasText = _input.text.trim().isNotEmpty;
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
                      MaterialPageRoute<void>(builder: (_) => ContactInfoScreen(person: p)),
                    ),
                    child: Row(
                      children: [
                        Avatar(asset: p.avatar, size: 42, online: p.online),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.titleMedium),
                              Text(widget.group ? 'مجموعة' : 'متصل الآن',
                                  style: t.bodySmall?.copyWith(
                                    color: widget.group ? null : const Color(0xFF239B5A),
                                  )),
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
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: RasilPalette.cardBorder),
                    ),
                    child: Text('اليوم', style: t.bodySmall?.copyWith(color: RasilPalette.navy)),
                  ),
                ),
                const SizedBox(height: 14),
                for (final m in _messages) _Bubble(m: m),
              ],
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
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            style: t.bodyLarge,
                            decoration: const InputDecoration(
                              hintText: 'اكتب رسالة...',
                              filled: false,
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
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m});

  final ChatMessage m;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fg = m.mine ? Colors.white : RasilPalette.navy;
    final meta = t.bodySmall?.copyWith(
      color: m.mine ? Colors.white70 : RasilPalette.textSecondary,
      fontSize: 11,
    );
    final Widget body = m.voiceDuration != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RasilPalette.goldGradient,
                ),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 8),
              for (var i = 0; i < 24; i++)
                Container(
                  width: 2.5,
                  height: 6.0 + (i * 7 % 17),
                  margin: const EdgeInsets.symmetric(horizontal: 1.2),
                  decoration: BoxDecoration(
                    color: i < 10 ? const Color(0xFF1F4E86) : const Color(0xFFC9A16A),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          )
        : Text(m.text, style: t.bodyLarge?.copyWith(color: fg));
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
            body,
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.voiceDuration != null) ...[
                  Text(m.voiceDuration!, style: meta),
                  const SizedBox(width: 12),
                ],
                Text(m.time, style: meta),
                if (m.mine) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.done_all_rounded, size: 14, color: Colors.white70),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

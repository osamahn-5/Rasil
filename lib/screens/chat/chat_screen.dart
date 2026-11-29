import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.chat});

  final ChatPreview chat;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final List<ChatMessage> _messages;

  @override
  void initState() {
    super.initState();
    _messages = widget.chat.name == 'عمر' || widget.chat.message.isNotEmpty
        ? [...kOmarMessages]
        : [];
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
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _attach() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RasilPalette.creamTop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final (icon, label) in [
                (Icons.image_rounded, 'صورة'),
                (Icons.insert_drive_file_rounded, 'ملف'),
                (Icons.location_on_rounded, 'موقع'),
              ])
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    showRasilSnack(context, 'إرسال $label قريباً');
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RasilPalette.goldGradient,
                          ),
                          child: Icon(icon, color: RasilPalette.goldText),
                        ),
                        const SizedBox(height: 6),
                        Text(label),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = widget.chat;
    final hasText = _input.text.trim().isNotEmpty;
    return Scaffold(
      body: RasilBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    const BackCircle(),
                    const SizedBox(width: 10),
                    Avatar(asset: c.avatar, size: 48, online: c.avatar != null && !c.isGroup),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.name, style: text.titleMedium),
                          Text(
                            'متصل الآن',
                            style: text.bodySmall?.copyWith(color: RasilPalette.ok),
                          ),
                        ],
                      ),
                    ),
                    RoundIconButton(
                      icon: Icons.videocam_rounded,
                      size: 44,
                      onTap: () => showRasilSnack(context, 'مكالمات الفيديو قريباً'),
                    ),
                    const SizedBox(width: 8),
                    RoundIconButton(
                      icon: Icons.call_rounded,
                      size: 44,
                      onTap: () => showRasilSnack(context, 'المكالمات الصوتية قريباً'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: RasilPalette.cardFill,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: RasilPalette.cardBorder),
                        ),
                        child: Text('اليوم', style: text.bodySmall),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final m in _messages) _Bubble(message: m),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: RasilPalette.cardFill,
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(color: RasilPalette.cardBorder),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'إرفاق',
                              icon: const Icon(Icons.attach_file_rounded),
                              onPressed: _attach,
                            ),
                            Expanded(
                              child: TextField(
                                controller: _input,
                                minLines: 1,
                                maxLines: 4,
                                decoration: const InputDecoration(
                                  hintText: 'اكتب رسالة...',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: hasText
                          ? _send
                          : () => showRasilSnack(context, 'الرسائل الصوتية قريباً'),
                      child: hasText
                          ? Image.asset('assets/images/send_icon.png', width: 56, height: 56)
                          : Container(
                              width: 56,
                              height: 56,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RasilPalette.goldGradient,
                              ),
                              child: const Icon(
                                Icons.mic_rounded,
                                color: RasilPalette.goldText,
                              ),
                            ),
                    ),
                  ],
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
  const _Bubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mine = message.mine;
    final fg = mine ? Colors.white : RasilPalette.navy;
    final Widget body = message.voiceDuration != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.play_arrow_rounded, color: fg),
              const SizedBox(width: 6),
              for (var i = 0; i < 14; i++)
                Container(
                  width: 3,
                  height: 6.0 + (i * 7 % 14),
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              const SizedBox(width: 8),
              Text(message.voiceDuration!, style: text.bodySmall?.copyWith(color: fg)),
            ],
          )
        : Text(message.text, style: text.bodyLarge?.copyWith(color: fg));
    // في الواجهة العربية: رسائلي على اليمين، رسائل الآخر على اليسار.
    return Align(
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        decoration: BoxDecoration(
          gradient: mine ? RasilPalette.sentGradient : null,
          color: mine ? null : RasilPalette.received,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            body,
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message.time,
                  style: text.labelSmall?.copyWith(color: fg.withValues(alpha: 0.75)),
                ),
                if (mine) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.done_all_rounded, size: 15, color: RasilPalette.goldLight),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import '../more/contact_info_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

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
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _input.text.trim().isNotEmpty;
    return DesignScreen(
      asset: 'assets/screens/chat.jpg',
      size: const Size(910, 1966),
      placed: [
        hot(box(790, 150, 910, 290), () => Navigator.of(context).maybePop(),
            radius: 60),
        hot(box(560, 150, 790, 290), () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ContactInfoScreen()),
          );
        }),
        hot(box(30, 150, 140, 280),
            () => showRasilSnack(context, 'المكالمات الصوتية قريباً'),
            radius: 50),
        hot(box(160, 150, 270, 280),
            () => showRasilSnack(context, 'مكالمات الفيديو قريباً'),
            radius: 50),
        Placed(box(0, 660, 910, 1760), (context, s) {
          return ListView(
            controller: _scroll,
            padding: EdgeInsets.symmetric(horizontal: 22 * s, vertical: 6 * s),
            children: [for (final m in _messages) _Bubble(m: m, s: s)],
          );
        }),
        Placed(box(300, 1800, 900, 1900), (context, s) {
          return TextField(
            controller: _input,
            minLines: 1,
            maxLines: 1,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            style: TextStyle(
              fontSize: 38 * s,
              color: const Color(0xFF0B2350),
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'اكتب رسالة...',
              hintStyle: TextStyle(
                fontSize: 38 * s,
                color: const Color(0xFF6B6A78),
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
            ),
          );
        }),
        hot(box(240, 1790, 330, 1890), () => showRasilSnack(context, 'الإرفاق قريباً'),
            radius: 50),
        Placed(box(55, 1775, 195, 1905), (context, s) {
          return Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: hasText
                  ? _send
                  : () => showRasilSnack(context, 'الرسائل الصوتية قريباً'),
              child: hasText
                  ? Image.asset('assets/images/send_icon.png', fit: BoxFit.contain)
                  : const SizedBox.expand(),
            ),
          );
        }),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.s});

  final ChatMessage m;
  final double s;

  @override
  Widget build(BuildContext context) {
    final fg = m.mine ? Colors.white : const Color(0xFF0B2350);
    final Widget body = m.voiceDuration != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.play_circle_fill_rounded,
                  size: 62 * s, color: RasilPalette.gold),
              SizedBox(width: 10 * s),
              for (var i = 0; i < 22; i++)
                Container(
                  width: 4 * s,
                  height: (14 + (i * 11 % 40)) * s,
                  margin: EdgeInsets.symmetric(horizontal: 2.5 * s),
                  decoration: BoxDecoration(
                    color: (i < 11 ? const Color(0xFF1F5A8C) : RasilPalette.gold)
                        .withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          )
        : Text(
            m.text,
            style: TextStyle(
              fontSize: 40 * s,
              height: 1.45,
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          );
    return Align(
      alignment:
          m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        margin: EdgeInsets.only(bottom: 26 * s),
        padding: EdgeInsets.fromLTRB(30 * s, 22 * s, 30 * s, 14 * s),
        constraints: BoxConstraints(maxWidth: 660 * s),
        decoration: BoxDecoration(
          gradient: m.mine ? RasilPalette.sentGradient : null,
          color: m.mine ? null : const Color(0xFFF1E6D6),
          borderRadius: BorderRadius.circular(46 * s),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            body,
            SizedBox(height: 6 * s),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  m.voiceDuration != null ? '${m.voiceDuration}  ${m.time}' : m.time,
                  style: TextStyle(
                    fontSize: 30 * s,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ),
                if (m.mine) ...[
                  SizedBox(width: 8 * s),
                  Icon(Icons.done_all_rounded,
                      size: 34 * s, color: Colors.white70),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

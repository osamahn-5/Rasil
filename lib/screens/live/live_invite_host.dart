import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/calls.dart' show rasilNavigatorKey;
import '../../services/chat_store.dart';
import '../../services/live_link.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'board_screen.dart';
import 'watch_screen.dart';

/// بيفتح شاشة الجلسة حسب نوعها.
Widget liveScreen(LiveLink link) => switch (link.kind) {
      LiveKind.board => BoardScreen(link: link),
      LiveKind.watch => WatchScreen(link: link, info: link.info),
    };

/// ليش سكّرت (للعرض).
String liveCloseText(String? why, String name) => switch (why) {
      'declined' => 'لم تُقبل الدعوة.',
      'busy' => 'لا يمكن البدء الآن: أحدكما في مكالمة أو جلسة أخرى.',
      'no_answer' => 'لم يصل رد. قد يكون رَسيل مغلقاً لدى $name أو بحاجة إلى تحديث.',
      'left' => 'انتهت الجلسة.',
      _ => 'تعذّر الاتصال. تحقق من الإنترنت وحاول مجدداً.',
    };

/// اسم الشخص للعرض. المحادثة المخفية ما بينكتب اسمها.
Future<String> livePeerName(String peer) async {
  try {
    final c = await ChatStore.contact(peer);
    if (c != null) return c.hidden ? 'محادثة مخفية' : c.title;
  } catch (_) {}
  return 'جهة اتصال';
}

/// شريط الدعوة فوق كل الشاشات (سبورة أو مشاهدة).
class LiveInviteHost extends StatefulWidget {
  const LiveInviteHost({super.key, required this.child});

  final Widget child;

  @override
  State<LiveInviteHost> createState() => _LiveInviteHostState();
}

class _LiveInviteHostState extends State<LiveInviteHost> with WidgetsBindingObserver {
  LiveInvite? _invite;
  String _name = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    LiveLink.pending.addListener(_onPending);
    _onPending();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LiveLink.pending.removeListener(_onPending);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // دعوة وصلت بإشعار والتطبيق بالخلفية
    if (s == AppLifecycleState.resumed) LiveLink.pullBackground();
  }

  Future<void> _onPending() async {
    final i = LiveLink.pending.value;
    if (i == null) {
      if (_invite != null && mounted) setState(() => _invite = null);
      return;
    }
    final name = await livePeerName(i.peer);
    if (!mounted || LiveLink.pending.value != i) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _invite = i;
      _name = name;
    });
  }

  Future<void> _accept(LiveInvite i) async {
    if (LiveLink.pending.value?.sid != i.sid) return; // البانر عم يختفي
    final nav = rasilNavigatorKey.currentState;
    if (nav == null) return;
    final link = await LiveLink.accept(i);
    if (link.state.value == LiveState.closed) {
      if (nav.mounted) showRasilSnack(nav.context, liveCloseText(link.closeReason, _name));
      return;
    }
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => liveScreen(link))));
  }

  @override
  Widget build(BuildContext context) {
    final i = _invite;
    return Stack(
      children: [
        widget.child,
        PositionedDirectional(
          top: 0,
          start: 0,
          end: 0,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (c, a) => SlideTransition(
              position: Tween(begin: const Offset(0, -1), end: Offset.zero)
                  .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
              child: c,
            ),
            child: i == null
                ? const SizedBox.shrink()
                : LiveInviteBanner(
                    key: ValueKey(i.sid),
                    name: _name,
                    kind: i.kind,
                    onAccept: () => _accept(i),
                    onDecline: () => LiveLink.decline(i),
                  ),
          ),
        ),
      ],
    );
  }
}

class LiveInviteBanner extends StatelessWidget {
  const LiveInviteBanner({
    super.key,
    required this.name,
    required this.kind,
    required this.onAccept,
    required this.onDecline,
  });

  final String name;
  final LiveKind kind;
  final VoidCallback onAccept, onDecline;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final board = kind == LiveKind.board;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Material(
              color: Colors.white,
              elevation: 10,
              shadowColor: const Color(0x66785A32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: const BorderSide(color: RasilPalette.gold, width: 1.2),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RasilPalette.goldGradient),
                            child: Icon(board ? Icons.draw_rounded : Icons.smart_display_rounded,
                                color: RasilPalette.goldText, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                                Text(board ? 'دعوة إلى السبورة المشتركة' : 'دعوة إلى المشاهدة معاً',
                                    style: t.bodyMedium),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: RasilButton(label: 'قبول', height: 46, onPressed: onAccept)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: RasilButton(
                                label: 'رفض', height: 46, kind: RasilButtonKind.ghost, onPressed: onDecline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

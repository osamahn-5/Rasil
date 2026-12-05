import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../services/calls.dart';

/// شاشة المكالمة (الدفعة ٣)، بشكل قريب من تيليغرام:
/// - الفيديو تبع الطرف التاني بكل الشاشة، وكاميرتي بمربع صغير بتقدر تسحبه.
/// - فوق: تصغير (نافذة صغيرة)، رموز التحقق الأربعة، المكبّر، ونقطة الطريق.
/// - بالنص: الاسم، خطوط جودة الشبكة، والعدّاد.
/// - تحت: قلب الكاميرا، الكاميرا، كتم، مشاركة الشاشة، وإنهاء.
/// - كبسة عالشاشة بالفيديو بتخبّي/بتبيّن الأزرار.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _calls = CallService.instance;
  Timer? _tick;
  Timer? _hide;
  bool _controls = true;
  bool _emojiOpen = false;
  Offset? _pipPos;

  @override
  void initState() {
    super.initState();
    _calls.state.addListener(_changed);
    _calls.pip.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _calls.state.value?.phase == CallPhase.active) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _hide?.cancel();
    _calls.state.removeListener(_changed);
    _calls.pip.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_calls.state.value == null) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  void _tap() {
    final s = _calls.state.value;
    if (s == null || !s.remoteVideo || s.phase != CallPhase.active) return;
    setState(() => _controls = !_controls);
    _hide?.cancel();
    if (_controls) {
      _hide = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _controls = false);
      });
    }
  }

  String _status(CallState s) => switch (s.phase) {
        CallPhase.outgoing => 'جارٍ الاتصال…',
        CallPhase.incoming => s.video ? 'مكالمة فيديو واردة' : 'مكالمة صوتية واردة',
        CallPhase.connecting => 'جارٍ الربط…',
        CallPhase.active => _timer(s.since),
        CallPhase.ended => s.note ?? 'انتهت المكالمة',
      };

  static String _timer(DateTime? since) {
    if (since == null) return '';
    final sec = DateTime.now().difference(since).inSeconds;
    final h = sec ~/ 3600;
    final m = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
    final ss = (sec % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$ss' : '$m:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final s = _calls.state.value;
    return PopScope(
      canPop: s == null || s.phase == CallPhase.ended,
      onPopInvokedWithResult: (didPop, _) {
        // زر الرجوع وسط مكالمة: نافذة صغيرة بدل ما تنقطع
        if (!didPop && s != null && s.phase == CallPhase.active) _calls.minimize();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1426),
        body: s == null ? const SizedBox.shrink() : (_calls.pip.value ? _pipView(s) : _body(context, s)),
      ),
    );
  }

  /// بالنافذة الصغيرة: الفيديو بس.
  Widget _pipView(CallState s) {
    if (s.remoteVideo) {
      return RTCVideoView(_calls.remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.call_rounded, color: Colors.white, size: 28),
          const SizedBox(height: 6),
          Text(s.title, style: const TextStyle(color: Colors.white, fontSize: 13)),
          Text(_timer(s.since), style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, CallState s) {
    final active = s.phase == CallPhase.active;
    final showRemote = s.remoteVideo && active;
    final showLocal = (s.camOn || s.sharing) && s.phase != CallPhase.ended && s.phase != CallPhase.incoming;
    final controls = _controls || !showRemote;
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    const pipW = 112.0;
    const pipH = 168.0;
    final pipPos = _pipPos ?? Offset(size.width - pipW - 16, size.height - pipH - pad.bottom - 150);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // الخلفية: فيديو الطرف التاني أو تدرّج
          if (showRemote)
            RTCVideoView(
              _calls.remoteRenderer,
              objectFit: s.remoteScreen
                  ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                  : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else if (showLocal && !active)
            Opacity(
              opacity: 0.6,
              child: RTCVideoView(
                _calls.localRenderer,
                mirror: !s.sharing,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2B4F9E), Color(0xFF15264A), Color(0xFF0B1426)],
                ),
              ),
            ),
          // تعتيم خفيف فوق وتحت لتنقرا الأزرار فوق الفيديو
          if (showRemote && controls)
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x88000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)],
                    stops: [0, 0.25, 0.7, 1],
                  ),
                ),
              ),
            ),
          // كاميرتي (مربع صغير بينسحب)
          if (showLocal && active)
            Positioned(
              left: pipPos.dx,
              top: pipPos.dy,
              width: pipW,
              height: pipH,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() {
                  final p = (_pipPos ?? pipPos) + d.delta;
                  _pipPos = Offset(
                    p.dx.clamp(8, size.width - pipW - 8),
                    p.dy.clamp(pad.top + 8, size.height - pipH - 8),
                  );
                }),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: s.sharing
                      ? Container(
                          color: const Color(0xFF15264A),
                          alignment: Alignment.center,
                          child: const Icon(Icons.screen_share_rounded, color: Colors.white70, size: 34),
                        )
                      : RTCVideoView(
                          _calls.localRenderer,
                          mirror: true,
                          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        ),
                ),
              ),
            ),
          // الشريط الفوقاني
          if (controls)
            Positioned(
              top: pad.top + 8,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  if (active)
                    IconButton(
                      tooltip: 'تصغير',
                      onPressed: _calls.minimize,
                      icon: const Icon(Icons.close_fullscreen_rounded, color: Colors.white),
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: Center(
                      child: s.emojis == null || !active
                          ? const SizedBox.shrink()
                          : GestureDetector(
                              onTap: () => setState(() => _emojiOpen = !_emojiOpen),
                              child: Text(s.emojis!.join(' '), style: const TextStyle(fontSize: 24)),
                            ),
                    ),
                  ),
                  if (s.relay != null && active) _RouteDot(relay: s.relay!),
                  if (active)
                    IconButton(
                      tooltip: 'مكبّر الصوت',
                      onPressed: _calls.toggleSpeaker,
                      icon: Icon(
                        s.speaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
                        color: Colors.white,
                      ),
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),
          // الاسم والحالة
          if (controls)
            Positioned(
              top: pad.top + (showRemote ? 70 : 110),
              left: 24,
              right: 24,
              child: Column(
                children: [
                  if (!showRemote) ...[
                    _Avatar(title: s.title),
                    const SizedBox(height: 18),
                  ],
                  Text(
                    s.title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (active) ...[
                        _Bars(bars: s.bars),
                        const SizedBox(width: 6),
                      ],
                      Text(_status(s), style: const TextStyle(color: Colors.white70, fontSize: 16)),
                    ],
                  ),
                  if (active && (s.bars <= 1 || s.weakVideo)) ...[
                    const SizedBox(height: 8),
                    _Pill(text: s.weakVideo ? 'تم إيقاف الفيديو مؤقتاً لضعف الشبكة' : 'الشبكة ضعيفة'),
                  ],
                  if (active && s.remoteScreen) ...[
                    const SizedBox(height: 8),
                    const _Pill(text: 'يشارك شاشته'),
                  ],
                  if (active && s.sharing) ...[
                    const SizedBox(height: 8),
                    const _Pill(text: 'أنت تشارك شاشتك'),
                  ],
                ],
              ),
            ),
          // بطاقة رموز التحقق
          if (_emojiOpen && s.emojis != null && active)
            Positioned(
              top: pad.top + 64,
              left: 32,
              right: 32,
              child: GestureDetector(
                onTap: () => setState(() => _emojiOpen = false),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                  decoration: BoxDecoration(
                    color: const Color(0xE6101A30),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(s.emojis!.join('  '), style: const TextStyle(fontSize: 40)),
                      const SizedBox(height: 12),
                      const Text(
                        'هذه المكالمة مشفّرة من طرف لطرف',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'إذا كانت الرموز نفسها على شاشة ${s.title}، فلا أحد بينكما ومكالمتكما آمنة.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // الأزرار
          if (controls)
            Positioned(
              left: 0,
              right: 0,
              bottom: pad.bottom + 24,
              child: _controlsRow(s),
            ),
        ],
      ),
    );
  }

  Widget _controlsRow(CallState s) {
    if (s.phase == CallPhase.ended) return const SizedBox(height: 90);
    if (s.phase == CallPhase.incoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _RoundButton(icon: Icons.call_end_rounded, color: const Color(0xFFE53935), label: 'رفض', onTap: _calls.decline),
          _RoundButton(
            icon: s.video ? Icons.videocam_rounded : Icons.call_rounded,
            color: const Color(0xFF2EAD5B),
            label: 'رد',
            onTap: _calls.accept,
          ),
        ],
      );
    }
    final active = s.phase == CallPhase.active;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (s.camOn && !s.sharing)
          _RoundButton(
            icon: Icons.cameraswitch_rounded,
            color: Colors.white,
            iconColor: const Color(0xFF0B1426),
            label: 'قلب',
            onTap: _calls.switchCamera,
          ),
        _RoundButton(
          icon: s.camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
          color: s.camOn ? Colors.white24 : Colors.white,
          iconColor: s.camOn ? Colors.white : const Color(0xFF0B1426),
          label: s.camOn ? 'إيقاف الفيديو' : 'الفيديو',
          onTap: _calls.toggleCamera,
        ),
        _RoundButton(
          icon: s.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
          color: s.muted ? Colors.white : Colors.white24,
          iconColor: s.muted ? const Color(0xFF0B1426) : Colors.white,
          label: s.muted ? 'إلغاء الكتم' : 'كتم',
          onTap: _calls.toggleMute,
        ),
        if (active)
          _RoundButton(
            icon: s.sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
            color: s.sharing ? Colors.white : Colors.white24,
            iconColor: s.sharing ? const Color(0xFF0B1426) : Colors.white,
            label: s.sharing ? 'إيقاف المشاركة' : 'مشاركة الشاشة',
            onTap: () async {
              final ok = await _calls.toggleScreenShare();
              if (!ok && mounted && !(_calls.state.value?.sharing ?? false)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('لم تبدأ مشاركة الشاشة')),
                );
              }
            },
          ),
        _RoundButton(icon: Icons.call_end_rounded, color: const Color(0xFFE53935), label: 'إنهاء', onTap: _calls.hangup),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final letter = title.replaceAll(RegExp(r'[+\s]'), '');
    return Container(
      width: 110,
      height: 110,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(colors: [Color(0xFF4F8DFF), Color(0xFF2F5FD0)]),
        boxShadow: [BoxShadow(color: const Color(0xFF2F7BFF).withValues(alpha: 0.4), blurRadius: 30)],
      ),
      child: Text(
        letter.isEmpty ? 'ر' : letter.characters.first,
        style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// خطوط جودة الشبكة (١..٤).
class _Bars extends StatelessWidget {
  const _Bars({required this.bars});

  final int bars;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 4; i++)
          Container(
            width: 3.5,
            height: 4.0 + i * 3,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(
              color: i <= bars ? Colors.white : Colors.white30,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    );
  }
}

/// نقطة الطريق: زرقا مباشر (WebRTC)، حمرا عبر الخادم (TURN).
class _RouteDot extends StatelessWidget {
  const _RouteDot({required this.relay});

  final bool relay;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: relay ? 'عبر الخادم' : 'مباشر',
      child: Container(
        width: 10,
        height: 10,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: relay ? const Color(0xFFE53935) : const Color(0xFF2F7BFF),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(14)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13)),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: 60, height: 60, child: Icon(icon, color: iconColor, size: 28)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

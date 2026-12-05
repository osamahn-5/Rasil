import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../services/calls.dart';

/// شاشة المكالمة (الدفعة ٣): واردة، صادرة، وشغّالة. صوت أو فيديو.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _calls = CallService.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _calls.state.addListener(_changed);
    // العدّاد
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _calls.state.value?.phase == CallPhase.active) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _calls.state.removeListener(_changed);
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
    return '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = _calls.state.value;
    return PopScope(
      canPop: s == null || s.phase == CallPhase.ended,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1426),
        body: s == null ? const SizedBox.shrink() : _body(context, s),
      ),
    );
  }

  Widget _body(BuildContext context, CallState s) {
    final showRemote = s.video && s.remoteVideo && s.phase == CallPhase.active;
    final showLocal = s.video && !s.cameraOff && s.phase != CallPhase.ended;
    final letter = s.title.replaceAll(RegExp(r'[+\s]'), '');
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showRemote)
          RTCVideoView(_calls.remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
        else
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF15264A), Color(0xFF0B1426)],
              ),
            ),
          ),
        // الكاميرا تبعي (صغيرة بالزاوية، أو كاملة قبل ما يرد)
        if (showLocal)
          showRemote
              ? PositionedDirectional(
                  top: 60,
                  end: 16,
                  width: 110,
                  height: 160,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: RTCVideoView(
                      _calls.localRenderer,
                      mirror: true,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                )
              : Opacity(
                  opacity: 0.55,
                  child: RTCVideoView(
                    _calls.localRenderer,
                    mirror: true,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
        // نقطة الطريق فوق يمين الشاشة: زرقا = مباشر بين الموبايلين (مجاني)،
        // حمرا = عبر خادم TURN (من باقة كلاود فلير)
        if (s.relay != null && s.phase == CallPhase.active)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 12,
            right: 16,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.relay! ? 'عبر الخادم' : 'مباشر',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: s.relay! ? const Color(0xFFE53935) : const Color(0xFF2F7BFF),
                    boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 40),
              if (!showRemote) ...[
                CircleAvatar(
                  radius: 52,
                  backgroundColor: const Color(0xFF2F7BFF),
                  child: Text(
                    letter.isEmpty ? 'ر' : letter.characters.first,
                    style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 18),
              ],
              Text(
                s.title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(_status(s), style: const TextStyle(color: Colors.white70, fontSize: 16)),
              const SizedBox(height: 6),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_rounded, size: 13, color: Color(0xFFC9A16A)),
                  SizedBox(width: 6),
                  Text('مشفّرة من طرف لطرف', style: TextStyle(color: Colors.white54, fontSize: 12)),
                ],
              ),
              const Spacer(),
              _controls(s),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ],
    );
  }

  Widget _controls(CallState s) {
    if (s.phase == CallPhase.ended) return const SizedBox(height: 72);
    if (s.phase == CallPhase.incoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _RoundButton(
            icon: Icons.call_end_rounded,
            color: const Color(0xFFD9443B),
            label: 'رفض',
            onTap: _calls.decline,
          ),
          _RoundButton(
            icon: s.video ? Icons.videocam_rounded : Icons.call_rounded,
            color: const Color(0xFF2EAD5B),
            label: 'رد',
            onTap: _calls.accept,
          ),
        ],
      );
    }
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _RoundButton(
              icon: s.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
              color: s.muted ? Colors.white : Colors.white24,
              iconColor: s.muted ? const Color(0xFF0B1426) : Colors.white,
              label: 'كتم',
              onTap: _calls.toggleMute,
              small: true,
            ),
            _RoundButton(
              icon: s.speaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
              color: s.speaker ? Colors.white : Colors.white24,
              iconColor: s.speaker ? const Color(0xFF0B1426) : Colors.white,
              label: 'مكبّر',
              onTap: _calls.toggleSpeaker,
              small: true,
            ),
            if (s.video) ...[
              _RoundButton(
                icon: s.cameraOff ? Icons.videocam_off_rounded : Icons.videocam_rounded,
                color: s.cameraOff ? Colors.white : Colors.white24,
                iconColor: s.cameraOff ? const Color(0xFF0B1426) : Colors.white,
                label: 'الكاميرا',
                onTap: _calls.toggleCamera,
                small: true,
              ),
              _RoundButton(
                icon: Icons.cameraswitch_rounded,
                color: Colors.white24,
                label: 'تبديل',
                onTap: _calls.switchCamera,
                small: true,
              ),
            ],
          ],
        ),
        const SizedBox(height: 24),
        _RoundButton(
          icon: Icons.call_end_rounded,
          color: const Color(0xFFD9443B),
          label: 'إنهاء',
          onTap: _calls.hangup,
        ),
      ],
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
    this.small = false,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 58.0 : 72.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, color: iconColor, size: small ? 26 : 32)),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}

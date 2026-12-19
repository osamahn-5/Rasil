import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../services/group_calls.dart';

/// شاشة المكالمة الجماعية (الدفعة ٦): شبكة مربعات، مربع لكل مشارك (كاميرته أو أول حرف
/// من اسمه)، ومربعي أنا. تحت: كتم، مكبّر، كاميرا، قلب الكاميرا، مغادرة.
/// الرنين: «انضمام» أو «تجاهل» (التجاهل ما بيبعت شي، والمكالمة بتكمّل للباقيين).
class GroupCallScreen extends StatefulWidget {
  const GroupCallScreen({super.key});

  @override
  State<GroupCallScreen> createState() => _GroupCallScreenState();
}

class _GroupCallScreenState extends State<GroupCallScreen> {
  final _calls = GroupCallService.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _calls.state.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _calls.state.value?.phase == GroupCallPhase.active) setState(() {});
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

  static String _timer(DateTime? since) {
    if (since == null) return '';
    final sec = DateTime.now().difference(since).inSeconds;
    final m = (sec % 3600) ~/ 60;
    final h = sec ~/ 3600;
    final ss = (sec % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }

  static String _letter(String name) {
    final s = name.replaceAll(RegExp(r'[+\s]'), '');
    return s.isEmpty ? 'ر' : s.characters.first;
  }

  Widget _tile({required String name, RTCVideoRenderer? renderer, bool video = false, bool mirror = false, bool waiting = false}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        color: const Color(0xFF17264A),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video && renderer != null)
              RTCVideoView(renderer, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
            else
              Center(
                child: CircleAvatar(
                  radius: 34,
                  backgroundColor: const Color(0xFF2F7BFF),
                  child: Text(_letter(name),
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                ),
              ),
            PositionedDirectional(
              start: 8,
              bottom: 8,
              end: 8,
              child: Row(
                children: [
                  if (waiting) ...[
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: Colors.white70),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, shadows: [
                        Shadow(color: Colors.black54, blurRadius: 4),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap, {bool on = false, Color? color}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color ?? (on ? Colors.white : Colors.white.withValues(alpha: 0.14)),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 58,
              height: 58,
              child: Icon(icon, color: on && color == null ? const Color(0xFF0E1C3D) : Colors.white, size: 26),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _calls.state.value;
    if (s == null) return const Scaffold(backgroundColor: Color(0xFF0E1C3D));
    final ringing = s.phase == GroupCallPhase.ringing;
    final status = switch (s.phase) {
      GroupCallPhase.ringing => s.by != null
          ? '${s.by} بدأ ${s.video ? 'مكالمة فيديو' : 'مكالمة'} جماعية'
          : 'مكالمة جماعية',
      GroupCallPhase.joining => 'جارٍ الانضمام…',
      GroupCallPhase.active =>
        s.peers.isEmpty ? 'بانتظار انضمام الآخرين… · ${_timer(s.since)}' : '${s.peers.length + 1} مشاركين · ${_timer(s.since)}',
      GroupCallPhase.ended => s.note ?? 'انتهت المكالمة',
    };
    final tiles = <Widget>[
      _tile(name: 'أنت', renderer: _calls.localRenderer, video: s.camOn, mirror: true),
      for (final p in s.peers)
        _tile(name: p.name, renderer: p.renderer, video: p.cam && p.connected, waiting: !p.connected),
    ];
    final cols = tiles.length <= 1 ? 1 : (tiles.length <= 4 ? 2 : 3);
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1C3D),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Column(
                  children: [
                    Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(status, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 4),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_rounded, size: 13, color: Colors.white54),
                        SizedBox(width: 4),
                        Text('مشفّرة من طرف لطرف', style: TextStyle(color: Colors.white54, fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ringing || s.phase == GroupCallPhase.ended
                    ? Center(
                        child: CircleAvatar(
                          radius: 56,
                          backgroundColor: const Color(0xFF2F7BFF),
                          child: Icon(s.video ? Icons.videocam_rounded : Icons.groups_rounded, color: Colors.white, size: 54),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(12),
                        child: GridView.count(
                          crossAxisCount: cols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: cols == 1 ? 0.75 : 0.8,
                          children: tiles,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                child: ringing
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _btn(Icons.close_rounded, 'تجاهل', () => _calls.dismiss(), color: const Color(0xFFB3423A)),
                          _btn(Icons.call_rounded, 'انضمام', () async {
                            final err = await _calls.join(s.g, s.title, video: false);
                            if (err != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                            }
                          }, color: const Color(0xFF2EA86B)),
                        ],
                      )
                    : s.phase == GroupCallPhase.ended
                        ? const SizedBox(height: 80)
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _btn(s.muted ? Icons.mic_off_rounded : Icons.mic_rounded, 'كتم', _calls.toggleMute, on: s.muted),
                              _btn(s.speaker ? Icons.volume_up_rounded : Icons.hearing_rounded, 'مكبّر',
                                  () => _calls.toggleSpeaker(), on: s.speaker),
                              _btn(s.camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded, 'الكاميرا',
                                  () => _calls.toggleCamera(), on: s.camOn),
                              if (s.camOn) _btn(Icons.cameraswitch_rounded, 'قلب', () => _calls.switchCamera()),
                              _btn(Icons.call_end_rounded, 'مغادرة', () => _calls.hangup(), color: const Color(0xFFB3423A)),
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

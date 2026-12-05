import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/session.dart';
import 'connection.dart';
import 'server_check.dart' show kServerUrl;

/// مفتاح التنقل العام (لنفتح شاشة المكالمة من أي مكان).
final GlobalKey<NavigatorState> rasilNavigatorKey = GlobalKey<NavigatorState>();

enum CallPhase { outgoing, incoming, connecting, active, ended }

class CallState {
  const CallState({
    required this.peer,
    required this.title,
    required this.video,
    required this.phase,
    this.since,
    this.muted = false,
    this.speaker = false,
    this.cameraOff = false,
    this.remoteVideo = false,
    this.relay,
    this.note,
  });

  final String peer;
  final String title;
  final bool video;
  final CallPhase phase;

  /// إمتى صارت المكالمة شغّالة (للعدّاد).
  final DateTime? since;
  final bool muted;
  final bool speaker;
  final bool cameraOff;
  final bool remoteVideo;

  /// الطريق: null = لسا ما عرفنا، false = مباشر بين الموبايلين (WebRTC، مجاني)،
  /// true = عبر خادم TURN (من باقة كلاود فلير).
  final bool? relay;

  /// سبب الانتهاء (للعرض).
  final String? note;

  CallState copy({
    CallPhase? phase,
    DateTime? since,
    bool? muted,
    bool? speaker,
    bool? cameraOff,
    bool? remoteVideo,
    bool? relay,
    String? note,
  }) =>
      CallState(
        peer: peer,
        title: title,
        video: video,
        phase: phase ?? this.phase,
        since: since ?? this.since,
        muted: muted ?? this.muted,
        speaker: speaker ?? this.speaker,
        cameraOff: cameraOff ?? this.cameraOff,
        remoteVideo: remoteVideo ?? this.remoteVideo,
        relay: relay ?? this.relay,
        note: note ?? this.note,
      );
}

/// المكالمات (الدفعة ٣): صوت وفيديو بين موبايلين عبر WebRTC.
///
/// الأمان:
/// - الصوت والصورة مشفّرين بين الموبايلين (DTLS-SRTP، إجباري بـ WebRTC).
/// - «إشارات» المكالمة (العرض والجواب، وفيها مفاتيح DTLS وعناوين الشبكة) بتنشفّر
///   بجلسة سيغنال نفسها (Kotlin: seal/open)، فالسيرفر ما بيقدر يقراها ولا يبدّلها
///   (يعني ما بيقدر يحط حالو بالنص ويتنصّت).
/// - بس جهات الاتصال بيقدروا يرنّوا (السيرفر بيرفض الغريب والمحظور).
///
/// الاستهلاك:
/// - الإشارات: ٣ رسائل تقريباً لكل مكالمة (عرض، جواب، إنهاء). منجمع كل عناوين الشبكة
///   مع العرض/الجواب بدل ما نبعتها وحدة وحدة.
/// - الصوت والصورة مباشرة بين الموبايلين (ما بيمرقوا بالسيرفر). إذا الشبكة ما بتسمح،
///   بيمرقوا عبر TURN تبع كلاود فلير (أول ١٠٠٠ غيغا بالشهر مجانية)، وبيضلّوا مشفّرين.
class CallService {
  CallService._();

  static final CallService instance = CallService._();

  static const _media = MethodChannel('app.rasil/media');
  static const _ringFor = Duration(seconds: 45);

  final ValueNotifier<CallState?> state = ValueNotifier(null);

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersReady = false;

  RTCPeerConnection? _pc;
  MediaStream? _local;
  String? _cid;
  String? _offerSdp;
  Timer? _ringTimer;
  Timer? _lostTimer;
  Timer? _statsTimer;
  List<Map<String, dynamic>>? _ice;
  Completer<void>? _gathered;
  DateTime? _iceAt;
  bool _screenOpen = false;

  /// بتنفتح شاشة المكالمة (بتنحط من التطبيق).
  Widget Function()? screenBuilder;

  // ───────────── أدوات ─────────────

  String _newCid() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _ring(bool on) async {
    try {
      await _media.invokeMethod('ring', {'on': on});
    } catch (_) {}
  }

  Future<void> _lockScreen(bool on) async {
    try {
      await _media.invokeMethod('callScreen', {'on': on});
    } catch (_) {}
  }

  Future<void> _log(String peer, String text) async {
    try {
      await _media.invokeMethod('callLog', {'peer': peer, 'text': text});
    } catch (_) {}
  }

  /// بيشفّر الإشارة وبيبعتها. false إذا ما في اتصال أو ما في جلسة.
  Future<bool> _send(String peer, Map<String, Object?> sig, {bool ring = false, bool end = false}) async {
    String? body;
    try {
      body = await _media.invokeMethod<String>('seal', {'peer': peer, 'json': jsonEncode(sig)});
    } catch (_) {}
    if (body == null) return false;
    // الاتصال لسا عم يرجع (فتحنا التطبيق من إشعار المكالمة): منستنّى لحد ١٠ ثواني
    if (!RasilConnection.instance.isOnline) {
      RasilConnection.instance.wake();
      final until = DateTime.now().add(const Duration(seconds: 10));
      while (!RasilConnection.instance.isOnline && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    return RasilConnection.instance.send({
      't': 'call',
      'to': peer,
      'body': body,
      if (ring) 'ring': true,
      if (end) 'end': true,
    });
  }

  Future<List<Map<String, dynamic>>> _iceServers() async {
    final cached = _ice;
    if (cached != null && _iceAt != null && DateTime.now().difference(_iceAt!) < const Duration(minutes: 50)) {
      return cached;
    }
    const fallback = [
      {
        'urls': ['stun:stun.cloudflare.com:3478'],
      },
    ];
    final creds = await AppSession.credentials();
    if (creds == null) return fallback;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('$kServerUrl/v1/turn'));
      req.headers.set('authorization', 'Basic ${base64Encode(utf8.encode('${creds.accountId}:${creds.secret}'))}');
      final res = await req.close().timeout(const Duration(seconds: 10));
      final data = jsonDecode(await res.transform(utf8.decoder).join());
      if (data is Map && data['iceServers'] is List) {
        final list = [
          for (final s in data['iceServers'] as List)
            if (s is Map) Map<String, dynamic>.from(s),
        ];
        if (list.isNotEmpty) {
          _ice = list;
          _iceAt = DateTime.now();
          return list;
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return fallback;
  }

  Future<void> _initRenderers() async {
    if (_renderersReady) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersReady = true;
  }

  /// الميكروفون (والكاميرا) + الاتصال بين الموبايلين.
  Future<void> _setup(bool video) async {
    await _initRenderers();
    final local = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': video
          ? {
              'facingMode': 'user',
              // «مثالي» مش «إجباري»: الكاميرا بتاخد أقرب شي بتدعمه (إذا ما بتدعم ٦٠
              // إطار بتاخد ٣٠). 720p هي الأعلى، وWebRTC بينزّل لحاله إذا النت ضعف.
              'width': 1280,
              'height': 720,
              'frameRate': 60,
            }
          : false,
    });
    _local = local;
    localRenderer.srcObject = video ? local : null;
    final pc = await createPeerConnection({
      'iceServers': await _iceServers(),
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    _pc = pc;
    final gathered = Completer<void>();
    _gathered = gathered;
    pc.onIceGatheringState = (g) {
      if (g == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    for (final t in local.getTracks()) {
      await pc.addTrack(t, local);
    }
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) {
        remoteRenderer.srcObject = e.streams.first;
        if (e.track.kind == 'video') {
          final s = state.value;
          if (s != null) state.value = s.copy(remoteVideo: true);
        }
      }
    };
    pc.onConnectionState = (c) {
      final s = state.value;
      if (s == null) return;
      switch (c) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _lostTimer?.cancel();
          if (s.phase != CallPhase.active) {
            state.value = s.copy(phase: CallPhase.active, since: DateTime.now());
          }
          _watchRoute();
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          // ممكن يرجع لحاله (تبدّلت الشبكة): منستنّى شوي
          _lostTimer?.cancel();
          _lostTimer = Timer(const Duration(seconds: 12), () => _finish('انقطع الاتصال', notify: true));
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _finish('تعذّر الاتصال', notify: true);
        default:
          break;
      }
    };
    // الصوت: سمّاعة الأذن للصوت، والمكبّر للفيديو
    try {
      await Helper.setSpeakerphoneOn(video);
    } catch (_) {}
    final s = state.value;
    if (s != null) state.value = s.copy(speaker: video);
  }

  /// منستنّى نجمع عناوين الشبكة (٣ ثواني بالكتير) لنبعتهن كلهن مع العرض/الجواب.
  Future<String> _gatheredSdp() async {
    final pc = _pc!;
    final done = _gathered;
    if (done != null) await done.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    final d = await pc.getLocalDescription();
    return _tuneAudio(d?.sdp ?? '');
  }

  /// منحط H.264 أول بقائمة ترميزات الفيديو. إذا الموبايل ما عنده مرمّز H.264
  /// بالقطعة، أصلاً ما بيطلع بالقائمة، فبيضل VP8 (ما في خطر).
  static String _preferH264(String sdp) {
    final lines = sdp.split('\r\n');
    final h264 = <String>{};
    for (final l in lines) {
      final m = RegExp(r'^a=rtpmap:(\d+) H264/90000', caseSensitive: false).firstMatch(l);
      if (m != null) h264.add(m.group(1)!);
    }
    if (h264.isEmpty) return sdp;
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].startsWith('m=video ')) continue;
      final parts = lines[i].split(' ');
      if (parts.length <= 3) continue;
      final head = parts.sublist(0, 3);
      final pts = parts.sublist(3);
      final first = pts.where(h264.contains).toList();
      final rest = pts.where((p) => !h264.contains(p)).toList();
      lines[i] = [...head, ...first, ...rest].join(' ');
    }
    return lines.join('\r\n');
  }

  /// صوت Opus بأفضل جودة للمكالمات: لحد ٤٠ كيلوبت، مع تصحيح الأخطاء (FEC) لما
  /// النت يقطّع. هالإعداد بيقول للطرف التاني كيف يبعتلي.
  static String _tuneAudio(String sdp) {
    final m = RegExp(r'a=rtpmap:(\d+) opus/48000', caseSensitive: false).firstMatch(sdp);
    if (m == null) return sdp;
    final pt = m.group(1)!;
    final lines = sdp.split('\r\n');
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('a=fmtp:$pt ')) {
        final params = <String, String>{};
        for (final kv in lines[i].substring('a=fmtp:$pt '.length).split(';')) {
          final p = kv.trim();
          if (p.isEmpty) continue;
          final eq = p.indexOf('=');
          if (eq > 0) params[p.substring(0, eq)] = p.substring(eq + 1);
        }
        params['useinbandfec'] = '1';
        params['maxaveragebitrate'] = '40000';
        params['stereo'] = '0';
        lines[i] = 'a=fmtp:$pt ${params.entries.map((e) => '${e.key}=${e.value}').join(';')}';
      }
    }
    return lines.join('\r\n');
  }

  // ───────────── الطريق (مباشر أو TURN) والجودة ─────────────

  /// كل ٤ ثواني منشوف المكالمة ماشية مباشرة ولا عبر TURN، ومنظبط الجودة:
  /// - مباشر (مجاني): فيديو لحد 720p و٦٠ إطار (إذا الكاميرا بتدعم) و٣٫٥ ميغابت،
  ///   وWebRTC بيخفّف ويقوّي لحاله لحظة بلحظة حسب سرعة النت عند الطرفين.
  /// - عبر TURN (من الباقة): الصوت متل ما هو (أهم شي)، والفيديو بيضل 720p بس
  ///   لحد ٩٠٠ كيلوبت و٢٤ إطار، و«حافظ عالدقة»: إذا النت ضعف بتنزل الإطارات مش الدقة.
  ///   تقريباً ٦٨ ميغا لكل ١٠ دقايق بكل اتجاه.
  void _watchRoute() {
    _statsTimer?.cancel();
    _checkRoute();
    _statsTimer = Timer.periodic(const Duration(seconds: 4), (_) => _checkRoute());
  }

  bool? _appliedRelay;

  Future<void> _checkRoute() async {
    final pc = _pc;
    final s = state.value;
    if (pc == null || s == null || s.phase == CallPhase.ended) return;
    bool? relay;
    try {
      final stats = await pc.getStats();
      final byId = {for (final r in stats) r.id: r};
      String? pairId;
      for (final r in stats) {
        if (r.type == 'transport' && r.values['selectedCandidatePairId'] is String) {
          pairId = r.values['selectedCandidatePairId'] as String;
        }
      }
      StatsReport? pair = pairId == null ? null : byId[pairId];
      if (pair == null) {
        for (final r in stats) {
          final v = r.values;
          if (r.type == 'candidate-pair' &&
              '${v['state']}' == 'succeeded' &&
              ('${v['nominated']}' == 'true' || '${v['selected']}' == 'true')) {
            pair = r;
            break;
          }
        }
      }
      if (pair != null) {
        final local = byId['${pair.values['localCandidateId']}'];
        final remote = byId['${pair.values['remoteCandidateId']}'];
        relay = '${local?.values['candidateType']}' == 'relay' || '${remote?.values['candidateType']}' == 'relay';
      }
    } catch (_) {}
    if (relay == null) return;
    final now = state.value;
    if (now != null && now.relay != relay) state.value = now.copy(relay: relay);
    if (_appliedRelay != relay) {
      _appliedRelay = relay;
      await _applyQuality(relay);
    }
  }

  Future<void> _applyQuality(bool relay) async {
    final pc = _pc;
    if (pc == null) return;
    try {
      for (final sender in await pc.getSenders()) {
        final kind = sender.track?.kind;
        if (kind == null) continue;
        final p = sender.parameters;
        if (kind == 'video') {
          p.degradationPreference =
              relay ? RTCDegradationPreference.MAINTAIN_RESOLUTION : RTCDegradationPreference.BALANCED;
        }
        final enc = p.encodings;
        if (enc == null || enc.isEmpty) continue;
        for (final e in enc) {
          if (kind == 'audio') {
            // الصوت دايماً بأفضل جودة وأعلى أولوية
            e.maxBitrate = 48000;
            e.priority = RTCPriorityType.high;
          } else {
            e.maxBitrate = relay ? 900000 : 3500000;
            e.maxFramerate = relay ? 24 : 60;
            e.scaleResolutionDownBy = 1.0;
            e.priority = RTCPriorityType.low;
          }
        }
        await sender.setParameters(p);
      }
    } catch (_) {}
  }

  void _openScreen() {
    if (_screenOpen) return;
    final nav = rasilNavigatorKey.currentState;
    final b = screenBuilder;
    if (nav == null || b == null) return;
    _screenOpen = true;
    nav.push(MaterialPageRoute<void>(builder: (_) => b())).whenComplete(() => _screenOpen = false);
  }

  // ───────────── مكالمة صادرة ─────────────

  Future<void> start(String peer, String title, {required bool video}) async {
    if (state.value != null) return;
    if (!RasilConnection.instance.isOnline) {
      state.value = CallState(peer: peer, title: title, video: video, phase: CallPhase.ended, note: 'لا يوجد اتصال بالخادم');
      _openScreen();
      _clearSoon();
      return;
    }
    final cid = _newCid();
    _cid = cid;
    state.value = CallState(peer: peer, title: title, video: video, phase: CallPhase.outgoing);
    await _lockScreen(true);
    _openScreen();
    try {
      await _setup(video);
      final raw = await _pc!.createOffer({});
      // H.264 أول: أغلب الموبايلات إلها مرمّز H.264 بالقطعة نفسها (أسرع وأوفر بطارية)
      final offer = RTCSessionDescription(_preferH264(raw.sdp ?? ''), raw.type);
      await _pc!.setLocalDescription(offer);
      final sdp = await _gatheredSdp();
      if (_cid != cid) return; // انلغت بالنص
      final ok = await _send(peer, {'k': 'offer', 'cid': cid, 'sdp': sdp, 'video': video}, ring: true);
      if (!ok) {
        await _finish('تعذّر بدء المكالمة');
        return;
      }
      _ringTimer?.cancel();
      _ringTimer = Timer(_ringFor, () {
        if (state.value?.phase == CallPhase.outgoing) {
          _send(peer, {'k': 'end', 'cid': cid, 'why': 'timeout'}, end: true);
          _finish('لم يتم الرد', log: '📞 مكالمة لم يُرد عليها');
        }
      });
    } catch (_) {
      await _finish('تعذّر الوصول إلى الميكروفون أو الكاميرا');
    }
  }

  // ───────────── إشارات واصلة ─────────────

  /// إشارة مشفّرة وصلت عبر الاتصال: منفكّها (Kotlin) ومنتصرّف.
  Future<void> onFrame(String from, String body) async {
    String? plain;
    try {
      plain = await _media.invokeMethod<String>('open', {'from': from, 'body': body});
    } catch (_) {}
    if (plain == null) return;
    try {
      final sig = jsonDecode(plain);
      if (sig is Map<String, dynamic>) await onSignal(from, sig, title: null);
    } catch (_) {}
  }

  Future<void> onSignal(String from, Map<String, dynamic> sig, {String? title, bool accept = false}) async {
    final k = sig['k'];
    final cid = sig['cid'];
    if (cid is! String) return;
    final s = state.value;
    switch (k) {
      case 'offer':
        if (s != null && s.phase != CallPhase.ended) {
          // مشغول بمكالمة تانية
          if (_cid != cid) await _send(from, {'k': 'busy', 'cid': cid}, end: true);
          return;
        }
        _cid = cid;
        _offerSdp = sig['sdp'] as String?;
        state.value = CallState(
          peer: from,
          title: title ?? await _titleOf(from),
          video: sig['video'] == true,
          phase: CallPhase.incoming,
        );
        await _lockScreen(true);
        _openScreen();
        if (accept) {
          await this.accept();
          return;
        }
        await _ring(true);
        _ringTimer?.cancel();
        _ringTimer = Timer(_ringFor, () {
          if (state.value?.phase == CallPhase.incoming) _finish('مكالمة فائتة', log: '📞 مكالمة فائتة');
        });
      case 'answer':
        if (_cid != cid || s == null || s.peer != from || s.phase != CallPhase.outgoing) return;
        _ringTimer?.cancel();
        state.value = s.copy(phase: CallPhase.connecting);
        try {
          await _pc?.setRemoteDescription(RTCSessionDescription(sig['sdp'] as String? ?? '', 'answer'));
        } catch (_) {
          await _finish('تعذّر الاتصال', notify: true);
        }
      case 'busy':
        if (_cid == cid && s?.peer == from) await _finish('الخط مشغول', log: '📞 الخط مشغول');
      case 'end':
        if (_cid != cid || s?.peer != from) return;
        final missed = s?.phase == CallPhase.incoming;
        final why = sig['why'];
        await _finish(
          why == 'declined' ? 'تم رفض المكالمة' : 'انتهت المكالمة',
          log: missed ? '📞 مكالمة فائتة' : (why == 'declined' && s?.phase == CallPhase.outgoing ? '📞 مكالمة مرفوضة' : null),
        );
    }
  }

  Future<String> _titleOf(String peer) async {
    try {
      final m = await const MethodChannel('app.rasil/chat').invokeMethod<Map<Object?, Object?>>('contact', {'peer': peer});
      final n = (m?['name'] as String?)?.trim() ?? '';
      if (n.isNotEmpty) return n;
      return (m?['phone'] as String?) ?? 'مستخدم رَسيل';
    } catch (_) {
      return 'مستخدم رَسيل';
    }
  }

  /// السيرفر رفض الإشارة (مثلاً مش من جهات اتصاله).
  void onError(String to, String error) {
    final s = state.value;
    if (s == null || s.peer != to) return;
    _finish(error == 'not_contact' ? 'يمكنك الاتصال بجهات اتصالك فقط' : 'تعذّر الاتصال');
  }

  // ───────────── أزرار ─────────────

  Future<void> accept() async {
    final s = state.value;
    final cid = _cid;
    if (s == null || s.phase != CallPhase.incoming || cid == null) return;
    _ringTimer?.cancel();
    await _ring(false);
    state.value = s.copy(phase: CallPhase.connecting);
    try {
      await _setup(s.video);
      await _pc!.setRemoteDescription(RTCSessionDescription(_offerSdp ?? '', 'offer'));
      final answer = await _pc!.createAnswer({});
      await _pc!.setLocalDescription(answer);
      final sdp = await _gatheredSdp();
      final ok = await _send(s.peer, {'k': 'answer', 'cid': cid, 'sdp': sdp});
      if (!ok) await _finish('تعذّر الاتصال');
    } catch (_) {
      await _finish('تعذّر الوصول إلى الميكروفون أو الكاميرا', notify: true);
    }
  }

  Future<void> decline() async {
    final s = state.value;
    final cid = _cid;
    if (s == null || cid == null) return;
    await _send(s.peer, {'k': 'end', 'cid': cid, 'why': 'declined'}, end: true);
    await _finish('تم رفض المكالمة', log: '📞 مكالمة مرفوضة');
  }

  Future<void> hangup() async {
    final s = state.value;
    final cid = _cid;
    if (s == null) return;
    if (cid != null) await _send(s.peer, {'k': 'end', 'cid': cid, 'why': 'hangup'}, end: true);
    await _finish('انتهت المكالمة');
  }

  void toggleMute() {
    final s = state.value;
    if (s == null) return;
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = s.muted;
    }
    state.value = s.copy(muted: !s.muted);
  }

  Future<void> toggleSpeaker() async {
    final s = state.value;
    if (s == null) return;
    try {
      await Helper.setSpeakerphoneOn(!s.speaker);
    } catch (_) {}
    state.value = s.copy(speaker: !s.speaker);
  }

  void toggleCamera() {
    final s = state.value;
    if (s == null || !s.video) return;
    for (final t in _local?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = s.cameraOff;
    }
    state.value = s.copy(cameraOff: !s.cameraOff);
  }

  Future<void> switchCamera() async {
    final tracks = _local?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (_) {}
  }

  // ───────────── النهاية ─────────────

  Future<void> _finish(String note, {String? log, bool notify = false}) async {
    final s = state.value;
    if (s == null || s.phase == CallPhase.ended) return;
    final cid = _cid;
    _cid = null;
    _ringTimer?.cancel();
    _lostTimer?.cancel();
    _statsTimer?.cancel();
    _appliedRelay = null;
    await _ring(false);
    if (notify && cid != null) {
      await _send(s.peer, {'k': 'end', 'cid': cid, 'why': 'failed'}, end: true);
    }
    // سطر بالمحادثة: المدة إذا انحكت، وإلا السبب
    final since = s.since;
    final text = log ??
        (since != null
            ? '${s.video ? '🎥 مكالمة فيديو' : '📞 مكالمة صوتية'} · ${_dur(DateTime.now().difference(since))}'
            : null);
    if (text != null) await _log(s.peer, text);
    state.value = s.copy(phase: CallPhase.ended, note: note);
    await _cleanup();
    _clearSoon();
  }

  void _clearSoon() {
    Timer(const Duration(milliseconds: 1500), () {
      if (state.value?.phase == CallPhase.ended) {
        state.value = null;
        _lockScreen(false);
      }
    });
  }

  Future<void> _cleanup() async {
    try {
      for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _local?.dispose();
    } catch (_) {}
    _local = null;
    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;
    _offerSdp = null;
    if (_renderersReady) {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    }
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {}
  }

  static String _dur(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final ss = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }
}

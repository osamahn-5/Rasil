import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/session.dart';
import 'calls.dart';
import 'chat_store.dart';
import 'connection.dart';
import 'server_check.dart' show kServerUrl;

/// مشارك بالمكالمة الجماعية.
class GroupCallPeer {
  GroupCallPeer(this.id);

  final String id;
  String name = 'عضو';
  RTCPeerConnection? pc;
  final RTCVideoRenderer renderer = RTCVideoRenderer();
  bool rendererReady = false;
  bool connected = false;

  /// فاتح كاميرته.
  bool cam = false;

  /// منستنّى نجمع عناوين الشبكة قبل العرض/الجواب.
  Completer<void>? gathered;
  Timer? lost;
  RTCRtpSender? videoSender;
}

/// مكالمة جماعية شغّالة بمجموعة (للشريط «انضمام» بالمحادثة).
class ActiveGroupCall {
  const ActiveGroupCall({required this.g, required this.cid, this.by, this.video = false, this.at = 0});

  final String g;
  final String cid;
  final String? by;
  final bool video;
  final int at;
}

enum GroupCallPhase { ringing, joining, active, ended }

class GroupCallState {
  const GroupCallState({
    required this.g,
    required this.title,
    required this.phase,
    this.cid,
    this.video = false,
    this.by,
    this.muted = false,
    this.speaker = true,
    this.camOn = false,
    this.since,
    this.note,
    this.peers = const [],
  });

  final String g;
  final String title;
  final GroupCallPhase phase;
  final String? cid;
  final bool video;

  /// مين بلّش المكالمة (للرنين).
  final String? by;
  final bool muted;
  final bool speaker;
  final bool camOn;
  final DateTime? since;
  final String? note;

  /// المشاركين (غيري)، بالترتيب.
  final List<GroupCallPeer> peers;

  GroupCallState copy({
    GroupCallPhase? phase,
    String? cid,
    bool? muted,
    bool? speaker,
    bool? camOn,
    DateTime? since,
    String? note,
    List<GroupCallPeer>? peers,
  }) =>
      GroupCallState(
        g: g,
        title: title,
        phase: phase ?? this.phase,
        cid: cid ?? this.cid,
        video: video,
        by: by,
        muted: muted ?? this.muted,
        speaker: speaker ?? this.speaker,
        camOn: camOn ?? this.camOn,
        since: since ?? this.since,
        note: note ?? this.note,
        peers: peers ?? this.peers,
      );
}

/// المكالمات الجماعية (الدفعة ٦): مباشرة بين الموبايلات، كل اتنين بخط WebRTC، لحد ٨.
///
/// الأمان:
/// - الصوت والصورة مشفّرين بين كل موبايلين (DTLS-SRTP)، وما في سيرفر وسيط بيفكّهم.
/// - الإشارات (العروض والأجوبة، وفيها مفاتيح DTLS) مشفّرة بجلسة سيغنال الثنائية مع كل
///   مشارك، فالسيرفر ما بيقدر يقراها ولا يبدّلها.
/// - السيرفر بيعرف بس مين بالمكالمة هلأ، وما بيقبل إشارات إلا بين أعضاء فيها.
///
/// الاستهلاك:
/// - الصوت والصورة ما بيمرقوا بالسيرفر (إلا عبر TURN إذا الشبكة ما بتسمح بالمباشر).
/// - الإشارات: عرض وجواب لكل اتنين، و«لسا هون» كل ٣٠ ثانية لكل مشارك.
/// - الفيديو بينزل كل ما زاد العدد (كل موبايل بيبعت لكل الباقيين)، لحتى ما يختنق النت.
class GroupCallService {
  GroupCallService._();

  static final GroupCallService instance = GroupCallService._();

  static const maxPeople = 8;
  static const _ringFor = Duration(seconds: 45);
  static const _beatEvery = Duration(seconds: 30);
  static const _media = MethodChannel('app.rasil/media');

  final ValueNotifier<GroupCallState?> state = ValueNotifier(null);

  /// المكالمات الشغّالة بالمجموعات (لشريط «انضمام»).
  final ValueNotifier<Map<String, ActiveGroupCall>> calls = ValueNotifier(const {});

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  bool _localReady = false;
  MediaStream? _local;
  MediaStreamTrack? _camTrack;
  final Map<String, GroupCallPeer> _peers = {};
  Timer? _beat;
  Timer? _ringTimer;
  List<Map<String, dynamic>>? _ice;
  DateTime? _iceAt;
  bool _screenOpen = false;
  final Map<String, Completer<Map<String, dynamic>>> _waiting = {};
  int _rid = 0;

  /// بتنفتح شاشة المكالمة الجماعية (بتنحط من التطبيق).
  Widget Function()? screenBuilder;

  bool get inCall => state.value != null && state.value!.phase != GroupCallPhase.ended;

  // ───────────── أدوات ─────────────

  void _publish() {
    final s = state.value;
    if (s == null) return;
    state.value = s.copy(peers: _peers.values.toList());
  }

  void _setCall(ActiveGroupCall? c, String g) {
    final m = Map<String, ActiveGroupCall>.of(calls.value);
    if (c == null) {
      m.remove(g);
    } else {
      m[g] = c;
    }
    calls.value = m;
  }

  Future<Map<String, dynamic>> _ask(Map<String, dynamic> msg) async {
    final rid = 'c${DateTime.now().microsecondsSinceEpoch}-${_rid++}';
    msg['rid'] = rid;
    final c = Completer<Map<String, dynamic>>();
    _waiting[rid] = c;
    if (!RasilConnection.instance.send(msg)) {
      _waiting.remove(rid);
      return {'ok': false, 'error': 'offline'};
    }
    try {
      return await c.future.timeout(const Duration(seconds: 20), onTimeout: () => {'ok': false, 'error': 'timeout'});
    } finally {
      _waiting.remove(rid);
    }
  }

  void _openScreen() {
    if (_screenOpen) return;
    final nav = rasilNavigatorKey.currentState;
    final b = screenBuilder;
    if (nav == null || b == null) return;
    _screenOpen = true;
    nav.push(MaterialPageRoute<void>(builder: (_) => b())).whenComplete(() => _screenOpen = false);
  }

  Future<String> _nameOf(String g, String peer) async {
    try {
      final info = await ChatStore.groupInfo(g);
      for (final m in info?.members ?? const <GroupMember>[]) {
        if (m.peer == peer) return m.name;
      }
    } catch (_) {}
    return 'عضو';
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

  /// بيشفّر إشارة لمشارك (جلسة سيغنال الثنائية). إذا ما في جلسة: منجيب مفاتيحه أول.
  Future<bool> _send(String g, String to, Map<String, Object?> sig) async {
    final json = jsonEncode(sig);
    var body = await ChatStore.groupSeal(g, to, json);
    if (body == null) {
      try {
        final missing = await ChatStore.groupWithoutSession([to]);
        if (missing.isNotEmpty) {
          await ChatStore.groupStartSessions(await fetchGroupKeys(g, missing));
          body = await ChatStore.groupSeal(g, to, json);
        }
      } catch (_) {}
    }
    if (body == null) return false;
    return RasilConnection.instance.send({'t': 'gsig', 'g': g, 'to': to, 'body': body});
  }

  // ───────────── رنين وانضمام ─────────────

  /// حدث «مكالمة جماعية بلّشت» وصل (من السجل). إذا جديدة والتطبيق مفتوح: منرن.
  void onRing(String g, {required String cid, String? by, bool video = false, int at = 0}) {
    if (cid.isEmpty) return;
    _setCall(ActiveGroupCall(g: g, cid: cid, by: by, video: video, at: at), g);
    final fresh = at > 0 && DateTime.now().millisecondsSinceEpoch - at < _ringFor.inMilliseconds;
    if (!fresh || state.value != null || CallService.instance.state.value != null) return;
    unawaited(_ringFrom(g, cid, by, video));
  }

  Future<void> _ringFrom(String g, String cid, String? by, bool video) async {
    final info = await ChatStore.groupInfo(g);
    if (info == null || !info.active || info.muted) return;
    if (state.value != null) return;
    final who = by == null ? null : await _nameOf(g, by);
    state.value = GroupCallState(
      g: g,
      title: info.name,
      phase: GroupCallPhase.ringing,
      cid: cid,
      video: video,
      by: who,
    );
    try {
      await _media.invokeMethod('ring', {'on': true});
    } catch (_) {}
    _openScreen();
    _ringTimer?.cancel();
    _ringTimer = Timer(_ringFor, () {
      if (state.value?.phase == GroupCallPhase.ringing) _end('فاتتك المكالمة');
    });
  }

  /// معلومات المجموعة (ginfo) فيها مكالمة شغّالة.
  void onCallInfo(String g, Map<String, dynamic> call) {
    final cid = call['cid'];
    if (cid is! String) return;
    _setCall(
      ActiveGroupCall(
        g: g,
        cid: cid,
        by: call['by'] as String?,
        video: call['video'] == true,
        at: (call['at'] as num?)?.toInt() ?? 0,
      ),
      g,
    );
  }

  void onCallEnded(String g, String cid) {
    final c = calls.value[g];
    if (c != null && (cid.isEmpty || c.cid == cid)) _setCall(null, g);
    final s = state.value;
    if (s != null && s.g == g && s.phase == GroupCallPhase.ringing) _end('انتهت المكالمة');
  }

  /// منسأل السيرفر إذا في مكالمة شغّالة (فتحنا المجموعة).
  Future<void> checkActive(String g) async {
    final r = await _ask({'t': 'gcall', 'g': g, 'op': 'state'});
    if (r['ok'] != true) return;
    final call = r['call'];
    if (call is Map) {
      onCallInfo(g, Map<String, dynamic>.from(call));
    } else {
      _setCall(null, g);
    }
  }

  /// رفض الرنين (ما منبعت شي: المكالمة مكمّلة للباقيين).
  Future<void> dismiss() async {
    if (state.value?.phase == GroupCallPhase.ringing) await _end('');
  }

  /// بداية أو انضمام. [title]: اسم المجموعة.
  Future<String?> join(String g, String title, {bool video = false}) async {
    final cur = state.value;
    if (cur != null && cur.phase != GroupCallPhase.ringing) return 'أنت في مكالمة أخرى.';
    if (CallService.instance.state.value != null) return 'أنت في مكالمة أخرى.';
    if (!RasilConnection.instance.isOnline) return 'لا يوجد اتصال بالخادم.';
    _ringTimer?.cancel();
    try {
      await _media.invokeMethod('ring', {'on': false});
    } catch (_) {}
    state.value = GroupCallState(g: g, title: title, phase: GroupCallPhase.joining, video: video, camOn: video);
    _openScreen();
    try {
      await _media.invokeMethod('callScreen', {'on': true});
    } catch (_) {}
    try {
      await _setupLocal(video);
    } catch (_) {
      await _end('تعذّر الوصول إلى الميكروفون أو الكاميرا');
      return null;
    }
    final r = await _ask({'t': 'gcall', 'g': g, 'op': 'join', 'video': video});
    if (r['ok'] != true) {
      await _end(switch (r['error']) {
        'full' => 'المكالمة ممتلئة (الحد $maxPeople أشخاص).',
        'not_member' => 'لم تعد عضواً في هذه المجموعة.',
        _ => 'تعذّر الانضمام إلى المكالمة.',
      });
      return null;
    }
    final cid = (r['cid'] ?? '').toString();
    final s = state.value;
    if (s == null) return null;
    state.value = s.copy(phase: GroupCallPhase.active, cid: cid, since: DateTime.now());
    _setCall(ActiveGroupCall(g: g, cid: cid, video: r['video'] == true, at: DateTime.now().millisecondsSinceEpoch), g);
    await _callMode();
    _beat?.cancel();
    _beat = Timer.periodic(_beatEvery, (_) => _sendBeat());
    // أنا الجديد: ببعت عرض لكل يلي موجودين قبلي
    final peers = [for (final p in (r['peers'] as List? ?? const [])) if (p is String) p];
    for (final p in peers.take(maxPeople - 1)) {
      unawaited(_offerTo(g, p));
    }
    return null;
  }

  Future<void> _sendBeat() async {
    final s = state.value;
    if (s == null || s.phase != GroupCallPhase.active) return;
    RasilConnection.instance.send({'t': 'gcall', 'g': s.g, 'op': 'beat', 'rid': 'beat'});
  }

  // ───────────── الوسائط ─────────────

  static const _camera = {
    'facingMode': 'user',
    'width': 1280,
    'height': 720,
    'frameRate': 30,
  };

  Future<void> _setupLocal(bool video) async {
    if (!_localReady) {
      await localRenderer.initialize();
      _localReady = true;
    }
    final local = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': video ? _camera : false,
    });
    _local = local;
    final cams = local.getVideoTracks();
    _camTrack = cams.isEmpty ? null : cams.first;
    localRenderer.srcObject = video ? local : null;
    // المكبّر افتراضياً بالمكالمة الجماعية
    try {
      await Helper.setSpeakerphoneOn(true);
    } catch (_) {}
  }

  Future<GroupCallPeer> _peer(String g, String id) async {
    final old = _peers[id];
    if (old != null && old.pc != null) return old;
    final p = old ?? GroupCallPeer(id);
    _peers[id] = p;
    p.name = await _nameOf(g, id);
    if (!p.rendererReady) {
      await p.renderer.initialize();
      p.rendererReady = true;
    }
    final pc = await createPeerConnection({
      'iceServers': await _iceServers(),
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    p.pc = pc;
    final gathered = Completer<void>();
    p.gathered = gathered;
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    final local = _local;
    if (local != null) {
      for (final t in local.getAudioTracks()) {
        await pc.addTrack(t, local);
      }
      // خط فيديو دايماً، لحتى الكاميرا تنفتح بنص المكالمة بلا إعادة اتصال
      final init = RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [local]);
      final cam = state.value?.camOn == true ? _camTrack : null;
      final tr = cam != null
          ? await pc.addTransceiver(track: cam, kind: RTCRtpMediaType.RTCRtpMediaTypeVideo, init: init)
          : await pc.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeVideo, init: init);
      p.videoSender = tr.sender;
    }
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) {
        p.renderer.srcObject = e.streams.first;
        _publish();
      }
    };
    pc.onConnectionState = (c) {
      switch (c) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          p.lost?.cancel();
          p.connected = true;
          _publish();
          unawaited(_applyQuality());
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          p.connected = false;
          _publish();
          p.lost?.cancel();
          p.lost = Timer(const Duration(seconds: 15), () => _dropPeer(id));
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _dropPeer(id);
        default:
          break;
      }
    };
    _publish();
    return p;
  }

  Future<String> _gathered(GroupCallPeer p) async {
    final done = p.gathered;
    if (done != null) await done.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    final d = await p.pc!.getLocalDescription();
    return d?.sdp ?? '';
  }

  Future<void> _offerTo(String g, String id) async {
    final s = state.value;
    if (s == null || s.phase != GroupCallPhase.active) return;
    try {
      final p = await _peer(g, id);
      final offer = await p.pc!.createOffer({});
      await p.pc!.setLocalDescription(offer);
      final sdp = await _gathered(p);
      await _send(g, id, {'k': 'offer', 'cid': s.cid, 'sdp': sdp, 'cam': s.camOn});
    } catch (_) {
      _dropPeer(id);
    }
  }

  /// الفيديو بينزل كل ما زاد العدد: كل موبايل بيبعت لكل الباقيين، فلازم يضل النت مريّح.
  Future<void> _applyQuality() async {
    final n = _peers.length + 1;
    final bitrate = n <= 2 ? 1200000 : (n <= 4 ? 450000 : 250000);
    final fps = n <= 2 ? 30 : (n <= 4 ? 20 : 15);
    final scale = n <= 2 ? 1.0 : 2.0;
    for (final p in _peers.values) {
      final pc = p.pc;
      if (pc == null) continue;
      try {
        for (final sender in await pc.getSenders()) {
          final kind = sender.track?.kind;
          if (kind == null) continue;
          final params = sender.parameters;
          if (kind == 'video') params.degradationPreference = RTCDegradationPreference.BALANCED;
          final enc = params.encodings;
          if (enc == null || enc.isEmpty) continue;
          for (final e in enc) {
            if (kind == 'audio') {
              e.maxBitrate = 40000;
              e.priority = RTCPriorityType.high;
            } else {
              e.maxBitrate = bitrate;
              e.maxFramerate = fps;
              e.scaleResolutionDownBy = scale;
              e.priority = RTCPriorityType.low;
            }
          }
          await sender.setParameters(params);
        }
      } catch (_) {}
    }
  }

  // ───────────── من السيرفر ─────────────

  /// ردود طلبات المكالمة (gres فيها op).
  void onResult(Map<String, dynamic> f) {
    final rid = f['rid'];
    if (rid is String) _waiting[rid]?.complete(f);
    if (f['op'] == 'beat' && f['ok'] != true && f['error'] == 'not_in_call') {
      // السيرفر شالني (انقطع النت طويلاً): منرجع ننضم
      final s = state.value;
      if (s != null && s.phase == GroupCallPhase.active) {
        RasilConnection.instance.send({'t': 'gcall', 'g': s.g, 'op': 'join', 'video': s.camOn, 'rid': 'rejoin'});
      }
    }
  }

  /// أخبار المكالمة: انضم حدا، طلع حدا، أو إشارة مشفّرة.
  void onFrame(Map<String, dynamic> f) {
    final g = f['g'];
    final s = state.value;
    if (g is! String) return;
    switch (f['op']) {
      case 'joined':
        // هو رح يبعتلي عرض؛ منحضّر مكانه
        final id = f['id'];
        if (s != null && s.g == g && s.phase == GroupCallPhase.active && id is String && !_peers.containsKey(id)) {
          _peers[id] = GroupCallPeer(id);
          unawaited(_nameOf(g, id).then((n) {
            _peers[id]?.name = n;
            _publish();
          }));
          _publish();
        }
      case 'left':
        final id = f['id'];
        if (s != null && s.g == g && id is String) _dropPeer(id);
      case 'sig':
        final from = f['from'];
        final body = f['body'];
        if (s != null && s.g == g && from is String && body is String) unawaited(_onSignal(g, from, body));
    }
  }

  Future<void> _onSignal(String g, String from, String body) async {
    final plain = await ChatStore.groupOpen(g, from, body);
    if (plain == null) return;
    Map<String, dynamic> sig;
    try {
      sig = jsonDecode(plain) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final s = state.value;
    if (s == null || s.g != g || s.phase != GroupCallPhase.active) return;
    if (sig['cid'] != s.cid) return;
    switch (sig['k']) {
      case 'offer':
        try {
          final p = await _peer(g, from);
          p.cam = sig['cam'] == true;
          await p.pc!.setRemoteDescription(RTCSessionDescription(sig['sdp'] as String? ?? '', 'offer'));
          final answer = await p.pc!.createAnswer({});
          await p.pc!.setLocalDescription(answer);
          final sdp = await _gathered(p);
          await _send(g, from, {'k': 'answer', 'cid': s.cid, 'sdp': sdp, 'cam': s.camOn});
          _publish();
        } catch (_) {
          _dropPeer(from);
        }
      case 'answer':
        final p = _peers[from];
        if (p?.pc == null) return;
        try {
          p!.cam = sig['cam'] == true;
          await p.pc!.setRemoteDescription(RTCSessionDescription(sig['sdp'] as String? ?? '', 'answer'));
          _publish();
        } catch (_) {
          _dropPeer(from);
        }
      case 'cam':
        final p = _peers[from];
        if (p != null) {
          p.cam = sig['on'] == true;
          _publish();
        }
    }
  }

  void _dropPeer(String id) {
    final p = _peers.remove(id);
    if (p == null) return;
    p.lost?.cancel();
    unawaited(() async {
      try {
        await p.pc?.close();
      } catch (_) {}
      if (p.rendererReady) {
        p.renderer.srcObject = null;
        await p.renderer.dispose();
      }
    }());
    _publish();
    unawaited(_applyQuality());
  }

  // ───────────── أزرار ─────────────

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

  Future<void> toggleCamera() async {
    final s = state.value;
    if (s == null || s.phase != GroupCallPhase.active) return;
    final on = !s.camOn;
    try {
      if (on && _camTrack == null) {
        final cam = await navigator.mediaDevices.getUserMedia({'audio': false, 'video': _camera});
        _camTrack = cam.getVideoTracks().first;
        await _local?.addTrack(_camTrack!);
      }
      _camTrack?.enabled = on;
      localRenderer.srcObject = on ? _local : null;
      for (final p in _peers.values) {
        await p.videoSender?.replaceTrack(on ? _camTrack : null);
      }
    } catch (_) {
      return;
    }
    state.value = s.copy(camOn: on);
    await _applyQuality();
    await _callMode();
    for (final p in _peers.values) {
      unawaited(_send(s.g, p.id, {'k': 'cam', 'cid': s.cid, 'on': on}));
    }
  }

  Future<void> switchCamera() async {
    final t = _camTrack;
    if (t == null) return;
    try {
      await Helper.switchCamera(t);
    } catch (_) {}
  }

  Future<void> hangup() => _end('غادرتَ المكالمة');

  /// طلعت من المجموعة أو انطردت: إذا كنت بمكالمتها منطلع.
  Future<void> leaveIf(String g) async {
    if (state.value?.g == g) await _end('لم تعد عضواً في هذه المجموعة');
    _setCall(null, g);
  }

  Future<void> _callMode() async {
    final s = state.value;
    try {
      await _media.invokeMethod('callMode', {
        'active': s != null && s.phase == GroupCallPhase.active,
        'video': s != null && (s.camOn || _peers.values.any((p) => p.cam)),
        'sharing': false,
        'title': s?.title ?? 'رَسيل',
      });
    } catch (_) {}
  }

  Future<void> _end(String note) async {
    final s = state.value;
    if (s == null || s.phase == GroupCallPhase.ended) return;
    final wasActive = s.phase == GroupCallPhase.active || s.phase == GroupCallPhase.joining;
    _ringTimer?.cancel();
    _beat?.cancel();
    _beat = null;
    try {
      await _media.invokeMethod('ring', {'on': false});
    } catch (_) {}
    if (wasActive) {
      RasilConnection.instance.send({'t': 'gcall', 'g': s.g, 'op': 'leave', 'rid': 'leave'});
    }
    state.value = s.copy(phase: GroupCallPhase.ended, note: note);
    for (final id in _peers.keys.toList()) {
      _dropPeer(id);
    }
    try {
      for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _local?.dispose();
    } catch (_) {}
    _local = null;
    _camTrack = null;
    if (_localReady) localRenderer.srcObject = null;
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {}
    Timer(Duration(milliseconds: note.isEmpty ? 0 : 1500), () async {
      if (state.value?.phase == GroupCallPhase.ended) {
        state.value = null;
        try {
          await _media.invokeMethod('callScreen', {'on': false});
        } catch (_) {}
        await _callMode();
      }
    });
  }
}

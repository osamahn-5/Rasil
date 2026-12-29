import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/session.dart';
import 'chat_store.dart';
import 'messenger.dart';
import 'server_check.dart' show kServerUrl;

/// ملف جاهز للإرسال (مضغوط، لسا مش مشفّر، بمجلد مؤقت).
class PreparedMedia {
  const PreparedMedia(this.raw);

  final Map<Object?, Object?> raw;

  MediaKind get kind => switch (raw['kind']) {
        'video' => MediaKind.video,
        'voice' => MediaKind.voice,
        'file' => MediaKind.file,
        _ => MediaKind.image,
      };

  /// اسم الملف (للملفات والمستندات).
  String get name => (raw['name'] ?? '') as String;

  String get path => raw['path'] as String;
  int get size => (raw['size'] as num?)?.toInt() ?? 0;
  Duration get duration => Duration(milliseconds: (raw['dur'] as num?)?.toInt() ?? 0);
}

/// حالة مشغّل الرسائل الصوتية.
class VoiceState {
  const VoiceState({this.id, this.position = Duration.zero, this.duration = Duration.zero, this.playing = false});

  final String? id;
  final Duration position;
  final Duration duration;
  final bool playing;
}

/// الوسائط (الدفعة ٢): بين الشاشة والخزنة (Kotlin) ومخزن الملفات (R2).
///
/// - الإرسال: Kotlin بيضغط وبيشفّر (مفتاح جديد لكل ملف) ← منرفع الملف المشفّر ←
///   بعدها بس الرسالة (فيها المفتاح) بتدخل الدور وبتنبعت مشفّرة من طرف لطرف.
/// - الاستلام: الصور والصوتيات بتنزل لحالها (صغيرة)، والفيديو بكبسة (لتوفير النت).
///   بعد التنزيل Kotlin بيتأكد من التوقيع، ومنمسح الملف من السيرفر فوراً.
/// - الكلفة: طلب رفع + طلب تنزيل + طلب مسح لكل ملف. التنزيل من R2 مجاني.
class MediaService {
  MediaService._();

  static final MediaService instance = MediaService._();

  static const _ch = MethodChannel('app.rasil/media');

  /// تقدّم الرفع/التنزيل لكل رسالة (0..1).
  final ValueNotifier<Map<String, double>> progress = ValueNotifier(const {});

  /// مشغّل الصوت.
  final ValueNotifier<VoiceState> voice = ValueNotifier(const VoiceState());

  final Set<String> _busy = {};
  final Set<String> _triedAuto = {};
  final Map<String, Uint8List> _images = {};
  Timer? _voiceTimer;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }

  void _setProgress(String id, double? v) {
    final m = Map<String, double>.of(progress.value);
    if (v == null) {
      m.remove(id);
    } else {
      m[id] = v;
    }
    progress.value = m;
  }

  // ───────────── اختيار وتسجيل ─────────────

  /// صورة/فيديو من المعرض أو الكاميرا. null = ألغى.
  Future<PreparedMedia?> pick({required MediaKind kind, bool camera = false}) async {
    try {
      final m = await _call<Map<Object?, Object?>>(
          'pick', {
        'kind': switch (kind) {
          MediaKind.video => 'video',
          MediaKind.file => 'file',
          _ => 'image',
        },
        'camera': camera,
      });
      return m == null ? null : PreparedMedia(m);
    } on PlatformException catch (e) {
      throw ChatError(e.message ?? 'failed', switch (e.message) {
        'too_long' => 'الفيديو أطول من ٥ دقائق.',
        'too_big' => kind == MediaKind.file ? 'الملف أكبر من ٩٥ ميغابايت.' : 'الملف كبير جداً بعد الضغط.',
        'bad_file' => 'تعذّر قراءة الملف.',
        'no_app' => 'لا يوجد تطبيق كاميرا أو معرض.',
        'permission' => 'اسمح لرَسيل باستخدام الكاميرا، ثم أعد المحاولة.',
        'bad_image' => 'تعذّر فتح الصورة.',
        _ => 'تعذّر تجهيز الملف.',
      });
    }
  }

  /// بيرجّع ok / permission / failed.
  Future<String> recordStart() async {
    final r = await _call<String>('recordStart') ?? 'failed';
    _talking = r == 'ok';
    return r;
  }

  Future<double> recordLevel() async => await _call<double>('recordLevel') ?? 0;

  Future<PreparedMedia?> recordStop({bool cancel = false}) async {
    final m = await _call<Map<Object?, Object?>>('recordStop', {'cancel': cancel});
    _talking = false;
    unawaited(_walkieNext());
    return m == null ? null : PreparedMedia(m);
  }

  // ───────────── الإرسال ─────────────

  /// المرحلة ٧.٣: صورة السبورة (PNG): نفس طريق أي صورة من المعرض (ضغط، تشفير، رفع).
  Future<bool> sendPng(String peer, Uint8List png) async {
    final m = await _call<Map<Object?, Object?>>('prepPng', {'png': png});
    if (m == null) return false;
    await send(peer, PreparedMedia(m));
    return true;
  }

  Future<void> send(String peer, PreparedMedia p, {String caption = '', String? replyTo, bool walkie = false}) async {
    final r = await _call<Map<Object?, Object?>>('addMedia', {
      'peer': peer,
      'p': walkie ? {...p.raw, 'walkie': true} : p.raw,
      'caption': caption,
      'replyTo': replyTo,
    });
    Messenger.instance.peersChanged();
    Messenger.instance.refresh();
    if (r != null) unawaited(upload(r['id'] as String));
  }

  /// الرسائل يلي انقطع رفعها: منكمّلها (مع كل اتصال).
  Future<void> resumeUploads() async {
    try {
      final ids = await _call<List<Object?>>('pendingUploads') ?? const [];
      for (final id in ids) {
        if (id is String) await upload(id);
      }
    } catch (_) {}
  }

  Future<HttpClient> _client() async => HttpClient()..connectionTimeout = const Duration(seconds: 20);

  Future<String?> _auth() async {
    final c = await AppSession.credentials();
    if (c == null) return null;
    return 'Basic ${base64Encode(utf8.encode('${c.accountId}:${c.secret}'))}';
  }

  /// أكبر من هيك بيرتفع على أجزاء (لازم يطابق PART_BYTES بالسيرفر).
  static const partBytes = 8 * 1024 * 1024;

  /// للفحص: عنوان السيرفر للرفع على أجزاء.
  @visibleForTesting
  static String debugServer = kServerUrl;

  /// للفحص: الرفع على أجزاء مباشرة (بدون الخزنة).
  @visibleForTesting
  Future<bool?> debugUploadParts(String auth, String id, String mid, String to, File file) async {
    final client = await _client();
    try {
      return await _uploadParts(client, auth, id, mid, to, file, await file.length());
    } finally {
      client.close(force: true);
    }
  }

  Future<void> upload(String id) async {
    if (_busy.contains(id)) return;
    final info = await _call<Map<Object?, Object?>>('uploadInfo', {'id': id});
    final auth = info == null ? null : await _auth();
    if (info == null || auth == null || !_busy.add(id)) return;
    _setProgress(id, 0);
    final client = await _client();
    var ok = false;
    try {
      final file = File(info['path'] as String);
      final size = await file.length();
      final mid = info['mid'] as String;
      final to = info['peer'] as String;
      if (size > partBytes) {
        final r = await _uploadParts(client, auth, id, mid, to, file, size);
        // سيرفر قديم ما بيعرف الأجزاء: طلب واحد متل قبل
        ok = r ?? await _uploadOne(client, auth, id, mid, to, file, size);
      } else {
        ok = await _uploadOne(client, auth, id, mid, to, file, size);
      }
      if (ok) {
        await _call<bool>('mediaUploaded', {'id': id});
        Messenger.instance.pump();
      }
    } catch (_) {
      ok = false;
    } finally {
      client.close(force: true);
      if (!ok) await _call<bool>('mediaUploadFailed', {'id': id});
      _busy.remove(id);
      _setProgress(id, null);
      Messenger.instance.refresh();
    }
  }

  /// رفع بطلب واحد (الصور والصوتيات، وأي ملف ≤ ٨ ميغا).
  Future<bool> _uploadOne(
      HttpClient client, String auth, String id, String mid, String to, File file, int size) async {
    final req = await client.putUrl(Uri.parse('$kServerUrl/v1/media/$mid?to=${Uri.encodeQueryComponent(to)}'));
    req.headers.set('authorization', auth);
    req.headers.contentType = ContentType.binary;
    req.contentLength = size;
    var sent = 0;
    var last = 0.0;
    await req.addStream(file.openRead().map((chunk) {
      sent += chunk.length;
      final p = sent / size;
      if (p - last > 0.03) {
        last = p;
        _setProgress(id, p);
      }
      return chunk;
    }));
    final res = await req.close().timeout(const Duration(minutes: 2));
    await res.drain<void>();
    return res.statusCode == 200;
  }

  Future<(int, Map<String, dynamic>?)> _postJson(HttpClient client, String auth, Uri uri, [Object? body]) async {
    final req = await client.postUrl(uri);
    req.headers.set('authorization', auth);
    req.headers.contentType = ContentType.json;
    final bytes = utf8.encode(jsonEncode(body ?? const {}));
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic>? j;
    try {
      final d = jsonDecode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  /// رفع على أجزاء بيكمّل من وين وقف: الأجزاء يلي وصلت محفوظة بملف «.up» جنب الملف
  /// المشفّر، فإذا انقطع النت منعيد بس الناقص. null = السيرفر قديم (ما بيعرف الأجزاء).
  Future<bool?> _uploadParts(
      HttpClient client, String auth, String id, String mid, String to, File file, int size) async {
    final stateFile = File('${file.path}.up');
    final count = (size + partBytes - 1) ~/ partBytes;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    Map<String, dynamic>? st;
    try {
      if (await stateFile.exists()) {
        final d = jsonDecode(await stateFile.readAsString());
        if (d is Map<String, dynamic> &&
            d['mid'] == mid &&
            d['to'] == to &&
            d['size'] == size &&
            d['exp'] is int &&
            (d['exp'] as int) > nowSec + 3600) {
          st = d;
        }
      }
    } catch (_) {
      st = null;
    }
    if (st == null) {
      final (code, j) = await _postJson(
        client,
        auth,
        Uri.parse('$debugServer/v1/media/$mid/start?to=${Uri.encodeQueryComponent(to)}&size=$size'),
      );
      if (code == 404 && j?['error'] == 'not_found') return null;
      if (code != 200 || j == null || j['ok'] != true) return false;
      if (j['done'] == true) return true;
      if (j['part'] != partBytes) return false;
      st = {'mid': mid, 'to': to, 'size': size, 'u': j['upload'], 't': j['token'], 'exp': j['exp'], 'etags': {}};
      await stateFile.writeAsString(jsonEncode(st), flush: true);
    }
    final etags = Map<String, dynamic>.from(st['etags'] as Map);
    final q = 'u=${Uri.encodeQueryComponent(st['u'] as String)}&t=${st['t']}'
        '&to=${Uri.encodeQueryComponent(to)}&size=$size&exp=${st['exp']}';

    Future<void> forget() async {
      try {
        await stateFile.delete();
      } catch (_) {}
    }

    var done = 0;
    for (var n = 1; n <= count; n++) {
      final from = (n - 1) * partBytes;
      final end = n == count ? size : n * partBytes;
      if (etags['$n'] is String) {
        done += end - from;
        continue;
      }
      _setProgress(id, done / size);
      final req = await client.putUrl(Uri.parse('$debugServer/v1/media/$mid/part?$q&n=$n'));
      req.headers.set('authorization', auth);
      req.headers.contentType = ContentType.binary;
      req.contentLength = end - from;
      var sent = 0;
      var last = 0.0;
      await req.addStream(file.openRead(from, end).map((chunk) {
        sent += chunk.length;
        final p = (done + sent) / size;
        if (p - last > 0.02) {
          last = p;
          _setProgress(id, p);
        }
        return chunk;
      }));
      final res = await req.close().timeout(const Duration(minutes: 2));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 410 || res.statusCode == 400) {
        // الرفع انلغى أو التوقيع انتهى: منبلّش من جديد بالمحاولة الجاية
        await forget();
        return false;
      }
      if (res.statusCode != 200) return false;
      final j = jsonDecode(text);
      final etag = j is Map ? j['etag'] : null;
      if (etag is! String) return false;
      etags['$n'] = etag;
      st['etags'] = etags;
      await stateFile.writeAsString(jsonEncode(st), flush: true);
      done += end - from;
    }
    final (code, _) = await _postJson(
      client,
      auth,
      Uri.parse('$debugServer/v1/media/$mid/done?$q'),
      {
        'parts': [
          for (var n = 1; n <= count; n++) {'n': n, 'etag': etags['$n']},
        ],
      },
    );
    if (code == 200) {
      await forget();
      return true;
    }
    if (code == 410 || code == 400) await forget();
    return false;
  }

  // ───────────── الاستلام ─────────────

  // ───────────── الإعدادات ─────────────

  /// جودة الإرسال: high / medium / low.
  final ValueNotifier<String> quality = ValueNotifier('high');

  /// التنزيل التلقائي للصور والصوتيات: always / wifi / never.
  final ValueNotifier<String> auto = ValueNotifier('always');
  /// توفير البيانات: بيفرض «موفّرة» و«يدوياً فقط»، ولما ينطفى بيرجّع اختيارات المستخدم.
  final ValueNotifier<bool> saver = ValueNotifier(false);
  bool _prefsLoaded = false;

  Future<void> loadPrefs() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      quality.value = await _call<String>('getPref', {'key': 'quality'}) ?? 'high';
      auto.value = await _call<String>('getPref', {'key': 'auto'}) ?? 'always';
      saver.value = await _call<String>('getPref', {'key': 'saver'}) == '1';
    } catch (_) {}
  }

  @visibleForTesting
  void resetPrefsForTest() {
    _prefsLoaded = false;
    quality.value = 'high';
    auto.value = 'always';
    saver.value = false;
  }

  /// تشغيل/إطفاء توفير البيانات (بينحفظ). Kotlin بيقرا «quality» مباشرة وقت الضغط،
  /// فمنكتب القيمة المفروضة فعلاً، ومنحفظ اختيار المستخدم القديم لنرجّعه.
  Future<void> setSaver(bool on) async {
    await loadPrefs();
    if (on == saver.value) return;
    if (on) {
      await _call<bool>('setPref', {'key': 'quality_prev', 'value': quality.value});
      await _call<bool>('setPref', {'key': 'auto_prev', 'value': auto.value});
      await setPref('quality', 'low');
      await setPref('auto', 'never');
    } else {
      final q = await _call<String>('getPref', {'key': 'quality_prev'});
      final a = await _call<String>('getPref', {'key': 'auto_prev'});
      await setPref('quality', const {'high', 'medium', 'low'}.contains(q) ? q! : 'high');
      await setPref('auto', const {'always', 'wifi', 'never'}.contains(a) ? a! : 'always');
    }
    await _call<bool>('setPref', {'key': 'saver', 'value': on ? '1' : '0'});
    saver.value = on;
  }

  Future<void> setPref(String key, String value) async {
    await _call<bool>('setPref', {'key': key, 'value': value});
    if (key == 'quality') quality.value = value;
    if (key == 'auto') auto.value = value;
  }

  /// صور وصوتيات: بتنزل لحالها (مرة وحدة بكل تشغيل) حسب الإعداد. الفيديو بكبسة.
  void autoDownload(ChatMsg m) {
    final md = m.media;
    if (md == null || m.mine || md.state != MediaState.remote || md.kind == MediaKind.video) return;
    autoDownloadId(m.id);
  }

  void autoDownloadId(String id) {
    if (!_triedAuto.add(id)) return;
    unawaited(() async {
      await loadPrefs();
      if (auto.value == 'never') return;
      if (auto.value == 'wifi' && !(await _call<bool>('unmetered') ?? true)) return;
      await download(id);
    }());
  }

  Future<void> download(String id) async {
    if (_busy.contains(id)) return;
    final info = await _call<Map<Object?, Object?>>('downloadInfo', {'id': id});
    final auth = info == null ? null : await _auth();
    final dir = auth == null ? null : await _call<String>('tempDir');
    if (info == null || auth == null || dir == null || !_busy.add(id)) return;
    _setProgress(id, 0);
    final client = await _client();
    File? temp;
    try {
      final mid = info['mid'] as String;
      final total = (info['size'] as num?)?.toInt() ?? 0;
      final req = await client.getUrl(Uri.parse('$kServerUrl/v1/media/$mid'));
      req.headers.set('authorization', auth);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 404) {
        await res.drain<void>();
        await _call<bool>('mediaGone', {'id': id});
        return;
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        return;
      }
      temp = File('$dir/$id.part');
      final sink = temp.openWrite();
      var got = 0;
      var last = 0.0;
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          final p = got / total;
          if (p - last > 0.03) {
            last = p;
            _setProgress(id, p);
          }
        }
      }
      await sink.close();
      final ok = await _call<bool>('mediaDownloaded', {'id': id, 'path': temp.path}) ?? false;
      if (ok) {
        // نزل وانحفظ عندي: منمسحه من السيرفر فوراً (ما بيضل عند حدا)
        unawaited(_delete(mid));
      }
    } catch (_) {
      // منرجع منحاول لما يفتح المحادثة مرة تانية
      _triedAuto.remove(id);
    } finally {
      client.close(force: true);
      try {
        if (temp != null && await temp.exists()) await temp.delete();
      } catch (_) {}
      _busy.remove(id);
      _setProgress(id, null);
      Messenger.instance.refresh();
    }
  }

  Future<void> _delete(String mid) async {
    final client = await _client();
    try {
      final auth = await _auth();
      if (auth == null) return;
      final req = await client.deleteUrl(Uri.parse('$kServerUrl/v1/media/$mid'));
      req.headers.set('authorization', auth);
      final res = await req.close().timeout(const Duration(seconds: 20));
      await res.drain<void>();
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  /// حذفت رسالتي عند الجميع: منشيل ملفها من السيرفر كمان.
  Future<void> deleteRemote(String mid) => _delete(mid);

  // ───────────── العرض ─────────────

  /// الصورة مفكوكة بالذاكرة (ما بتنكتب مفكوكة على الموبايل).
  Future<Uint8List?> imageBytes(String id) async {
    final hit = _images[id];
    if (hit != null) return hit;
    final b = await _call<Uint8List>('bytes', {'id': id});
    if (b != null) {
      if (_images.length > 40) _images.remove(_images.keys.first);
      _images[id] = b;
    }
    return b;
  }

  /// نسخة بمعرض الموبايل (المستخدم طلبها). بيرجّع ok / permission / failed.
  Future<String> saveToGallery(String id, {required bool video}) async {
    try {
      return await _call<String>('saveToGallery', {'id': id, 'video': video}) ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }

  /// الدفعة ٤: فتح مستند بتطبيق تاني. بيرجّع ok / no_app / failed.
  Future<String> openFile(String id, MediaInfo md) async {
    try {
      return await _call<String>('openFile', {'id': id, 'name': md.name ?? '', 'mime': md.mime ?? ''}) ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }

  /// نسخة بمجلد التنزيلات (Download/Rasil). بيرجّع ok / permission / failed.
  Future<String> saveFile(String id, MediaInfo md) async {
    try {
      return await _call<String>('saveFile', {'id': id, 'name': md.name ?? '', 'mime': md.mime ?? ''}) ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }

  Future<bool> openVideo(String id) async => await _call<bool>('openVideo', {'id': id}) ?? false;

  Future<void> toggleVoice(String id) async {
    final v = voice.value;
    if (v.id == id) {
      if (v.playing) {
        await _call<bool>('pause');
      } else {
        await _call<bool>('resume');
      }
      await _pollVoice();
      return;
    }
    final ok = await _call<bool>('playVoice', {'id': id}) ?? false;
    if (!ok) return;
    _walkiePeer = null; // المستخدم شغّلها بإيده: رسالة صوتية عادية
    _startPolling();
    await _pollVoice();
  }

  void _startPolling() {
    _voiceTimer?.cancel();
    _voiceTimer = Timer.periodic(const Duration(milliseconds: 250), (_) => _pollVoice());
  }

  // ───────────── الدفعة ٥: اللاسلكي ─────────────

  final List<({String id, String peer})> _walkieQueue = [];

  /// محادثة اللاسلكي يلي عم يشتغل هلأ لحاله (null = ما في، أو رسالة صوتية عادية).
  String? _walkiePeer;
  bool _walkieStarting = false;

  /// عم سجّل: الواصل بيستنّى (لحتى ما يدخل صوته بتسجيلي، متل اللاسلكي الحقيقي).
  bool _talking = false;

  bool _isOpen(String peer) => Messenger.instance.openPeer == peer;

  /// وصلت رسالة لاسلكي والتطبيق مفتوح: منزّلها ومنشغّلها لحالها، بالدور
  /// (إذا في وحدة عم تشتغل، بتستنّى لتخلص). [peer] المحادثة: الشخص أو المجموعة.
  /// محادثتها مفتوحة: صوت صافي. غير هيك: صوت راديو مع خشّة (RadioFx.kt).
  Future<void> walkieIncoming(String id, String peer) async {
    for (var i = 0; i < 200 && _busy.contains(id); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await download(id);
    _walkieQueue.add((id: id, peer: peer));
    await _walkieNext();
  }

  Future<void> _walkieNext() async {
    while (!_walkieStarting && !_talking && voice.value.id == null && _walkieQueue.isNotEmpty) {
      _walkieStarting = true;
      final w = _walkieQueue.removeAt(0);
      try {
        _walkiePeer = w.peer;
        final clear = _isOpen(w.peer);
        final ok = await _call<bool>('playVoice', {'id': w.id, 'walkie': true, 'clear': clear}) ?? false;
        if (!ok) {
          _walkiePeer = null; // ما اشتغلت (ما نزلت مثلاً): منكمّل بالجاية
          continue;
        }
        // انفتحت أو تسكّرت المحادثة بين ما بلّش
        if (_isOpen(w.peer) != clear) await walkieFocus();
        _startPolling();
        voice.value = VoiceState(id: w.id, playing: true);
      } finally {
        _walkieStarting = false;
      }
      await _pollVoice();
    }
  }

  /// المحادثة المفتوحة تغيّرت: اللاسلكي الشغّال بيصفى أو بيرجع راديو (تدريجي، محلي بالكامل).
  Future<void> walkieFocus() async {
    final p = _walkiePeer;
    if (p != null) await _call<bool>('walkieClear', {'clear': _isOpen(p)});
  }

  /// طلعنا من محادثة: الرسالة الصوتية العادية بتوقف، واللاسلكي بيكمّل.
  Future<void> leaveChat() async {
    if (_walkiePeer != null) {
      await walkieFocus();
    } else {
      await stopVoice();
    }
  }

  Future<void> seekVoice(Duration to) async {
    await _call<bool>('seek', {'ms': to.inMilliseconds});
    await _pollVoice();
  }

  Future<void> stopVoice() async {
    await _call<bool>('stop');
    _voiceTimer?.cancel();
    _walkiePeer = null;
    voice.value = const VoiceState();
    unawaited(_walkieNext());
  }

  Future<void> _pollVoice() async {
    final m = await _call<Map<Object?, Object?>>('playState');
    final id = m?['id'] as String?;
    if (id == null) {
      _voiceTimer?.cancel();
      if (!_walkieStarting) _walkiePeer = null;
      voice.value = const VoiceState();
      // خلصت: إذا في رسائل لاسلكي ناطرة، منشغّل الجاية
      unawaited(_walkieNext());
      return;
    }
    voice.value = VoiceState(
      id: id,
      position: Duration(milliseconds: (m!['pos'] as num?)?.toInt() ?? 0),
      duration: Duration(milliseconds: (m['dur'] as num?)?.toInt() ?? 0),
      playing: m['playing'] == true,
    );
  }
}

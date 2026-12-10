// الرفع على أجزاء: إذا انقطع بالنص، المحاولة الجاية بتعيد بس الأجزاء الناقصة.
// سيرفر وهمي محلي (HttpServer) بيقلّد /start و/part و/done.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rasil/services/media_service.dart';

const _part = MediaService.partBytes;

class _FakeServer {
  late HttpServer server;
  final parts = <int, int>{}; // رقم الجزء ← طوله
  final partHits = <int>[];
  var starts = 0;
  var failPartOnce = 0; // رقم جزء بيفشل أول مرة (كأنو النت انقطع)
  var goneOnce = false; // الجزء الجاي بيرجع 410 (الرفع انلغى)
  var oldServer = false;
  Map<String, dynamic>? doneBody;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      final res = req.response;
      Future<void> send(int code, Object body) async {
        res.statusCode = code;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(body));
        await res.close();
      }

      if (req.headers.value('authorization') != 'Basic test') return send(401, {'ok': false});
      if (path.endsWith('/start')) {
        await req.drain<void>();
        if (oldServer) return send(404, {'ok': false, 'error': 'not_found'});
        starts++;
        return send(200, {'ok': true, 'upload': 'up$starts', 'token': 'a' * 64, 'exp': 4102444800, 'part': _part});
      }
      if (path.endsWith('/part')) {
        final n = int.parse(req.uri.queryParameters['n']!);
        partHits.add(n);
        var len = 0;
        await for (final c in req) {
          len += c.length;
        }
        if (goneOnce) {
          goneOnce = false;
          return send(410, {'ok': false, 'error': 'upload_gone'});
        }
        if (failPartOnce == n) {
          failPartOnce = 0;
          return send(500, {'ok': false});
        }
        expect(len, req.headers.contentLength);
        parts[n] = len;
        return send(200, {'ok': true, 'n': n, 'etag': 'e$n-${req.uri.queryParameters['u']}'});
      }
      if (path.endsWith('/done')) {
        doneBody = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        return send(200, {'ok': true});
      }
      return send(404, {'ok': false});
    });
    MediaService.debugServer = 'http://127.0.0.1:${server.port}';
  }
}

void main() {
  late Directory dir;
  late File file;
  late _FakeServer fake;
  final size = 2 * _part + 1000;
  const mid = '11111111-1111-4111-8111-111111111111';
  const to = '22222222-2222-4222-8222-222222222222';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('rasil_up');
    file = File('${dir.path}/$mid.enc');
    await file.writeAsBytes(List<int>.filled(size, 7));
    fake = _FakeServer();
    await fake.start();
  });

  tearDown(() async {
    await fake.server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('انقطع بالجزء ٢: المحاولة التانية بتبعت ٢ و٣ بس، وبتختم صح', () async {
    fake.failPartOnce = 2;
    final r1 = await MediaService.instance.debugUploadParts('Basic test', 'x', mid, to, file);
    expect(r1, isFalse);
    expect(fake.partHits, [1, 2]);
    expect(File('${file.path}.up').existsSync(), isTrue);

    fake.partHits.clear();
    final r2 = await MediaService.instance.debugUploadParts('Basic test', 'x', mid, to, file);
    expect(r2, isTrue);
    expect(fake.starts, 1, reason: 'ما بيبلّش رفع جديد');
    expect(fake.partHits, [2, 3], reason: 'الجزء ١ ما بينعاد');
    expect(fake.parts, {1: _part, 2: _part, 3: 1000});
    expect(fake.doneBody, {
      'parts': [
        {'n': 1, 'etag': 'e1-up1'},
        {'n': 2, 'etag': 'e2-up1'},
        {'n': 3, 'etag': 'e3-up1'},
      ],
    });
    expect(File('${file.path}.up').existsSync(), isFalse, reason: 'حالة الرفع بتنمسح بعد ما يخلص');
  });

  test('الرفع انلغى عند السيرفر (410): بينسى الحالة وبيبلّش من جديد', () async {
    fake.goneOnce = true;
    expect(await MediaService.instance.debugUploadParts('Basic test', 'x', mid, to, file), isFalse);
    expect(File('${file.path}.up').existsSync(), isFalse);
    expect(await MediaService.instance.debugUploadParts('Basic test', 'x', mid, to, file), isTrue);
    expect(fake.starts, 2);
  });

  test('سيرفر قديم: null (فبيرجع للرفع بطلب واحد)', () async {
    fake.oldServer = true;
    expect(await MediaService.instance.debugUploadParts('Basic test', 'x', mid, to, file), isNull);
  });
}

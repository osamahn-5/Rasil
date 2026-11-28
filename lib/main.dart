import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  runApp(const RasilApp());
}

/// عنوان سيرفر رَسيل (مو سر).
const String kServerUrl = 'https://rasil-server.rasil-app.workers.dev';

/// ألوان رَسيل المبدئية (رح تتغيّر لما نخلّص الهوية).
class RasilColors {
  static const ink = Color(0xFF0E2A3B); // حبر ليلي
  static const amber = Color(0xFFF2A541); // كهرماني دافي
  static const paper = Color(0xFFF7F3EC); // ورق
  static const ok = Color(0xFF3DDC97); // أخضر: شغّال
  static const bad = Color(0xFFFF8A80); // أحمر فاتح: مشكلة
}

class RasilApp extends StatelessWidget {
  const RasilApp({super.key, this.checkServer = true});

  /// بالفحص التلقائي منسكّره لأنه ما في نت.
  final bool checkServer;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'رسيل',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: RasilColors.ink,
          primary: RasilColors.ink,
          secondary: RasilColors.amber,
        ),
        scaffoldBackgroundColor: RasilColors.ink,
      ),
      home: SplashScreen(checkServer: checkServer),
    );
  }
}

enum ServerState { checking, online, offline }

/// بيسأل السيرفر إذا شغّال. ما بيبعت أي معلومات عن المستخدم.
Future<bool> pingServer() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse('$kServerUrl/health'));
    final response =
        await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return false;
    final body = await response.transform(utf8.decoder).join();
    final data = jsonDecode(body);
    return data is Map && data['ok'] == true;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.checkServer = true});

  final bool checkServer;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  ServerState _state = ServerState.checking;

  @override
  void initState() {
    super.initState();
    if (widget.checkServer) _check();
  }

  Future<void> _check() async {
    setState(() => _state = ServerState.checking);
    final ok = await pingServer();
    if (!mounted) return;
    setState(() => _state = ok ? ServerState.online : ServerState.offline);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: RasilColors.amber,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  size: 48,
                  color: RasilColors.ink,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'رَسيل',
                style: TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  color: RasilColors.paper,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'رسائلك إلك وبس',
                style: TextStyle(
                  fontSize: 18,
                  color: RasilColors.paper.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 40),
              _ServerStatus(state: _state, onRetry: _check),
              const SizedBox(height: 16),
              Text(
                'النسخة ٠.٠.٢ · قيد البناء',
                style: TextStyle(
                  fontSize: 13,
                  color: RasilColors.paper.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerStatus extends StatelessWidget {
  const _ServerStatus({required this.state, required this.onRetry});

  final ServerState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (Color color, String text) = switch (state) {
      ServerState.checking => (RasilColors.amber, 'عم نتصل بالسيرفر...'),
      ServerState.online => (RasilColors.ok, 'السيرفر شغّال'),
      ServerState.offline => (RasilColors.bad, 'ما في اتصال بالسيرفر'),
    };

    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(text, style: TextStyle(fontSize: 15, color: color)),
          ],
        ),
        if (state == ServerState.offline)
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'جرّب مرة تانية',
              style: TextStyle(color: RasilColors.amber),
            ),
          ),
      ],
    );
  }
}

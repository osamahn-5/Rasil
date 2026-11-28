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

/// ألوان هوية رَسيل.
class RasilColors {
  static const night = Color(0xFF061633); // ليل (الخلفية)
  static const deep = Color(0xFF0B2350); // كحلي غامق
  static const blue = Color(0xFF2F7BFF); // أزرق رَسيل (الأساسي)
  static const sky = Color(0xFF5AB0FF); // سماوي
  static const gold = Color(0xFFF5A93B); // ذهبي (اللون المساعد)
  static const white = Color(0xFFFFFFFF); // أبيض (للتصميم الفاتح)
  static const text = Color(0xFFF2F5FF); // نص فاتح
  static const muted = Color(0xFF9DB0D6); // نص ثانوي
  static const ok = Color(0xFF3DDC97); // أخضر: شغّال
  static const bad = Color(0xFFFF8A80); // أحمر فاتح: مشكلة

  // أسماء قديمة، منخليها لحتى ما ينكسر شي
  static const ink = night;
  static const amber = gold;
  static const paper = text;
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
        fontFamily: 'Tajawal',
        colorScheme: ColorScheme.fromSeed(
          seedColor: RasilColors.blue,
          brightness: Brightness.dark,
          primary: RasilColors.blue,
          secondary: RasilColors.gold,
          surface: RasilColors.night,
        ),
        scaffoldBackgroundColor: RasilColors.night,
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
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [RasilColors.deep, RasilColors.night],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(36),
                  child: Image.asset(
                    'assets/brand/rasil-logo.png',
                    width: 148,
                    height: 148,
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'رَسيل',
                  style: TextStyle(
                    fontSize: 48,
                    fontWeight: FontWeight.w800,
                    color: RasilColors.text,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'رسائلك إلك وبس',
                  style: TextStyle(fontSize: 18, color: RasilColors.muted),
                ),
                const SizedBox(height: 40),
                _ServerStatus(state: _state, onRetry: _check),
                const SizedBox(height: 16),
                Text(
                  'النسخة ٠.٠.٤ · قيد البناء',
                  style: TextStyle(
                    fontSize: 13,
                    color: RasilColors.muted.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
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
      ServerState.checking => (RasilColors.gold, 'عم نتصل بالسيرفر...'),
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
              style: TextStyle(color: RasilColors.gold),
            ),
          ),
      ],
    );
  }
}

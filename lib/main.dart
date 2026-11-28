import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  runApp(const RasilApp());
}

/// ألوان رَسيل المبدئية (رح تتغيّر لما نخلّص الهوية).
class RasilColors {
  static const ink = Color(0xFF0E2A3B); // حبر ليلي
  static const amber = Color(0xFFF2A541); // كهرماني دافي
  static const paper = Color(0xFFF7F3EC); // ورق
}

class RasilApp extends StatelessWidget {
  const RasilApp({super.key});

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
      home: const SplashScreen(),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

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
              Text(
                'النسخة ٠.٠.١ · قيد البناء',
                style: TextStyle(
                  fontSize: 13,
                  color: RasilColors.paper.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

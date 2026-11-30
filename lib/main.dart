import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/session.dart';
import 'screens/auth/splash_screen.dart';
import 'screens/home/home_shell.dart';
import 'theme/rasil_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSession.load();
  runApp(const RasilApp());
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
      theme: RasilTheme.light(),
      // إذا مسجّل من قبل، منفوت عالمحادثات مباشرة
      home: AppSession.isRegistered ? const HomeShell() : const SplashScreen(),
    );
  }
}

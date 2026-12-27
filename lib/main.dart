import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/session.dart';
import 'screens/auth/splash_screen.dart';
import 'screens/auth/vault_error_screen.dart';
import 'screens/call/call_screen.dart';
import 'screens/home/home_shell.dart';
import 'screens/live/live_invite_host.dart';
import 'screens/call/group_call_screen.dart';
import 'services/calls.dart';
import 'services/group_calls.dart';
import 'theme/rasil_theme.dart';
import 'widgets/update_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSession.load();
  // الدفعة ٣: شاشة المكالمة بتنفتح من أي مكان
  CallService.instance.screenBuilder = () => const CallScreen();
  // الدفعة ٦: شاشة المكالمة الجماعية
  GroupCallService.instance.screenBuilder = () => const GroupCallScreen();
  runApp(const RasilApp());
}

class RasilApp extends StatelessWidget {
  const RasilApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rasilNavigatorKey,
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
      // نسخة قديمة كتير (السيرفر قال): شاشة «يجب التحديث» فوق كل شي
      builder: (context, child) => UpdateGate(
        // المرحلة ٧.٣: دعوة سبورة أو مشاهدة، فوق أي شاشة
        child: LiveInviteHost(child: child ?? const SizedBox.shrink()),
      ),
      // إذا مسجّل من قبل، منفوت عالمحادثات مباشرة
      // إذا الخزنة ما انفتحت: «أعد المحاولة» (مش تسجيل جديد بيمحي الهوية)
      home: AppSession.loadFailed
          ? const VaultErrorScreen()
          : AppSession.isRegistered
              ? const HomeShell()
              : const SplashScreen(),
    );
  }
}

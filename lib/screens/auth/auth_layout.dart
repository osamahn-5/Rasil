import 'package:flutter/material.dart';

import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../home/home_shell.dart';

void goHome(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const HomeShell()),
    (route) => false,
  );
}

/// هيكل شاشات الدخول: الخلفية الليلية + رجوع + محتوى بيتمرّر.
class AuthLayout extends StatelessWidget {
  const AuthLayout({super.key, required this.children, this.back = true});

  final List<Widget> children;
  final bool back;

  @override
  Widget build(BuildContext context) {
    return RasilPage(
      backdrop: Backdrop.night,
      body: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        if (back) const BackCircle(onDark: true),
                      ],
                    ),
                  ),
                  ...children,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// سطر القفل تحت الزر (على الجزء الكحلي، فبالأبيض).
class LockNote extends StatelessWidget {
  const LockNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFF1C66E)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.white.withValues(alpha: 0.92)),
            ),
          ),
        ],
      ),
    );
  }
}

/// العنوان والشرح بشاشات الدخول.
class AuthTitle extends StatelessWidget {
  const AuthTitle(this.title, this.subtitle, {super.key});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(title, textAlign: TextAlign.center, style: t.headlineLarge),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: t.bodyLarge?.copyWith(color: RasilPalette.navy),
        ),
      ],
    );
  }
}

/// حقل بشاشات الدخول: زجاجي فاتح فوق الخلفية الليلية.
InputDecoration authFieldDecoration(BuildContext context, String hint) {
  OutlineInputBorder b(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: const Color(0xD9FBF3E6),
    border: b(const Color(0x99FFFFFF), 1.2),
    enabledBorder: b(const Color(0xB3FFFFFF), 1.2),
    focusedBorder: b(RasilPalette.blueLight, 1.8),
  );
}

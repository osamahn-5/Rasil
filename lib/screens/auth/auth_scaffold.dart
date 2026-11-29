import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

/// هيكل شاشات الدخول: خلفية ليلية + زر رجوع زجاجي + محتوى بيتمدد ويتمرّر.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.children, this.showBack = true});

  /// عناصر العمود. استعمل Spacer لدفع الزر لتحت.
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RasilNetworkBackground(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showBack)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: BackCircle(glassOnDark: true),
                          ),
                        )
                      else
                        const SizedBox(height: 12),
                      ...children,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// سطر القفل الصغير تحت الأزرار.
class LockNote extends StatelessWidget {
  const LockNote(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF0B2350);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFE0B65E)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: c, fontSize: 14),
          ),
        ),
      ],
    );
  }
}

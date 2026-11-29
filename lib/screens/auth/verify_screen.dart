import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/design_screen.dart';
import 'profile_screen.dart';
import 'splash_screen.dart';

class VerifyScreen extends StatefulWidget {
  const VerifyScreen({super.key});

  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _code.text;
    if (v.length < 6) {
      showRasilSnack(context, 'أدخل الرمز المكوّن من 6 أرقام');
      return;
    }
    if (v == '000000') {
      _attempts++;
      _code.clear();
      showRasilSnack(
        context,
        _attempts >= 3
            ? 'تم إيقاف المحاولات مؤقتاً'
            : 'الرمز غير صحيح. المحاولات المتبقية: ${5 - _attempts}',
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    const lefts = [0.0, 152.0, 305.0, 457.0, 610.0, 762.0];
    return DesignScreen(
      asset: 'assets/screens/verify.jpg',
      size: const Size(1065, 2244),
      darkIcons: false,
      background: const Color(0xFF1D3C7C),
      onSkip: () => goHome(context),
      placed: [
        hot(box(897, 130, 1017, 250), () => Navigator.of(context).maybePop(),
            radius: 60),
        Placed(box(95, 1076, 1000, 1229), (context, s) {
          final txt = _code.text;
          return Stack(
            children: [
              for (var i = 0; i < 6; i++)
                Positioned(
                  left: lefts[i] * s,
                  top: 0,
                  width: 143 * s,
                  height: 153 * s,
                  child: Center(
                    child: Text(
                      i < txt.length ? txt[i] : '',
                      style: TextStyle(
                        fontSize: 70 * s,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0B2350),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _code,
                    focusNode: _focus,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    onChanged: (v) {
                      if (v.length == 6) _submit();
                    },
                  ),
                ),
              ),
            ],
          );
        }),
        hot(box(95, 1330, 1000, 1500),
            () => showRasilSnack(context, 'إعادة الإرسال متاحة بعد انتهاء العدّ')),
        hot(box(95, 1500, 1000, 1700),
            () => showRasilSnack(context, 'الرسالة النصية متاحة لأرقام سوريا فقط')),
        hot(box(60, 2067, 1036, 2226), _submit, radius: 80),
      ],
    );
  }
}

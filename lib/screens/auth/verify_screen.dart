import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'auth_scaffold.dart';
import 'profile_screen.dart';

class VerifyScreen extends StatefulWidget {
  const VerifyScreen({super.key});

  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  static const _maxAttempts = 3;
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int _seconds = 45;
  int _attempts = 0;
  bool _error = false;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _seconds = 45;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        if (_seconds > 0) _seconds--;
        if (_seconds == 0) t.cancel();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text;
    if (code.length < 6 || _locked) return;
    // تحقق تجريبي: أي رمز مقبول ما عدا 000000 (يُستبدل بالسيرفر لاحقاً).
    if (code == '000000') {
      setState(() {
        _attempts++;
        _error = true;
        _controller.clear();
        if (_attempts >= _maxAttempts) _locked = true;
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final code = _controller.text;
    return AuthScaffold(
      children: [
        const SizedBox(height: 30),
        Text(
          'أدخل رمز التحقق',
          textAlign: TextAlign.center,
          style: text.headlineMedium?.copyWith(fontSize: 30),
        ),
        const SizedBox(height: 10),
        Text(
          'أرسلنا رمزاً من 6 أرقام إلى',
          textAlign: TextAlign.center,
          style: text.bodyLarge,
        ),
        const SizedBox(height: 4),
        Text(
          AppSession.fullPhone,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: text.titleMedium?.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 30),
        GestureDetector(
          onTap: _locked ? null : () => _focus.requestFocus(),
          child: Stack(
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 6; i++)
                      _DigitBox(
                        digit: i < code.length ? code[i] : '',
                        active: i == code.length && !_locked,
                        error: _error,
                      ),
                  ],
                ),
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    enabled: !_locked,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    onChanged: (_) {
                      setState(() => _error = false);
                      if (_controller.text.length == 6) _submit();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (_locked)
          Text(
            'تم إيقاف المحاولات مؤقتاً. حاول مرة أخرى لاحقاً.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(
              color: const Color(0xFFFFB4A8),
              fontWeight: FontWeight.w700,
            ),
          )
        else if (_error)
          Text(
            'الرمز غير صحيح. المحاولات المتبقية: ${_maxAttempts - _attempts}',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(
              color: const Color(0xFFFFB4A8),
              fontWeight: FontWeight.w700,
            ),
          )
        else
          Text(
            _seconds > 0
                ? 'يمكنك إعادة الإرسال بعد $_seconds ثانية'
                : 'لم يصلك الرمز؟',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: RasilPalette.navy),
          ),
        if (!_locked && _seconds == 0)
          Center(
            child: TextButton(
              onPressed: () {
                _startTimer();
                setState(() {});
                showRasilSnack(context, 'تم إرسال رمز جديد');
              },
              child: const Text('إعادة الإرسال'),
            ),
          ),
        const Spacer(),
        RasilButton(
          label: 'تأكيد',
          kind: RasilButtonKind.night,
          height: 62,
          onPressed: (code.length == 6 && !_locked) ? _submit : null,
        ),
        const SizedBox(height: 14),
        const LockNote('رسائلك مشفّرة ولا يراها أحد غيرك.'),
        const SizedBox(height: 20),
      ],
    );
  }
}

class _DigitBox extends StatelessWidget {
  const _DigitBox({
    required this.digit,
    required this.active,
    required this.error,
  });

  final String digit;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final border = error
        ? RasilPalette.danger
        : active
            ? RasilPalette.blueLight
            : const Color(0xFF3B5C9E);
    return Container(
      width: 48,
      height: 62,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xCCF3E7D0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: active || error ? 2 : 1.5),
      ),
      child: Text(
        digit,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 26),
      ),
    );
  }
}

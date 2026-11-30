import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../services/device.dart';
import '../../services/register_api.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'auth_layout.dart';
import 'profile_screen.dart';

class VerifyScreen extends StatefulWidget {
  const VerifyScreen({super.key, required this.start});

  /// جلسة التحقق من السيرفر (فيها رابط البوت).
  final RegisterStart start;

  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  static const _maxAttempts = 5;
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int _seconds = 60;
  int _left = _maxAttempts;
  bool _error = false;
  bool _busy = false;
  String? _lockMessage;
  late RegisterStart _start = widget.start;

  bool get _locked => _left <= 0 || _lockMessage != null;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _seconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _seconds = _seconds > 0 ? _seconds - 1 : 0);
      if (_seconds == 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _openBot() async {
    final ok = await openTelegram(_start.botUrl);
    if (!ok && mounted) {
      showRasilSnack(context, 'تعذّر فتح تيليغرام. تأكد أنه مثبّت على جهازك.');
    }
  }

  /// طلب رمز جديد = جلسة جديدة بالسيرفر، ومنفتح البوت من جديد.
  Future<void> _resend() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await startRegistration(
        phone: _start.phone,
        deviceId: await deviceId(),
      );
      if (!mounted) return;
      setState(() {
        _start = next;
        _error = false;
        _code.clear();
      });
      _startTimer();
      await _openBot();
    } on RegisterError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_locked || _busy) return;
    final v = _code.text;
    if (v.length < 6) {
      showRasilSnack(context, 'أدخل الرمز المكوّن من 6 أرقام');
      return;
    }
    setState(() => _busy = true);
    try {
      final ok = await verifyCode(sessionId: _start.sessionId, code: v);
      AppSession.verifiedPhone = ok.phone;
      AppSession.ticket = ok.ticket;
      await AppSession.save();
      if (!mounted) return;
      // ما في رجعة لشاشات التسجيل بعد النجاح
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
        (route) => false,
      );
    } on RegisterError catch (e) {
      if (!mounted) return;
      setState(() {
        _code.clear();
        if (e.code == 'wrong_code') {
          _error = true;
          _left = e.attemptsLeft ?? (_left - 1);
        } else if (e.code == 'phone_locked') {
          _left = 0;
          _lockMessage = e.message;
        } else {
          showRasilSnack(context, e.message);
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final code = _code.text;
    final sy = AppSession.countryCode == '+963';
    final mm = '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';
    return AuthLayout(
      children: [
        const SizedBox(height: 4),
        Center(
          child: Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.45),
              border: Border.all(color: Colors.white.withValues(alpha: 0.8)),
              boxShadow: const [
                BoxShadow(color: Color(0x33FFFFFF), blurRadius: 24),
              ],
            ),
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3B7BE0), Color(0xFF1B3F86), Color(0xFFD9A24A)],
              ).createShader(r),
              child: const Icon(Icons.mail_rounded, size: 48, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const AuthTitle(
          'أدخل رمز التحقق',
          'افتح بوت RasilVerifyBot@ على تيليغرام، واضغط «مشاركة رقمي»، ثم أدخل الرمز الذي يصلك للرقم',
        ),
        const SizedBox(height: 4),
        Text(
          AppSession.fullPhone,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: t.titleMedium?.copyWith(color: const Color(0xFF9A6418), fontSize: 18),
        ),
        const SizedBox(height: 14),
        RasilButton(
          label: 'فتح تيليغرام',
          icon: Icons.send_rounded,
          kind: RasilButtonKind.blue,
          height: 48,
          onPressed: _busy ? null : _openBot,
        ),
        const SizedBox(height: 18),
        GestureDetector(
          onTap: () => _focus.requestFocus(),
          child: Stack(
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _DigitBox(
                          digit: i < code.length ? code[i] : '',
                          active: i == code.length && !_locked,
                          error: _error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _code,
                    focusNode: _focus,
                    enabled: !_locked && !_busy,
                    autofocus: true,
                    showCursor: false,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    onChanged: (v) {
                      if (_error) setState(() => _error = false);
                      if (v.length == 6) _submit();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            Text('لم يصلك الرمز؟ ', style: t.bodyMedium?.copyWith(color: RasilPalette.navy)),
            if (_seconds > 0)
              Text('يمكنك إعادة الطلب بعد $mm',
                  style: t.bodyMedium?.copyWith(color: RasilPalette.navy))
            else
              GestureDetector(
                onTap: _busy ? null : _resend,
                child: Text('أعد الإرسال',
                    style: t.titleSmall?.copyWith(color: RasilPalette.blueDeep)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Opacity(
          opacity: sy ? 1 : 0.5,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showRasilSnack(
              context,
              sy
                  ? 'التحقق بالرسالة النصية سيتوفر قريباً. استخدم تيليغرام حالياً.'
                  : 'الرسالة النصية متاحة لأرقام سوريا فقط',
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.sms_outlined, size: 20, color: RasilPalette.navy),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text('إرسال الرمز برسالة نصية (أرقام سوريا فقط)',
                        style: t.titleSmall?.copyWith(fontSize: 14)),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(
              color: _error || _locked
                  ? const Color(0xE6A9443D)
                  : Colors.white.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.7)),
            ),
            child: Text(
              _locked
                  ? (_lockMessage ?? 'تم إيقاف المحاولات مؤقتاً، حاول لاحقاً')
                  : _error
                      ? 'الرمز غير صحيح. المحاولات المتبقية: $_left'
                      : 'المحاولات المتبقية: $_left',
              style: t.labelMedium?.copyWith(
                color: _error || _locked ? Colors.white : RasilPalette.navy,
              ),
            ),
          ),
        ),
        const Spacer(),
        const SizedBox(height: 20),
        RasilButton(
          label: _busy ? 'جارٍ التحقق…' : 'تأكيد',
          onPressed: code.length == 6 && !_locked && !_busy ? _submit : null,
        ),
        const LockNote('رسائلك مشفّرة ولا يراها أحد غيرك.'),
      ],
    );
  }
}

class _DigitBox extends StatelessWidget {
  const _DigitBox({required this.digit, required this.active, required this.error});

  final String digit;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final border = error
        ? const Color(0xFFC0392B)
        : active
            ? RasilPalette.blueLight
            : const Color(0xFF8C9BB8);
    return AspectRatio(
      aspectRatio: 0.86,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xE6FBF3E6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: active || error ? 2 : 1.2),
          boxShadow: active
              ? const [BoxShadow(color: Color(0x665A93EE), blurRadius: 12)]
              : null,
        ),
        child: Text(
          digit,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
    );
  }
}

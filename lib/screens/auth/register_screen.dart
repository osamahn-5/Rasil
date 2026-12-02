import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../services/device.dart';
import '../../services/register_api.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'auth_layout.dart';
import 'verify_screen.dart';

/// الدول المتاحة لرمز الهاتف (مستعملة كمان بـ «مراسلة جديدة»).
const List<(String, String)> kCountries = [
  ('سوريا', '+963'),
  ('تركيا', '+90'),
  ('الأردن', '+962'),
  ('لبنان', '+961'),
  ('العراق', '+964'),
  ('السعودية', '+966'),
  ('الإمارات', '+971'),
  ('ألمانيا', '+49'),
];

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _phone = TextEditingController();
  String _code = '+963';
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RasilPalette.creamTop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final c in kCountries)
              ListTile(
                title: Text(c.$1, style: Theme.of(ctx).textTheme.titleMedium),
                trailing: Text(c.$2,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(ctx).textTheme.bodyLarge),
                onTap: () => Navigator.of(ctx).pop(c.$2),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _code = picked);
  }

  Future<void> _next() async {
    if (_busy) return;
    // الصفر بأول الرقم المحلي (0933...) ما بينكتب مع رمز الدولة
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
    if (digits.length < 6) {
      showRasilSnack(context, 'أدخل رقم هاتفك');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final id = await deviceId();
      final start = await startRegistration(phone: '$_code$digits', deviceId: id);
      AppSession.countryCode = _code;
      AppSession.phone = digits;
      if (!mounted) return;
      if (start.codeSent) {
        // الرمز وصله قبل ولسا صالح: ما منفتح تيليغرام، بيكتب نفس الرمز
        showRasilSnack(context, 'أُرسل إليك الرمز سابقاً على تيليغرام، وما زال صالحاً.');
      } else {
        // منفتح البوت مباشرة، ومنروح لشاشة الرمز
        final opened = await openTelegram(start.botUrl);
        if (!mounted) return;
        if (!opened) showRasilSnack(context, 'تعذّر فتح تيليغرام. تأكد أنه مثبّت على جهازك.');
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => VerifyScreen(start: start)),
      );
    } on RegisterError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AuthLayout(
      children: [
        const SizedBox(height: 6),
        Center(
          child: Image.asset('assets/brand/rasil-mark.png',
              width: 104, height: 104, filterQuality: FilterQuality.medium),
        ),
        const Center(child: Wordmark(size: 40)),
        const SizedBox(height: 14),
        const AuthTitle(
          'أهلاً بك',
          'أدخل رقم هاتفك لنرسل إليك رمز التحقق عبر تيليغرام.',
        ),
        const SizedBox(height: 26),
        Text('رقم الهاتف', style: t.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')),
                ],
                style: t.bodyLarge?.copyWith(fontSize: 18),
                decoration: authFieldDecoration(context, '9XX XXX XXX'),
                onSubmitted: (_) => _next(),
              ),
            ),
            const SizedBox(width: 10),
            Material(
              color: const Color(0xD9FBF3E6),
              shape: const StadiumBorder(
                side: BorderSide(color: Color(0xB3FFFFFF), width: 1.2),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: _pickCountry,
                child: SizedBox(
                  height: 54,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        Text(_code, textDirection: TextDirection.ltr, style: t.titleMedium),
                        const SizedBox(width: 2),
                        const Icon(Icons.keyboard_arrow_down_rounded,
                            color: RasilPalette.navy, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'التحقق عبر تيليغرام متاح لجميع الدول، أما التحقق بالرسالة النصية فمتاح حالياً لأرقام سوريا (\u2066+963\u2069) فقط.',
          style: t.bodyMedium?.copyWith(color: RasilPalette.navy),
        ),
        const Spacer(),
        const SizedBox(height: 20),
        RasilButton(
          label: _busy ? 'جارٍ الإرسال…' : 'متابعة',
          onPressed: _busy ? null : _next,
        ),
        const LockNote('عدد المحاولات محدود حفاظاً على الخدمة.'),
      ],
    );
  }
}

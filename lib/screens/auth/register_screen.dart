import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/session.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'auth_scaffold.dart';
import 'verify_screen.dart';

const List<(String, String)> _countries = [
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
      builder: (ctx) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final c in _countries)
                ListTile(
                  title: Text(c.$1),
                  trailing: Text(c.$2, textDirection: TextDirection.ltr),
                  onTap: () => Navigator.of(ctx).pop(c.$2),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) setState(() => _code = picked);
  }

  void _continue() {
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) {
      showRasilSnack(context, 'أدخل رقم هاتفك');
      return;
    }
    AppSession.countryCode = _code;
    AppSession.phone = _phone.text.trim();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VerifyScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AuthScaffold(
      children: [
        const SizedBox(height: 4),
        const Center(child: WordmarkLogo(markSize: 96, wordWidth: 120)),
        const SizedBox(height: 8),
        Text(
          'أهلاً بك',
          textAlign: TextAlign.center,
          style: text.headlineMedium?.copyWith(fontSize: 30),
        ),
        const SizedBox(height: 8),
        Text(
          'أدخل رقم هاتفك لنرسل إليك رمز التحقق عبر تيليغرام.',
          textAlign: TextAlign.center,
          style: text.bodyLarge,
        ),
        const SizedBox(height: 26),
        Text('رقم الهاتف', style: text.titleSmall),
        const SizedBox(height: 10),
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
                style: text.bodyLarge?.copyWith(fontSize: 20),
                decoration: _fieldDecoration('9XX XXX XXX'),
              ),
            ),
            const SizedBox(width: 10),
            _CodeChip(code: _code, onTap: _pickCountry),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'التحقق عبر تيليغرام متاح لجميع الدول، أما التحقق بالرسالة النصية فمتاح حالياً لأرقام سوريا (+963) فقط.',
          style: text.bodyMedium?.copyWith(height: 1.7),
        ),
        const Spacer(),
        RasilButton(
          label: 'متابعة',
          kind: RasilButtonKind.night,
          height: 62,
          onPressed: _continue,
        ),
        const SizedBox(height: 14),
        const LockNote('عدد المحاولات محدود حفاظاً على الخدمة.'),
        const SizedBox(height: 20),
      ],
    );
  }
}

InputDecoration _fieldDecoration(String hint) {
  const border = BorderSide(color: Color(0xFF3B5C9E), width: 1.5);
  return InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: const Color(0xCCF3E7D0),
    contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: border,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: border,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: const BorderSide(color: RasilPalette.blueLight, width: 2),
    ),
  );
}

class _CodeChip extends StatelessWidget {
  const _CodeChip({required this.code, required this.onTap});

  final String code;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xA6F3E7D0),
      shape: const StadiumBorder(
        side: BorderSide(color: Color(0x99FFFFFF)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.ltr,
              children: [
                Text(
                  code,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontSize: 20),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: RasilPalette.navy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

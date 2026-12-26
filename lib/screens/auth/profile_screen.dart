import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../services/register_api.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../more/backup_screen.dart';
import 'auth_layout.dart';
import 'register_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// [restore]: بعد ما ينعمل الحساب منفتح شاشة استعادة النسخة الاحتياطية.
  Future<void> _done({bool restore = false}) async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      showRasilSnack(context, 'اكتب اسمك أولاً');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // ١) المفاتيح بتتولّد هون على الموبايل، والخاصة منها ما بتطلع منه
      final Map<String, dynamic> keys;
      try {
        keys = await AppSession.prepareKeys();
      } catch (_) {
        throw const RegisterError('keys', 'تعذّر إنشاء مفاتيح التشفير على هذا الجهاز.');
      }
      // ٢) منرفع العامة بس مع التذكرة (طلب واحد)
      final id = await createAccount(ticket: AppSession.ticket, keys: keys);
      // ٣) منحفظ رقم الحساب والاسم بالخزنة المشفّرة
      await AppSession.finish(id, n);
      if (!mounted) return;
      final nav = Navigator.of(context);
      goHome(context);
      if (restore) nav.push(MaterialPageRoute<void>(builder: (_) => const RestoreScreen()));
    } on RegisterError catch (e) {
      if (!mounted) return;
      showRasilSnack(context, e.message);
      if (e.code == 'ticket_expired' || e.code == 'banned') {
        await AppSession.reset();
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const RegisterScreen()),
          (route) => false,
        );
      }
    } catch (_) {
      if (mounted) showRasilSnack(context, 'حدث خطأ غير متوقع. حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AuthLayout(
      back: false,
      children: [
        const SizedBox(height: 18),
        const AuthTitle(
          'أنشئ ملفك الشخصي',
          'أضف اسمك ليتعرّف عليك أصدقاؤك.',
        ),
        const SizedBox(height: 26),
        Text('الاسم', style: t.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textInputAction: TextInputAction.done,
          enabled: !_busy,
          onSubmitted: (_) => _done(),
          style: t.bodyLarge?.copyWith(fontSize: 18),
          decoration: authFieldDecoration(context, 'اكتب اسمك'),
        ),
        const SizedBox(height: 8),
        Text('يظهر هذا الاسم لجهات اتصالك.',
            style: t.bodyMedium?.copyWith(color: RasilPalette.navy)),
        const Spacer(),
        const SizedBox(height: 20),
        RasilButton(
          label: _busy ? 'جارٍ إنشاء حسابك…' : 'ابدأ',
          onPressed: _busy ? null : _done,
        ),
        const SizedBox(height: 10),
        RasilButton(
          label: 'ابدأ واستعد نسخة احتياطية',
          kind: RasilButtonKind.ghost,
          height: 48,
          onPressed: _busy ? null : () => _done(restore: true),
        ),
        const LockNote('رسائلك مشفّرة ولا يراها أحد غيرك.'),
      ],
    );
  }
}

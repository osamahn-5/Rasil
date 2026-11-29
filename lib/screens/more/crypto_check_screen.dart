import 'package:flutter/material.dart';

import '../../services/crypto_check.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';

/// شاشة مخفية: «فحص التشفير». بتفتح بضغطة مطوّلة على «عن رَسيل» بالإعدادات.
class CryptoCheckScreen extends StatefulWidget {
  const CryptoCheckScreen({super.key});

  @override
  State<CryptoCheckScreen> createState() => _CryptoCheckScreenState();
}

class _CryptoCheckScreenState extends State<CryptoCheckScreen> {
  bool _running = false;
  CryptoCheckResult? _result;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _result = null;
    });
    final r = await runCryptoSelfTest();
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _result;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: 'فحص التشفير'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'يُنشئ هذا الفحص شخصين تجريبيين داخل الهاتف، ويُجري بينهما جلسة '
                    'مشفّرة ببروتوكول Signal ويتبادلان رسائل. لا يتصل بالإنترنت ولا يحفظ شيئاً.',
                    style: t.bodyLarge,
                  ),
                ),
                const SizedBox(height: 16),
                RasilButton(
                  label: _running ? 'جارٍ الفحص…' : 'ابدأ الفحص',
                  icon: Icons.lock_outline_rounded,
                  onPressed: _running ? null : _run,
                ),
                const SizedBox(height: 16),
                if (_running)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(color: RasilPalette.blue),
                    ),
                  ),
                if (r != null) ...[
                  GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          r.ok ? Icons.verified_rounded : Icons.error_outline_rounded,
                          color: r.ok ? RasilPalette.ok : RasilPalette.danger,
                          size: 34,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.ok ? 'نجح الفحص' : 'فشل الفحص', style: t.titleLarge),
                              Text('المدة: ${r.ms} مللي ثانية', style: t.bodyMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final s in r.steps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded,
                              color: RasilPalette.ok, size: 20),
                          const SizedBox(width: 10),
                          Expanded(child: Text(s, style: t.bodyLarge)),
                        ],
                      ),
                    ),
                  if (r.error != null)
                    GlassCard(
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(
                        r.error!,
                        textDirection: TextDirection.ltr,
                        style: t.bodyMedium?.copyWith(color: RasilPalette.danger),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

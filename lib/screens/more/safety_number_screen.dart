import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';

/// رمز الأمان مع شخص: ٦٠ رقماً (١٢ مجموعة). إذا تطابقت عندك وعنده، فالمحادثة
/// مشفّرة بينكما فقط ولا أحد في المنتصف. الحساب محلي بالكامل (بلا أي طلب للسيرفر).
class SafetyNumberScreen extends StatefulWidget {
  const SafetyNumberScreen({super.key, required this.peer, required this.title});

  final String peer;
  final String title;

  @override
  State<SafetyNumberScreen> createState() => _SafetyNumberScreenState();
}

class _SafetyNumberScreenState extends State<SafetyNumberScreen> {
  SafetyInfo? _info;
  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    SafetyInfo? info;
    try {
      info = await ChatStore.safetyNumber(widget.peer);
    } catch (_) {
      info = null;
    }
    if (!mounted) return;
    setState(() {
      _info = info;
      _loaded = true;
    });
  }

  Future<void> _set(bool verified) async {
    if (_busy) return;
    _busy = true;
    try {
      final ok = await Messenger.instance.setSafety(widget.peer, verified);
      if (!mounted) return;
      if (!ok) {
        showRasilSnack(context, 'تعذّر تنفيذ العملية. حاول مجدداً.');
        return;
      }
      await _load();
      if (mounted) {
        showRasilSnack(context, verified ? 'تم التحقق من رمز الأمان' : 'أُلغي التحقق');
      }
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر تنفيذ العملية. حاول مجدداً.');
    } finally {
      _busy = false;
    }
  }

  /// الرمز تغيّر بعد التحقق: المتابعة بلا تحقق تحتاج تأكيداً صريحاً.
  Future<void> _continueUnverified() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('المتابعة دون تحقق؟'),
        content: const Text(
          'سيُستأنف الإرسال دون التأكد من أن الرمز الجديد يخص الشخص نفسه. '
          'الأفضل مقارنة الرمز معه أولاً، وجهاً لوجه أو عبر مكالمة.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('متابعة')),
        ],
      ),
    );
    if (ok == true) await _set(false);
  }

  Future<void> _copy() async {
    final d = _info?.digits;
    if (d == null) return;
    await Clipboard.setData(ClipboardData(text: _info!.groups.join(' ')));
    if (mounted) showRasilSnack(context, 'نُسخ رمز الأمان');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final info = _info;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
        children: [
          const PageHeader(title: 'رمز الأمان'),
          if (!_loaded)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (info == null)
            GlassCard(
              padding: const EdgeInsets.all(18),
              child: Text(
                'لا يتوفر رمز أمان بعد. يظهر الرمز بعد أول رسالة بينك وبين ${widget.title}.',
                style: t.bodyMedium,
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            if (info.safety == SafetyState.changed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassCard(
                  key: const Key('safety-changed'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: RasilPalette.danger),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'تغيّر رمز الأمان مع ${widget.title} بعد أن تحققت منه. '
                          'أُوقف الإرسال والمكالمات حتى تقارن الرمز الجديد وتؤكده.',
                          style: t.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
              child: Column(
                children: [
                  _DigitsGrid(groups: info.groups),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('نسخ'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'قارن هذه الأرقام مع ما يظهر على جهاز ${widget.title}، وجهاً لوجه أو عبر مكالمة. '
              'إذا تطابقت، فرسائلكما مشفّرة بينكما فقط ولا يستطيع أحد قراءتها، ولا حتى خادم رَسيل.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 20),
            if (info.safety == SafetyState.verified) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.verified_user_rounded, color: RasilPalette.ok),
                  const SizedBox(width: 6),
                  Text('تم التحقق', style: t.titleMedium),
                ],
              ),
              const SizedBox(height: 12),
              RasilButton(
                label: 'إلغاء التحقق',
                kind: RasilButtonKind.ghost,
                onPressed: () => _set(false),
              ),
            ] else if (info.safety == SafetyState.changed) ...[
              RasilButton(
                label: 'تطابق الرمز الجديد، تأكيد',
                icon: Icons.verified_user_rounded,
                onPressed: () => _set(true),
              ),
              const SizedBox(height: 10),
              RasilButton(
                label: 'متابعة دون تحقق',
                kind: RasilButtonKind.ghost,
                onPressed: _continueUnverified,
              ),
            ] else
              RasilButton(
                label: 'وضع علامة «تم التحقق»',
                icon: Icons.verified_user_outlined,
                onPressed: () => _set(true),
              ),
          ],
        ],
      ),
    );
  }
}

/// ١٢ مجموعة × ٥ أرقام بثلاثة أعمدة، من اليسار لليمين (أسهل للمقارنة).
class _DigitsGrid extends StatelessWidget {
  const _DigitsGrid({required this.groups});

  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge?.copyWith(
          // أرقام بعرض ثابت بخط التطبيق (أسهل للمقارنة عمود بعمود)
          fontFeatures: const [FontFeature.tabularFigures()],
          letterSpacing: 1.5,
          color: RasilPalette.navy,
        );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          for (var r = 0; r < groups.length; r += 3)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = r; i < r + 3 && i < groups.length; i++)
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(groups[i], key: Key('sg-$i'), style: style),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

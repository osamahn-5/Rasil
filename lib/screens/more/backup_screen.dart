import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/backup.dart';
import '../../services/device.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

/// الدفعة ٨: النسخة الاحتياطية المشفّرة (إنشاء، رمز الاستعادة، استعادة).
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  BackupInfo _info = const BackupInfo();
  bool _media = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final i = await Backup.info();
      if (mounted) setState(() => _info = i);
    } catch (_) {}
  }

  Future<void> _create() async {
    if (_busy) return;
    if (!_info.ready) {
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const RecoveryCodeScreen(confirm: true)),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final n = await Backup.create(media: _media);
      if (mounted && n != null) showRasilSnack(context, 'حُفظت النسخة الاحتياطية. احتفظ بالملف وبالرمز.');
    } on BackupError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  /// الرمز بيفتح كل النسخ، فمنطلب قفل الموبايل قبل ما نعرضه.
  Future<void> _showCode() async {
    final r = await deviceAuth(title: 'رمز الاستعادة');
    if (!mounted) return;
    if (r == 'fail') {
      showRasilSnack(context, 'لم يتم التحقق.');
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RecoveryCodeScreen(confirm: !_info.ready)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final last = _info.last;
    return PopScope(
      canPop: !_busy,
      child: RasilPage(
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
          children: [
            const PageHeader(title: 'النسخة الاحتياطية'),
            GlassCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        last == null ? Icons.shield_outlined : Icons.verified_user_rounded,
                        color: last == null ? RasilPalette.gold : RasilPalette.ok,
                        size: 34,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر نسخة', style: t.bodySmall),
                            Text(last == null ? 'لا توجد نسخة بعد' : _date(last), style: t.titleMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'تُحفظ محادثاتك في ملف مشفّر تختار أنت مكانه: على الهاتف أو في Google Drive. '
                    'لا يستطيع أحد فتحه دون رمز الاستعادة، ولا يمر عبر خادم رَسيل.',
                    style: t.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SettingRow(
              icon: Icons.perm_media_outlined,
              title: 'تضمين الصور والملفات',
              subtitle: _info.mediaBytes > 0 ? 'نحو ${_size(_info.mediaBytes)}' : 'لا توجد ملفات حالياً',
              trailing: RasilSwitch(value: _media, onChanged: _busy ? (_) {} : _setMedia),
              onTap: _busy ? null : () => _setMedia(!_media),
            ),
            const SizedBox(height: 4),
            if (_busy)
              const _Progress('جارٍ حفظ النسخة الاحتياطية…')
            else
              RasilButton(label: 'إنشاء نسخة احتياطية', icon: Icons.save_alt_rounded, onPressed: _create),
            const SizedBox(height: 22),
            SettingRow(
              icon: Icons.key_rounded,
              title: 'رمز الاستعادة',
              chevron: true,
              onTap: _busy ? null : _showCode,
            ),
            SettingRow(
              icon: Icons.restore_rounded,
              title: 'استعادة من نسخة',
              chevron: true,
              onTap: _busy
                  ? null
                  : () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const RestoreScreen()),
                      );
                      await _load();
                    },
            ),
            const SizedBox(height: 6),
            Text('الرسائل المؤقتة لا تدخل في النسخة الاحتياطية.', style: t.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  void _setMedia(bool v) => setState(() => _media = v);

  static String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}/${d.month}/${d.day} - ${two(d.hour)}:${two(d.minute)}';
  }

  static String _size(int b) {
    final mb = b / (1024 * 1024);
    if (mb < 1) return 'أقل من ١ ميغابايت';
    return mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} غيغابايت' : '${mb.round()} ميغابايت';
  }
}

/// شريط التقدّم (منسأل Kotlin مرتين بالثانية، بلا أي طلب للسيرفر).
class _Progress extends StatefulWidget {
  const _Progress(this.label);

  final String label;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  Timer? _timer;
  double? _value;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final v = await Backup.progress();
      if (mounted) setState(() => _value = v);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.label, style: t.titleMedium),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _value,
              minHeight: 8,
              color: RasilPalette.blue,
              backgroundColor: RasilPalette.cardBorder,
            ),
          ),
          const SizedBox(height: 10),
          Text('أبقِ رَسيل مفتوحاً حتى تنتهي العملية.', style: t.bodySmall),
        ],
      ),
    );
  }
}

/// رمز الاستعادة: ٦٤ خانة. [confirm] = أول مرة، لازم يأكّد إنه حفظه.
class RecoveryCodeScreen extends StatefulWidget {
  const RecoveryCodeScreen({super.key, this.confirm = false});

  final bool confirm;

  @override
  State<RecoveryCodeScreen> createState() => _RecoveryCodeScreenState();
}

class _RecoveryCodeScreenState extends State<RecoveryCodeScreen> {
  String? _code;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    Backup.code().then((c) {
      if (mounted) setState(() => _code = c.toUpperCase());
    }).catchError((Object _) {
      if (mounted) showRasilSnack(context, 'تعذّر إنشاء الرمز. حاول مجدداً.');
    });
  }

  List<String> get _groups {
    final c = _code ?? '';
    return [for (var i = 0; i + 4 <= c.length; i += 4) c.substring(i, i + 4)];
  }

  Future<void> _copy() async {
    try {
      await Backup.copyCode(_groups.join(' '));
      if (mounted) showRasilSnack(context, 'نُسخ الرمز. ألصقه في مكان آمن.');
    } on BackupError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    }
  }

  Future<void> _continue() async {
    try {
      await Backup.confirmCode();
      if (mounted) Navigator.of(context).pop(true);
    } on BackupError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
        children: [
          const PageHeader(title: 'رمز الاستعادة'),
          Text(
            'هذا الرمز هو المفتاح الوحيد لنسختك الاحتياطية. اكتبه على ورقة أو احفظه في مدير كلمات السر.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
            child: _code == null
                ? const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    children: [
                      _CodeGrid(groups: _groups),
                      const SizedBox(height: 6),
                      Text('الأرقام بالأزرق، والحروف بالكحلي.', style: t.bodySmall),
                      TextButton.icon(
                        onPressed: _copy,
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('نسخ'),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: RasilPalette.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'إذا ضاع الرمز فلن تُفتح النسخة أبداً، ولا يستطيع فريق رَسيل استرجاعه. لا ترسله لأحد.',
                    style: t.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          if (widget.confirm) ...[
            const SizedBox(height: 10),
            CheckboxListTile(
              value: _saved,
              onChanged: _code == null ? null : (v) => setState(() => _saved = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: RasilPalette.navy,
              contentPadding: EdgeInsets.zero,
              title: Text('حفظتُ الرمز في مكان آمن', style: t.titleMedium),
            ),
            const SizedBox(height: 8),
            RasilButton(label: 'متابعة', onPressed: _saved ? _continue : null),
          ],
        ],
      ),
    );
  }
}

/// ١٦ مجموعة × ٤، من اليسار لليمين. لون الأرقام غير لون الحروف (0 و O، ‏1 و I).
class _CodeGrid extends StatelessWidget {
  const _CodeGrid({required this.groups});

  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.titleLarge?.copyWith(letterSpacing: 2, color: RasilPalette.navy);
    final digit = base?.copyWith(color: RasilPalette.blue);
    bool isDigit(String c) => c.compareTo('0') >= 0 && c.compareTo('9') <= 0;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          for (var r = 0; r < groups.length; r += 4)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  for (var i = r; i < r + 4 && i < groups.length; i++)
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text.rich(
                            key: Key('code-$i'),
                            TextSpan(children: [
                              for (final c in groups[i].split('')) TextSpan(text: c, style: isDigit(c) ? digit : base),
                            ]),
                          ),
                        ),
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

/// استعادة: ملف، وبعده الرمز. ما بتمسح شي موجود (دمج).
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _code = TextEditingController();
  bool _picked = false;
  bool _busy = false;
  bool _picking = false;
  int? _restored;

  @override
  void dispose() {
    _code.dispose();
    // نسخة الملف المؤقتة عندنا (مشفّرة) ما عاد إلها لزوم
    if (_restored == null) unawaited(Backup.drop());
    super.dispose();
  }

  static String _clean(String s) => s.replaceAll(RegExp('[^A-Za-z0-9]'), '');

  Future<void> _pick() async {
    if (_picking || _busy) return;
    setState(() => _picking = true);
    try {
      final ok = await Backup.pick();
      if (mounted && ok) setState(() => _picked = true);
    } on BackupError catch (e) {
      if (!mounted) return;
      setState(() => _picked = false);
      showRasilSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    if (_clean(_code.text).length != 64) {
      showRasilSnack(context, const BackupError('bad_code').message);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final n = await Backup.restore(_code.text);
      if (mounted) setState(() => _restored = n);
    } on BackupError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final restored = _restored;
    return PopScope(
      canPop: !_busy,
      child: RasilPage(
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
          children: [
            const PageHeader(title: 'استعادة نسخة احتياطية'),
            if (restored != null) ...[
              GlassCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    const Icon(Icons.check_circle_rounded, color: RasilPalette.ok, size: 52),
                    const SizedBox(height: 10),
                    Text('تمت الاستعادة', style: t.titleLarge),
                    const SizedBox(height: 6),
                    Text(
                      restored == 0 ? 'كل رسائل هذه النسخة موجودة لديك.' : 'عدد الرسائل المستعادة: $restored',
                      style: t.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              RasilButton(label: 'تم', onPressed: () => Navigator.of(context).pop()),
            ] else ...[
              Text(
                'تعود محادثاتك القديمة إلى جانب الحالية، ولا يُحذف شيء موجود. تصلح النسخة لرقم الهاتف نفسه فقط.',
                style: t.bodyMedium,
              ),
              const SizedBox(height: 14),
              SettingRow(
                icon: _picked ? Icons.check_circle_rounded : Icons.folder_open_rounded,
                title: _picking ? 'جارٍ قراءة الملف…' : (_picked ? 'تم اختيار الملف' : '١. اختر ملف النسخة'),
                subtitle: _picked ? 'اضغط لاختيار ملف آخر' : 'اسمه يبدأ بـ Rasil وينتهي بـ rasilbackup.',
                chevron: true,
                onTap: _busy || _picking ? null : _pick,
              ),
              const SizedBox(height: 6),
              if (_picked) ...[
                Text('٢. أدخل رمز الاستعادة', style: t.titleSmall),
                const SizedBox(height: 8),
                TextField(
                  controller: _code,
                  enabled: !_busy,
                  minLines: 3,
                  maxLines: 5,
                  autocorrect: false,
                  enableSuggestions: false,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  keyboardType: TextInputType.visiblePassword,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\s-]'))],
                  style: t.titleMedium?.copyWith(letterSpacing: 1.5),
                  decoration: InputDecoration(
                    hintText: 'ABCD 1234 …',
                    hintTextDirection: TextDirection.ltr,
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.85),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: const BorderSide(color: RasilPalette.cardBorder),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 6),
                Text('${_clean(_code.text).length} من 64', style: t.bodySmall),
                const SizedBox(height: 14),
                if (_busy)
                  const _Progress('جارٍ استعادة محادثاتك…')
                else
                  RasilButton(label: 'استعادة', icon: Icons.restore_rounded, onPressed: _restore),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

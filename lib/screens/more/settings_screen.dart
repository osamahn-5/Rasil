import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../services/chat_store.dart';
import '../../services/media_service.dart';
import '../../services/messenger.dart';
import '../../services/push.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../auth/splash_screen.dart';
import 'crypto_check_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _saver = false;

  @override
  void initState() {
    super.initState();
    MediaService.instance.loadPrefs();
  }

  /// قائمة خيارات وحفظ الاختيار (إعدادات الوسائط).
  Future<void> _choose({
    required String title,
    required String key,
    required String current,
    required Map<String, String> options,
  }) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(title, style: Theme.of(ctx).textTheme.bodyMedium),
            ),
            for (final e in options.entries)
              ListTile(
                title: Text(e.value),
                trailing: e.key == current ? const Icon(Icons.check_rounded, color: RasilPalette.navy) : null,
                onTap: () => Navigator.of(ctx).pop(e.key),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || choice == current) return;
    await MediaService.instance.setPref(key, choice);
    if (mounted) showRasilSnack(context, 'تم الحفظ');
  }

  /// شرح وأزرار لأذونات شاشة المكالمة فوق القفل.
  Future<void> _callScreenHelp() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'لتظهر شاشة المكالمة وهاتفك مقفل:\n'
                '١. اسمح «بالظهور فوق التطبيقات».\n'
                '٢. من أذونات التطبيق فعّل «العرض على شاشة القفل» و«النوافذ المنبثقة» إن وُجدت '
                '(خاصة في realme وOPPO وXiaomi).\n'
                '٣. أوقف «توفير البطارية» لرَسيل.',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              RasilButton(
                label: 'الظهور فوق التطبيقات',
                kind: RasilButtonKind.blue,
                height: 46,
                onPressed: RasilPush.openOverlaySettings,
              ),
              const SizedBox(height: 8),
              RasilButton(
                label: 'أذونات التطبيق',
                kind: RasilButtonKind.slate,
                height: 46,
                onPressed: RasilPush.openAppSettings,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// مين بيشوف «آخر ظهور» و«متصل» (الدفعة ١). متل واتساب: يلي بيخبّي تبعو ما بيشوف تبع غيرو.
  Future<void> _privacy() async {
    final current = Messenger.instance.seenPolicy.value;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        Widget opt(String v, String label) => ListTile(
              title: Text(label),
              trailing: v == current ? const Icon(Icons.check_rounded, color: RasilPalette.navy) : null,
              onTap: () => Navigator.of(ctx).pop(v),
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Text(
                  'من يرى آخر ظهوري وأنني متصل؟ إذا أخفيته، لن ترى آخر ظهور الآخرين أيضاً.',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
              ),
              opt('all', 'الجميع'),
              opt('contacts', 'جهات اتصالي'),
              opt('nobody', 'لا أحد'),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (choice == null || choice == current) return;
    try {
      await Messenger.instance.setSeenPolicy(choice);
      if (mounted) showRasilSnack(context, 'تم الحفظ');
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر الحفظ. حاول مجدداً.');
    }
  }

  /// المحظورين: الضغط على واحد بيلغي حظره.
  Future<void> _blocked() async {
    final all = await ChatStore.chats();
    final list = all.where((c) => c.contact.state == PeerState.blocked).toList();
    if (!mounted) return;
    if (list.isEmpty) {
      showRasilSnack(context, 'لا يوجد مستخدمون محظورون');
      return;
    }
    final peer = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text('اضغط على مستخدم لإلغاء حظره', style: Theme.of(ctx).textTheme.bodyMedium),
            ),
            for (final c in list)
              ListTile(
                leading: const Icon(Icons.block_rounded, color: Color(0xFFB3423A)),
                title: Text(c.contact.title),
                onTap: () => Navigator.of(ctx).pop(c.contact.peer),
              ),
          ],
        ),
      ),
    );
    if (peer == null) return;
    await Messenger.instance.setBlocked(peer, false);
    if (mounted) showRasilSnack(context, 'تم إلغاء الحظر');
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RasilPalette.creamTop,
        title: Text('تسجيل الخروج', style: Theme.of(ctx).textTheme.titleLarge),
        content: Text('هل تريد تسجيل الخروج من رَسيل؟',
            style: Theme.of(ctx).textTheme.bodyLarge),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('خروج', style: TextStyle(color: Color(0xFFA9443D)))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    void soon(String m) => showRasilSnack(context, m);
    final name = AppSession.name.isEmpty ? 'اسمك هنا' : AppSession.name;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: 'الإعدادات'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              children: [
                GlassCard(
                  onTap: () => soon('تعديل الملف الشخصي قريباً'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Avatar(letter: name.characters.first, size: 62),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: t.titleLarge),
                            Text(AppSession.fullPhone,
                                textDirection: TextDirection.ltr, style: t.bodyMedium),
                          ],
                        ),
                      ),
                      const Icon(Icons.edit_outlined, color: RasilPalette.navy, size: 22),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SettingRow(
                  icon: Icons.dark_mode_outlined,
                  title: 'المظهر',
                  trailing: RasilSegmented(
                    options: const ['فاتح', 'غامق'],
                    index: 0,
                    expand: false,
                    height: 36,
                    onChanged: (i) {
                      if (i == 1) soon('المظهر الغامق قريباً');
                    },
                  ),
                ),
                SettingRow(
                  icon: Icons.notifications_none_rounded,
                  title: 'الإشعارات',
                  chevron: true,
                  onTap: () => soon('إعدادات الإشعارات قريباً'),
                ),
                SettingRow(
                  icon: Icons.shield_outlined,
                  title: 'آخر ظهور',
                  chevron: true,
                  onTap: _privacy,
                ),
                SettingRow(
                  icon: Icons.high_quality_outlined,
                  title: 'جودة الصور والفيديو المرسلة',
                  chevron: true,
                  onTap: () => _choose(
                    title: 'جودة ما ترسله. الجودة الأعلى أوضح لكنها تستهلك إنترنت أكثر عندك وعند المستلم.',
                    key: 'quality',
                    current: MediaService.instance.quality.value,
                    options: const {
                      'high': 'عالية (الدقة الأصلية)',
                      'medium': 'متوسطة (حتى 1080p)',
                      'low': 'موفّرة (480p، أقل استهلاك)',
                    },
                  ),
                ),
                SettingRow(
                  icon: Icons.download_for_offline_outlined,
                  title: 'التنزيل التلقائي للصور والصوتيات',
                  chevron: true,
                  onTap: () => _choose(
                    title: 'الفيديو لا يُنزَّل تلقائياً أبداً، بل عند الضغط عليه.',
                    key: 'auto',
                    current: MediaService.instance.auto.value,
                    options: const {
                      'always': 'دائماً',
                      'wifi': 'عبر Wi-Fi فقط',
                      'never': 'يدوياً فقط',
                    },
                  ),
                ),
                SettingRow(
                  icon: Icons.phone_in_talk_outlined,
                  title: 'شاشة المكالمات الواردة',
                  chevron: true,
                  onTap: _callScreenHelp,
                ),
                SettingRow(
                  icon: Icons.block_rounded,
                  title: 'المستخدمون المحظورون',
                  chevron: true,
                  onTap: _blocked,
                ),
                SettingRow(
                  icon: Icons.data_saver_off_outlined,
                  title: 'توفير البيانات',
                  trailing: RasilSwitch(value: _saver, onChanged: (v) => setState(() => _saver = v)),
                  onTap: () => setState(() => _saver = !_saver),
                ),
                SettingRow(
                  icon: Icons.info_outline_rounded,
                  title: 'عن رَسيل',
                  chevron: true,
                  onTap: () => soon('رَسيل — نسخة تجريبية'),
                  // مخفي: ضغطة مطوّلة بتفتح «فحص التشفير»
                  onLongPress: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CryptoCheckScreen()),
                  ),
                ),
                SettingRow(
                  icon: Icons.logout_rounded,
                  title: 'تسجيل الخروج',
                  danger: true,
                  onTap: _logout,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

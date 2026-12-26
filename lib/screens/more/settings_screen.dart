import 'package:flutter/material.dart';

import '../../data/session.dart';
import '../../services/account_api.dart';
import '../../services/chat_store.dart';
import '../../services/device.dart';
import '../../services/media_service.dart';
import '../../services/messenger.dart';
import '../../services/push.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../auth/splash_screen.dart';
import 'about_screen.dart';
import 'backup_screen.dart';
import 'crypto_check_screen.dart';
import 'hidden_chats_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _secure = false;

  @override
  void initState() {
    super.initState();
    MediaService.instance.loadPrefs();
    MediaService.instance.saver.addListener(_refresh);
    getSecure().then((v) {
      if (mounted) setState(() => _secure = v);
    });
  }

  @override
  void dispose() {
    MediaService.instance.saver.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// توفير البيانات: بيفرض جودة «موفّرة» وتنزيل «يدوياً فقط»، وبيرجّع اختياراتك لما ينطفى.
  Future<void> _setSaver(bool on) async {
    try {
      await MediaService.instance.setSaver(on);
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر الحفظ. حاول مجدداً.');
    }
  }

  /// «منع لقطات الشاشة»: بيتطبّق فوراً على شاشة رَسيل وبينحفظ.
  Future<void> _setSecure(bool on) async {
    setState(() => _secure = on);
    await setSecure(on);
  }

  /// قائمة خيارات وحفظ الاختيار (إعدادات الوسائط).
  Future<void> _choose({
    required String title,
    required String key,
    required String current,
    required Map<String, String> options,
  }) async {
    if (MediaService.instance.saver.value) {
      showRasilSnack(context, 'أوقف «توفير البيانات» أولاً لتغيير هذا الإعداد.');
      return;
    }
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
                '١. من أذونات رَسيل فعّل «العرض على شاشة القفل» و«النوافذ المنبثقة» إن وُجدت '
                '(خاصة في realme وOPPO وXiaomi وvivo).\n'
                '٢. أوقف «توفير البطارية» لرَسيل.',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              RasilButton(
                label: 'أذونات رَسيل',
                kind: RasilButtonKind.blue,
                height: 46,
                onPressed: RasilPush.openLockPermission,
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

  /// تعديل اسمي (بيوصل للناس مع رسائلي الجاية).
  Future<void> _editName() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: AppSession.name),
    );
    if (name == null || !mounted) return;
    if (name.length < 2) {
      showRasilSnack(context, 'أدخل اسماً من حرفين على الأقل.');
      return;
    }
    if (name == AppSession.name) return;
    try {
      await AppSession.setName(name);
      if (!mounted) return;
      setState(() {});
      showRasilSnack(context, 'تم الحفظ');
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر الحفظ. حاول مجدداً.');
    }
  }

  /// بعد ما انمسح كل شي: منرجع لأول شاشة (تسجيل من جديد).
  Future<void> _wipeAndExit({required bool dropPushToken}) async {
    final ok = await AccountApi.wipeDevice(dropPushToken: dropPushToken);
    if (!mounted) return;
    if (!ok) {
      showRasilSnack(context, 'تعذّر حذف بعض البيانات من هذا الجهاز. أعد تشغيل التطبيق.');
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      (route) => false,
    );
  }

  bool _leaving = false;

  Future<void> _logout() async {
    if (_leaving) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RasilPalette.creamTop,
        title: Text('تسجيل الخروج', style: Theme.of(ctx).textTheme.titleLarge),
        content: Text(
          'ستُحذف جميع رسائلك ومفاتيح التشفير والوسائط من هذا الجهاز، ولا يمكن استرجاعها '
          'إلا من نسخة احتياطية أنشأتها قبل الخروج. '
          'ستحتاج إلى التسجيل من جديد لاستخدام رَسيل.',
          style: Theme.of(ctx).textTheme.bodyLarge,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('حذف وخروج', style: TextStyle(color: Color(0xFFA9443D)))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _leaving = true;
    try {
      await _wipeAndExit(dropPushToken: true);
    } finally {
      _leaving = false;
    }
  }

  /// حذف الحساب من السيرفر نهائياً، وبعدها مسح الجهاز. إذا السيرفر ما حذف، ما منمسح شي.
  Future<void> _deleteAccount() async {
    if (_leaving) return;
    final ok = await showDialog<bool>(context: context, builder: (_) => const _DeleteDialog());
    if (ok != true || !mounted) return;
    _leaving = true;
    try {
      try {
        await AccountApi.deleteAccount();
      } on ChatError catch (e) {
        if (mounted) showRasilSnack(context, e.message);
        return;
      }
      if (!mounted) return;
      // الحساب انحذف من السيرفر (ورمز الإشعارات معه)
      await _wipeAndExit(dropPushToken: false);
    } finally {
      _leaving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final saver = MediaService.instance.saver.value;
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
                  onTap: _editName,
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
                  icon: Icons.notifications_none_rounded,
                  title: 'الإشعارات',
                  chevron: true,
                  onTap: openNotificationSettings,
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
                  subtitle: saver ? 'موفّرة (يفرضها توفير البيانات)' : null,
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
                  subtitle: saver ? 'يدوياً فقط (يفرضه توفير البيانات)' : null,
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
                  icon: Icons.lock_outline_rounded,
                  title: 'المحادثات المخفية',
                  subtitle: 'تُفتح ببصمتك أو رمز قفل الجهاز',
                  chevron: true,
                  onTap: () => openHiddenChats(context),
                ),
                SettingRow(
                  icon: Icons.settings_backup_restore_rounded,
                  title: 'النسخة الاحتياطية',
                  subtitle: 'احفظ محادثاتك في ملف مشفّر، واستعدها على أي هاتف',
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
                  ),
                ),
                SettingRow(
                  icon: Icons.block_rounded,
                  title: 'المستخدمون المحظورون',
                  chevron: true,
                  onTap: _blocked,
                ),
                SettingRow(
                  icon: Icons.screenshot_monitor_outlined,
                  title: 'منع لقطات الشاشة',
                  subtitle: 'يخفي محتوى رَسيل من لقطات الشاشة وقائمة التطبيقات الأخيرة',
                  trailing: RasilSwitch(value: _secure, onChanged: _setSecure),
                  onTap: () => _setSecure(!_secure),
                ),
                SettingRow(
                  icon: Icons.data_saver_off_outlined,
                  title: 'توفير البيانات',
                  subtitle: 'جودة موفّرة للإرسال، ولا تنزيل تلقائي للوسائط',
                  trailing: RasilSwitch(value: saver, onChanged: _setSaver),
                  onTap: () => _setSaver(!saver),
                ),
                SettingRow(
                  icon: Icons.info_outline_rounded,
                  title: 'عن رَسيل',
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
                  ),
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
                SettingRow(
                  icon: Icons.delete_forever_outlined,
                  title: 'حذف الحساب',
                  danger: true,
                  onTap: _deleteAccount,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// تعديل الاسم (الحقل بيملكه الحوار، فبينمسح بعد ما يتسكّر تماماً).
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تعديل الاسم'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(hintText: 'اسمك'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
        TextButton(onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()), child: const Text('حفظ')),
      ],
    );
  }
}

/// تأكيد حذف الحساب: لازم يكتب «حذف».
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      backgroundColor: RasilPalette.creamTop,
      title: Text('حذف الحساب', style: t.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'سيُحذف حسابك من خادم رَسيل مع مفاتيحك العامة والرسائل التي تنتظر التسليم، '
            'وستُحذف كل رسائلك من هذا الجهاز. لا يمكن التراجع عن ذلك.\n\nاكتب كلمة «حذف» للتأكيد:',
            style: t.bodyLarge,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            autofocus: true,
            textAlign: TextAlign.center,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('إلغاء')),
        TextButton(
          onPressed: _ctrl.text.trim() == 'حذف' ? () => Navigator.of(context).pop(true) : null,
          child: const Text('حذف الحساب نهائياً', style: TextStyle(color: Color(0xFFA9443D))),
        ),
      ],
    );
  }
}

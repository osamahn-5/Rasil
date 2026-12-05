import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/connection.dart';
import '../../services/messenger.dart';
import '../../services/push.dart';
import '../chat/chat_screen.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'calls_tab.dart';
import 'chats_tab.dart';
import 'new_chat_tab.dart';

/// الشاشة الرئيسية: الشريط السفلي ثابت، والتبويبات بتتبدّل فوقه.
/// 0 = إرسال جديد، 1 = الدردشات، 2 = المكالمات.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 1;

  @override
  void initState() {
    super.initState();
    // الاتصال الدايم بالسيرفر (بيرجع يتصل لحاله إذا انقطع)
    RasilConnection.instance.start();
    // الرسائل: الإرسال والاستلام عبر الاتصال (١.٦ب)
    Messenger.instance.start();
    // الإشعارات (١.٧): تحديث الشاشة، وفتح المحادثة لما ينضغط الإشعار
    RasilPush.start(onChanged: Messenger.instance.refresh, onOpen: _openChat);
    // الدفعة ٣: أندرويد ١٤+ ممكن يمنع المكالمة تضوّي الشاشة: منطلب الإذن مرة
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkFullScreen());
  }

  static bool _askedFullScreen = false;

  Future<void> _checkFullScreen() async {
    if (_askedFullScreen) return;
    _askedFullScreen = true;
    if (await RasilPush.fullScreenOk()) {
      await _checkOverlay();
      return;
    }
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('السماح بشاشة المكالمات'),
        content: const Text(
          'حتى تضيء الشاشة وتظهر المكالمة الواردة وهاتفك مقفل، اسمح لرَسيل بعرض الإشعارات بملء الشاشة.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('لاحقاً')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('فتح الإعدادات')),
        ],
      ),
    );
    if (go == true) await RasilPush.openFullScreenSettings();
  }

  /// «الظهور فوق التطبيقات»: من دونه، بعض الموبايلات بتبيّن المكالمة كإشعار بس.
  Future<void> _checkOverlay() async {
    if (await RasilPush.overlayOk() || !mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('شاشة المكالمات الواردة'),
        content: const Text(
          'حتى تظهر شاشة المكالمة وهاتفك مقفل، اسمح لرَسيل «بالظهور فوق التطبيقات». '
          'في بعض الهواتف (مثل realme وOPPO وXiaomi) فعّل أيضاً «العرض على شاشة القفل» من أذونات التطبيق.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('لاحقاً')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('السماح')),
        ],
      ),
    );
    if (go == true) await RasilPush.openOverlaySettings();
  }

  /// فتح محادثة من إشعار: منرجع للشاشة الرئيسية ومنفتحها.
  Future<void> _openChat(String peer) async {
    Contact? c;
    try {
      c = await ChatStore.contact(peer);
    } catch (_) {}
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    setState(() => _index = 1);
    nav.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(peer: peer, title: c?.title)));
  }

  @override
  Widget build(BuildContext context) {
    return RasilPage(
      body: IndexedStack(
        index: _index,
        children: [
          const NewChatTab(),
          ChatsTab(onNewChat: () => setState(() => _index = 0)),
          const CallsTab(),
        ],
      ),
      bottomBar: FloatingNavBar(
        index: _index,
        onChanged: (i) => setState(() => _index = i),
      ),
    );
  }
}

/// المسافة تحت كل قائمة حتى ما يغطيها الشريط السفلي.
const double kNavSpace = 110;

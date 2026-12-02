import 'package:flutter/material.dart';

import '../../services/connection.dart';
import '../../services/messenger.dart';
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

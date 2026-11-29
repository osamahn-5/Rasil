import 'package:flutter/material.dart';

import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'calls_screen.dart';
import 'chats_screen.dart';
import 'new_chat_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: RasilBackground(
        child: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _index,
            children: const [NewChatScreen(), ChatsScreen(), CallsScreen()],
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        index: _index,
        onChanged: (i) => setState(() => _index = i),
      ),
    );
  }
}

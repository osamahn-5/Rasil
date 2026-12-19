import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/calls.dart';
import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../chat/chat_screen.dart';
import 'home_shell.dart';

/// سجل المكالمات الحقيقي: من سطور المكالمات بالمحادثات (بالخزنة، بدون سيرفر).
class CallsTab extends StatefulWidget {
  const CallsTab({super.key});

  @override
  State<CallsTab> createState() => _CallsTabState();
}

class _CallsTabState extends State<CallsTab> {
  int _filter = 0;
  List<CallEntry> _calls = const [];
  bool _loaded = false;
  Timer? _afterCall;

  @override
  void initState() {
    super.initState();
    Messenger.instance.revision.addListener(_load);
    CallService.instance.state.addListener(_onCall);
    _load();
  }

  @override
  void dispose() {
    _afterCall?.cancel();
    Messenger.instance.revision.removeListener(_load);
    CallService.instance.state.removeListener(_onCall);
    super.dispose();
  }

  // خلصت مكالمة: سطرها بينكتب بعد لحظة، فمنعيد القراءة
  void _onCall() {
    if (CallService.instance.state.value != null) return;
    _afterCall?.cancel();
    _afterCall = Timer(const Duration(milliseconds: 600), _load);
  }

  int _seq = 0;

  Future<void> _load() async {
    final seq = ++_seq;
    try {
      final list = await ChatStore.callHistory();
      if (!mounted || seq != _seq) return;
      setState(() {
        _calls = list;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _openChat(CallEntry c) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChatScreen(peer: c.peer, title: c.name)),
      );

  /// معاودة الاتصال (صوتي). إذا الشخص مش بجهات اتصالي، منفتح المحادثة بدلها.
  void _callBack(CallEntry c) {
    // الدفعة ٦: مكالمة جماعية: منفتح المجموعة (منها بتنضم أو بتبلّش)
    if (c.state != PeerState.ok || c.peer.startsWith('g')) {
      _openChat(c);
      return;
    }
    CallService.instance.start(c.peer, c.name, video: false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final calls = _filter == 1 ? _calls.where((c) => c.missed).toList() : _calls;
    return ListView(
      padding: const EdgeInsets.only(bottom: kNavSpace),
      children: [
        const PageHeader(title: 'المكالمات', back: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RasilSegmented(
                options: const ['الكل', 'الفائتة'],
                index: _filter,
                expand: false,
                onChanged: (i) => setState(() => _filter = i),
              ),
              const SizedBox(height: 14),
              if (calls.isNotEmpty)
                GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (var i = 0; i < calls.length; i++) ...[
                        if (i > 0) const Divider(indent: 16, endIndent: 16),
                        _CallRow(
                          call: calls[i],
                          onTap: () => _openChat(calls[i]),
                          onCall: () => _callBack(calls[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_loaded && calls.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text(
                      _filter == 1 && _calls.isNotEmpty ? 'لا توجد مكالمات فائتة' : 'لا توجد مكالمات بعد',
                      style: t.bodyLarge,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow({required this.call, required this.onTap, required this.onCall});

  final CallEntry call;
  final VoidCallback onTap;
  final VoidCallback onCall;

  static String _when(DateTime time) {
    final d = DateUtils.dateOnly(time);
    if (d == DateUtils.dateOnly(DateTime.now())) return hhmm(time);
    return '${dayLabel(d)} ${hhmm(time)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final missed = call.missed;
    const red = Color(0xFFA9443D);
    final icon = missed
        ? Icons.call_missed_rounded
        : call.video
            ? Icons.videocam_outlined
            : Icons.call_outlined;
    final letter = call.name.replaceAll(RegExp(r'[+\s]'), '');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Avatar(letter: letter.isEmpty ? 'ر' : letter.characters.first, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    call.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleMedium?.copyWith(color: missed ? red : RasilPalette.navy),
                  ),
                  Row(
                    children: [
                      Icon(icon, size: 15, color: missed ? red : RasilPalette.textSecondary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text('${call.label}، ${_when(call.time)}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'اتصال',
              onPressed: onCall,
              icon: const Icon(Icons.call_outlined, color: RasilPalette.blueDeep, size: 22),
            ),
          ],
        ),
      ),
    );
  }
}

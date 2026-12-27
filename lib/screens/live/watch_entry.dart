import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/live_link.dart';
import '../../theme/rasil_widgets.dart';
import 'watch_screen.dart';

/// بتنعرض «مشاهدة معاً» على هالرسالة؟ (محادثة شخصين بس، فيديو موجود أو بينزل)
bool canWatch(ChatMsg m, String peer) {
  final md = m.media;
  return !peer.startsWith('g') &&
      !m.deleted &&
      !m.system &&
      md != null &&
      md.kind == MediaKind.video &&
      (md.state == MediaState.ready || (md.state == MediaState.remote && !m.mine));
}

/// الرسالة يلي بالدعوة: لازم تكون فيديو بهالمحادثة نفسها. غير هيك null.
Future<ChatMsg?> watchMessage(String peer, Map<String, dynamic> info) async {
  final id = info['id'];
  if (peer.startsWith('g') || id is! String || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) return null;
  try {
    final m = (await ChatStore.messages(peer, ids: [id])).where((m) => m.id == id).firstOrNull;
    if (m == null || m.deleted || m.system || m.media?.kind != MediaKind.video) return null;
    return m;
  } catch (_) {
    return null;
  }
}

/// دعوة للمشاهدة: الدعوة فيها رقم الرسالة بس.
Future<void> startWatch(BuildContext context, String peer, String id) async {
  final info = {'id': id};
  final link = await LiveLink.invite(peer, LiveKind.watch, info: info);
  if (!context.mounted) {
    await link.close();
    return;
  }
  if (link.state.value == LiveState.closed) {
    showRasilSnack(
      context,
      link.closeReason == 'busy' ? 'أنهِ المكالمة أو الجلسة الحالية أولاً.' : 'تعذّر إرسال الدعوة. حاول مجدداً.',
    );
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WatchScreen(link: link, info: info)));
}

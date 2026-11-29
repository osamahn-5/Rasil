import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../theme/rasil_palette.dart';
import '../theme/rasil_widgets.dart';
import 'common.dart';

class ChatTile extends StatelessWidget {
  const ChatTile({super.key, required this.chat, required this.onTap});

  final ChatPreview chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        onTap: onTap,
        child: Row(
          children: [
            Avatar(
              asset: chat.avatar,
              size: 62,
              ring: chat.avatar == null ? AvatarRing.gold : AvatarRing.white,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          chat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium,
                        ),
                      ),
                      if (chat.emoji != null) Text(' ${chat.emoji}'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (chat.delivered)
                        const Padding(
                          padding: EdgeInsetsDirectional.only(end: 4),
                          child: Icon(
                            Icons.done_all_rounded,
                            size: 18,
                            color: RasilPalette.blue,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          chat.message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: RasilPalette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(chat.time, style: text.bodySmall),
                const SizedBox(height: 8),
                if (chat.unread > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 26),
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.rectangle,
                      borderRadius: BorderRadius.all(Radius.circular(13)),
                      gradient: RasilPalette.blueGradient,
                    ),
                    child: Text(
                      '${chat.unread}',
                      style: text.labelSmall?.copyWith(color: Colors.white),
                    ),
                  )
                else
                  const SizedBox(height: 26),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

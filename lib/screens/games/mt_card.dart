import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// بطاقة «متخفّي» جوّا محادثة المجموعة: الحالة، اللاعبين، وزر واحد واضح.
class MtCard extends StatelessWidget {
  const MtCard({super.key, required this.game, this.onOpen, this.onJoin, this.width = 236});

  final MtGame game;

  /// null = للعرض بس.
  final VoidCallback? onOpen;
  final VoidCallback? onJoin;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = game;
    final joinable = g.phase == MtPhase.lobby && !g.inGame && !g.full;
    final (label, act) = switch (g.phase) {
      MtPhase.closed => ('', null),
      MtPhase.done => ('شاهد النتيجة', onOpen),
      _ when joinable => ('انضم', onJoin),
      MtPhase.lobby when g.isHost && g.missing == 0 => ('ابدأ', onOpen),
      _ => (g.inGame ? 'ادخل اللعبة' : 'شاهد الجولة', onOpen),
    };
    final mine = g.move != null;
    const shown = 5;
    final n = g.players.length;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(mtIcon, color: mtGoldDark, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text('متخفّي', style: t.titleMedium)),
              Text(mtPlayers(n), style: t.bodySmall),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < n && i < shown; i++) ...[if (i > 0) const SizedBox(width: 6), MtAvatar(g, i, size: 34)],
              if (n > shown) ...[
                const SizedBox(width: 8),
                Text('+${arNum(n - shown)}', textDirection: TextDirection.ltr, style: t.labelMedium),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            mtStatus(g),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.titleSmall?.copyWith(color: mine ? RasilPalette.blueDeep : RasilPalette.navy),
          ),
          if (g.phase == MtPhase.done && g.word != null) Text('الكلمة: ${g.word}', style: t.bodySmall),
          if (act != null) ...[
            const SizedBox(height: 10),
            RasilButton(
              key: const Key('mt-card'),
              label: label,
              height: 44,
              kind: mine || g.phase == MtPhase.lobby ? RasilButtonKind.navy : RasilButtonKind.ghost,
              onPressed: act,
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// «دورك» فوق شريط الكتابة، لما الجولة ناطرتني وأنا بالمحادثة.
class MtTurnBar extends StatelessWidget {
  const MtTurnBar({super.key, required this.game, required this.onTap});

  final MtGame game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: Colors.white.withValues(alpha: 0.94),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: RasilPalette.gold),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(mtIcon, color: mtGoldDark, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(mtMoveLabel(game) ?? 'متخفّي',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                ),
                const SizedBox(width: 8),
                Text('ادخل', style: t.labelMedium?.copyWith(color: RasilPalette.blueDeep)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

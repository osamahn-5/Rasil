import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// التصويت: كل واحد بيختار أسماء قد عدد المتخفّين بالظبط، وبعدها منشوف مين صوّت (مش لمين).
class MtVote extends StatefulWidget {
  const MtVote({super.key, required this.game, required this.locked, required this.act});

  final MtGame game;
  final bool locked;
  final MtAct act;

  @override
  State<MtVote> createState() => _MtVoteState();
}

class _MtVoteState extends State<MtVote> {
  final List<int> _picked = [];

  @override
  void didUpdateWidget(MtVote old) {
    super.didUpdateWidget(old);
    _picked.removeWhere((i) => i >= widget.game.players.length || widget.game.players[i].left);
    // طلع لاعب وصار العدد المطلوب أقل
    while (_picked.length > widget.game.voteSize) {
      _picked.removeLast();
    }
  }

  void _tap(int i) {
    final need = widget.game.voteSize;
    setState(() {
      if (_picked.remove(i)) return;
      if (need == 1) _picked.clear();
      if (_picked.length < need) _picked.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final t = Theme.of(context).textTheme;
    final close = g.canCloseVote
        ? RasilButton(
            key: const Key('mt-close-vote'),
            label: 'إغلاق التصويت',
            height: 48,
            kind: RasilButtonKind.ghost,
            onPressed: widget.locked
                ? null
                : () async {
                    if (await mtConfirm(context, 'إغلاق التصويت؟', 'لن يُنتظر من لم يصوّت بعد.', 'إغلاق', danger: false)) {
                      await widget.act('closeVote');
                    }
                  },
          )
        : null;
    if (!g.canVote) {
      return MtView(
        bottom: [if (close != null) close],
        children: [
          MtTitle(
            g.iVoted ? 'وصل صوتك' : 'التصويت جارٍ',
            sub: 'صوّت ${arNum(g.votedCount)} من ${arNum(g.activeCount)}. تظهر الأصوات في النهاية.',
          ),
          if (g.myVote.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('اخترت: ${mtNames(g, g.myVote)}', textAlign: TextAlign.center, style: t.titleSmall),
          ],
          const SizedBox(height: 14),
          MtPanel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final (i, p) in g.players.indexed)
                  if (!p.left)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          MtAvatar(g, i, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall)),
                          if (g.voted.contains(i)) ...[
                            Text('صوّت', style: t.labelMedium?.copyWith(color: mtGreen)),
                            const SizedBox(width: 4),
                            const Icon(Icons.check_circle_rounded, color: mtGreen, size: 20),
                          ] else
                            Text('ينتظر', style: t.bodyMedium),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      );
    }
    final need = g.voteSize;
    final ready = _picked.length == need;
    final others = [for (final (i, p) in g.players.indexed) if (i != g.me && !p.left) i];
    return MtView(
      bottom: [
        if (close != null) close,
        RasilButton(
          key: const Key('mt-vote'),
          label: widget.locked
              ? 'جارٍ الإرسال…'
              : ready
                  ? 'أكّد صوتك'
                  : need == 1
                      ? 'اختر لاعباً'
                      : 'اخترت ${arNum(_picked.length)} من ${arNum(need)}',
          onPressed: ready && !widget.locked ? () => widget.act('vote', nums: List.of(_picked)..sort()) : null,
        ),
      ],
      children: [
        MtTitle(
          g.imposters == 1 ? 'من المتخفّي؟' : 'من المتخفّون؟',
          sub: need == 1 ? 'اختر من تشكّ فيه. لا يمكن تغيير الصوت لاحقاً.' : 'اختر ${need == 2 ? 'لاعبَين اثنين' : mtPlayers(need)}. لا يمكن تغيير الصوت لاحقاً.',
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, c) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final i in others) SizedBox(width: (c.maxWidth - 8) / 2, child: _tile(g, i, t, ready))],
          ),
        ),
      ],
    );
  }

  Widget _tile(MtGame g, int i, TextTheme t, bool ready) {
    final on = _picked.contains(i);
    final dim = !on && ready && g.voteSize > 1;
    return Semantics(
      button: true,
      selected: on,
      child: Opacity(
        opacity: dim ? 0.55 : 1,
        child: Material(
          key: Key('mt-pick-$i'),
          color: on ? RasilPalette.goldLight : Colors.white.withValues(alpha: 0.9),
          shape: StadiumBorder(side: BorderSide(color: on ? mtGoldDark : RasilPalette.cardBorder, width: on ? 2 : 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.locked ? null : () => _tap(i),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  MtAvatar(g, i, size: 40),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(g.players[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                  ),
                  if (on) const Icon(Icons.check_rounded, color: RasilPalette.navy, size: 20),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

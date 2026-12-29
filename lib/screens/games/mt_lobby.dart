import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// غرفة الانتظار: مين انضم، والصاحب بيختار عدد المتخفّين وبيبلّش.
class MtLobby extends StatefulWidget {
  const MtLobby({super.key, required this.game, required this.locked, required this.act});

  final MtGame game;
  final bool locked;
  final MtAct act;

  @override
  State<MtLobby> createState() => _MtLobbyState();
}

class _MtLobbyState extends State<MtLobby> {
  int _k = 1;

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final t = Theme.of(context).textTheme;
    final k = _k.clamp(1, g.max);
    final busy = widget.locked;
    final n = g.players.length;
    return MtView(
      bottom: [
        if (g.isHost) ...[
          _stepper(g, k, t),
          RasilButton(
            key: const Key('mt-begin'),
            label: g.missing > 0 ? 'ينقصنا ${mtPlayers(g.missing)}' : (busy ? 'جارٍ البدء…' : 'ابدأ'),
            onPressed: g.missing > 0 || busy ? null : () => widget.act('begin', k: k),
          ),
        ] else if (g.inGame)
          RasilButton(
            key: const Key('mt-leave'),
            label: 'مغادرة',
            kind: RasilButtonKind.ghost,
            onPressed: busy ? null : () => widget.act('leave'),
          )
        else
          RasilButton(
            key: const Key('mt-join'),
            label: g.full ? 'اكتمل العدد' : (busy ? 'جارٍ الانضمام…' : 'انضم'),
            onPressed: g.full || busy ? null : () => widget.act('join'),
          ),
      ],
      children: [
        MtTitle(
          'من المتخفّي بيننا؟',
          sub: g.why == 'sync'
              ? 'جارٍ تجهيز الاتصال المشفّر باللاعبين…'
              : g.isHost
              ? 'ينضم أعضاء المجموعة من بطاقة اللعبة في المحادثة.'
              : g.missing > 0
                  ? 'ينقصنا ${mtPlayers(g.missing)} لنبدأ.'
                  : 'بانتظار ${g.hostName} ليبدأ.',
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            MtTag(Icons.repeat_rounded, mtLaps(g.laps)),
            MtTag(g.hint ? Icons.lightbulb_outline_rounded : Icons.lightbulb_circle_outlined,
                g.hint ? 'مع تلميح' : 'بلا تلميح'),
            if (g.cats.length >= mtCats.length)
              const MtTag(Icons.category_outlined, 'كل الفئات')
            else
              for (final (key, l, icon) in mtCats)
                if (g.cats.contains(key)) MtTag(icon, l),
          ],
        ),
        const SizedBox(height: 14),
        MtPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('انضم ${mtPlayers(n)}', style: t.titleSmall),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (_, c) {
                  final per = c.maxWidth >= 290 && MediaQuery.textScalerOf(context).scale(10) < 12 ? 4 : 3;
                  return Wrap(
                    runSpacing: 12,
                    children: [
                      for (var i = 0; i < n; i++) SizedBox(width: c.maxWidth / per, child: _player(g, i, t)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _player(MtGame g, int i, TextTheme t) {
    final p = g.players[i];
    final host = p.id == g.host;
    return MergeSemantics(
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              MtAvatar(g, i, size: 48),
              if (host)
                const PositionedDirectional(
                  top: -5,
                  end: -5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                    child: Icon(Icons.stars_rounded, color: RasilPalette.goldDeep, size: 20, semanticLabel: 'صاحب الجولة'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium),
          ),
          Text(mtPoints(p.points), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        ],
      ),
    );
  }

  Widget _stepper(MtGame g, int k, TextTheme t) {
    Widget b(Key key, IconData icon, String tip, int to) => IconButton.outlined(
          key: key,
          tooltip: tip,
          onPressed: to < 1 || to > g.max || widget.locked ? null : () => setState(() => _k = to),
          icon: Icon(icon),
          color: RasilPalette.navy,
        );
    return MtPanel(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('عدد المتخفّين', style: t.titleSmall),
                if (g.max == 1) Text('يزيد من ٦ لاعبين فأكثر.', style: t.bodySmall),
              ],
            ),
          ),
          b(const Key('mt-minus'), Icons.remove_rounded, 'أقل', k - 1),
          SizedBox(width: 34, child: Text(arNum(k), textAlign: TextAlign.center, style: t.titleLarge)),
          b(const Key('mt-plus'), Icons.add_rounded, 'أكثر', k + 1),
        ],
      ),
    );
  }
}

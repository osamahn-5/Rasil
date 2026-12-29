import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import 'mt_common.dart';
import 'mt_reveal.dart';

/// النتيجة: مين فاز، الكلمة، المتخفّون، النقاط، ومين صوّت لمين.
class MtResult extends StatelessWidget {
  const MtResult({super.key, required this.game, required this.bottom});

  final MtGame game;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) {
    final g = game;
    final t = Theme.of(context).textTheme;
    return MtView(
      bottom: bottom,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            gradient: RasilPalette.sentGradient,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: RasilPalette.gold, width: 1.5),
          ),
          child: Column(
            children: [
              Icon(g.civiliansWon == false ? mtIcon : Icons.emoji_events_rounded, color: RasilPalette.goldLight, size: 38),
              const SizedBox(height: 2),
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(mtWinner(g),
                    textAlign: TextAlign.center, style: t.headlineMedium?.copyWith(color: Colors.white)),
              ),
              const SizedBox(height: 8),
              _fact('الكلمة', g.word ?? '…', t),
              _fact(g.imps.length == 1 ? 'المتخفّي' : 'المتخفّون', mtNames(g, g.imps), t),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final i in g.imps) _impLine(g, i, t),
        const SizedBox(height: 12),
        MtPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('النقاط', style: t.titleSmall),
              const SizedBox(height: 4),
              for (final i in g.ranking) _score(context, g, i, t),
            ],
          ),
        ),
        const SizedBox(height: 12),
        MtPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('من صوّت لمن؟', style: t.titleSmall),
              if (g.votes.isEmpty) Text('لا أصوات.', style: t.bodyMedium),
              for (final (who, to) in g.votes)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      MtAvatar(g, who, size: 28),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${g.players[who].title}: '),
                            for (final (n, x) in to.indexed) ...[
                              if (n > 0) const TextSpan(text: ' و'),
                              TextSpan(
                                text: g.players[x].title,
                                style: TextStyle(
                                    color: g.imps.contains(x) ? mtGreen : RasilPalette.navy, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ]),
                          style: t.bodyMedium?.copyWith(color: RasilPalette.navy),
                        ),
                      ),
                      if (to.any(g.imps.contains))
                        const Icon(Icons.check_circle_rounded, size: 18, color: mtGreen, semanticLabel: 'أصاب'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fact(String a, String b, TextTheme t) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$a: ', style: const TextStyle(color: RasilPalette.goldLight)),
          TextSpan(text: b),
        ]),
        textAlign: TextAlign.center,
        style: t.titleMedium?.copyWith(color: Colors.white),
      );

  /// شو صار مع كل متخفّي.
  Widget _impLine(MtGame g, int i, TextTheme t) {
    final name = g.players[i].title;
    final w = g.guesses[i];
    final word = w != null && w >= 0 && w < g.options.length ? g.options[w] : null;
    final (icon, color, text) = !g.caught.contains(i)
        ? (Icons.directions_run_rounded, mtGoldDark, '$name: لم ينكشف في التصويت')
        : word == null
            ? (Icons.hourglass_disabled_rounded, mtRed, '$name: انكشف ولم يختر كلمة')
            : word == g.word
                ? (Icons.check_circle_rounded, mtGreen, '$name: انكشف وعرف الكلمة')
                : (Icons.cancel_rounded, mtRed, '$name: انكشف واختار «$word» خطأً');
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: t.bodyMedium?.copyWith(color: RasilPalette.navy))),
        ],
      ),
    );
  }

  Widget _score(BuildContext context, MtGame g, int i, TextTheme t) {
    final p = g.players[i];
    final gain = g.gain(i);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            MtAvatar(g, i, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text(p.left ? '${p.title} (غادر)' : p.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
            ),
            if (gain > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: RasilPalette.goldLight, borderRadius: BorderRadius.circular(10)),
                child: Text('+${arNum(gain)}',
                    textDirection: TextDirection.ltr, style: t.labelMedium?.copyWith(color: RasilPalette.goldText)),
              ),
              const SizedBox(width: 10),
            ],
            // عرض واحد لكل السطور: النقاط والزيادة تحت بعض
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(76),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(mtPoints(g.total(i)), maxLines: 1, style: t.titleSmall),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ناطرين كشف الصاحب (آلي من هاتفه)، أو إعلان الكلمة.
class MtHold extends StatelessWidget {
  const MtHold({super.key, required this.game});

  final MtGame game;

  @override
  Widget build(BuildContext context) {
    final g = game;
    final late = g.isHost ? 'أبقِ رَسيل مفتوحاً حتى تصل النتيجة.' : 'إذا تأخّر ذلك، فاطلب من ${g.hostName} فتح رَسيل.';
    if (g.phase == MtPhase.count) {
      return MtView(children: [
        const SizedBox(height: 50),
        MtWaiting(title: 'اكتمل التصويت', sub: 'لحظة ونكشف المتخفّي. $late'),
      ]);
    }
    return MtView(children: [
      const SizedBox(height: 20),
      if (g.accused.isEmpty) const MtTitle('تعادلت الأصوات', sub: 'لم يُتَّهم أحد.') else MtSuspects(g, size: 72),
      const SizedBox(height: 10),
      MtEscaped(g),
      MtWaiting(title: 'لحظة إعلان النتيجة…', sub: late),
    ]);
  }
}

class MtClosed extends StatelessWidget {
  const MtClosed({super.key, this.deleted = false, this.blocked = false, required this.bottom});

  final bool deleted, blocked;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) => MtView(
        bottom: bottom,
        children: [
          const SizedBox(height: 60),
          const Icon(mtIcon, size: 64, color: RasilPalette.gold),
          const SizedBox(height: 16),
          MtTitle(
            deleted ? 'لم تعد هذه الجولة موجودة' : 'انتهت الجولة قبل اكتمالها',
            sub: deleted
                ? 'حُذفت من المحادثة.'
                : blocked
                    ? mtBlocked
                    : 'أنهاها أحد اللاعبين، أو لم يبقَ عدد كافٍ. لم تُحتسب نقاط لأحد.',
          ),
        ],
      );
}

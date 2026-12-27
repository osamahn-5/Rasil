import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// لحظة الكشف: المتّهمون، وبعد لحظة تشويق بتبيّن الحقيقة. لمسة وحدة بتتخطّاها.
class MtSuspense extends StatefulWidget {
  const MtSuspense({super.key, required this.game, required this.onDone});

  final MtGame game;
  final VoidCallback onDone;

  static const length = Duration(milliseconds: 3600);

  @override
  State<MtSuspense> createState() => _MtSuspenseState();
}

class _MtSuspenseState extends State<MtSuspense> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: MtSuspense.length)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static String _truth(MtGame g) {
    if (g.accused.isEmpty) return 'تعادلت الأصوات';
    if (g.caught.isEmpty) return g.accused.length == 1 ? 'اتّهمتم بريئاً!' : 'اتّهمتم أبرياء!';
    if (g.escaped.isNotEmpty) return 'انكشف بعضهم!';
    return g.caught.length == 1 ? 'انكشف المتخفّي!' : 'انكشف المتخفّون!';
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    return Semantics(
      button: true,
      label: 'لحظة الكشف. فعّلها للتخطّي.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onDone,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            // ٠–٠.٥ تشويق (نبض هادي)، وبعدها الكشف
            final open = _c.value > 0.5;
            final beat = open ? 0.0 : (1 - (2 * ((_c.value * 8) % 1) - 1).abs());
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    MtTitle(
                      open ? _truth(g) : (g.accused.isEmpty ? 'تعادلت الأصوات' : (g.accused.length == 1 ? 'اتّهمتم…' : 'المتّهمون…')),
                      sub: g.accused.isEmpty ? 'لم يُتَّهم أحد.' : null,
                    ),
                    const SizedBox(height: 26),
                    if (g.accused.isEmpty)
                      Transform.scale(
                        scale: 1 + beat * 0.08,
                        child: const Icon(mtIcon, size: 84, color: RasilPalette.gold),
                      )
                    else
                      MtSuspects(g, open: open, scale: 1 + beat * 0.08, size: g.accused.length == 1 ? 104 : 72),
                    const SizedBox(height: 22),
                    Opacity(opacity: open ? 1 : 0, child: MtEscaped(g)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// المتّهمون، وتحت كل واحد: متخفّي أو بريء.
class MtSuspects extends StatelessWidget {
  const MtSuspects(this.game, {super.key, this.open = true, this.scale = 1, this.size = 46});

  final MtGame game;
  final bool open;
  final double scale;
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = game;
    final t = Theme.of(context).textTheme;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final i in g.accused)
          MergeSemantics(
            child: SizedBox(
              width: size + 40,
              child: Column(
                children: [
                  Transform.scale(scale: scale, child: MtAvatar(g, i, size: size)),
                  const SizedBox(height: 6),
                  Text(g.players[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                  const SizedBox(height: 4),
                  _badge(g.imps.contains(i), t),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _badge(bool imp, TextTheme t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: !open ? RasilPalette.received : (imp ? RasilPalette.navy : const Color(0xFFDCEFE4)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          !open ? '؟' : (imp ? 'متخفّي' : 'بريء'),
          style: t.labelMedium?.copyWith(color: open && imp ? Colors.white : (open ? mtGreen : RasilPalette.navy)),
        ),
      );
}

/// «نجا سمير من التصويت».
class MtEscaped extends StatelessWidget {
  const MtEscaped(this.game, {super.key});

  final MtGame game;

  @override
  Widget build(BuildContext context) {
    final e = game.escaped;
    if (e.isEmpty) return const SizedBox.shrink();
    return Text(
      e.length == 1 ? 'نجا المتخفّي: ${mtNames(game, e)}' : 'نجا المتخفّون: ${mtNames(game, e)}',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: mtRed),
    );
  }
}

/// الفرصة الأخيرة: المتخفّي المكشوف بيختار الكلمة من ١٠.
class MtGuess extends StatelessWidget {
  const MtGuess({super.key, required this.game, required this.locked, required this.act});

  final MtGame game;
  final bool locked;
  final MtAct act;

  Future<void> _pick(BuildContext context, int i) async {
    if (await mtConfirm(context, 'هل أنت متأكد؟', 'اخترت «${game.options[i]}». لا يمكن تغيير الاختيار.', 'نعم، هذه هي',
        danger: false)) {
      await act('guess', i: i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = game;
    final t = Theme.of(context).textTheme;
    final waiting = [for (final i in g.caught) if (!g.guessed.contains(i) && !g.players[i].left) i];
    final mineDone = g.caught.contains(g.me) && !g.canGuess && g.inGame;
    return MtView(
      bottom: [
        if (g.isHost && waiting.any((i) => i != g.me))
          RasilButton(
            key: const Key('mt-close-guess'),
            label: 'إنهاء التخمين',
            height: 48,
            kind: RasilButtonKind.ghost,
            onPressed: locked
                ? null
                : () async {
                    if (await mtConfirm(context, 'إنهاء التخمين؟', 'من لم يختر بعد يُحسب مخطئاً.', 'إنهاء')) {
                      await act('closeGuess');
                    }
                  },
          ),
      ],
      children: [
        if (g.canGuess)
          const MtTitle('انكشفت! لك فرصة أخيرة', sub: 'ما الكلمة السرية؟')
        else ...[
          MtSuspects(g),
          const SizedBox(height: 6),
          MtEscaped(g),
          const SizedBox(height: 10),
          MtTitle(
            mineDone ? 'وصل اختيارك' : 'الفرصة الأخيرة',
            sub: waiting.isEmpty
                ? 'لحظة إعلان النتيجة…'
                : 'يحاول ${mtNames(g, waiting)} معرفة الكلمة من هذه الخيارات.',
          ),
        ],
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (_, c) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, w) in g.options.indexed)
                SizedBox(width: (c.maxWidth - 8) / 2, child: _word(context, i, w, t)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _word(BuildContext context, int i, String w, TextTheme t) {
    final can = game.canGuess;
    final mine = game.myGuess == i;
    return Material(
      key: Key('mt-word-$i'),
      color: mine ? RasilPalette.goldLight : Colors.white.withValues(alpha: can ? 0.95 : 0.6),
      shape: StadiumBorder(side: BorderSide(color: can || mine ? RasilPalette.gold : RasilPalette.cardBorder, width: 1.2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: can && !locked ? () => _pick(context, i) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: can ? 50 : 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Center(
              child: Text(w,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: can ? t.titleMedium : t.titleSmall),
            ),
          ),
        ),
      ),
    );
  }
}

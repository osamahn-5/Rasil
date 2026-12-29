import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// وقت الأسئلة: «أحمد، اسأل خالد».
class MtAsk extends StatefulWidget {
  const MtAsk({super.key, required this.game, required this.locked, required this.act});

  final MtGame game;
  final bool locked;
  final MtAct act;

  @override
  State<MtAsk> createState() => _MtAskState();
}

class _MtAskState extends State<MtAsk> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(MtAsk old) {
    super.didUpdateWidget(old);
    // دور جديد (أو انبعت سؤالي): الحقل بيفضى
    if (old.game.turn != widget.game.turn || old.game.asked != widget.game.asked) _text.clear();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String act) async {
    final x = _text.text.trim();
    if (x.isEmpty || widget.locked) return;
    await widget.act(act, i: widget.game.turn, text: x);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final t = Theme.of(context).textTheme;
    final c = g.current;
    if (c == null) return const Center(child: MtWaiting(title: 'انتهت الأسئلة', sub: 'ننتقل إلى التصويت…'));
    final (title, sub) = switch (null) {
      _ when g.iAsk && !g.asked => ('اسأل ${g.target}', 'دورك. اكتب سؤالك، أو اسأل بالصوت.'),
      _ when g.iAsk => ('انتظر جواب ${g.target}', 'وصله سؤالك.'),
      _ when g.iAnswer && g.asked => ('أجب ${g.asker}', 'دورك. لا تذكر الكلمة السرية.'),
      _ when g.iAnswer => ('${g.asker} يسألك', 'استعدّ للجواب.'),
      _ => ('${g.asker}، اسأل ${g.target}', g.asked ? 'بانتظار جواب ${g.target}.' : 'بانتظار السؤال.'),
    };
    final log = [
      for (var i = g.turns.length - 1; i >= 0; i--)
        if (g.turns[i].state != 0) g.turns[i],
    ];
    return MtView(
      bottom: [
        if (g.iAsk && !g.asked) ...[
          _field('اكتب سؤالك…', 'ask'),
          _oral('تمّ السؤال والجواب بالصوت'),
        ] else if (g.iAsk)
          _oral('وصلني الجواب بالصوت')
        else if (g.iAnswer) ...[
          if (g.asked) _field('اكتب جوابك…', 'answer'),
          _oral(g.asked ? 'أجبت بالصوت' : 'تمّ السؤال والجواب بالصوت'),
        ],
      ],
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text('اللفة ${arNum(g.lap)} من ${arNum(g.laps)}', style: t.labelMedium),
            Text('السؤال ${arNum(g.turn + 1)} من ${arNum(g.turns.length)}', style: t.labelMedium),
          ],
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: g.turn / g.turns.length,
              minHeight: 7,
              color: RasilPalette.goldDeep,
              backgroundColor: RasilPalette.received,
            ),
          ),
        ),
        const SizedBox(height: 12),
        MtPanel(
          gold: g.iAsk || g.iAnswer,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  MtAvatar(g, c.from, size: 54),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    // بينقلب لحاله بالعربي: من السائل للمسؤول
                    child: Icon(Icons.arrow_forward_rounded, color: RasilPalette.gold, size: 28),
                  ),
                  MtAvatar(g, c.to, size: 54),
                ],
              ),
              const SizedBox(height: 10),
              Semantics(liveRegion: true, child: MtTitle(title, sub: sub)),
              if (c.q != null) ...[
                const SizedBox(height: 10),
                MtSpeech(name: g.players[c.from].title, text: c.q!),
              ],
            ],
          ),
        ),
        if (log.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('ما قيل حتى الآن', style: t.titleSmall),
          for (final x in log) MtLogRow(g, x),
        ],
      ],
    );
  }

  Widget _oral(String label) => RasilButton(
        key: const Key('mt-oral'),
        label: label,
        icon: Icons.record_voice_over_outlined,
        height: 48,
        kind: RasilButtonKind.ghost,
        onPressed: widget.locked ? null : () => widget.act('done', i: widget.game.turn),
      );

  Widget _field(String hint, String act) {
    final ready = _text.text.trim().isNotEmpty && !widget.locked;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            key: const Key('mt-text'),
            controller: _text,
            enabled: !widget.locked,
            minLines: 1,
            maxLines: 3,
            maxLength: MtGame.maxText,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(act),
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: InputDecoration(hintText: hint, counterText: ''),
          ),
        ),
        const SizedBox(width: 8),
        Opacity(
          opacity: ready ? 1 : 0.5,
          child: DecoratedBox(
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RasilPalette.blueGradient),
            child: IconButton(
              key: const Key('mt-send'),
              tooltip: 'إرسال',
              constraints: const BoxConstraints.tightFor(width: 52, height: 52),
              onPressed: ready ? () => _send(act) : null,
              icon: const Icon(Icons.send_rounded, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

/// كلام لاعب.
class MtSpeech extends StatelessWidget {
  const MtSpeech({super.key, required this.name, required this.text});

  final String name;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: RasilPalette.received, borderRadius: BorderRadius.circular(16)),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$name: ', style: const TextStyle(color: RasilPalette.blueDeep, fontWeight: FontWeight.w700)),
          TextSpan(text: text),
        ]),
        style: t.bodyLarge?.copyWith(fontSize: 15),
      ),
    );
  }
}

/// دور خلص: السؤال والجواب، أو «بالصوت»، أو انتخطّى.
class MtLogRow extends StatelessWidget {
  const MtLogRow(this.game, this.turn, {super.key});

  final MtGame game;
  final MtTurn turn;

  @override
  Widget build(BuildContext context) {
    final from = game.players[turn.from], to = game.players[turn.to];
    final t = Theme.of(context).textTheme;
    final note = turn.state == 2
        ? 'تم تخطّيه'
        : turn.q == null && turn.a == null
            ? 'بالصوت'
            : turn.a == null
                ? 'الجواب بالصوت'
                : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (turn.q != null) MtSpeech(name: from.title, text: turn.q!),
          if (turn.a != null) MtSpeech(name: to.title, text: turn.a!),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Row(
                children: [
                  Icon(turn.state == 2 ? Icons.do_not_disturb_on_outlined : Icons.record_voice_over_outlined,
                      size: 16, color: mtGoldDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(turn.q == null ? 'سؤال ${from.name} إلى ${to.name}: $note' : note, style: t.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

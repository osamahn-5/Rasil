import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../services/xo_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';

/// بطاقة إكس أو جوّا المحادثة (المرحلة ٧.٢).
class XoCard extends StatelessWidget {
  const XoCard({super.key, required this.game, required this.peerTitle, this.onPlay, this.onAgain, this.width = 236});

  final XoGame game;
  final String peerTitle;

  /// null = للعرض بس.
  final ValueChanged<int>? onPlay;
  final VoidCallback? onAgain;
  final double width;

  String get _status => switch (game.won) {
        true => 'فزت بهذه الجولة!',
        false => 'خسرت هذه الجولة.',
        null => game.over ? 'تعادل' : (game.myTurn ? 'دورك' : 'دور $peerTitle'),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final win = game.winLine;
    final canPlay = game.myTurn && onPlay != null;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text('إكس أو', style: t.titleSmall),
              const SizedBox(width: 6),
              SizedBox.square(
                dimension: 14,
                child: CustomPaint(painter: _MarkPainter(game.iAmFirst, 1), size: Size.infinite),
              ),
              const Spacer(),
              Text('أنت ${game.myScore} : ${game.theirScore}', style: t.bodySmall),
            ],
          ),
          const SizedBox(height: 8),
          for (var r = 0; r < 3; r++)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
              child: Row(
                children: [
                  for (var c = 0; c < 3; c++) ...[
                    if (c > 0) const SizedBox(width: 6),
                    Expanded(child: _cell(r * 3 + c, win, canPlay)),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            _status,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.titleMedium?.copyWith(
              color: game.won == true
                  ? const Color(0xFF1E8A55)
                  : (game.myTurn ? RasilPalette.blueDeep : RasilPalette.navy),
            ),
          ),
          if (game.over && onAgain != null) ...[
            const SizedBox(height: 8),
            RasilButton(label: 'جولة جديدة', height: 44, onPressed: onAgain),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _cell(int i, List<int> win, bool canPlay) {
    final v = game.at(i);
    final free = v == null && canPlay;
    return Semantics(
      button: free,
      label: 'الخانة ${i + 1}، ${v == null ? 'فارغة' : (v ? 'إكس' : 'أو')}',
      child: AspectRatio(
        aspectRatio: 1,
        child: Material(
          key: Key('xo-$i'),
          color: win.contains(i) ? RasilPalette.goldLight : RasilPalette.received,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: free
                ? () {
                    HapticFeedback.lightImpact();
                    onPlay!(i);
                  }
                : null,
            child: v == null
                ? null
                : Padding(
                    padding: const EdgeInsets.all(15),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOut,
                      builder: (_, p, child) => CustomPaint(painter: _MarkPainter(v, p), size: Size.infinite),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// إكس أزرق أو دائرة ذهبية، بتنرسم خط خط ([p] من ٠ لـ ١).
class _MarkPainter extends CustomPainter {
  _MarkPainter(this.x, this.p);

  final bool x;
  final double p;

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s.width * 0.18
      ..color = x ? RasilPalette.blueDeep : const Color(0xFFC0762B);
    final r = Offset.zero & s;
    if (x) {
      final a = (p * 2).clamp(0.0, 1.0), b = (p * 2 - 1).clamp(0.0, 1.0);
      canvas.drawLine(r.topLeft, Offset.lerp(r.topLeft, r.bottomRight, a)!, paint);
      if (b > 0) canvas.drawLine(r.topRight, Offset.lerp(r.topRight, r.bottomLeft, b)!, paint);
    } else {
      canvas.drawArc(r, -1.57, 6.2832 * p, false, paint);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.p != p || old.x != x;
}

/// «دورك في إكس أو» فوق شريط الكتابة، إذا البطاقة طلعت لفوق بين الرسائل.
class XoTurnBar extends StatelessWidget {
  const XoTurnBar({super.key, required this.onTap});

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
          side: const BorderSide(color: RasilPalette.cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.grid_3x3_rounded, color: RasilPalette.blueDeep, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text('دورك في إكس أو', style: t.titleSmall)),
                const Icon(Icons.keyboard_arrow_up_rounded, color: RasilPalette.navy),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// اللعبة بنافذة كبيرة من تحت (من [XoTurnBar]). بتتحدّث لحالها.
class XoSheet extends StatefulWidget {
  const XoSheet({super.key, required this.peer, required this.id, required this.peerTitle});

  final String peer;
  final String id;
  final String peerTitle;

  @override
  State<XoSheet> createState() => _XoSheetState();
}

class _XoSheetState extends State<XoSheet> {
  XoGame? _game;

  @override
  void initState() {
    super.initState();
    Messenger.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Messenger.instance.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await ChatStore.messages(widget.peer, ids: [widget.id]);
      if (!mounted) return;
      // انحذفت اللعبة
      if (m.isEmpty || m.first.game == null || m.first.deleted) {
        Navigator.of(context).pop();
        return;
      }
      setState(() => _game = m.first.game);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final g = _game;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          height: 420,
          child: Center(
            child: g == null
                ? const CircularProgressIndicator()
                : XoCard(
                    game: g,
                    peerTitle: widget.peerTitle,
                    width: 300,
                    onPlay: (c) => Messenger.instance.gamePlay(widget.peer, widget.id, c),
                  ),
          ),
        ),
      ),
    );
  }
}

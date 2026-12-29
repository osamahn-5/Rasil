import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/device.dart';
import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

/// دوري السري: بيبيّن وقت الضغط بس.
///
/// المتخفّي والبريء شاشتهن وحدة: نفس الأسطر والألوان والأحجام، بلا اهتزاز ولا حركة،
/// لحتى يلي جنبي ما يعرف من بعيد.
class MtRoleView extends StatefulWidget {
  const MtRoleView({
    super.key,
    required this.game,
    required this.seen,
    required this.onSeen,
    required this.onContinue,
    required this.onAskAgain,
  });

  final MtGame game;

  /// شافه قبل هالمرة؟ (وقتها فيه يكمّل بلا ما يضغط)
  final bool seen;
  final VoidCallback onSeen;
  final VoidCallback onContinue;
  final Future<bool> Function() onAskAgain;

  /// بعد قديش منعرض «اطلبه من جديد».
  /// (الخزنة بتطلبه مرة كل ١٥ ثانية بالكتير)
  static const patience = Duration(seconds: 16);

  @override
  State<MtRoleView> createState() => _MtRoleViewState();
}

class _MtRoleViewState extends State<MtRoleView> {
  Timer? _wait;
  bool _late = false;

  @override
  void initState() {
    super.initState();
    unawaited(secureWindow(true));
    _arm();
  }

  void _arm() {
    _wait?.cancel();
    _late = false;
    _wait = Timer(MtRoleView.patience, () {
      if (mounted) setState(() => _late = true);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    unawaited(secureWindow(false));
    super.dispose();
  }

  Future<void> _again() async {
    setState(_arm);
    await widget.onAskAgain();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    if (g.role == null) {
      return MtView(
        bottom: [
          if (_late) RasilButton(label: 'اطلبه من جديد', onPressed: _again),
          RasilButton(label: 'متابعة', kind: RasilButtonKind.ghost, onPressed: widget.onContinue),
        ],
        children: [
          const SizedBox(height: 40),
          MtWaiting(
            title: 'جارٍ استلام دورك…',
            sub: _late ? 'تأخّر وصوله. ربما هاتف ${g.isHost ? 'اللاعب' : g.hostName} غير متصل.' : 'يصلك مشفّراً من صاحب الجولة.',
          ),
        ],
      );
    }
    return MtView(
      bottom: [
        RasilButton(
          key: const Key('mt-role-go'),
          label: widget.seen ? 'إلى الجولة' : 'اضغط على البطاقة أولاً',
          onPressed: widget.seen ? widget.onContinue : null,
        ),
      ],
      children: [
        const SizedBox(height: 8),
        const MtTitle('دورك السري', sub: 'لا تدع أحداً يرى شاشتك.'),
        const SizedBox(height: 16),
        MtSecretCard(game: g, onSeen: widget.onSeen),
        const SizedBox(height: 14),
        Text(
          'ارفع إصبعك ليختفي. تجده لاحقاً في زر «دوري».',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'في هذه الجولة ${mtImposters(g.imposters)}.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}

/// البطاقة نفسها: اضغط مطوّلاً لتشوف، وشيل إصبعك ليختفي فوراً.
class MtSecretCard extends StatefulWidget {
  const MtSecretCard({super.key, required this.game, required this.onSeen});

  final MtGame game;
  final VoidCallback onSeen;

  @override
  State<MtSecretCard> createState() => _MtSecretCardState();
}

class _MtSecretCardState extends State<MtSecretCard> with WidgetsBindingObserver {
  bool _open = false;
  int? _finger;
  Timer? _hold;

  /// قارئ الشاشة: بينقرا بس لما يفعّله المستخدم، وبيرجع يتخبّى.
  bool _spoken = false;
  Timer? _hush;

  /// لمسة سريعة بالغلط ما بتكشف شي.
  static const _holdFor = Duration(milliseconds: 180);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) return;
    _hide();
    if (_spoken) setState(() => _spoken = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hold?.cancel();
    _hush?.cancel();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (_finger != null) return;
    _finger = e.pointer;
    _hold = Timer(_holdFor, () {
      if (!mounted || _finger == null) return;
      setState(() => _open = true);
      widget.onSeen();
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _finger) return;
    final box = context.findRenderObject();
    if (box is RenderBox && !(Offset.zero & box.size).contains(e.localPosition)) _hide();
  }

  void _hide() {
    _hold?.cancel();
    _finger = null;
    if (_open && mounted) setState(() => _open = false);
  }

  void _speak() {
    setState(() => _spoken = true);
    widget.onSeen();
    _hush?.cancel();
    _hush = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _spoken = false);
    });
  }

  (String, String, String) get _lines {
    final g = widget.game;
    final cat = 'الفئة: ${mtCatLabel(g.cat)}';
    return g.role == 'i'
        ? (cat, 'أنت المتخفّي', g.tip == null ? 'اعرف الكلمة من أسئلتهم' : 'تلميح: ${g.tip}')
        : (cat, g.word ?? '…', 'لا تكشفها للمتخفّي');
  }

  @override
  Widget build(BuildContext context) {
    final (top, big, low) = _lines;
    final t = Theme.of(context).textTheme;
    Widget line(String s, TextStyle? style, double h) => SizedBox(
          height: h,
          child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(s, maxLines: 1, style: style))),
        );
    final small = t.titleMedium?.copyWith(color: Colors.white);
    return Semantics(
      button: true,
      liveRegion: _spoken,
      label: _spoken ? '$top. $big. $low' : 'دورك السري مخفي. فعّله لسماعه، ويُفضَّل أن تستعمل السماعة.',
      onTap: _speak,
      child: ExcludeSemantics(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: (e) {
            if (e.pointer == _finger) _hide();
          },
          onPointerCancel: (_) => _hide(),
          child: GestureDetector(
            // السحب فوق البطاقة ما بيحرّك الشاشة
            onVerticalDragUpdate: (_) {},
            child: Container(
              key: const Key('mt-secret'),
              height: 210,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                gradient: RasilPalette.sentGradient,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: RasilPalette.gold, width: 1.5),
                boxShadow: RasilPalette.blueGlow,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _open
                    ? [
                        line(top, small, 34),
                        line(big, t.headlineLarge?.copyWith(color: Colors.white, fontSize: 36), 76),
                        line(low, small, 34),
                      ]
                    : [
                        const SizedBox(height: 72, child: Icon(Icons.touch_app_rounded, color: RasilPalette.goldLight, size: 46)),
                        line('اضغط مطولاً لتراه', small, 40),
                      ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

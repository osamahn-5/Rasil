import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// المرحلة ٧: الحبر السري. النص مغطّى بغبار عم يلمع:
/// بينكشف **بالمسح بس** (قرار المستخدم): يلي تحت إصبعك بيبيّن، والغبار بيرجع بسرعة.
/// الضغطة ما بتعمل شي، والطلعة من التطبيق بتغطّيه فوراً.
///
/// كله رسم محلي: ولا طلب للسيرفر، وما بينبعت شي للمرسل.
class InkText extends StatefulWidget {
  const InkText(this.text, {super.key, required this.style, required this.dust});

  final String text;
  final TextStyle style;

  /// ألوان الغبار (حسب لون الفقاعة).
  final List<Color> dust;

  @override
  State<InkText> createState() => _InkTextState();
}

class _Hole {
  _Hole(this.at, this.born);

  final Offset at;
  final double born;
}

class _InkTextState extends State<InkText> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  final ValueNotifier<int> _frame = ValueNotifier(0);
  final List<_Hole> _holes = [];

  /// الوقت بالثواني من أول ما انرسم.
  double _now = 0;
  double _lastPaint = 0;

  /// قديش بيضل المكان مكشوف بعد ما يمرق الإصبع (آخر ٤٠٪ منها الغبار عم يرجع).
  static const holeLife = 1.5;

  /// قارئ الشاشة ما بيقدر يمسح: بتفعيل العنصر بيقرا النص، وبيرجع يتخبّى.
  bool _spoken = false;
  Timer? _hush;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(InkText old) {
    super.didUpdateWidget(old);
    // انعدّلت: نص جديد لازم يرجع مغطّى
    if (old.text != widget.text) _cover();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _cover();
  }

  void _cover() {
    _holes.clear();
    _frame.value++;
  }

  void _tick(Duration t) {
    final now = t.inMicroseconds / 1e6;
    _now = now;
    // اللمعان لحاله ١٥ رسمة بالثانية (توفير بطارية)، ووقت المسح بأعلى سرعة
    final busy = _holes.isNotEmpty;
    _holes.removeWhere((h) => now - h.born > holeLife);
    if (!busy && now - _lastPaint < 1 / 15) return;
    _lastPaint = now;
    _frame.value++;
  }

  void _wipe(Offset at) {
    if (_holes.isNotEmpty && (_holes.last.at - at).distance < 7) return;
    if (_holes.isEmpty) HapticFeedback.selectionClick();
    _holes.add(_Hole(at, _now));
    if (_holes.length > 80) _holes.removeAt(0);
  }

  void _speak() {
    setState(() => _spoken = true);
    _hush?.cancel();
    _hush = Timer(const Duration(seconds: 20), () {
      if (mounted) setState(() => _spoken = false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hush?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _spoken ? widget.text : 'رسالة بالحبر السري. فعّلها لسماعها.',
      liveRegion: _spoken,
      onTap: _speak,
      child: Listener(
        onPointerMove: (e) => _wipe(e.localPosition),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          // المسح لليمين واليسار إلنا (وبعدها فيه ينزل للسطر التاني)، والسحب لفوق ولتحت للقائمة
          onHorizontalDragUpdate: (_) {},
          child: RepaintBoundary(
            child: CustomPaint(
              foregroundPainter: _InkPainter(
                this,
                text: widget.text,
                style: DefaultTextStyle.of(context).style.merge(widget.style),
                direction: Directionality.of(context),
                scaler: MediaQuery.textScalerOf(context),
              ),
              // النص الحقيقي هون للقياس بس (شفّاف)؛ يلي بينشاف بيرسمه _InkPainter
              child: ExcludeSemantics(
                child: Opacity(opacity: 0, child: Text(widget.text, style: widget.style)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.s, {required this.text, required this.style, required this.direction, required this.scaler})
      : super(repaint: s._frame);

  final _InkTextState s;
  final String text;
  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;

  TextPainter? _tp;
  Size? _for;

  /// كل حبة غبار: x, y, سرعة اللمعان, بدايته.
  Float32List _grains = Float32List(0);

  void _layout(Size size) {
    if (_for == size) return;
    _for = size;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
    )..layout(minWidth: size.width, maxWidth: size.width);
    _tp = tp;
    // الغبار فوق السطور نفسها (مش كل المربع)، وعدده محدود مهما طال النص
    final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: text.length));
    var area = 0.0;
    for (final b in boxes) {
      area += (b.right - b.left) * (b.bottom - b.top);
    }
    final count = (area / 7).clamp(60, 1400).toInt();
    final rnd = math.Random(text.length * 31 + 7); // مش من محتوى النص
    final out = <double>[];
    for (final b in boxes) {
      final w = b.right - b.left, h = b.bottom - b.top;
      if (area <= 0) break;
      final n = (count * w * h / area).round();
      for (var i = 0; i < n; i++) {
        out
          ..add(b.left + rnd.nextDouble() * w)
          ..add(b.top + h * (0.12 + 0.76 * rnd.nextDouble()))
          ..add(0.6 + rnd.nextDouble() * 1.6)
          ..add(rnd.nextDouble() * 6.283);
      }
    }
    _grains = Float32List.fromList(out);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _layout(size);
    final tp = _tp!;
    final area = (Offset.zero & size).inflate(6);
    final hasMask = s._holes.isNotEmpty;
    if (hasMask) {
      // النص بس جوّا المكشوف
      canvas.saveLayer(area, Paint());
      _mask(canvas, Paint());
      canvas.saveLayer(area, Paint()..blendMode = BlendMode.srcIn);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
      canvas.restore();
    }
    // والغبار بس برّاته
    if (hasMask) canvas.saveLayer(area, Paint());
    _dust(canvas);
    if (hasMask) {
      _mask(canvas, Paint()..blendMode = BlendMode.dstOut);
      canvas.restore();
    }
  }

  void _mask(Canvas canvas, Paint p) {
    p.maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    for (final h in s._holes) {
      final age = (s._now - h.born) / _InkTextState.holeLife;
      final a = age < 0.6 ? 1.0 : (1 - (age - 0.6) / 0.4).clamp(0.0, 1.0);
      p.color = Color.fromRGBO(0, 0, 0, a);
      canvas.drawCircle(h.at, 21, p);
    }
  }

  void _dust(Canvas canvas) {
    final colors = s.widget.dust;
    // ٣ درجات سطوع × الألوان: كم رسمة كبيرة بدل ألف صغيرة
    final buckets = List.generate(colors.length * 3, (_) => <double>[]);
    final t = s._now;
    for (var i = 0; i < _grains.length; i += 4) {
      final phase = _grains[i + 3] + t * _grains[i + 2] * 2;
      final glow = (math.sin(phase) + 1) / 2;
      final level = glow < 0.34 ? 0 : (glow < 0.72 ? 1 : 2);
      buckets[((i ~/ 4) % colors.length) * 3 + level]
        ..add(_grains[i] + math.sin(phase * 0.5) * 1.6)
        ..add(_grains[i + 1] + math.cos(phase * 0.4) * 1.3);
    }
    for (var b = 0; b < buckets.length; b++) {
      if (buckets[b].isEmpty) continue;
      final level = b % 3;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(buckets[b]),
        Paint()
          ..color = colors[b ~/ 3].withValues(alpha: const [0.35, 0.7, 1.0][level])
          ..strokeWidth = const [1.5, 1.9, 2.4][level]
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) => true;
}

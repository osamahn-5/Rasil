import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/board_model.dart';
import '../../theme/rasil_palette.dart';

/// نفس ألوان المعاينة المعتمدة.
const boardColors = [
  RasilPalette.navy,
  RasilPalette.blue,
  RasilPalette.danger,
  Color(0xFF2E8B62),
  RasilPalette.goldDeep,
  Color(0xFF7B4DD6),
];
const boardColorNames = ['كحلي', 'أزرق', 'أحمر', 'أخضر', 'ذهبي', 'بنفسجي'];

/// السماكة بوحدات السبورة (عرضها ٤٠٠٠). الممحاة أعرض.
const _widths = [34.0, 74.0, 150.0], _eraserWidths = [140.0, 260.0, 420.0];

/// خط ناعم: منحنيات بتمر بأنصاف المسافات. بيكبر بلا ما ينعاد من الأول.
class _Trace {
  final path = Path();
  int n = 0;

  void draw(Canvas c, BoardStroke s) {
    final p = s.pts;
    final len = s.length;
    if (n == 0) {
      path.moveTo(p[0].toDouble(), p[1].toDouble());
      n = 1;
    }
    for (; n < len; n++) {
      final x = p[n * 2 - 2].toDouble(), y = p[n * 2 - 1].toDouble();
      path.quadraticBezierTo(x, y, (x + p[n * 2]) / 2, (y + p[n * 2 + 1]) / 2);
    }
    final era = s.color == BoardModel.eraser;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (era ? _eraserWidths : _widths)[s.width]
      ..color = era ? Colors.white : boardColors[s.color];
    final last = Offset(p[len * 2 - 2].toDouble(), p[len * 2 - 1].toDouble());
    if (len == 1) {
      c.drawCircle(last, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      return;
    }
    c.drawPath(path, paint);
    c.drawLine(Offset((p[len * 2 - 4] + last.dx) / 2, (p[len * 2 - 3] + last.dy) / 2), last, paint);
  }
}

/// الخطوط يلي خلصت بصورة وحدة، ويلي عم تنرسم هلأ فوقها. فكل نقطة جديدة بتكلّف خط واحد
/// مهما كانت السبورة مليانة.
class BoardRaster {
  BoardRaster(this.model);

  final BoardModel model;

  ui.Image? image;
  Size _px = Size.zero;
  final Set<BoardStroke> _baked = {};
  final Map<BoardStroke, _Trace> _live = {};
  BoardStroke? _top; // أعلى ختم بالصورة
  int _removals = 0;
  bool _dirty = false;
  DateTime _rebuilt = DateTime(0);

  /// كم مرة انرسمت الصورة من أولها (للفحص).
  int rebuilds = 0;

  void resize(Size px) {
    if (px == _px) return;
    _px = px;
    _dirty = true;
    _rebuilt = DateTime(0);
  }

  /// الموبايل ممكن يفضّي ذاكرة الشاشة والتطبيق بالخلفية.
  void invalidate() {
    _dirty = true;
    _rebuilt = DateTime(0);
  }

  /// بترجع كم لازم نستنّى لنعيد الرسم (null = خلص). [_px] لازم تكون انحطت.
  Duration? update() {
    if (_px.isEmpty) return null;
    if (_removals != model.removals) {
      _removals = model.removals;
      final alive = model.strokes.toSet();
      if (_baked.any((s) => !alive.contains(s))) _dirty = true;
      _live.removeWhere((s, _) => !alive.contains(s));
    }
    if (!_dirty) _bakeNew();
    if (!_dirty) return null;
    // إعادة كاملة: ٥ بالثانية بالكتير (طرف مؤذي ما بيقدر يعلّق الموبايل)
    final wait = const Duration(milliseconds: 200) - DateTime.now().difference(_rebuilt);
    if (!wait.isNegative) return wait + const Duration(milliseconds: 1);
    _dirty = false;
    _rebuilt = DateTime.now();
    rebuilds++;
    image?.dispose();
    image = null;
    _baked.clear();
    _top = null;
    _bakeNew();
    return null;
  }

  void _bakeNew() {
    final add = <BoardStroke>[];
    final late = <BoardStroke>[];
    var open = false;
    for (final s in model.strokes) {
      if (!s.done) {
        open = true;
      } else if (!_baked.contains(s)) {
        (open ? late : add).add(s);
      }
    }
    // خط لسا ما خلص وفوقه كتير خطوط خلصت: منخبّيهن، ولما يخلص الأول منعيد الترتيب
    if (late.length > 12) add.addAll(late);
    if (add.isEmpty) return;
    final top = _top;
    if (top != null && add.first.compareTo(top) < 0) {
      _dirty = true;
      return;
    }
    final old = image;
    image = _draw((c) {
      if (old != null) c.drawImage(old, Offset.zero, Paint()..filterQuality = FilterQuality.none);
      _scale(c, _px);
      for (final s in add) {
        (_live.remove(s) ?? _Trace()).draw(c, s);
      }
    });
    old?.dispose();
    _baked.addAll(add);
    _top = add.last;
  }

  ui.Image _draw(void Function(Canvas c) f) {
    final r = ui.PictureRecorder();
    f(Canvas(r));
    final p = r.endRecording();
    final i = p.toImageSync(_px.width.round(), _px.height.round());
    p.dispose();
    return i;
  }

  static void _scale(Canvas c, Size s) => c.scale(s.width / BoardModel.w, s.height / BoardModel.h);

  void paintLive(Canvas c, Size size) {
    c.save();
    _scale(c, size);
    for (final s in model.strokes) {
      if (!_baked.contains(s)) (_live[s] ??= _Trace()).draw(c, s);
    }
    c.restore();
  }

  void dispose() {
    image?.dispose();
    image = null;
  }

  /// كل السبورة صورة PNG (للإرسال)، بحجم ثابت مهما كانت الشاشة.
  static Future<ui.Image> export(BoardModel m) async {
    const size = Size(1200, 1440);
    final r = ui.PictureRecorder();
    final c = Canvas(r)..drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _scale(c, size);
    for (final s in m.strokes) {
      _Trace().draw(c, s);
    }
    final p = r.endRecording();
    try {
      return await p.toImage(size.width.toInt(), size.height.toInt());
    } finally {
      p.dispose();
    }
  }
}

class BoardBasePainter extends CustomPainter {
  BoardBasePainter(this.raster, Listenable tick) : super(repaint: tick);

  final BoardRaster raster;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final i = raster.image;
    if (i == null) return;
    canvas.drawImageRect(i, Offset.zero & Size(i.width.toDouble(), i.height.toDouble()), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low);
  }

  @override
  bool shouldRepaint(BoardBasePainter old) => old.raster != raster;
}

class BoardLivePainter extends CustomPainter {
  BoardLivePainter(this.raster, this.name, Listenable tick) : super(repaint: tick);

  final BoardRaster raster;
  final TextPainter name;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    raster.paintLive(canvas, size);
    final pen = raster.model.peerPen;
    if (pen == null) return;
    // وين قلم الطرف التاني، واسمه فوقه
    final at = Offset(pen.$1 * size.width / BoardModel.w, pen.$2 * size.height / BoardModel.h);
    canvas.drawCircle(at, 7, Paint()..color = Colors.white);
    canvas.drawCircle(at, 5, Paint()..color = RasilPalette.gold);
    final w = name.width + 16, h = name.height + 6;
    final above = at.dy - h - 12;
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        (at.dx - w / 2).clamp(4, size.width - w - 4),
        above < 4 ? at.dy + 12 : above,
        w,
        h,
      ),
      const Radius.circular(12),
    );
    canvas.drawRRect(box, Paint()..color = RasilPalette.goldLight);
    name.paint(canvas, Offset(box.left + 8, box.top + 3));
  }

  @override
  bool shouldRepaint(BoardLivePainter old) => old.raster != raster || old.name != name;
}

/// أيقونة ممحاة (ما في وحدة بأيقونات ماتيريال).
class EraserIcon extends StatelessWidget {
  const EraserIcon({super.key, required this.color, this.size = 24});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _EraserPainter(color));
}

class _EraserPainter extends CustomPainter {
  _EraserPainter(this.color);

  final Color color;

  @override
  void paint(Canvas c, Size s) {
    final u = s.width / 24;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * u
      ..strokeCap = StrokeCap.round
      ..color = color;
    c.drawLine(Offset(11 * u, 21 * u), Offset(21 * u, 21 * u), line);
    c.save();
    c.translate(11.5 * u, 11 * u);
    c.rotate(-0.78);
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 17 * u, height: 9.5 * u), Radius.circular(2.2 * u));
    c.drawRRect(body, line);
    c.save();
    c.clipRect(Rect.fromLTRB(-9 * u, -6 * u, -1.5 * u, 6 * u));
    c.drawRRect(body, Paint()..color = color);
    c.restore();
    c.restore();
  }

  @override
  bool shouldRepaint(_EraserPainter old) => old.color != color;
}

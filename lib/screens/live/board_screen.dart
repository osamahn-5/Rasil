import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../services/board_model.dart';
import '../../services/live_link.dart';
import '../../services/media_service.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'board_painter.dart';
import 'live_invite_host.dart';

/// السبورة المشتركة (المرحلة ٧.٣): الاتنين بيرسموا سوا. ما بينحفظ شي إلا إذا انبعتت كصورة.
class BoardScreen extends StatefulWidget {
  const BoardScreen({super.key, required this.link, this.title});

  final LiveLink link;
  final String? title;

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> with WidgetsBindingObserver {
  BoardModel? _model;
  BoardRaster? _raster;
  StreamSubscription<Map<String, dynamic>>? _sub;
  late String _title = widget.title ?? '';
  late TextPainter _name = _label();

  int _color = 0;
  int _width = 1;
  bool _eraser = false;
  int? _finger;
  bool _saving = false;
  bool _saved = true;
  bool _fullTold = false;

  LiveLink get _link => widget.link;
  LiveState get _state => _link.state.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _link.state.addListener(_onState);
    if (widget.title == null) {
      livePeerName(_link.peer).then((n) {
        if (!mounted) return;
        setState(() {
          _title = n;
          _name.dispose();
          _name = _label();
        });
      });
    }
    // دور الداعي بيثبت بس لما ينفتح الخط (ممكن نكون دعينا بعض)، فالرسم بيبلّش وقتها
    _onState();
  }

  TextPainter _label() => TextPainter(
        text: TextSpan(
          text: _title.split(' ').first,
          style: const TextStyle(
              fontFamily: 'Tajawal', fontSize: 13, fontWeight: FontWeight.w700, color: RasilPalette.goldText, height: 1.3),
        ),
        textDirection: TextDirection.rtl,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 120);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _link.state.removeListener(_onState);
    _sub?.cancel();
    _retry?.cancel();
    _penTimer?.cancel();
    _model?.dispose();
    _raster?.dispose();
    _baseTick.dispose();
    _liveTick.dispose();
    _drawing.dispose();
    _name.dispose();
    unawaited(_link.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) {
      _finger = null;
      _model?.end();
    } else {
      _raster?.invalidate();
      _frame();
    }
  }

  void _onState() {
    if (_state == LiveState.open && _model == null) {
      final m = BoardModel(first: _link.isCaller, emit: _link.send);
      _model = m;
      _raster = BoardRaster(m);
      m.addListener(_frame);
      m.clearedByPeer.addListener(_onPeerClear);
      _sub = _link.messages.listen(m.receive);
    }
    _model?.online = _state == LiveState.open;
    if (_state == LiveState.closed) {
      _finger = null;
      _model?.finish();
    }
    if (mounted) setState(() {});
  }

  void _onPeerClear() {
    if (mounted) showRasilSnack(context, 'مُسحت السبورة من جهة $_title');
  }

  // ───────────── الرسم: مرة وحدة لكل إطار، بلا إعادة بناء ─────────────

  final _baseTick = ValueNotifier(0);
  final _liveTick = ValueNotifier(0);

  /// الطرف التاني عم يرسم (للسطر تحت الاسم).
  final _drawing = ValueNotifier(false);
  bool _scheduled = false;
  bool? _hadAny, _hadUndo;
  Timer? _retry, _penTimer;

  void _frame() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final r = _raster!, m = _model!;
      final before = r.image;
      final wait = r.update();
      if (wait != null) {
        _retry?.cancel();
        _retry = Timer(wait, _frame);
      }
      if (!identical(before, r.image)) _baseTick.value++;
      _liveTick.value++;
      final pen = m.peerPen != null;
      _drawing.value = pen;
      _penTimer?.cancel();
      // القلم بيختفي إذا وقف ٣ ثواني
      if (pen) _penTimer = Timer(const Duration(milliseconds: 3100), _frame);
      // الأزرار بس: تراجع، مسح، حفظ
      if (_hadAny != !m.isEmpty || _hadUndo != m.canUndo) {
        setState(() {
          _hadAny = !m.isEmpty;
          _hadUndo = m.canUndo;
        });
      }
    });
  }

  (int, int) _at(Offset p, Size s) =>
      ((p.dx / s.width * BoardModel.w).round(), (p.dy / s.height * BoardModel.h).round());

  bool get _canDraw => _model != null && (_state == LiveState.open || _state == LiveState.reconnecting);

  void _down(PointerDownEvent e, Size s) {
    if (_finger != null || !_canDraw) return;
    _finger = e.pointer;
    final (x, y) = _at(e.localPosition, s);
    _saved = false;
    _full(_model!.begin(_eraser ? BoardModel.eraser : _color, _width, x, y));
  }

  void _move(PointerMoveEvent e, Size s) {
    if (e.pointer != _finger || !_canDraw) return;
    final (x, y) = _at(e.localPosition, s);
    _full(_model!.extend(x, y));
  }

  void _up(PointerEvent e) {
    if (e.pointer != _finger) return;
    _finger = null;
    _model?.end();
  }

  void _full(bool ok) {
    if (ok) return;
    _finger = null;
    if (_fullTold) return;
    _fullTold = true;
    showRasilSnack(context, 'امتلأت السبورة. احفظها ثم امسحها لتتابع.');
  }

  // ───────────── الأزرار ─────────────

  Future<bool> _ask(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(yes, style: const TextStyle(color: Color(0xFFB3423A))),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _clear() async {
    if (!await _ask('مسح السبورة؟', 'ستُمسح الرسمة عندكما معاً، ولا يمكن التراجع.', 'مسح')) return;
    if (!mounted || !_canDraw) return;
    _fullTold = false;
    _model!.clear();
  }

  Future<void> _leave() async {
    final open = _state != LiveState.closed;
    // لسا ما انفتحت: الرجوع بيلغي الدعوة بلا سؤال
    if (_model != null && (open || !_saved)) {
      final ok = await _ask(
        'مغادرة السبورة؟',
        [
          if (open) 'ستنتهي الجلسة عندكما معاً.',
          if (!_saved && !(_model?.isEmpty ?? true)) 'لن تبقى الرسمة إن لم تحفظها في المحادثة.',
        ].join(' '),
        'مغادرة',
      );
      if (!ok || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _save() async {
    final m = _model;
    if (m == null || m.isEmpty || _saving) return;
    setState(() => _saving = true);
    var ok = false;
    try {
      final img = await BoardRaster.export(m);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      ok = data != null && await MediaService.instance.sendPng(_link.peer, data.buffer.asUint8List());
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _saved = true;
    });
    showRasilSnack(context, ok ? 'أُرسلت الرسمة إلى المحادثة' : 'تعذّر حفظ الرسمة. حاول مجدداً.');
  }

  // ───────────── العرض ─────────────

  String _status(bool drawing) => switch (_state) {
        LiveState.inviting || LiveState.ringing => 'بانتظار قبول الدعوة…',
        LiveState.connecting => 'جارٍ الاتصال…',
        LiveState.open => drawing ? 'يرسم الآن…' : 'متصل الآن',
        LiveState.reconnecting => 'انقطع الاتصال، جارٍ إعادته…',
        LiveState.closed => liveCloseText(_link.closeReason, _title),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final m = _model;
    final empty = m?.isEmpty ?? true;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _leave();
      },
      child: RasilPage(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  const BackCircle(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title.isEmpty ? 'السبورة' : 'سبورة مع $_title',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                        ValueListenableBuilder(
                          valueListenable: _drawing,
                          builder: (_, d, __) => Text(
                            _status(d),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall?.copyWith(
                              color: _state == LiveState.open ? RasilPalette.blueDeep : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Center(
                  child: AspectRatio(aspectRatio: BoardModel.w / BoardModel.h, child: _board(t)),
                ),
              ),
              const SizedBox(height: 10),
              _tools(empty),
              const SizedBox(height: 10),
              RasilButton(
                label: _saving ? 'جارٍ الحفظ…' : 'حفظ في المحادثة',
                height: 48,
                onPressed: empty || _saving ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _board(TextTheme t) {
    final r = _raster;
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: RasilPalette.cardBorder, width: 1.4),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: RasilPalette.softShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: r == null
            ? _waiting(t)
            : LayoutBuilder(
                builder: (context, box) {
                  final size = box.biggest;
                  r.resize(size * MediaQuery.devicePixelRatioOf(context));
                  _frame();
                  return Semantics(
                    label: 'سبورة رسم',
                    child: Listener(
                      key: const Key('board'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => _down(e, size),
                      onPointerMove: (e) => _move(e, size),
                      onPointerUp: _up,
                      onPointerCancel: _up,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(child: CustomPaint(painter: BoardBasePainter(r, _baseTick))),
                          RepaintBoundary(child: CustomPaint(painter: BoardLivePainter(r, _name, _liveTick))),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _waiting(TextTheme t) {
    final closed = _state == LiveState.closed;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(closed ? Icons.link_off_rounded : Icons.draw_rounded, size: 44, color: RasilPalette.gold),
            const SizedBox(height: 14),
            Text(
              closed
                  ? liveCloseText(_link.closeReason, _title)
                  : _state == LiveState.connecting
                      ? 'جارٍ فتح السبورة…'
                      : 'أُرسلت الدعوة إلى $_title',
              textAlign: TextAlign.center,
              style: t.titleMedium,
            ),
            if (!closed) ...[
              const SizedBox(height: 6),
              Text('سترسمان معاً على السبورة نفسها. الاتصال مباشر ومشفّر.',
                  textAlign: TextAlign.center, style: t.bodyMedium),
              const SizedBox(height: 18),
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tools(bool empty) {
    final on = _canDraw;
    return IgnorePointer(
      ignoring: !on,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: on ? 1 : 0.45,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < boardColors.length; i++)
                    _Dot(
                      key: Key('color-$i'),
                      label: 'لون ${boardColorNames[i]}',
                      selected: !_eraser && _color == i,
                      onTap: () => setState(() {
                        _color = i;
                        _eraser = false;
                      }),
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: boardColors[i]),
                        child: const SizedBox.square(dimension: 28),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (var i = 0; i < BoardModel.widths; i++)
                    Expanded(
                      flex: 4,
                      child: _Dot(
                        key: Key('width-$i'),
                        label: const ['سماكة رفيعة', 'سماكة متوسطة', 'سماكة عريضة'][i],
                        selected: _width == i,
                        onTap: () => setState(() => _width = i),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: RasilPalette.navy),
                          child: SizedBox.square(dimension: const [6.0, 12.0, 20.0][i]),
                        ),
                      ),
                    ),
                  Container(width: 1, height: 30, color: RasilPalette.cardBorder),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 5,
                    child: _Tool(
                      key: const Key('eraser'),
                      label: 'ممحاة',
                      selected: _eraser,
                      icon: (c) => EraserIcon(color: c, size: 21),
                      onTap: () => setState(() => _eraser = !_eraser),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: _Tool(
                      key: const Key('undo'),
                      label: 'تراجع',
                      icon: (c) => Icon(Icons.undo_rounded, color: c, size: 22),
                      onTap: _model?.canUndo ?? false ? () => _model!.undo() : null,
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: _Tool(
                      key: const Key('clear'),
                      label: 'مسح',
                      icon: (c) => Icon(Icons.delete_outline_rounded, color: c, size: 22),
                      onTap: empty ? null : _clear,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// زر دائري (لون أو سماكة)، وحلقة زرقاء حول المختار.
class _Dot extends StatelessWidget {
  const _Dot({super.key, required this.label, required this.selected, required this.onTap, required this.child});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          radius: 26,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Center(
            widthFactor: 1,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.9),
                border: Border.all(
                  color: selected ? RasilPalette.blue : RasilPalette.cardBorder,
                  width: selected ? 3 : 1.2,
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
}

class _Tool extends StatelessWidget {
  const _Tool({super.key, required this.label, required this.icon, required this.onTap, this.selected = false});

  final String label;
  final Widget Function(Color) icon;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = selected ? Colors.white : RasilPalette.navy.withValues(alpha: onTap == null ? 0.38 : 1);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? RasilPalette.navy : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 50,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon(c),
                const SizedBox(height: 2),
                Text(label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c, height: 1.2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

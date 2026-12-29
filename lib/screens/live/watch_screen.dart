import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/chat_store.dart';
import '../../services/live_link.dart';
import '../../services/media_service.dart';
import '../../services/messenger.dart';
import '../../services/watch_sync.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'watch_entry.dart';
import 'watch_player.dart';

/// ترتيبها بينبعت بالرسالة: ما ينغيّر (وعددها = WatchSync.reactionCount).
const watchEmojis = ['❤️', '😂', '😮', '👏', '🔥'];

/// المرحلة ٧.٤: مشاهدة معاً. فيديو موجود أصلاً بالمحادثة، وبيمشي بنفس اللحظة عند التنين.
class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, required this.link, this.info = const {}, @visibleForTesting this.player, @visibleForTesting this.now});

  final LiveLink link;

  /// من الدعوة (غير موثوقة): فيها رقم الرسالة بس.
  final Map<String, dynamic> info;
  final WatchPlayer? player;
  final int Function()? now;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> with WidgetsBindingObserver {
  // ساعة ما بترجع لورا (ساعة الموبايل ممكن تتغيّر بالنص)
  final _watch = Stopwatch()..start();
  late final int Function() _now = widget.now ?? (() => _watch.elapsedMilliseconds);
  late final WatchPlayer _player = widget.player ?? NativeWatchPlayer(_now);
  WatchSync? _sync;
  Timer? _tick;
  final _subs = <StreamSubscription<Object?>>[];
  final _feed = WatchFeed();
  final _fly = GlobalKey<_FloatLayerState>();

  String _name = 'صديقك';
  ChatMsg? _msg;
  bool _checked = false;
  bool _opening = false;
  bool _opened = false;
  bool _broken = false;
  bool _away = false;
  double? _drag;
  bool _full = false;
  bool _controls = true;
  Timer? _hide;

  LiveLink get _link => widget.link;
  LiveState get _state => _link.state.value;
  bool get _over => _state == LiveState.closed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _link.state.addListener(_onLink);
    _player.addListener(_status);
    Messenger.instance.revision.addListener(_check);
    MediaService.instance.progress.addListener(_onProgress);
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) => _sync?.tick());
    ChatStore.contact(_link.peer).then((c) {
      if (mounted && c != null) setState(() => _name = c.title);
    }, onError: (_) {});
    _check();
    _onLink();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _link.state.removeListener(_onLink);
    Messenger.instance.revision.removeListener(_check);
    MediaService.instance.progress.removeListener(_onProgress);
    _player.removeListener(_status);
    _tick?.cancel();
    _hide?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _sync?.dispose();
    unawaited(_player.close());
    _player.dispose();
    unawaited(_link.close());
    if (_full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // متل عارض الفيديو: بالخلفية بيوقف. والطرف التاني بينتظر
    final away = s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached;
    if (away == _away) return;
    _away = away;
    _status();
  }

  // ───────────── الجلسة ─────────────

  void _onLink() {
    if (!mounted) return;
    final s = _state;
    if (_over) {
      _sync?.setLink(false);
      _player.close(); // خلصت: النسخة المفكوكة ما بتضل
      if (_full) _setFull(false);
    } else if (s == LiveState.open && _sync == null) {
      // isCaller بيثبت بس لما ينفتح الخط
      final y = _sync = WatchSync(
        isCaller: _link.isCaller,
        now: _now,
        send: _link.send,
        driver: _player,
        durationMs: _msg?.media?.duration.inMilliseconds ?? 0,
      );
      _subs.add(y.events.listen((e) {
        if (mounted) setState(() => _feed.add(e));
      }));
      _subs.add(y.reactions.listen((k) => _fly.currentState?.add(k, false)));
      _subs.add(_link.messages.listen(y.onMessage));
    }
    _sync?.setLink(s == LiveState.open);
    _openIfReady();
    _status();
    setState(() {});
  }

  /// الرسالة لسا موجودة؟ (انحذفت، أو خلصت مدتها: منوقف فوراً متل ما هي قاعدتها)
  Future<void> _check() async {
    final m = await watchMessage(_link.peer, widget.info);
    if (!mounted) return;
    if (m == null && _msg != null) unawaited(_player.close());
    setState(() {
      _checked = true;
      _msg = m;
    });
    if (m != null) _sync?.hintDuration(m.media!.duration.inMilliseconds);
    _openIfReady();
    _status();
  }

  void _onProgress() {
    if (!mounted) return;
    setState(() {});
    _status();
  }

  Future<void> _openIfReady() async {
    final m = _msg;
    final early = _state == LiveState.inviting || _state == LiveState.ringing;
    if (_opening || _opened || _over || early || m?.media?.state != MediaState.ready) return;
    _opening = true;
    unawaited(MediaService.instance.stopVoice());
    final ok = await _player.open(m!.id);
    if (!mounted) return;
    setState(() {
      _opening = false;
      _opened = true;
      _broken = !ok;
    });
    _status();
  }

  WatchReady get _mine {
    if (_away) return WatchReady.away;
    if (!_checked) return WatchReady.opening;
    final m = _msg;
    if (m == null || _broken || _player.failed) return WatchReady.gone;
    if (MediaService.instance.progress.value.containsKey(m.id) && !m.mine) return WatchReady.downloading;
    return switch (m.media!.state) {
      MediaState.ready => _player.snap.open ? WatchReady.ready : WatchReady.opening,
      MediaState.remote => m.mine ? WatchReady.gone : WatchReady.missing,
      _ => WatchReady.gone,
    };
  }

  int get _progress => ((MediaService.instance.progress.value[_msg?.id] ?? 0) * 100).round().clamp(0, 100);

  (bool, double)? _look;

  void _status() {
    if (!mounted) return;
    _sync?.setMyStatus(_mine, progress: _progress);
    // الفيديو جهز (أو عرفنا قياسه) بعد ما انرسمت الشاشة: منبدّل الصورة المصغّرة
    final look = (_player.view() != null, _aspect);
    if (look != _look) setState(() => _look = look);
  }

  Future<void> _download() async {
    final id = _msg?.id;
    if (id == null) return;
    await MediaService.instance.download(id);
    await _check();
    if (mounted && _mine == WatchReady.missing) showRasilSnack(context, 'تعذّر التنزيل. تأكد من الإنترنت وحاول مجدداً.');
  }

  Future<void> _leave() async {
    if (_full) return _setFull(false);
    if (_state == LiveState.open || _state == LiveState.reconnecting) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إنهاء المشاهدة؟'),
          content: Text('سيتوقف الفيديو عندك وعند $_name.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('متابعة المشاهدة')),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('إنهاء', style: TextStyle(color: Color(0xFFB3423A))),
            ),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (!mounted) return;
    // سكّرنا نحنا: ما في داعي لشاشة «انتهت»
    _link.state.removeListener(_onLink);
    unawaited(_link.close());
    unawaited(_player.close()); // قبل حركة الرجوع: الصوت بيوقف فوراً
    Navigator.of(context).pop();
  }

  void _setFull(bool on) {
    setState(() {
      _full = on;
      _controls = true;
    });
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(on
        ? (_aspect >= 1 ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const [])
        : const [DeviceOrientation.portraitUp]);
    _autoHide();
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && (_sync?.running ?? false) && _drag == null) setState(() => _controls = false);
    });
  }

  void _react(int k) {
    HapticFeedback.selectionClick();
    if (_sync?.react(k) ?? false) _fly.currentState?.add(k, true);
  }

  // ───────────── النصوص ─────────────

  double get _aspect {
    if (_player.aspect > 0) return _player.aspect;
    final md = _msg?.media;
    return md == null || md.width <= 0 || md.height <= 0 ? 16 / 9 : md.width / md.height;
  }

  /// ليش ما عم يمشي؟ null = كلشي تمام.
  ({String text, bool busy, bool download})? get _notice {
    ({String text, bool busy, bool download}) say(String t, {bool busy = true, bool download = false}) =>
        (text: t, busy: busy, download: download);
    final me = _mine;
    if (_over) return null;
    if (me == WatchReady.gone) return say(_broken || _player.failed ? 'تعذّر تشغيل الفيديو.' : 'لم يعد هذا الفيديو متوفراً لديك.', busy: false);
    if (me == WatchReady.missing) return say('نزّل الفيديو لتبدأ المشاهدة', busy: false, download: true);
    if (me == WatchReady.downloading) return say('جارٍ تنزيل الفيديو… $_progress%');
    switch (_state) {
      case LiveState.inviting:
        return say('جارٍ إرسال الدعوة…');
      case LiveState.ringing:
        return say('بانتظار قبول $_name…');
      case LiveState.connecting:
        return say('جارٍ الربط…');
      case LiveState.reconnecting:
        return say('انقطع الاتصال، جارٍ إعادة الربط…');
      default:
    }
    final y = _sync;
    if (y == null || me == WatchReady.opening) return say('جارٍ تجهيز الفيديو…');
    return switch (y.wait) {
      WatchWait.none => null,
      WatchWait.link => say('جارٍ الربط…'),
      WatchWait.me => say('جارٍ التحميل…'),
      WatchWait.peer => switch (y.peerStatus) {
          WatchReady.missing => say('بانتظار $_name…\nلم يبدأ تنزيل الفيديو هناك بعد'),
          WatchReady.downloading => say('بانتظار $_name…\nتنزيل الفيديو ${y.peerProgress}%'),
          WatchReady.gone => say('الفيديو غير متوفر لدى $_name.\nأرسله من جديد ثم ابدأ المشاهدة.', busy: false),
          _ => say('بانتظار $_name…'),
        },
    };
  }

  String _who(bool mine) => mine ? 'أنت' : _name;

  /// بلا فعل مؤنث أو مذكر: ما منعرف جنس الشخص.
  String _line(WatchEvent e) => '${_who(e.mine)}: ${switch (e.act) {
        WatchAct.play => 'تشغيل الفيديو',
        WatchAct.pause => 'إيقاف الفيديو عند ${_time(e.posMs)}',
        WatchAct.seek => 'انتقال إلى ${_time(e.posMs)}',
      }}';

  String get _chip {
    final y = _sync;
    if (y == null) return 'غير متصل';
    if (y.ended) return 'انتهى الفيديو';
    if (y.running) return 'متزامنان';
    if (!y.wantsPlay) return 'متوقف مؤقتاً';
    return y.wait == WatchWait.none ? 'لحظة…' : 'انتظار';
  }

  static String _time(int ms) => durLabel(Duration(milliseconds: ms));

  // ───────────── الشكل ─────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = !_over && (_full || size.width > size.height);
    return PopScope(
      canPop: _over && !_full,
      onPopInvokedWithResult: (did, _) {
        if (!did) _leave();
      },
      child: wide ? _wide(context) : _tall(context, size),
    );
  }

  Widget _tall(BuildContext context, Size size) {
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: Column(
        children: [
          PageHeader(
            title: 'تشاهدان معاً',
            trailing: [
              _live((y) {
                final on = y?.peerOnline ?? false;
                return Semantics(
                  label: on ? '$_name: حاضر الآن' : '$_name: غير متصل',
                  excludeSemantics: true,
                  child: Avatar(size: 42, letter: _name.characters.first, online: on && !_over),
                );
              }),
            ],
          ),
          Expanded(
            child: _over
                ? _ended(t)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    children: [
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xFF081A3C),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: RasilPalette.cardBorder),
                          boxShadow: RasilPalette.softShadow,
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              height: math.min((size.width - 34) / _aspect, size.height * 0.5).clamp(170, 900),
                              child: _stage(chip: true),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                              child: Column(children: [_bar(), Row(children: [_playPill(), const Spacer(), _fullButton()])]),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _reactions(),
                      const SizedBox(height: 10),
                      for (final e in _feed.items) _bubble(e, t),
                      if (_feed.items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            'من يوقف الفيديو أو يقدّمه يغيّره عند الاثنين.',
                            textAlign: TextAlign.center,
                            style: t.bodyMedium,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// بالعرض أو ملء الشاشة: الفيديو كله، والأزرار فوقه بتختفي لحالها.
  Widget _wide(BuildContext context) {
    final show = _controls || _notice != null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() => _controls = !_controls);
          if (_controls) _autoHide();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            _stage(chip: false),
            if (show) ...[
              PositionedDirectional(
                top: 0,
                start: 0,
                end: 0,
                child: _shade(
                  top: true,
                  child: Row(
                    children: [
                      RoundIconButton(
                        icon: Icons.chevron_left_rounded,
                        onDark: true,
                        color: Colors.white,
                        tooltip: 'رجوع',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: _live((_) => _chipView()))),
                      if (MediaQuery.sizeOf(context).width >= 520) _reactions(dark: true),
                    ],
                  ),
                ),
              ),
              PositionedDirectional(
                bottom: 0,
                start: 0,
                end: 0,
                child: _shade(
                  top: false,
                  child: Row(
                    children: [
                      _playPill(),
                      const SizedBox(width: 10),
                      Expanded(child: _bar()),
                      _fullButton(exit: true),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _shade({required bool top, required Widget child}) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Color(0xB3081A3C), Color(0x00081A3C)],
          ),
        ),
        child: SafeArea(
          top: top,
          bottom: !top,
          child: Padding(padding: EdgeInsets.fromLTRB(14, top ? 8 : 18, 14, top ? 18 : 8), child: child),
        ),
      );

  Widget _live(Widget Function(WatchSync? y) build) {
    final y = _sync;
    return y == null ? build(null) : ListenableBuilder(listenable: y, builder: (context, _) => build(y));
  }

  Widget _stage({required bool chip}) {
    final video = _player.view();
    final thumb = _msg?.media?.thumb;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: _aspect,
            child: video ??
                (thumb == null
                    ? const ColoredBox(color: Color(0xFF0E2450))
                    : Image.memory(thumb, fit: BoxFit.cover, gaplessPlayback: true)),
          ),
        ),
        _live((y) {
          final n = _notice;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (n != null) _noticeView(n),
              if (chip) PositionedDirectional(top: 10, start: 10, child: _chipView()),
            ],
          );
        }),
        _FloatLayer(key: _fly),
      ],
    );
  }

  Widget _noticeView(({String text, bool busy, bool download}) n) => ColoredBox(
        color: const Color(0xB3081A3C),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (n.busy) ...[
                  const SizedBox.square(
                    dimension: 26,
                    child: CircularProgressIndicator(strokeWidth: 3, color: RasilPalette.goldLight),
                  ),
                  const SizedBox(height: 10),
                ],
                Semantics(
                  liveRegion: true,
                  child: Text(
                    n.text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700, height: 1.5),
                  ),
                ),
                if (n.download) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: 210,
                    child: RasilButton(
                      label: 'تنزيل · ${sizeLabel(_msg?.media?.size ?? 0)}',
                      icon: Icons.download_rounded,
                      kind: RasilButtonKind.navyGold,
                      height: 46,
                      onPressed: _download,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _chipView() {
    final y = _sync;
    final ok = y?.running ?? false;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(color: const Color(0xCC081A3C), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: ok ? RasilPalette.ok : RasilPalette.goldLight, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              _chip,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  bool get _usable => _sync != null && _state == LiveState.open && _mine == WatchReady.ready;

  Widget _playPill() => _live((y) {
        final on = _usable && (y?.wantsPlay ?? false);
        final end = y?.ended ?? false;
        final label = on ? 'إيقاف' : (end ? 'إعادة' : 'تشغيل');
        return Opacity(
          opacity: _usable ? 1 : 0.5,
          child: Material(
            color: Colors.white,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const Key('watch-play'),
              customBorder: const StadiumBorder(),
              onTap: _usable
                  ? () {
                      HapticFeedback.selectionClick();
                      y!.toggle();
                      if (_full) _autoHide();
                    }
                  : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 108, minHeight: 46),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(on ? Icons.pause_rounded : (end ? Icons.replay_rounded : Icons.play_arrow_rounded),
                        color: RasilPalette.navy, size: 24),
                    const SizedBox(width: 6),
                    Text(label,
                        style: const TextStyle(color: RasilPalette.navy, fontSize: 16, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        );
      });

  /// الشريط من اليسار لليمين، متل عارض الفيديو العادي بالتطبيق.
  Widget _bar() => _live((y) {
        final dur = y?.durationMs ?? _msg?.media?.duration.inMilliseconds ?? 0;
        final pos = (_drag ?? (y?.positionMs ?? 0).toDouble()).clamp(0.0, math.max(1, dur).toDouble());
        const st = TextStyle(color: Colors.white, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]);
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              Text(_time(pos.round()), style: st),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
                    activeTrackColor: RasilPalette.goldLight,
                    thumbColor: RasilPalette.goldLight,
                    inactiveTrackColor: Colors.white24,
                    disabledActiveTrackColor: Colors.white38,
                    disabledInactiveTrackColor: Colors.white24,
                    disabledThumbColor: Colors.white38,
                  ),
                  child: Slider(
                    key: const Key('watch-seek'),
                    max: math.max(1, dur).toDouble(),
                    value: pos,
                    semanticFormatterCallback: (v) => _time(v.round()),
                    onChanged: _usable && dur > 0 ? (v) => setState(() => _drag = v) : null,
                    onChangeEnd: (v) {
                      setState(() => _drag = null);
                      _sync?.seekTo(v.round());
                      _autoHide();
                    },
                  ),
                ),
              ),
              Text(_time(dur), style: st),
            ],
          ),
        );
      });

  Widget _fullButton({bool exit = false}) => IconButton(
        tooltip: exit ? 'إنهاء ملء الشاشة' : 'ملء الشاشة',
        onPressed: () => _setFull(!exit),
        icon: Icon(exit ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white, size: 28),
      );

  Widget _reactions({bool dark = false}) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, e) in watchEmojis.indexed)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: dark ? 2 : 5),
              child: Semantics(
                button: true,
                label: 'تفاعل $e',
                excludeSemantics: true,
                child: Material(
                  color: dark ? const Color(0x33FFFFFF) : const Color(0xD9FFFFFF),
                  shape: CircleBorder(side: BorderSide(color: dark ? Colors.white30 : RasilPalette.cardBorder)),
                  child: InkWell(
                    key: Key('watch-react-$i'),
                    customBorder: const CircleBorder(),
                    onTap: () => _react(i),
                    child: SizedBox.square(
                      dimension: dark ? 44 : 50,
                      child: Center(child: Text(e, style: TextStyle(fontSize: dark ? 20 : 24, height: 1.2))),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ));

  Widget _bubble(WatchEvent e, TextTheme t) => Align(
        alignment: e.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            gradient: e.mine ? RasilPalette.sentGradient : null,
            color: e.mine ? null : RasilPalette.received,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            _line(e),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium?.copyWith(color: e.mine ? Colors.white : RasilPalette.navy),
          ),
        ),
      );

  Widget _ended(TextTheme t) {
    final (title, text) = switch (_link.closeReason) {
      'declined' => ('اعتذار عن المشاهدة', 'لم يقبل $_name الدعوة الآن. يمكنك المحاولة لاحقاً.'),
      'busy' => ('توقفت المشاهدة', 'أحدكما في مكالمة أو جلسة أخرى الآن.'),
      'no_answer' => ('لا يوجد رد', 'لم يصل رد من $_name على الدعوة.'),
      'failed' => ('انقطع الاتصال', 'تعذّر الربط مع $_name. تأكد من الإنترنت ثم حاول مجدداً.'),
      _ => ('انتهت المشاهدة', 'أُغلقت الجلسة مع $_name.'),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: GlassCard(
          padding: const EdgeInsets.all(22),
          radius: 26,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.live_tv_rounded, size: 46, color: RasilPalette.gold),
              const SizedBox(height: 12),
              Text(title, style: t.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(text, style: t.bodyLarge, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              RasilButton(label: 'رجوع إلى المحادثة', onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
      ),
    );
  }
}

/// التفاعلات الطايرة: ١٢ بالكتير، وإذا المستخدم مطفّي الحركة بتبيّن مكانها وبتختفي.
class _FloatLayer extends StatefulWidget {
  const _FloatLayer({super.key});

  @override
  State<_FloatLayer> createState() => _FloatLayerState();
}

class _FloatLayerState extends State<_FloatLayer> {
  final _items = <({int id, int k, double x})>[];
  final _rnd = math.Random(5);
  final _timers = <Timer>{};
  int _id = 0;

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  void add(int k, bool mine) {
    if (!mounted || k < 0 || k >= watchEmojis.length) return;
    setState(() {
      // تفاعلاتي من جهة اليمين، وتفاعلاته من اليسار
      _items.add((id: _id++, k: k, x: (mine ? 1 : -1) * (0.25 + _rnd.nextDouble() * 0.6)));
      if (_items.length > 12) _items.removeAt(0);
    });
    final id = _id - 1;
    late final Timer t;
    t = Timer(const Duration(milliseconds: 1800), () {
      _timers.remove(t);
      setState(() => _items.removeWhere((x) => x.id == id));
    });
    _timers.add(t);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final it in _items)
              if (still)
                Align(key: ValueKey(it.id), alignment: Alignment(it.x, 0.4), child: _glyph(it.k))
              else
                TweenAnimationBuilder<double>(
                  key: ValueKey(it.id),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 1800),
                  builder: (_, v, child) => Align(
                    alignment: Alignment(it.x, 0.8 - Curves.easeOut.transform(v) * 1.5),
                    child: Opacity(opacity: (1 - math.max(0.0, v - 0.5) * 2).clamp(0.0, 1.0), child: child),
                  ),
                  child: _glyph(it.k),
                ),
          ],
        ),
      ),
    );
  }

  Widget _glyph(int k) => Text(watchEmojis[k], style: const TextStyle(fontSize: 38, height: 1.2));
}

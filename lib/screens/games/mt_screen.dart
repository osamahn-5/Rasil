import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/chat_store.dart';
import '../../services/messenger.dart';
import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_ask.dart';
import 'mt_common.dart';
import 'mt_lobby.dart';
import 'mt_result.dart';
import 'mt_reveal.dart';
import 'mt_role.dart';
import 'mt_setup.dart';
import 'mt_vote.dart';

/// شاشة جولة «متخفّي» (المرحلة ٧.٢ب). كل مرحلة إلها عرض واحد، وبتتحدّث لحالها من نفس
/// إشارة المحادثة (Messenger.revision). ولا طلب للسيرفر إلا لما أعمل حركة.
class MtScreen extends StatefulWidget {
  const MtScreen({super.key, required this.peer, required this.id});

  final String peer;
  final String id;

  static Future<void> open(BuildContext context, String peer, String id) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => MtScreen(peer: peer, id: id)),
      );

  @override
  State<MtScreen> createState() => _MtScreenState();
}

class _MtScreenState extends State<MtScreen> {
  /// جولات شفت دوري فيها (لحتى ما نرجع نوقّفه عندها كل ما فتح الشاشة).
  static final Set<String> _seenRoles = {};

  MtGame? _game;
  bool _gone = false;
  int _seq = 0;

  /// دوري مفتوح بزر «دوري».
  bool _roleOpen = false;

  /// شاف دوره بس لسا ما ضغط «إلى الجولة».
  bool _gate = false;

  /// كمّل بلا ما يشوفه (ما كان واصل بعد): ما منوقّفه مرة تانية، وزر «دوري» موجود.
  bool _skipped = false;

  /// كنت هون قبل الكشف: بيستاهل لحظة التشويق.
  bool _wasHidden = false;
  bool _suspense = false;

  /// حركة عم تنبعت: الأزرار بتقفل لحتى تنحسب بالجولة (ما بتنبعت مرتين).
  bool _sending = false;
  String? _sentAt;
  Timer? _unlock;
  Timer? _idle;

  /// عند الصاحب: الكشف آلي، وممكن الخزنة تأجّله شوي (صوت لسا مقفول). منرجع نسألها محلياً.
  Timer? _nudge;

  /// جولة أحدث بنفس المحادثة (فتحها غيري بعد النتيجة).
  String? _next;

  bool get _locked => _sending || (_sentAt != null && _sentAt == _game?.stamp);

  @override
  void initState() {
    super.initState();
    Messenger.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Messenger.instance.revision.removeListener(_load);
    _unlock?.cancel();
    _idle?.cancel();
    _nudge?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    try {
      final m = await ChatStore.messages(widget.peer, ids: [widget.id]);
      if (!mounted || seq != _seq) return;
      final g = m.isEmpty || m.first.deleted ? null : m.first.mt;
      if (g == null) {
        setState(() => _gone = true);
        return;
      }
      _next = g.phase == MtPhase.done || g.phase == MtPhase.closed ? await _newer() : null;
      if (!mounted || seq != _seq) return;
      setState(() => _apply(g));
    } catch (_) {
      // الخزنة مشغولة: بترجع تنقرا مع التغيير الجاي
    }
  }

  void _apply(MtGame g) {
    final before = _game;
    _game = g;
    _gone = false;
    if (g.stamp != _sentAt) _sentAt = null;
    if (g.phase == MtPhase.ask && g.inGame && !_skipped && !_seenRoles.contains(widget.id)) _gate = true;
    if (g.phase != MtPhase.ask) _gate = false;
    if (g.phase == MtPhase.done || g.phase == MtPhase.closed || !g.inGame) _roleOpen = false;
    final hidden = const {MtPhase.ask, MtPhase.vote, MtPhase.count}.contains(g.phase);
    if (hidden) _wasHidden = true;
    final revealed = const {MtPhase.guess, MtPhase.reveal, MtPhase.done}.contains(g.phase);
    if (before != null && _wasHidden && revealed) {
      _wasHidden = false;
      _suspense = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      _roleOpen = false;
    }
    if (!revealed) _suspense = false;
    if (g.isHost && (g.phase == MtPhase.count || g.phase == MtPhase.reveal)) {
      _nudge ??= Timer.periodic(const Duration(seconds: 10), (_) => unawaited(Messenger.instance.pump()));
    } else {
      _nudge?.cancel();
      _nudge = null;
    }
    // «إنهاء الجولة» بعد السكون: مؤقت محلي بس
    _idle?.cancel();
    if (g.running && g.last > 0) {
      final left = g.last + g.idle - DateTime.now().millisecondsSinceEpoch;
      if (left > 0) {
        _idle = Timer(Duration(milliseconds: left + 50), () {
          if (mounted) setState(() {});
        });
      }
    }
  }

  /// أحدث لعبة متخفّي بعد هاي (سؤال محلي).
  Future<String?> _newer() async {
    String? found;
    for (final m in (await ChatStore.messages(widget.peer, limit: 30)).reversed) {
      if (m.id == widget.id) return found;
      final g = m.mt;
      if (g != null && !m.deleted && g.phase != MtPhase.closed) found ??= m.id;
    }
    return null;
  }

  Future<bool> _act(String act, {int? i, String? text, List<int>? nums, String? p, int? k}) async {
    if (_locked) return false;
    final stamp = _game?.stamp;
    setState(() => _sending = true);
    var ok = false, blocked = false;
    try {
      ok = await Messenger.instance.mtAct(widget.peer, widget.id, act, i: i, text: text, nums: nums, p: p, k: k);
    } on PlatformException catch (e) {
      blocked = e.details == 'blocked_member';
    } catch (_) {}
    if (!mounted) return ok;
    if (ok && act != 'role') {
      _sentAt = stamp;
      // ما انحسبت بعد فترة (ما في نت مثلاً): منفتح الأزرار من جديد
      _unlock?.cancel();
      _unlock = Timer(const Duration(seconds: 12), () {
        if (mounted) setState(() => _sentAt = null);
      });
    } else if (!ok) {
      showRasilSnack(
        context,
        blocked ? mtBlocked : act == 'role' ? 'طُلب دورك قبل قليل. انتظر لحظات.' : 'تعذّر تنفيذ ذلك. ربما تغيّرت الجولة، حاول مجدداً.',
      );
    }
    await _load();
    if (mounted) setState(() => _sending = false);
    return ok;
  }

  Future<void> _again() async {
    final g = _game;
    if (g == null || _sending) return;
    setState(() => _sending = true);
    final r = await openMt(widget.peer, cats: g.cats, laps: g.laps, hint: g.hint);
    if (!mounted) return;
    setState(() => _sending = false);
    if (r.id != null) {
      _goto(r.id!);
    } else {
      showRasilSnack(context, r.error);
    }
  }

  void _goto(String id) => Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => MtScreen(peer: widget.peer, id: id)),
      );

  Future<void> _end() async {
    if (await mtConfirm(context, 'إنهاء الجولة؟', 'تنتهي للجميع، ولا تُحتسب نقاط.', 'إنهاء') && mounted) await _act('end');
  }

  Future<void> _menu(String v) async {
    final g = _game;
    if (g == null) return;
    switch (v) {
      case 'skip':
        final turn = g.turn;
        if (await mtConfirm(context, 'تخطّي هذا الدور؟', 'ينتقل السؤال إلى اللاعبين التاليين.', 'تخطّي', danger: false) &&
            mounted) {
          await _act('done', i: turn);
        }
      case 'openVote':
        if (await mtConfirm(context, 'الانتقال إلى التصويت؟', 'تنتهي الأسئلة الآن.', 'إلى التصويت', danger: false) &&
            mounted) {
          await _act('openVote');
        }
      case 'kick':
        final who = await showDialog<int>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('إزالة لاعب'),
            children: [
              for (final (i, p) in g.players.indexed)
                if (i != g.me && !p.left)
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(ctx).pop(i),
                    child: Row(children: [
                      MtAvatar(g, i, size: 36),
                      const SizedBox(width: 12),
                      Expanded(child: Text(p.name, style: Theme.of(ctx).textTheme.titleMedium)),
                    ]),
                  ),
            ],
          ),
        );
        if (who == null || !mounted) return;
        if (await mtConfirm(context, 'إزالة ${g.players[who].name}؟', 'لن يكمل هذه الجولة.', 'إزالة') && mounted) {
          await _act('kick', p: g.players[who].id);
        }
      case 'leave':
        if (await mtConfirm(context, 'مغادرة الجولة؟', 'لا يمكنك العودة إلى هذه الجولة.', 'مغادرة') && mounted) {
          await _act('leave');
        }
      case 'end':
        await _end();
      case 'how':
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('كيف نلعب؟'),
            content: const SingleChildScrollView(child: MtHowTo()),
            actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('حسناً'))],
          ),
        );
    }
  }

  // ───────────── العرض ─────────────

  static String _sub(MtGame g) => switch (g.phase) {
        MtPhase.lobby => 'غرفة الانتظار',
        MtPhase.ask => 'الأسئلة',
        MtPhase.vote => 'التصويت',
        MtPhase.count || MtPhase.reveal => 'لحظة الكشف',
        MtPhase.guess => 'الفرصة الأخيرة',
        MtPhase.done => 'النتيجة',
        MtPhase.closed => 'انتهت',
      };

  Widget _header(MtGame? g) {
    final t = Theme.of(context).textTheme;
    final host = g?.isHost ?? false;
    final role = g != null && g.running && g.inGame && !_gate && !_roleOpen && !_suspense;
    final live = g != null && (g.running || g.phase == MtPhase.lobby);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          const BackCircle(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('متخفّي', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge?.copyWith(height: 1.3)),
                if (g != null)
                  Text(g.running && !g.inGame ? '${_sub(g)} · مشاهدة' : _sub(g),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ],
            ),
          ),
          if (role)
            Material(
              color: Colors.white.withValues(alpha: 0.9),
              shape: const StadiumBorder(side: BorderSide(color: RasilPalette.gold)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('mt-role'),
                onTap: () => setState(() => _roleOpen = true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(children: [
                    const Icon(Icons.visibility_off_outlined, size: 18, color: mtGoldDark),
                    const SizedBox(width: 6),
                    Text('دوري', style: t.labelMedium?.copyWith(color: RasilPalette.navy)),
                  ]),
                ),
              ),
            ),
          PopupMenuButton<String>(
            key: const Key('mt-menu'),
            tooltip: 'خيارات الجولة',
            icon: const Icon(Icons.more_vert_rounded, color: RasilPalette.navy),
            onSelected: _menu,
            itemBuilder: (_) => [
              if (g != null && host && live && !_locked) ...[
                if (g.current != null) const PopupMenuItem(value: 'skip', child: Text('تخطّي هذا الدور')),
                if (g.phase == MtPhase.ask) const PopupMenuItem(value: 'openVote', child: Text('إلى التصويت الآن')),
                if (g.activeCount > 1) const PopupMenuItem(value: 'kick', child: Text('إزالة لاعب')),
                const PopupMenuItem(value: 'end', child: Text('إنهاء الجولة')),
              ] else if (g != null && g.running && g.inGame && !_locked)
                const PopupMenuItem(value: 'leave', child: Text('مغادرة الجولة')),
              const PopupMenuItem(value: 'how', child: Text('كيف نلعب؟')),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _nextButtons() {
    final n = _next;
    return [
      if (n != null)
        RasilButton(
          key: const Key('mt-next'),
          label: 'ادخل الجولة الجديدة',
          onPressed: () => _goto(n),
        )
      else
        RasilButton(
          key: const Key('mt-again'),
          label: _sending ? 'جارٍ الفتح…' : 'جولة جديدة',
          onPressed: _sending || (_game?.cats.isEmpty ?? true) ? null : _again,
        ),
    ];
  }

  Widget _body(MtGame g) {
    if (_gate || _roleOpen) {
      return MtRoleView(
        game: g,
        seen: _seenRoles.contains(widget.id),
        onSeen: () {
          if (_seenRoles.add(widget.id)) setState(() {});
        },
        onContinue: () => setState(() {
          _gate = false;
          _roleOpen = false;
          _skipped = true;
        }),
        onAskAgain: () => _act('role'),
      );
    }
    if (_suspense) return MtSuspense(game: g, onDone: () => setState(() => _suspense = false));
    return switch (g.phase) {
      MtPhase.lobby => MtLobby(game: g, locked: _locked, act: _act),
      MtPhase.ask => MtAsk(game: g, locked: _locked, act: _act),
      MtPhase.vote => MtVote(game: g, locked: _locked, act: _act),
      MtPhase.guess => MtGuess(game: g, locked: _locked, act: _act),
      MtPhase.count || MtPhase.reveal => MtHold(game: g),
      MtPhase.done => MtResult(game: g, bottom: _nextButtons()),
      MtPhase.closed => MtClosed(blocked: g.why == 'blocked', bottom: _nextButtons()),
    };
  }

  @override
  Widget build(BuildContext context) {
    final g = _game;
    final t = Theme.of(context).textTheme;
    final idle = g != null && g.inGame && g.idleAt(DateTime.now()) && !_gate && !_roleOpen && !_suspense;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: RasilPage(
        body: Column(
          children: [
            _header(_gone ? null : g),
            Expanded(
              child: _gone
                  ? const MtClosed(deleted: true, bottom: [])
                  : g == null
                      ? const Center(child: CircularProgressIndicator())
                      : _body(g),
            ),
            if (idle && !_gone)
              Container(
                color: Colors.white.withValues(alpha: 0.75),
                padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 8, 2),
                child: Row(
                  children: [
                    const Icon(Icons.hourglass_empty_rounded, size: 18, color: mtGoldDark),
                    const SizedBox(width: 8),
                    Expanded(child: Text('لا حركة منذ مدة.', style: t.bodyMedium)),
                    TextButton(
                      key: const Key('mt-idle-end'),
                      onPressed: _locked ? null : _end,
                      child: const Text('إنهاء الجولة', style: TextStyle(color: mtRed, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

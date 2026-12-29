import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/calls.dart';
import '../../services/chat_store.dart';
import '../../services/group_calls.dart';
import '../../services/groups.dart';
import '../../services/live_link.dart';
import '../../services/media_service.dart';
import '../../services/messenger.dart';
import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../../widgets/disappearing.dart';
import '../games/mt_card.dart';
import '../games/mt_common.dart' show mtBlocked;
import '../games/mt_screen.dart';
import '../games/mt_setup.dart';
import '../live/watch_entry.dart';
import '../group/group_info_screen.dart';
import '../live/board_screen.dart';
import '../live/live_invite_host.dart';
import 'ink_text.dart';
import 'xo_card.dart';
import '../more/contact_info_screen.dart';
import '../more/safety_number_screen.dart';
import 'media_widgets.dart';

/// المحادثة الحقيقية (١.٦ب): الرسائل من الخزنة المشفّرة، والإرسال عبر Messenger.
/// الرسالة بتطلع فوراً (ساعة صغيرة)، وبعدين ✓ انبعتت، ✓✓ وصلت، ✓✓ ذهبي انقرت.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.peer, this.title});

  /// رقم حساب الطرف التاني.
  final String peer;

  /// عنوان مبدئي لحد ما تنقرا بيانات الشخص.
  final String? title;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// الرسائل المحمّلة (الأقدم أول): أحدث صفحة، وفوقها الصفحات الأقدم يلي طلبها المستخدم بالسحب.
  List<ChatMsg> _messages = const [];

  /// في رسائل أقدم بالخزنة لسا ما حمّلناها؟
  bool _hasOlder = false;
  bool _loadingOlder = false;

  /// آخر تغيير برسائل معيّنة شفناه (Messenger.touchSeq).
  int _touchSeen = 0;

  /// وسائط عم تنزل/تنرفع: لما تخلص لازم نحدّثها حتى لو كانت بصفحة قديمة.
  final Set<String> _mediaBusy = {};
  Contact? _contact;
  bool _sending = false;

  /// الدفعة ٦: مجموعة (رقمها بيبلّش بـ g)؟ ومعلوماتها من الخزنة.
  bool get _isGroup => widget.peer.startsWith('g');
  GroupInfo? _group;
  bool _groupRefreshed = false;

  /// الرسالة يلي عم نرد عليها / نعدّلها (وحدة بس بنفس الوقت).
  ChatMsg? _reply;
  ChatMsg? _editing;

  // «عم يكتب»: منبعت مرة كل ٤ ثواني بالكتير وقت الكتابة، ومرة لما نوقف
  DateTime? _typingSentAt;
  bool _typingOn = false;

  // متصل/آخر ظهور: منشترك وقت الفتح (السيرفر بيدفع التغييرات)، ومنلغي الاشتراك وقت الطلعة

  // الدفعة ٢: تسجيل رسالة صوتية (ضغطة مطوّلة عالمايك)
  bool _recording = false;

  /// المرحلة ٧: الرسالة الجاية بالحبر السري (لرسالة وحدة بس، وبعدها بيرجع عادي).
  bool _ink = false;

  /// الدفعة ٥: وضع اللاسلكي (زر كبير: اضغط واحكي، وبيشتغل لحاله عند الطرف التاني).
  bool _walkie = false;
  bool _recCancel = false;
  DateTime? _recStart;
  Timer? _recTimer;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInput);
    WidgetsBinding.instance.addObserver(this);
    Messenger.instance.openPeer = widget.peer;
    // لاسلكي منه عم يشتغل هلأ: بيصفى الصوت
    MediaService.instance.walkieFocus();
    Messenger.instance.revision.addListener(_load);
    _touchSeen = Messenger.instance.touchSeq;
    MediaService.instance.progress.addListener(_onProgress);
    _scroll.addListener(_onScroll);
    _load();
    Messenger.instance.markRead(widget.peer);
    if (_isGroup) {
      // في مكالمة جماعية شغّالة؟ (لشريط «انضمام»)
      GroupCallService.instance.calls.addListener(_onCalls);
      GroupCallService.instance.checkActive(widget.peer);
    }
  }

  void _onCalls() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_isGroup) GroupCallService.instance.calls.removeListener(_onCalls);
    _stopTyping();
    Messenger.instance.unsubscribePresence(widget.peer);
    MediaService.instance.progress.removeListener(_onProgress);
    _scroll.dispose();
    _recTimer?.cancel();
    if (_recording) MediaService.instance.recordStop(cancel: true);
    WidgetsBinding.instance.removeObserver(this);
    Messenger.instance.revision.removeListener(_load);
    if (Messenger.instance.openPeer == widget.peer) Messenger.instance.openPeer = null;
    // رسالة صوتية: بتوقف. لاسلكي حي: بيكمّل بصوت الراديو
    MediaService.instance.leaveChat();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _askPresence();
    if (s != AppLifecycleState.resumed) _stopTyping();
  }

  bool get _accepted => (_contact?.state ?? PeerState.ok) == PeerState.ok;

  void _askPresence() {
    if (!mounted || !_accepted || _contact == null || _isGroup) return;
    Messenger.instance.askPresence(widget.peer);
  }

  void _onInput() {
    setState(() {});
    if (!_accepted || _editing != null || _isGroup) return;
    if (_input.text.trim().isEmpty) {
      _stopTyping();
      return;
    }
    final now = DateTime.now();
    if (_typingSentAt == null || now.difference(_typingSentAt!) > const Duration(seconds: 4)) {
      _typingSentAt = now;
      _typingOn = true;
      Messenger.instance.sendTyping(widget.peer, true);
    }
  }

  void _stopTyping() {
    if (!_typingOn) return;
    _typingOn = false;
    _typingSentAt = null;
    Messenger.instance.sendTyping(widget.peer, false);
  }

  int _loadSeq = 0;

  /// قديش رسالة منقرا بكل مرة (أحدث صفحة، وكل صفحة أقدم).
  static const pageSize = 60;

  void _onProgress() {
    _mediaBusy.addAll(MediaService.instance.progress.value.keys);
  }

  void _onScroll() {
    // القائمة مقلوبة: extentAfter = قديش باقي لفوق (للأقدم)
    if (_hasOlder && !_loadingOlder && _scroll.hasClients && _scroll.position.extentAfter < 800) _loadOlder();
  }

  /// منقرا أحدث صفحة بس، ومندمجها مع الصفحات الأقدم يلي محمّلة (ما منعيد قراءتها كلها).
  /// الرسائل القديمة يلي تغيّرت فعلاً (تعديل، حذف، علامة، ملف خلص) منقراها لحالها.
  Future<void> _load() async {
    final seq = ++_loadSeq;
    final touchNow = Messenger.instance.touchSeq;
    try {
      final page = await ChatStore.messages(widget.peer, limit: pageSize);
      final c = await ChatStore.contact(widget.peer);
      final grp = _isGroup ? await ChatStore.groupInfo(widget.peer) : null;
      // قراءة أحدث بلّشت بعدنا: نتيجتنا قديمة
      if (!mounted || seq != _loadSeq) return;
      // الرسائل القديمة (برّا أحدث صفحة) يلي لازم تتحدّث
      final boundary = page.isEmpty ? null : page.first.pos;
      final touched = Messenger.instance.touchedSince(_touchSeen);
      final busyNow = MediaService.instance.progress.value.keys.toSet();
      final dirty = <String>[
        for (final m in _messages)
          if (boundary != null && m.pos < boundary && (touched.contains(m.id) || _mediaBusy.contains(m.id))) m.id,
      ];
      Map<String, ChatMsg>? fresh;
      if (dirty.isNotEmpty) {
        fresh = {for (final m in await ChatStore.messages(widget.peer, ids: dirty)) m.id: m};
        if (!mounted || seq != _loadSeq) return;
      }
      // الصور والصوتيات يلي لسا ما نزلت: منزّلها لحالها
      for (final m in [...page, ...?fresh?.values]) {
        if (m.media != null && !m.deleted) MediaService.instance.autoDownload(m);
      }
      final firstContact = _contact == null && c != null;
      setState(() {
        final r = mergeNewestPage(_messages, page, pageSize, refreshed: fresh, refreshedIds: dirty);
        _messages = r.messages;
        if (r.hasOlder != null) _hasOlder = r.hasOlder!;
        _touchSeen = touchNow;
        _mediaBusy.removeWhere((id) => !busyNow.contains(id));
        _contact = c ?? _contact;
        _group = grp ?? _group;
        // الرسالة يلي عم نعدّلها انحذفت أو خلص وقتها
        if (_editing != null && !_messages.any((m) => m.id == _editing!.id && m.editable)) _editing = null;
      });
      if (firstContact) _askPresence();
      // انضفت جديد: القائمة الكاملة للأعضاء من السيرفر (مرة وحدة)
      if (grp != null && grp.active && grp.needInfo && !_groupRefreshed) {
        _groupRefreshed = true;
        unawaited(GroupService.instance.refreshInfo(widget.peer));
      }
    } catch (_) {}
  }

  /// الصفحة الأقدم (لما المستخدم يسحب لفوق).
  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || _messages.isEmpty) return;
    _loadingOlder = true;
    final before = _messages.first.pos;
    try {
      final page = await ChatStore.messages(widget.peer, limit: pageSize, before: before);
      if (!mounted) return;
      // القائمة انبدلت بالنص (مثلاً وصل سيل رسائل): منتجاهل هالصفحة
      if (_messages.isEmpty || _messages.first.pos != before) return;
      for (final m in page) {
        if (m.media != null && !m.deleted) MediaService.instance.autoDownload(m);
      }
      setState(() {
        _messages = prependOlderPage(_messages, page);
        _hasOlder = page.length >= pageSize;
      });
    } catch (_) {
      // منرجع منحاول مع السحب الجاي
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _send() async {
    final t = _input.text.trim();
    if (t.isEmpty || _sending) return;
    _sending = true;
    final editing = _editing;
    final reply = _reply;
    final ink = _ink && editing == null;
    _input.clear();
    _stopTyping();
    setState(() {
      if (editing == null) _ink = false;
      _editing = null;
      _reply = null;
    });
    try {
      if (editing != null) {
        if (t != editing.text) {
          final ok = await Messenger.instance.edit(widget.peer, editing.id, t);
          if (!ok && mounted) showRasilSnack(context, 'انتهت مدة تعديل هذه الرسالة.');
        }
      } else {
        await Messenger.instance.sendText(widget.peer, t, replyTo: reply?.id, ink: ink);
        _toBottom();
      }
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر حفظ الرسالة. حاول مجدداً.');
    } finally {
      _sending = false;
    }
  }

  void _soon(String m) => showRasilSnack(context, m);

  /// بعد الإرسال: إذا كان طالع لفوق، منرجع لآخر المحادثة (لتحت).
  void _toBottom() {
    if (!mounted || !_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  String get _title => _contact?.title ?? widget.title ?? 'مستخدم رَسيل';

  // ───────────── أوامر الرسالة (ضغطة مطوّلة) ─────────────

  Future<void> _actions(ChatMsg m) async {
    if (m.system) return;
    final blocked = _contact?.state == PeerState.blocked;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        Widget item(String key, String label, IconData icon, {Color? color}) => ListTile(
              leading: Icon(icon, color: color ?? RasilPalette.navy),
              title: Text(label,
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(color: color)),
              onTap: () => Navigator.of(ctx).pop(key),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!m.deleted && !blocked && _accepted) item('reply', 'رد', Icons.reply_rounded),
                if (!m.deleted && m.text.isNotEmpty && !m.isGame && (m.mine || !m.ink)) item('copy', 'نسخ', Icons.copy_rounded),
                if (!blocked && _accepted && canWatch(m, widget.peer))
                  item('watch', 'مشاهدة معاً', Icons.live_tv_rounded),
                if (m.textEditable) item('edit', 'تعديل', Icons.edit_outlined),
                if (!m.deleted &&
                    m.media != null &&
                    m.media!.state == MediaState.ready &&
                    m.media!.kind != MediaKind.voice)
                  item(
                    'save',
                    m.media!.kind == MediaKind.file ? 'حفظ في التنزيلات' : 'حفظ في المعرض',
                    Icons.download_rounded,
                  ),
                item('delete', 'حذف', Icons.delete_outline_rounded, color: const Color(0xFFB3423A)),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'reply':
        setState(() {
          _editing = null;
          _reply = m;
        });
        _focus.requestFocus();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
        if (mounted) showRasilSnack(context, 'تم نسخ الرسالة');
      case 'edit':
        setState(() {
          _reply = null;
          _editing = m;
        });
        _input.text = m.text;
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
        _focus.requestFocus();
      case 'delete':
        await _delete(m);
      case 'watch':
        await startWatch(context, widget.peer, m.id);
      case 'save':
        {
          final md = m.media!;
          final file = md.kind == MediaKind.file;
          final r = file
              ? await MediaService.instance.saveFile(m.id, md)
              : await MediaService.instance.saveToGallery(m.id, video: md.kind == MediaKind.video);
          if (!mounted) return;
          showRasilSnack(context, switch (r) {
            'ok' => file ? 'تم الحفظ في التنزيلات (Download/Rasil)' : 'تم الحفظ في المعرض',
            'permission' => 'اسمح لرَسيل بحفظ الملفات، ثم أعد المحاولة.',
            _ => 'تعذّر الحفظ.',
          });
        }
    }
  }

  Future<void> _delete(ChatMsg m) async {
    final forAll = m.editable;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الرسالة؟'),
        content: Text(forAll
            ? 'يمكنك حذفها لديك فقط، أو لدى الجميع خلال ٢٤ ساعة من إرسالها.'
            : 'سيتم حذف الرسالة من جهازك فقط.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop('me'), child: const Text('حذف لدي')),
          if (forAll)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('all'),
              child: const Text('حذف لدى الجميع', style: TextStyle(color: Color(0xFFB3423A))),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (_reply?.id == m.id || _editing?.id == m.id) {
      setState(() {
        _reply = null;
        _editing = null;
      });
      _input.clear();
    }
    try {
      if (choice == 'all') {
        final ok = await Messenger.instance.deleteForAll(widget.peer, m.id,
            // لسا ما وصلت: السيرفر بيشيلها من صندوق الطرف التاني كمان
            unsend: m.status == MsgStatus.sent);
        if (!ok && mounted) showRasilSnack(context, 'انتهت مدة الحذف لدى الجميع.');
        // ملفّي عالسيرفر (إذا لسا ما حدا نزّله): منمسحه كمان
        final md = m.media;
        if (ok && md != null && md.mid.isNotEmpty) MediaService.instance.deleteRemote(md.mid);
      } else {
        await Messenger.instance.deleteForMe(widget.peer, m.id);
      }
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر حذف الرسالة.');
    }
  }

  // ───────────── الدفعة ٣: المكالمات ─────────────

  void _call(bool video) {
    if (_isGroup) {
      _groupCall(video);
      return;
    }
    if (!_accepted) {
      _soon('اقبل طلب المراسلة أولاً');
      return;
    }
    if (_contact?.state == PeerState.blocked) {
      _soon('ألغِ الحظر أولاً');
      return;
    }
    if (_contact?.safety == SafetyState.changed) {
      _soon('تغيّر رمز الأمان. راجعه وأكّده أولاً');
      return;
    }
    CallService.instance.start(widget.peer, _title, video: video);
  }

  /// الدفعة ٦: مكالمة جماعية (أو انضمام للشغّالة). مباشرة بين الموبايلات، لحد ٨.
  Future<void> _groupCall(bool video) async {
    final g = _group;
    if (g == null || !g.active) {
      _soon('لم تعد عضواً في هذه المجموعة');
      return;
    }
    if (CallService.instance.state.value != null) {
      _soon('أنت في مكالمة أخرى');
      return;
    }
    final err = await GroupCallService.instance.join(widget.peer, _title, video: video);
    if (err != null && mounted) _soon(err);
  }

  void _openInfo() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _isGroup
            ? GroupInfoScreen(group: widget.peer, title: _title)
            : ContactInfoScreen(peer: widget.peer, title: _title),
      ),
    );
  }

  // ───────────── الدفعة ٢: الوسائط ─────────────

  /// المرحلة ٧.٢: جولة إكس أو جديدة.
  Future<void> _newGame() async {
    var ok = false;
    try {
      ok = await Messenger.instance.gameStart(widget.peer);
    } catch (_) {}
    if (!mounted) return;
    if (!ok) {
      showRasilSnack(context, 'تعذّر بدء اللعبة. حاول مجدداً.');
    } else if (_scroll.hasClients) {
      unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    }
  }

  /// المرحلة ٧.٣: دعوة إلى سبورة مشتركة.
  Future<void> _board() async {
    if (_contact?.safety == SafetyState.changed) {
      _soon('تغيّر رمز الأمان. راجعه وأكّده أولاً');
      return;
    }
    final link = await LiveLink.invite(widget.peer, LiveKind.board);
    if (!mounted) return unawaited(link.close());
    if (link.state.value == LiveState.closed) {
      _soon(liveCloseText(link.closeReason, _title));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BoardScreen(link: link, title: _title)));
  }

  /// آخر لعبة محمّلة بالمحادثة.
  ChatMsg? get _lastGame {
    for (final m in _messages.reversed) {
      if (m.game != null && !m.deleted) return m;
    }
    return null;
  }

  /// دوري بلعبة طلعت لفوق بين الرسائل: منعرض شريط صغير يفتحها.
  ChatMsg? get _gameWaiting {
    final g = _lastGame;
    if (g == null || !g.game!.myTurn || _isGroup || !_accepted) return null;
    return _messages.length - 1 - _messages.lastIndexOf(g) >= 4 ? g : null;
  }

  void _openGame(String id) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: RasilPalette.creamTop,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => XoSheet(peer: widget.peer, id: id, peerTitle: _title),
      );

  // ───── المرحلة ٧.٢ب: متخفّي (بالمجموعات) ─────

  bool _mtBusy = false;

  Future<void> _newMt() async {
    // نفس فحص الخزنة، بس قبل ما يتعب ويختار
    if ((_group?.members.length ?? 0) > MtGame.maxGroup) {
      showRasilSnack(context, mtBigGroup);
      return;
    }
    final id = await showMtSetup(context, widget.peer);
    if (id == null || !mounted) return;
    _toBottom();
    await MtScreen.open(context, widget.peer, id);
  }

  Future<void> _joinMt(String id) async {
    if (_mtBusy) return;
    _mtBusy = true;
    var ok = false;
    try {
      ok = await Messenger.instance.mtAct(widget.peer, id, 'join');
    } on PlatformException catch (e) {
      if (e.details == 'blocked_member') {
        _mtBusy = false;
        if (mounted) showRasilSnack(context, mtBlocked);
        return;
      }
    } catch (_) {}
    _mtBusy = false;
    if (!mounted) return;
    if (!ok) showRasilSnack(context, 'تعذّر الانضمام. ربما بدأت الجولة أو اكتمل العدد.');
    await MtScreen.open(context, widget.peer, id);
  }

  /// آخر لعبة متخفّي إذا كانت ناطرتني (الأقدم منها ما منذكّر فيها).
  ChatMsg? get _mtWaiting {
    if (!_isGroup) return null;
    for (final m in _messages.reversed) {
      if (m.mt != null && !m.deleted) return m.mt!.move == null ? null : m;
    }
    return null;
  }

  Future<void> _attach() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      // القائمة طوّلت: بتطلع كلها، وبالشاشات القصيرة بتنسحب
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        Widget item(String key, String label, IconData icon) => ListTile(
              leading: Icon(icon, color: RasilPalette.navy),
              title: Text(label, style: Theme.of(ctx).textTheme.titleMedium),
              onTap: () => Navigator.of(ctx).pop(key),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item('gallery_image', 'صورة من المعرض', Icons.photo_outlined),
                item('camera_image', 'التقاط صورة', Icons.photo_camera_outlined),
                item('gallery_video', 'فيديو من المعرض', Icons.video_library_outlined),
                item('camera_video', 'تصوير فيديو', Icons.videocam_outlined),
                item('file', 'مستند أو ملف', Icons.insert_drive_file_outlined),
                if (_editing == null) item('ink', 'رسالة بالحبر السري', Icons.auto_awesome_rounded),
                if (!_isGroup) item('xo', 'لعبة إكس أو', Icons.grid_3x3_rounded),
                if (_isGroup) item('mt', 'لعبة متخفّي', Icons.theater_comedy_rounded),
                if (!_isGroup && _accepted) item('board', 'سبورة مشتركة', Icons.draw_rounded),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice == 'xo') {
      await _newGame();
      return;
    }
    if (choice == 'mt') {
      await _newMt();
      return;
    }
    if (choice == 'board') {
      await _board();
      return;
    }
    if (choice == 'ink') {
      setState(() => _ink = true);
      _focus.requestFocus();
      return;
    }
    final kind = choice == 'file'
        ? MediaKind.file
        : choice.endsWith('video')
            ? MediaKind.video
            : MediaKind.image;
    if (kind == MediaKind.video) showRasilSnack(context, 'جارٍ تجهيز الفيديو وضغطه…');
    PreparedMedia? p;
    try {
      p = await MediaService.instance.pick(kind: kind, camera: choice.startsWith('camera'));
    } on ChatError catch (e) {
      if (mounted) showRasilSnack(context, e.message);
      return;
    }
    if (p == null || !mounted) return;
    final caption = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => MediaPreviewScreen(media: p!)),
    );
    if (caption == null || !mounted) return;
    final reply = _reply;
    setState(() => _reply = null);
    try {
      await MediaService.instance.send(widget.peer, p, caption: caption, replyTo: reply?.id);
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر إرسال الملف.');
    }
  }

  Future<void> _recordStart() async {
    if (_recording) return;
    final r = await MediaService.instance.recordStart();
    if (!mounted) return;
    if (r == 'permission') {
      showRasilSnack(context, 'اسمح لرَسيل باستخدام الميكروفون، ثم اضغط مطولاً من جديد.');
      return;
    }
    if (r != 'ok') {
      showRasilSnack(context, 'تعذّر بدء التسجيل.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _recording = true;
      _recCancel = false;
      _recStart = DateTime.now();
    });
    // الطرف التاني بيشوف «يسجّل رسالة صوتية…» (كل ٤ ثواني تذكير صغير)
    var lastHint = DateTime.fromMillisecondsSinceEpoch(0);
    _recTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {});
      if (_accepted && !_isGroup && DateTime.now().difference(lastHint) > const Duration(seconds: 4)) {
        lastHint = DateTime.now();
        Messenger.instance.sendTyping(widget.peer, true, voice: true);
      }
    });
  }

  Future<void> _recordEnd() async {
    if (!_recording) return;
    _recTimer?.cancel();
    if (_accepted && !_isGroup) Messenger.instance.sendTyping(widget.peer, false);
    final cancel = _recCancel;
    setState(() => _recording = false);
    final p = await MediaService.instance.recordStop(cancel: cancel);
    if (!mounted) return;
    if (cancel) {
      showRasilSnack(context, 'تم إلغاء التسجيل');
      return;
    }
    if (p == null) {
      showRasilSnack(context, 'التسجيل قصير جداً.');
      return;
    }
    final reply = _reply;
    setState(() => _reply = null);
    try {
      await MediaService.instance.send(widget.peer, p, replyTo: reply?.id, walkie: _walkie);
    } catch (_) {
      if (mounted) showRasilSnack(context, 'تعذّر إرسال الرسالة الصوتية.');
    }
  }

  // ───────────── الطلبات والحظر ─────────────

  Future<void> _accept() async {
    await Messenger.instance.accept(widget.peer);
    await _load();
    _askPresence();
  }

  Future<void> _block(bool on) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('حظر $_title؟'),
          content: const Text('لن تصلك رسائله، ولن يرى آخر ظهورك ولا أنك تكتب. لن يُبلَّغ بالحظر.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('حظر', style: TextStyle(color: Color(0xFFB3423A))),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _stopTyping();
    await Messenger.instance.setBlocked(widget.peer, on);
    await _load();
    if (mounted) showRasilSnack(context, on ? 'تم الحظر' : 'تم إلغاء الحظر');
  }

  Future<void> _ignore() async {
    await Messenger.instance.ignore(widget.peer);
    if (mounted) Navigator.of(context).maybePop();
  }

  // ───────────── العرض ─────────────

  String _subtitle(String? phone) {
    if (_isGroup) {
      final g = _group;
      if (g == null) return 'مجموعة';
      if (!g.active) return 'لم تعد عضواً في هذه المجموعة';
      final n = g.members.length;
      return '$n ${n == 1 ? 'عضو' : 'أعضاء'}';
    }
    final typingUntil = Messenger.instance.typing.value[widget.peer];
    if (_accepted && typingUntil != null && typingUntil.isAfter(DateTime.now())) {
      return Messenger.instance.typingVoice.contains(widget.peer) ? 'يسجّل رسالة صوتية…' : 'يكتب…';
    }
    final p = Messenger.instance.presence.value[widget.peer];
    if (_accepted && p != null && !p.hidden) {
      if (p.online) return 'متصل الآن';
      if (p.seen != null) return 'آخر ظهور ${_seenLabel(p.seen!)}';
    }
    return (phone != null && phone != _title) ? phone : 'مشفّرة من طرف لطرف';
  }

  static String _seenLabel(DateTime t) {
    final d = DateUtils.dateOnly(t);
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'اليوم ${hhmm(t)}';
    if (diff == 1) return 'أمس ${hhmm(t)}';
    return '${t.year}/${t.month}/${t.day}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hasText = _input.text.trim().isNotEmpty;
    final phone = _contact?.phone;
    final state = _contact?.state ?? PeerState.ok;
    return RasilPage(
      body: Column(
        children: [
          // الرأس
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: RasilPalette.cardBorder),
              boxShadow: RasilPalette.softShadow,
            ),
            child: Row(
              children: [
                const BackCircle(),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _openInfo,
                    child: Row(
                      children: [
                        _isGroup
                            ? const Avatar(size: 42, icon: Icons.groups_rounded)
                            : Avatar(size: 42, letter: _letter(_title)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AnimatedBuilder(
                            animation: Listenable.merge(
                                [Messenger.instance.typing, Messenger.instance.presence]),
                            builder: (context, _) {
                              final sub = _subtitle(phone);
                              final live = sub == 'يكتب…' || sub == 'متصل الآن' || sub == 'يسجّل رسالة صوتية…';
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(_title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.titleMedium),
                                      ),
                                      if ((_contact?.ttl ?? 0) > 0) ...[
                                        const SizedBox(width: 4),
                                        const Icon(Icons.timer_outlined, size: 15, color: RasilPalette.navy),
                                      ],
                                    ],
                                  ),
                                  Text(sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textDirection: phone == sub ? TextDirection.ltr : null,
                                      style: live
                                          ? t.bodySmall?.copyWith(
                                              color: const Color(0xFF2F7BFF),
                                              fontWeight: FontWeight.w600)
                                          : t.bodySmall),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'فيديو',
                  onPressed: () => _call(true),
                  icon: const Icon(Icons.videocam_outlined, color: RasilPalette.navy),
                ),
                IconButton(
                  tooltip: 'اتصال',
                  onPressed: () => _call(false),
                  icon: const Icon(Icons.call_outlined, color: RasilPalette.navy),
                ),
                if (_isGroup)
                  PopupMenuButton<String>(
                    tooltip: 'المزيد',
                    icon: const Icon(Icons.more_vert_rounded, color: RasilPalette.navy),
                    onSelected: (v) {
                      if (v == 'walkie') {
                        _toggleWalkie();
                      } else {
                        _openInfo();
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'info', child: Text('معلومات المجموعة')),
                      if (_group?.active ?? false)
                        PopupMenuItem(
                          value: 'walkie',
                          child: Text(_walkie ? 'إيقاف وضع اللاسلكي' : 'وضع اللاسلكي'),
                        ),
                    ],
                  )
                else if (_contact != null)
                  PopupMenuButton<String>(
                    tooltip: 'المزيد',
                    icon: const Icon(Icons.more_vert_rounded, color: RasilPalette.navy),
                    onSelected: (v) {
                      if (v == 'timer') {
                        chooseDisappearing(context, _contact!);
                      } else if (v == 'walkie') {
                        _toggleWalkie();
                      } else {
                        _block(v == 'block');
                      }
                    },
                    itemBuilder: (_) => [
                      if (state == PeerState.ok)
                        PopupMenuItem(
                          value: 'walkie',
                          child: Text(_walkie ? 'إيقاف وضع اللاسلكي' : 'وضع اللاسلكي'),
                        ),
                      if (state != PeerState.blocked)
                        PopupMenuItem(
                          value: 'timer',
                          child: Text(_contact!.ttl > 0
                              ? 'الرسائل المؤقتة: ${ttlLabel(_contact!.ttl)}'
                              : 'الرسائل المؤقتة'),
                        ),
                      if (state == PeerState.blocked)
                        const PopupMenuItem(value: 'unblock', child: Text('إلغاء الحظر'))
                      else
                        const PopupMenuItem(value: 'block', child: Text('حظر')),
                    ],
                  ),
              ],
            ),
          ),
          // رمز الأمان تغيّر بعد التحقق: الإرسال موقوف لحتى يأكّد
          if (_contact?.safety == SafetyState.changed)
            _SafetyChangedBar(
              title: _title,
              onReview: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => SafetyNumberScreen(peer: widget.peer, title: _title),
              )),
            ),
          // الدفعة ٦: مكالمة جماعية شغّالة بهالمجموعة
          if (_isGroup) _groupCallBanner(t),
          // الرسائل
          Expanded(
            // الأحدث تحت: منقلب القائمة (reverse) فبتبلّش من تحت لحالها.
            // كل سطر بينبنى بس لما يبيّن (فاصل اليوم بينحسب وقتها من الرسالة يلي قبلها).
            child: ListView.builder(
              controller: _scroll,
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              itemCount: _messages.length + 1,
              itemBuilder: _item,
            ),
          ),
          // تحت: طلب مراسلة، محظور، أو شريط الكتابة
          if (_isGroup && _group != null && !_group!.active)
            _LeftGroupBar(onInfo: _openInfo)
          else if (state == PeerState.request)
            _RequestBar(
              onAccept: _accept,
              onIgnore: _ignore,
              onBlock: () => _block(true),
            )
          else if (state == PeerState.blocked)
            _BlockedBar(onUnblock: () => _block(false))
          else if (_walkie)
            _walkieBar(t)
          else ...[
            if (_gameWaiting case final g?) XoTurnBar(onTap: () => _openGame(g.id)),
            if (_mtWaiting case final m?)
              MtTurnBar(game: m.mt!, onTap: () => MtScreen.open(context, widget.peer, m.id)),
            if (_ink && _editing == null) _InkBar(onClose: () => setState(() => _ink = false)),
            if (_reply != null || _editing != null)
              _ComposeBanner(
                editing: _editing != null,
                text: _editing == null && _reply!.ink ? '✨ رسالة بالحبر السري' : (_editing ?? _reply)!.text,
                title: _editing != null
                    ? 'تعديل الرسالة'
                    : (_reply!.mine ? 'رد على نفسك' : 'رد على ${_reply!.senderName ?? _title}'),
                onClose: () {
                  if (_editing != null) _input.clear();
                  setState(() {
                    _reply = null;
                    _editing = null;
                  });
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: RasilPalette.cardBorder),
                        boxShadow: RasilPalette.softShadow,
                      ),
                      child: Row(
                        children: [
                          // الرموز التعبيرية من لوحة مفاتيح الموبايل نفسها
                          const SizedBox(width: 18),
                          Expanded(
                            child: _recording
                                ? _RecordingLabel(
                                    since: _recStart ?? DateTime.now(),
                                    cancel: _recCancel,
                                  )
                                : TextField(
                              controller: _input,
                              focusNode: _focus,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 4000,
                              textInputAction: TextInputAction.newline,
                              style: t.bodyLarge,
                              decoration: InputDecoration(
                                hintText: _ink ? 'اكتب رسالة سرية...' : 'اكتب رسالة...',
                                filled: false,
                                counterText: '',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'إرفاق',
                            onPressed: _recording ? null : _attach,
                            icon: const Icon(Icons.attach_file_rounded, color: RasilPalette.navy),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: _ink && hasText ? RasilPalette.goldGradient : RasilPalette.blueGradient,
                      boxShadow: RasilPalette.blueGlow,
                    ),
                    child: GestureDetector(
                      // اضغط مطوّلاً عالمايك وسجّل، شيل إصبعك ليتبعت، اسحب لجنب لتلغي
                      onLongPressStart: hasText || _editing != null ? null : (_) => _recordStart(),
                      onLongPressMoveUpdate: hasText || _editing != null
                          ? null
                          : (d) {
                              final cancel = d.offsetFromOrigin.dx.abs() > 90;
                              if (cancel != _recCancel) setState(() => _recCancel = cancel);
                            },
                      onLongPressEnd: hasText || _editing != null ? null : (_) => _recordEnd(),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: hasText
                              ? _send
                              : () => _soon('اضغط مطولاً على الميكروفون لتسجيل رسالة صوتية'),
                          child: Icon(
                            hasText
                                ? (_editing != null ? Icons.check_rounded : Icons.send_rounded)
                                : (_recording ? Icons.mic_rounded : Icons.mic_none_rounded),
                            color: Colors.white,
                            size: _recording ? 30 : 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// الدفعة ٦: «مكالمة جماعية جارية» مع زر انضمام (إذا مش فيها أصلاً).
  Widget _groupCallBanner(TextTheme t) {
    final call = GroupCallService.instance.calls.value[widget.peer];
    final mine = GroupCallService.instance.state.value?.g == widget.peer;
    if (call == null || mine || !(_group?.active ?? false)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            Icon(call.video ? Icons.videocam_rounded : Icons.call_rounded, color: const Color(0xFF2EA86B)),
            const SizedBox(width: 10),
            Expanded(child: Text('مكالمة جماعية جارية', style: t.titleMedium)),
            TextButton(
              onPressed: () => _groupCall(false),
              child: const Text('انضمام'),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleWalkie() {
    setState(() => _walkie = !_walkie);
    if (_walkie) {
      showRasilSnack(
          context,
          _isGroup
              ? 'وضع اللاسلكي: اضغط مطولاً على الزر وتكلّم. يُشغَّل صوتك فوراً لدى أعضاء المجموعة الذين يفتحون رَسيل.'
              : 'وضع اللاسلكي: اضغط مطولاً على الزر وتكلّم. يُشغَّل صوتك فوراً لدى الطرف الآخر إذا كان رَسيل مفتوحاً لديه.');
    }
  }

  /// الدفعة ٥: زر اللاسلكي الكبير. اضغط مطولاً واحكي، شيل إصبعك ليتبعت، اسحب لجنب لتلغي.
  Widget _walkieBar(TextTheme t) {
    final rec = _recording;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              rec
                  ? (_recCancel ? 'اترك الزر للإلغاء' : 'تكلّم الآن… اترك الزر للإرسال')
                  : 'اضغط مطولاً وتكلّم',
              style: t.bodyMedium?.copyWith(
                color: rec && _recCancel ? const Color(0xFFB3423A) : RasilPalette.navy,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              key: const Key('walkie-button'),
              onLongPressStart: (_) => _recordStart(),
              onLongPressMoveUpdate: (d) {
                final cancel = d.offsetFromOrigin.distance > 110;
                if (cancel != _recCancel) setState(() => _recCancel = cancel);
              },
              onLongPressEnd: (_) => _recordEnd(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: rec ? 104 : 88,
                height: rec ? 104 : 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: rec && !_recCancel ? RasilPalette.goldGradient : RasilPalette.blueGradient,
                  boxShadow: RasilPalette.blueGlow,
                ),
                child: Icon(
                  rec ? Icons.settings_voice_rounded : Icons.mic_none_rounded,
                  color: Colors.white,
                  size: rec ? 46 : 40,
                ),
              ),
            ),
            if (rec) ...[
              const SizedBox(height: 8),
              Text(durLabel(DateTime.now().difference(_recStart ?? DateTime.now())), style: t.titleMedium),
            ],
            TextButton(
              onPressed: rec ? null : () => setState(() => _walkie = false),
              child: const Text('العودة إلى الكتابة'),
            ),
          ],
        ),
      ),
    );
  }

  /// سطر رقم [i] من تحت: رسالة (مع فاصل اليوم فوقها إذا بلّش يوم جديد)،
  /// وآخر سطر (فوق الكل): الملاحظة عن التشفير، أو «جارٍ التحميل» إذا في رسائل أقدم.
  Widget _item(BuildContext context, int i) {
    final n = _messages.length;
    if (i >= n) {
      if (_hasOlder) {
        // وصلنا لفوق: منجيب الصفحة الأقدم (بعد هالإطار)
        if (!_loadingOlder) WidgetsBinding.instance.addPostFrameCallback((_) => _loadOlder());
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          ),
        );
      }
      return _Chip(
        text: _isGroup
            ? 'الرسائل في هذه المجموعة مشفّرة من طرف لطرف. لا يستطيع أحد خارجها قراءتها، ولا حتى خادم رَسيل.'
            : 'الرسائل في هذه المحادثة مشفّرة من طرف لطرف. لا أحد غيركما يستطيع قراءتها.',
        lock: true,
      );
    }
    final idx = n - 1 - i;
    final m = _messages[idx];
    final d = DateUtils.dateOnly(m.time);
    final newDay = idx == 0 || DateUtils.dateOnly(_messages[idx - 1].time) != d;
    final Widget body = m.system
        ? _Chip(text: m.text, lock: true)
        : _Bubble(
            m: m,
            peerTitle: _title,
            group: _isGroup,
            onLongPress: () => _actions(m),
            onPlay: _accepted && m.game != null ? (cell) => Messenger.instance.gamePlay(widget.peer, m.id, cell) : null,
            onAgain: _accepted && m.id == _lastGame?.id ? _newGame : null,
            onMtOpen: m.mt == null ? null : () => MtScreen.open(context, widget.peer, m.id),
            onMtJoin: m.mt == null || !(_group?.active ?? false) ? null : () => _joinMt(m.id),
          );
    if (!newDay) return body;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_Chip(text: dayLabel(d)), body],
    );
  }
}

/// نتيجة دمج أحدث صفحة مع يلي محمّل.
typedef MergeResult = ({List<ChatMsg> messages, bool? hasOlder});

/// بيدمج أحدث صفحة [page] (الأقدم أول) مع الرسائل المحمّلة [current]:
/// - الصفحة ناقصة (< pageSize) = هيدي كل المحادثة: منبدّل كل شي.
/// - في فجوة (وصل أكتر من صفحة رسائل جديدة): منبدّل بأحدث صفحة بس (والأقدم بتنقرا بالسحب).
/// - وإلا: الصفحات الأقدم بتضل متل ما هي (مع تحديث [refreshed] أو حذف يلي اختفى من [refreshedIds]).
/// hasOlder = null يعني «متل ما كان».
@visibleForTesting
MergeResult mergeNewestPage(
  List<ChatMsg> current,
  List<ChatMsg> page,
  int pageSize, {
  Map<String, ChatMsg>? refreshed,
  List<String> refreshedIds = const [],
}) {
  if (page.length < pageSize) return (messages: page, hasOlder: false);
  if (current.isEmpty) return (messages: page, hasOlder: true);
  final boundary = page.first.pos;
  if (current.last.pos < boundary) return (messages: page, hasOlder: true);
  final inPage = {for (final m in page) m.id};
  final gone = refreshedIds.toSet();
  final older = <ChatMsg>[];
  for (final m in current) {
    if (m.pos >= boundary || inPage.contains(m.id)) continue;
    if (gone.contains(m.id)) {
      final f = refreshed?[m.id];
      if (f != null) older.add(f); // انحذفت من عندي = ما رجعت
    } else {
      older.add(m);
    }
  }
  return (messages: [...older, ...page], hasOlder: null);
}

/// بيزيد صفحة أقدم فوق الرسائل المحمّلة (بلا تكرار).
@visibleForTesting
List<ChatMsg> prependOlderPage(List<ChatMsg> current, List<ChatMsg> older) {
  if (current.isEmpty) return older;
  final have = {for (final m in current) m.id};
  final first = current.first.pos;
  return [
    for (final m in older)
      if (!have.contains(m.id) && m.pos < first) m,
    ...current,
  ];
}

String _letter(String name) {
  final s = name.replaceAll(RegExp(r'[+\s]'), '');
  return s.isEmpty ? 'ر' : s.characters.first;
}

/// «اليوم» / «أمس» / التاريخ.
String dayLabel(DateTime d) {
  final today = DateUtils.dateOnly(DateTime.now());
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  return '${d.year}/${d.month}/${d.day}';
}

String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _Chip extends StatelessWidget {
  const _Chip({required this.text, this.lock = false});

  final String text;
  final bool lock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: RasilPalette.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (lock) ...[
                const Icon(Icons.lock_rounded, size: 13, color: Color(0xFFC9A16A)),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: t.bodySmall?.copyWith(color: RasilPalette.navy),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.m,
    required this.peerTitle,
    required this.onLongPress,
    this.group = false,
    this.onPlay,
    this.onAgain,
    this.onMtOpen,
    this.onMtJoin,
  });

  /// المرحلة ٧.٢: لعبت بخانة / جولة جديدة (بآخر لعبة بس).
  final ValueChanged<int>? onPlay;
  final VoidCallback? onAgain;

  /// المرحلة ٧.٢ب: فتح جولة متخفّي / انضمام.
  final VoidCallback? onMtOpen;
  final VoidCallback? onMtJoin;

  final ChatMsg m;
  final String peerTitle;
  final VoidCallback onLongPress;

  /// الدفعة ٦: بالمجموعة منكتب اسم المرسل فوق رسالته (بلون ثابت إلو).
  final bool group;

  static const _nameColors = [
    Color(0xFF2F7BFF),
    Color(0xFF2EA86B),
    Color(0xFFB3423A),
    Color(0xFF8A5A00),
    Color(0xFF7B4DD6),
    Color(0xFF0E8C9A),
    Color(0xFFD9611C),
  ];

  static Color _colorOf(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return _nameColors[h % _nameColors.length];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // اللعبة: بطاقة فاتحة من الجهتين (الألوان لازم تبيّن)
    final game = m.deleted ? null : m.game;
    final mt = m.deleted ? null : m.mt;
    final card = game != null || mt != null;
    final dark = m.mine && !card;
    final fg = dark ? Colors.white : RasilPalette.navy;
    final meta = t.bodySmall?.copyWith(
      color: dark ? Colors.white70 : RasilPalette.textSecondary,
      fontSize: 11,
    );
    final reply = m.reply;
    return Align(
      alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: GestureDetector(
        onLongPress: () {
          HapticFeedback.selectionClick();
          onLongPress();
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
          decoration: BoxDecoration(
            gradient: dark ? RasilPalette.sentGradient : null,
            color: dark ? null : (card ? RasilPalette.creamTop : const Color(0xF2F1E6D6)),
            border: card ? Border.all(color: RasilPalette.cardBorder) : null,
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(20),
              topEnd: const Radius.circular(20),
              bottomStart: Radius.circular(m.mine ? 6 : 20),
              bottomEnd: Radius.circular(m.mine ? 20 : 6),
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (group && !m.mine && m.senderName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    m.senderName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(
                      color: _colorOf(m.sender ?? m.senderName!),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (reply != null && !m.deleted)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                  decoration: BoxDecoration(
                    color: m.mine ? Colors.white.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                    border: BorderDirectional(
                      start: BorderSide(
                        color: m.mine ? const Color(0xFFF1C66E) : const Color(0xFF2F7BFF),
                        width: 3,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        reply.mine ? 'أنت' : (reply.name ?? peerTitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(
                          color: m.mine ? const Color(0xFFF1C66E) : const Color(0xFF2F7BFF),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        !reply.found
                            ? 'رسالة غير متوفرة'
                            : reply.deleted
                                ? 'تم حذف هذه الرسالة'
                                : reply.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: m.mine ? Colors.white70 : RasilPalette.navy),
                      ),
                    ],
                  ),
                ),
              if (m.media != null && !m.deleted) ...[
                MediaContent(m: m),
                if (m.text.isNotEmpty) const SizedBox(height: 6),
              ],
              if (m.deleted)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.block_rounded, size: 15, color: fg.withValues(alpha: 0.7)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        m.mine ? 'حذفتَ هذه الرسالة' : 'تم حذف هذه الرسالة',
                        style: t.bodyMedium?.copyWith(
                          color: fg.withValues(alpha: 0.75),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                )
              else if (game != null)
                XoCard(game: game, peerTitle: peerTitle, onPlay: onPlay, onAgain: onAgain)
              else if (mt != null)
                MtCard(game: mt, onOpen: onMtOpen, onJoin: onMtJoin)
              else if (m.ink && m.text.isNotEmpty)
                InkText(
                  m.text,
                  key: ValueKey('ink-${m.id}'),
                  style: t.bodyLarge!.copyWith(color: fg),
                  dust: m.mine
                      ? const [Color(0xFFF6CE7C), Colors.white, Color(0xFFBFD6FF)]
                      : const [Color(0xFFC9974A), RasilPalette.navy, Color(0xFFDDA040)],
                )
              else if (m.text.isNotEmpty)
                Text(m.text, style: t.bodyLarge?.copyWith(color: fg)),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.edited && !m.deleted) ...[
                    Text('معدّلة', style: meta),
                    const SizedBox(width: 6),
                  ],
                  Text(hhmm(m.time), style: meta),
                  if (m.mine && !m.deleted) ...[
                    const SizedBox(width: 4),
                    StatusTick(m.status, light: dark),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// فوق شريط الكتابة: الرسالة الجاية رح تنبعت بالحبر السري.
class _InkBar extends StatelessWidget {
  const _InkBar({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      key: const Key('ink-bar'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RasilPalette.gold),
        boxShadow: RasilPalette.softShadow,
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome_rounded, color: RasilPalette.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('حبر سري', style: t.titleSmall),
                Text('تصل الرسالة مغطاة، وتنكشف بالمسح عليها.', style: t.bodySmall),
              ],
            ),
          ),
          IconButton(
            tooltip: 'إلغاء الحبر السري',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, color: RasilPalette.navy, size: 20),
          ),
        ],
      ),
    );
  }
}

/// فوق شريط الكتابة: «رد على…» أو «تعديل الرسالة»، مع زر إلغاء.
class _ComposeBanner extends StatelessWidget {
  const _ComposeBanner({
    required this.editing,
    required this.title,
    required this.text,
    required this.onClose,
  });

  final bool editing;
  final String title;
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: const BorderDirectional(
          start: BorderSide(color: Color(0xFF2F7BFF), width: 3),
        ),
        boxShadow: RasilPalette.softShadow,
      ),
      child: Row(
        children: [
          Icon(editing ? Icons.edit_outlined : Icons.reply_rounded, color: const Color(0xFF2F7BFF), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    style: t.bodySmall?.copyWith(color: const Color(0xFF2F7BFF), fontWeight: FontWeight.w700)),
                Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
              ],
            ),
          ),
          IconButton(
            tooltip: 'إلغاء',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, color: RasilPalette.navy, size: 20),
          ),
        ],
      ),
    );
  }
}

/// تحت محادثة طلب مراسلة: قبول / تجاهل / حظر (متل تصميم الطلبات).
/// تنبيه: رمز الأمان تغيّر لشخص تحقّقت منه. الرسائل بتنحفظ بس ما بتنبعت لحتى يأكّد.
class _SafetyChangedBar extends StatelessWidget {
  const _SafetyChangedBar({required this.title, required this.onReview});

  final String title;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      key: const Key('safety-changed-bar'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RasilPalette.dangerBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.gpp_maybe_outlined, color: RasilPalette.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'تغيّر رمز الأمان مع $title. الرسائل لن تُرسل حتى تراجعه.',
              style: t.bodySmall,
            ),
          ),
          TextButton(onPressed: onReview, child: const Text('مراجعة')),
        ],
      ),
    );
  }
}

class _RequestBar extends StatelessWidget {
  const _RequestBar({required this.onAccept, required this.onIgnore, required this.onBlock});

  final VoidCallback onAccept;
  final VoidCallback onIgnore;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: RasilPalette.cardBorder),
        boxShadow: RasilPalette.softShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'هذا الشخص ليس في جهات اتصالك. لن يعرف أنك قرأت رسائله قبل أن تقبل.',
            textAlign: TextAlign.center,
            style: t.bodyMedium,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: RasilButton(label: 'قبول', kind: RasilButtonKind.blue, height: 44, onPressed: onAccept),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RasilButton(label: 'تجاهل', kind: RasilButtonKind.slate, height: 44, onPressed: onIgnore),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RasilButton(label: 'حظر', kind: RasilButtonKind.danger, height: 44, onPressed: onBlock),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BlockedBar extends StatelessWidget {
  const _BlockedBar({required this.onUnblock});

  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: RasilPalette.cardBorder),
        boxShadow: RasilPalette.softShadow,
      ),
      child: Row(
        children: [
          const Icon(Icons.block_rounded, color: Color(0xFFB3423A)),
          const SizedBox(width: 10),
          Expanded(child: Text('لقد حظرت هذا الشخص.', style: t.bodyMedium)),
          TextButton(onPressed: onUnblock, child: const Text('إلغاء الحظر')),
        ],
      ),
    );
  }
}

/// علامة حالة رسالتي: ساعة (ناطرة)، ✓ انبعتت، ✓✓ وصلت، ✓✓ ذهبي انقرت، ! ما انبعتت.
/// الدفعة ٦: طلعت من المجموعة أو انطردت: ما في كتابة.
class _LeftGroupBar extends StatelessWidget {
  const _LeftGroupBar({required this.onInfo});

  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: GlassCard(
          onTap: onInfo,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded, color: RasilPalette.navy),
              const SizedBox(width: 10),
              Expanded(
                child: Text('لم تعد عضواً في هذه المجموعة.',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusTick extends StatelessWidget {
  const StatusTick(this.status, {super.key, this.light = false});

  final MsgStatus status;

  /// على فقاعة غامقة (أبيض) أو على خلفية فاتحة.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final base = light ? Colors.white70 : RasilPalette.textSecondary;
    return switch (status) {
      MsgStatus.pending => Icon(Icons.schedule_rounded, size: 14, color: base),
      MsgStatus.sent => Icon(Icons.done_rounded, size: 15, color: base),
      MsgStatus.delivered => Icon(Icons.done_all_rounded, size: 15, color: base),
      MsgStatus.read => const Icon(Icons.done_all_rounded, size: 15, color: Color(0xFFF1C66E)),
      MsgStatus.failed => const Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFFE57373)),
    };
  }
}

/// مكان خانة الكتابة وقت التسجيل: نقطة حمرا، الوقت، و«اسحب للإلغاء».
class _RecordingLabel extends StatelessWidget {
  const _RecordingLabel({required this.since, required this.cancel});

  final DateTime since;
  final bool cancel;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.now().difference(since);
    final t = Theme.of(context).textTheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Icon(cancel ? Icons.delete_outline_rounded : Icons.fiber_manual_record_rounded,
              color: const Color(0xFFD9443B), size: cancel ? 22 : 14),
          const SizedBox(width: 8),
          Text(durLabel(d), style: t.titleMedium),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              cancel ? 'اترك للإلغاء' : 'جارٍ تسجيل صوت… اسحب جانباً للإلغاء',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

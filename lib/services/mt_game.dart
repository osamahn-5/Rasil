import 'dart:convert';

/// مراحل جولة «متخفّي» (المرحلة ٧.٢ب).
enum MtPhase { lobby, ask, vote, count, guess, reveal, done, closed }

/// شو المطلوب مني هلأ.
enum MtMove { ask, answer, vote, guess }

class MtPlayer {
  const MtPlayer({required this.id, required this.name, this.points = 0, this.left = false, this.me = false});

  final String id;
  final String name;

  /// النقاط قبل هالجولة.
  final int points;
  final bool left;
  final bool me;

  /// الاسم للعرض («أنت» إلي).
  String get title => me ? 'أنت' : name;
}

class MtTurn {
  const MtTurn({required this.from, required this.to, this.q, this.a, this.state = 0});

  final int from;
  final int to;
  final String? q;
  final String? a;

  /// ٠ ناطر، ١ خلص، ٢ انتخطّى.
  final int state;
}

/// يلي بيبيّن من جولة متخفّي (القوانين الملزمة بـ MtRules.kt، وهون للعرض بس).
class MtGame {
  const MtGame({
    required this.phase,
    required this.players,
    this.host = '',
    this.me = -1,
    this.cats = const [],
    this.cat,
    this.laps = 2,
    this.hint = false,
    this.imposters = 1,
    this.max = 1,
    this.role,
    this.word,
    this.tip,
    this.turns = const [],
    this.turn = -1,
    this.voted = const [],
    this.myVote = const [],
    this.votes = const [],
    this.imps = const [],
    this.accused = const [],
    this.caught = const [],
    this.options = const [],
    this.guessed = const [],
    this.myGuess = -1,
    this.guesses = const {},
    this.gains = const [],
    this.civiliansWon,
    this.last = 0,
    this.idle = 180000,
    this.why,
  });

  static const minPlayers = 3;
  static const maxPlayers = 16;
  static const maxText = 300;

  /// أكبر مجموعة بتقدر تفتح لعبة.
  static const maxGroup = 50;

  final MtPhase phase;
  final List<MtPlayer> players;
  final String host;

  /// رقمي بـ [players]، أو -1 (متفرّج).
  final int me;
  final List<String> cats;
  final String? cat;
  final int laps;
  final bool hint;

  /// عدد المتخفّين.
  final int imposters;
  final int max;

  /// i = متخفّي، c = بريء، null = لسا ما وصل.
  final String? role;
  final String? word;
  final String? tip;
  final List<MtTurn> turns;
  final int turn;
  final List<int> voted;
  final List<int> myVote;
  final List<(int, List<int>)> votes;
  final List<int> imps;
  final List<int> accused;
  final List<int> caught;
  final List<String> options;
  final List<int> guessed;
  final int myGuess;
  final Map<int, int> guesses;
  final List<int> gains;
  final bool? civiliansWon;
  final int last;
  final int idle;

  /// ملاحظة من الخزنة: blocked (بيني وبين لاعب حظر)، sync (ناطر مفتاح لاعب)، أو null.
  final String? why;

  /// null إذا مش لعبة مفهومة. ما بيرمي خطأ أبداً.
  static MtGame? parse(Object? raw) {
    try {
      final m = raw is String ? jsonDecode(raw) : raw;
      if (m is! Map || m['g'] != 'mt') return null;
      final phase = MtPhase.values.asNameMap()[m['ph']];
      final pl = m['pl'];
      if (phase == null || pl is! List || pl.length > 64) return null;
      final me = _int(m['me'], -1);
      final players = <MtPlayer>[
        for (final (i, p) in pl.indexed)
          if (p is Map)
            MtPlayer(
              id: _str(p['id'], 64) ?? '',
              name: _name(_str(p['name'], 40), i),
              points: _int(p['pts'], 0),
              left: p['left'] == true,
              me: i == me,
            ),
      ];
      final n = players.length;
      if (n != pl.length || me >= n) return null;
      List<int> idx(Object? v) => [
            for (final x in v is List ? v : const [])
              if (_int(x, -1) case final i when i >= 0 && i < n) i,
          ];
      List<(int, List)> pairs(Object? v) => [
            for (final x in v is List ? v : const [])
              if (x is List && x.length == 2 && idx([x[0]]).isNotEmpty) (_int(x[0], 0), x[1] is List ? x[1] as List : [x[1]]),
          ];
      final turns = <MtTurn>[
        for (final t in m['turns'] is List ? m['turns'] as List : const [])
          if (t is Map)
            MtTurn(from: _int(t['f'], -1), to: _int(t['t'], -1), q: _str(t['q'], maxText), a: _str(t['a'], maxText), state: _int(t['s'], 0)),
      ];
      if (turns.any((t) => t.from < 0 || t.to < 0 || t.from >= n || t.to >= n)) return null;
      final turn = _int(m['turn'], -1);
      final role = m['role'] == 'i' || m['role'] == 'c' ? m['role'] as String : null;
      // حزام أمان: لو وصل السر بكير بالغلط، ما منعرضه
      final open = phase == MtPhase.guess || phase == MtPhase.reveal || phase == MtPhase.done;
      final done = phase == MtPhase.done;
      return MtGame(
        phase: phase,
        players: players,
        host: _str(m['host'], 64) ?? '',
        me: me < 0 ? -1 : me,
        cats: [for (final c in m['cats'] is List ? m['cats'] as List : const []) if (c is String) c],
        cat: _str(m['cat'], 40),
        laps: _int(m['laps'], 2).clamp(1, 9),
        hint: m['hint'] == true,
        imposters: _int(m['k'], 1).clamp(1, 9),
        max: _int(m['max'], 1).clamp(1, 9),
        role: role,
        word: done || role == 'c' ? _str(m['word'], 60) : null,
        tip: _str(m['tip'], 60),
        turns: turns,
        turn: turn >= 0 && turn < turns.length ? turn : -1,
        voted: idx(m['voted']),
        myVote: idx(m['myVote']),
        votes: open ? [for (final (a, b) in pairs(m['votes'])) (a, idx(b))] : const [],
        imps: open ? idx(m['imps']) : const [],
        accused: open ? idx(m['accused']) : const [],
        caught: open ? idx(m['caught']) : const [],
        options: open ? [for (final o in m['op'] is List ? m['op'] as List : const []) _str(o, 60) ?? '؟'] : const [],
        guessed: idx(m['guessed']),
        myGuess: _int(m['myGuess'], -1),
        guesses: done ? {for (final (a, b) in pairs(m['guess'])) a: _int(b.firstOrNull, -1)} : const {},
        gains: done ? [for (final x in m['gain'] is List ? m['gain'] as List : const []) _int(x, 0)] : const [],
        civiliansWon: !done ? null : switch (m['win']) { 'c' => true, 'i' => false, _ => null },
        last: _int(m['last'], 0),
        idle: _int(m['idle'], 180000).clamp(10000, 86400000),
        why: _str(m['why'], 16),
      );
    } catch (_) {
      return null;
    }
  }

  static int _int(Object? v, int or) => v is num && v.isFinite ? v.toInt() : or;

  /// بلا أحرف بتقلب اتجاه السطر، وبطول محدود.
  static String? _str(Object? v, int max) {
    if (v is! String) return null;
    final s = v.replaceAll(RegExp('[\u202A-\u202E\u2066-\u2069\u0000-\u0009\u000B-\u001F]'), ' ').trim();
    if (s.isEmpty) return null;
    return s.length <= max ? s : String.fromCharCodes(s.runes.take(max));
  }

  static String _name(String? s, int i) {
    if (s == null) return 'لاعب ${i + 1}';
    final n = s.replaceAll('\n', ' ');
    // رقم هاتف: بيضل من اليسار لليمين جوّا الجملة
    return RegExp(r'^\+?[\d\s]+$').hasMatch(n) ? '\u2066$n\u2069' : n;
  }

  // ───── أنا ─────

  bool get isHost => me >= 0 && host.isNotEmpty && players[me].id == host;

  /// لاعب فعلي (مش متفرّج ولا طالع).
  bool get inGame => me >= 0 && !players[me].left;
  bool get running => !const {MtPhase.lobby, MtPhase.done, MtPhase.closed}.contains(phase);

  MtTurn? get current => phase == MtPhase.ask && turn >= 0 ? turns[turn] : null;
  bool get iAsk => inGame && current?.from == me;
  bool get iAnswer => inGame && current?.to == me;
  bool get asked => current?.q != null;

  bool get iVoted => voted.contains(me);
  bool get canVote => phase == MtPhase.vote && inGame && !iVoted;
  bool get canGuess => phase == MtPhase.guess && inGame && caught.contains(me) && myGuess < 0 && !guessed.contains(me);

  /// دوري؟ (للشريط فوق الكتابة والبطاقة)
  MtMove? get move {
    if (iAsk && !asked) return MtMove.ask;
    if (iAnswer && asked) return MtMove.answer;
    if (canVote) return MtMove.vote;
    if (canGuess) return MtMove.guess;
    return null;
  }

  // ───── الكل ─────

  String get hostName {
    for (final p in players) {
      if (p.id == host) return p.name;
    }
    return 'صاحب الجولة';
  }

  String get asker => current == null ? '' : players[current!.from].name;
  String get target => current == null ? '' : players[current!.to].name;

  int get activeCount => players.where((p) => !p.left).length;

  /// كم لاعب ناقص لنبلّش.
  int get missing => players.length >= minPlayers ? 0 : minPlayers - players.length;
  bool get full => players.length >= maxPlayers;

  /// اللفة الحالية (من ١).
  int get lap {
    if (turn < 0 || turns.isEmpty) return laps;
    final per = (turns.length / laps).ceil();
    return (turn ~/ per + 1).clamp(1, laps);
  }

  /// كم اسم لازم أختار (عدد المتخفّين، أو كل الباقين إذا صاروا أقل).
  int get voteSize => activeCount - 1 < imposters ? activeCount - 1 : imposters;

  int get votedCount => voted.where((i) => !players[i].left).length;

  /// نص اللاعبين صوّتوا: صاحب الجولة بيقدر يسكّر.
  bool get canCloseVote => phase == MtPhase.vote && isHost && votedCount * 2 >= activeCount;

  /// المتخفّون يلي نجوا من التصويت.
  List<int> get escaped => [for (final i in imps) if (!caught.contains(i)) i];

  int gain(int i) => i < gains.length ? gains[i] : 0;
  int total(int i) => players[i].points + gain(i);

  /// الترتيب بعد الجولة (الأعلى أول).
  List<int> get ranking {
    final l = [for (var i = 0; i < players.length; i++) i];
    l.sort((a, b) => total(a) != total(b) ? total(b) - total(a) : (gain(a) != gain(b) ? gain(b) - gain(a) : a - b));
    return l;
  }

  bool idleAt(DateTime now) => running && last > 0 && now.millisecondsSinceEpoch - last >= idle;

  /// بيتغيّر لما حركتي (أو حركة بتلغيها) تنحسب: لحتى ما تنبعت مرتين.
  String get stamp => [
        phase.name, inGame, turn, asked, iVoted, myGuess >= 0 || guessed.contains(me), //
        players.where((p) => p.left).length,
      ].join('|');
}

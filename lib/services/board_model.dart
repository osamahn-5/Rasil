import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// السبورة المشتركة (المرحلة ٧.٣): الحالة والمزامنة، بلا واجهة ولا شبكة.
///
/// كيف بيطلعوا الطرفين بنفس الرسمة:
/// - كل واحد صاحب خطوطه: بس هو بيزيدها وبيتراجع عنها، والقناة بتوصّل بالترتيب.
/// - كل خط إلو ختم (ساعة لامبورت + رقم الطرف)، والرسم بترتيب الختم عند الاتنين.
/// - «مسح» = ختم: كل خط ختمه أصغر بيروح عند الاتنين، حتى يلي كان لسا بالطريق.
/// - لما الخط يرجع بعد انقطاع، كل طرف بيبعت كل خطوطه من جديد (على قطع)، ويلي ناقص منها بينحذف.
///
/// النقاط أرقام صحيحة على لوح ثابت (٤٠٠٠ × ٤٨٠٠)، وبتنبعت فروقات، ورسالة وحدة كل ٥٠ جزء.
///
/// الرسائل: {k:'d', o:[…]} تغييرات، {k:'y', …} نسخة كاملة، {k:'q'} «ابعت نسخة كاملة».
class BoardStroke {
  BoardStroke._(this.mine, this.id, this.t, this.by, this.color, this.width);

  final bool mine;
  final int id;

  /// الختم: [t] ثم [by] (٠ = الداعي، ١ = التاني).
  final int t, by;

  /// ٠..٥ لون، و[BoardModel.eraser] ممحاة.
  final int color;
  final int width;

  /// x,y,x,y…
  final List<int> pts = [];
  bool done = false;

  int _sent = 0;
  bool _endSent = false;

  int get length => pts.length ~/ 2;
  bool get _dirty => _sent < length || (done && !_endSent);

  int compareTo(BoardStroke o) => t != o.t ? t.compareTo(o.t) : by.compareTo(o.by);
}

class BoardModel extends ChangeNotifier {
  /// [emit] بترجع false إذا ما انبعتت (الخط مقطوع أو المخزن مليان).
  BoardModel({required this.first, required bool Function(Map<String, dynamic>) emit}) : _emit = emit;

  static const w = 4000, h = 4800;
  static const colors = 6, eraser = 6, widths = 3;
  static const maxStrokes = 400, maxPoints = 40000, maxStrokePoints = 1500;
  static const batch = Duration(milliseconds: 50);
  static const _chunk = 2000; // نقاط بكل رسالة (≈ ٢٤ كيلوبايت بأسوأ حال)
  static const _minMove = 12;
  static const _maxJump = 100000; // أكبر قفزة بالساعة منقبلها من الطرف التاني

  /// أنا الداعي؟ (للترتيب بس، ولازم يكون عكسها عند الطرف التاني)
  final bool first;
  final bool Function(Map<String, dynamic>) _emit;

  int get _me => first ? 0 : 1;
  int get _him => first ? 1 : 0;

  final List<BoardStroke> _all = [];
  final Map<int, BoardStroke> _mine = {}, _his = {};
  int _myPts = 0, _hisPts = 0;
  int _clock = 0, _nextId = 1, _hisMax = 0;
  int _clearT = 0, _clearBy = 0;

  /// بيزيد كل ما انشال خط (تراجع أو مسح): الصورة المخبّاية لازم تنرسم من جديد.
  int removals = 0;

  /// بيزيد لما الطرف التاني يمسح السبورة.
  final ValueNotifier<int> clearedByPeer = ValueNotifier(0);

  List<BoardStroke> get strokes => _all;
  bool get isEmpty => _all.isEmpty;
  bool get canUndo => _mine.isNotEmpty;

  BoardStroke? _pen;
  DateTime _penAt = DateTime(0);

  /// قلم الطرف التاني هلأ (آخر نقطة بخطّه يلي لسا ما خلص).
  (int, int)? get peerPen {
    final p = _pen;
    if (p == null || p.done || p.pts.isEmpty || DateTime.now().difference(_penAt).inSeconds >= 3) return null;
    return (p.pts[p.pts.length - 2], p.pts.last);
  }

  // ───────────── رسمي ─────────────

  BoardStroke? _cur;
  ({int color, int width})? _style;

  /// false = السبورة امتلأت.
  bool begin(int color, int width, int x, int y) {
    end();
    if (_mine.length >= maxStrokes || _myPts >= maxPoints) return false;
    _style = (color: color, width: width);
    final s = BoardStroke._(true, _nextId++, ++_clock, _me, color, width);
    s.pts.addAll([x.clamp(0, w), y.clamp(0, h)]);
    _myPts++;
    _mine[s.id] = s;
    _all.add(s); // ختمي الجديد أكبر من كل يلي شفته
    _cur = s;
    _changed();
    return true;
  }

  /// false = امتلأت (والخط خلص).
  bool extend(int x, int y) {
    final st = _style;
    if (st == null) return true;
    x = x.clamp(0, w);
    y = y.clamp(0, h);
    final s = _cur;
    // انمسحت السبورة وإصبعي لسا نازل: منكمّل بخط جديد
    if (s == null) return begin(st.color, st.width, x, y);
    final n = s.pts.length;
    final lx = s.pts[n - 2], ly = s.pts[n - 1];
    if ((x - lx) * (x - lx) + (y - ly) * (y - ly) < _minMove * _minMove) return true;
    if (_myPts >= maxPoints) {
      end();
      return false;
    }
    if (s.length >= maxStrokePoints) {
      if (!begin(st.color, st.width, lx, ly)) return false;
      return extend(x, y);
    }
    s.pts.addAll([x, y]);
    _myPts++;
    _changed();
    return true;
  }

  void end() {
    _style = null;
    final s = _cur;
    if (s == null) return;
    _cur = null;
    s.done = true;
    _changed();
  }

  final List<int> _undos = [];

  void undo() {
    if (_mine.isEmpty) return;
    final s = _mine[_mine.keys.last]!;
    if (identical(s, _cur)) {
      _cur = null;
      _style = null;
    }
    if (s._sent > 0) _undos.add(s.id);
    _remove(s);
    _changed();
  }

  bool _clearDirty = false;

  void clear() {
    if (_all.isEmpty) return;
    _applyClear(++_clock, _me);
    _undos.clear();
    _clearDirty = true;
    _changed();
  }

  // ───────────── الإرسال ─────────────

  bool _online = false, _was = false;
  Timer? _timer;
  final List<Map<String, dynamic>> _sync = [];
  bool _ask = false;

  /// الخط انفتح (أو رجع) أو انقطع.
  set online(bool on) {
    if (on == _online) return;
    _online = on;
    _timer?.cancel();
    _timer = null;
    _sync.clear();
    if (!on) return;
    if (_was || _all.isNotEmpty || _clearT > 0) _snapshot();
    _was = true;
    _schedule();
  }

  /// الجلسة خلصت: ما عاد في خط ناقص رح يكمل.
  void finish() {
    online = false;
    end();
    for (final s in _his.values) {
      s.done = true;
    }
    notifyListeners();
  }

  void _changed() {
    notifyListeners();
    _schedule();
  }

  bool get _pending =>
      _sync.isNotEmpty || _ask || _clearDirty || _undos.isNotEmpty || _mine.values.any((s) => s._dirty);

  void _schedule([Duration d = batch]) {
    if (!_online || _timer != null || !_pending) return;
    _timer = Timer(d, () {
      _timer = null;
      _schedule(_flush() ? batch : batch * 5);
    });
  }

  bool _flush() {
    if (!_online) return true;
    if (_sync.isNotEmpty) {
      if (!_emit(_sync.first)) return false;
      if (_sync.isNotEmpty) _sync.removeAt(0);
      return true;
    }
    if (_ask) {
      if (!_emit({'k': 'q'})) return false;
      _ask = false;
      return true;
    }
    final ops = <Map<String, dynamic>>[
      if (_clearDirty) {'x': _clearT},
      for (final u in _undos) {'u': u},
    ];
    final undone = _undos.length;
    var room = _chunk - ops.length * 2;
    final upTo = <(BoardStroke, int, bool)>[];
    for (final s in _mine.values) {
      if (!s._dirty) continue;
      if (room <= 0) break;
      final to = min(s.length, s._sent + room);
      final end = s.done && to == s.length;
      ops.add(_op(s, s._sent, to, end));
      upTo.add((s, to, end));
      room -= to - s._sent + 4;
    }
    if (ops.isEmpty) return true;
    if (!_emit({'k': 'd', 'o': ops})) return false;
    _clearDirty = false;
    _undos.removeRange(0, undone);
    for (final (s, to, end) in upTo) {
      s._sent = to;
      s._endSent = end;
    }
    return true;
  }

  static Map<String, dynamic> _op(BoardStroke s, int from, int to, bool end) {
    var x = from == 0 ? 0 : s.pts[from * 2 - 2], y = from == 0 ? 0 : s.pts[from * 2 - 1];
    final p = <int>[];
    for (var i = from; i < to; i++) {
      p.add(s.pts[i * 2] - x);
      p.add(s.pts[i * 2 + 1] - y);
      x = s.pts[i * 2];
      y = s.pts[i * 2 + 1];
    }
    return {
      'i': s.id,
      if (from == 0) ...{'t': s.t, 'c': s.color, 'w': s.width},
      'o': from,
      'p': p,
      if (end) 'f': 1,
    };
  }

  /// كل خطوطي على قطع. يلي بيتغيّر بعدها بينبعت وراها عادي.
  void _snapshot() {
    _sync.clear();
    _undos.clear();
    _clearDirty = false;
    final parts = <List<Map<String, dynamic>>>[[]];
    var room = _chunk;
    for (final s in _mine.values) {
      if (s.length + 4 > room && parts.last.isNotEmpty) {
        parts.add([]);
        room = _chunk;
      }
      parts.last.add(_op(s, 0, s.length, s.done));
      s._sent = s.length;
      s._endSent = s.done;
      room -= s.length + 4;
    }
    for (var i = 0; i < parts.length; i++) {
      _sync.add({
        'k': 'y',
        if (i == 0) 'a': 1,
        if (i == parts.length - 1) 'z': 1,
        'x': [_clearT, _clearBy],
        'q': _nextId,
        's': parts[i],
      });
    }
  }

  // ───────────── الاستلام (كل شي مشكوك فيه) ─────────────

  Set<int>? _syncIds;
  DateTime? _lastAsked, _lastAnswered;

  void receive(Map<String, dynamic> m) {
    try {
      switch (m['k']) {
        case 'd':
          final o = m['o'];
          if (o is! List || o.length > maxStrokes * 2 + 1) return;
          for (final e in o) {
            if (e is Map<String, dynamic>) _onOp(e);
          }
        case 'y':
          _onSync(m);
        case 'q':
          final now = DateTime.now(), l = _lastAnswered;
          if (!_online || (l != null && now.difference(l).inSeconds < 2)) return;
          _lastAnswered = now;
          _snapshot();
          _schedule();
        default:
          return;
      }
    } catch (_) {
      // رسالة مخربطة: منتجاهل باقيها
    }
    notifyListeners();
  }

  static bool _int(Object? v, int lo, int hi) => v is int && v >= lo && v <= hi;

  void _onOp(Map<String, dynamic> e) {
    if (e.containsKey('x')) {
      if (_int(e['x'], 1, _clock + _maxJump) && _applyClear(e['x'] as int, _him)) clearedByPeer.value++;
    } else if (e.containsKey('u')) {
      final s = _his[e['u']];
      if (s != null) _remove(s);
    } else {
      _onStroke(e, false);
    }
  }

  void _onSync(Map<String, dynamic> m) {
    if (m['a'] == 1) _syncIds = {};
    final ids = _syncIds;
    if (ids == null) return;
    final x = m['x'];
    if (x is List && x.length == 2 && _int(x[0], 1, _clock + _maxJump) && _int(x[1], 0, 1)) {
      if (_applyClear(x[0] as int, x[1] as int) && x[1] == _him) clearedByPeer.value++;
    }
    final s = m['s'];
    if (s is List && s.length <= maxStrokes) {
      for (final e in s) {
        if (e is! Map<String, dynamic>) continue;
        if (e['i'] is int && ids.length <= maxStrokes) ids.add(e['i'] as int);
        _onStroke(e, true);
      }
    }
    if (m['z'] == 1) {
      _syncIds = null;
      final next = m['q'];
      if (next is! int) return;
      for (final s in _his.values.where((s) => s.id < next && !ids.contains(s.id)).toList()) {
        _remove(s);
      }
    }
  }

  void _onStroke(Map<String, dynamic> e, bool sync) {
    final id = e['i'], from = e['o'], p = e['p'];
    if (!_int(id, 1, 1 << 40) || !_int(from, 0, maxStrokePoints) || p is! List) return;
    if (p.length.isOdd || p.length > maxStrokePoints * 2) return;
    var s = _his[id];
    if (s == null) {
      if ((id as int) <= _hisMax && !sync) return; // كان موجود وانمسح
      if (from != 0) return _gap();
      final t = e['t'], c = e['c'], sw = e['w'];
      if (!_int(t, 1, _clock + _maxJump) || !_int(c, 0, eraser) || !_int(sw, 0, widths - 1) || p.isEmpty) return;
      _hisMax = max(_hisMax, id);
      _clock = max(_clock, t as int);
      if (_his.length >= maxStrokes || _hisPts >= maxPoints) return;
      s = BoardStroke._(false, id, t, _him, c as int, sw as int);
      if (_cleared(s)) return;
      if (!_points(s, 0, p)) return;
      _his[id] = s;
      var at = _all.length;
      while (at > 0 && _all[at - 1].compareTo(s) > 0) {
        at--;
      }
      _all.insert(at, s);
    } else {
      if (s.done) return;
      if ((from as int) > s.length) return _gap();
      _points(s, from, p);
    }
    if (e['f'] == 1) {
      s.done = true;
    } else {
      _pen = s;
      _penAt = DateTime.now();
    }
  }

  /// بيزيد النقاط الجديدة (ويلي عنا منها أصلاً بينتخطّى). false إذا ولا نقطة صالحة.
  bool _points(BoardStroke s, int from, List<dynamic> p) {
    var x = from == 0 ? 0 : s.pts[from * 2 - 2], y = from == 0 ? 0 : s.pts[from * 2 - 1];
    var i = from;
    for (var k = 0; k + 1 < p.length; k += 2, i++) {
      if (!_int(p[k], -h, h) || !_int(p[k + 1], -h, h)) break;
      x += p[k] as int;
      y += p[k + 1] as int;
      if (x < 0 || x > w || y < 0 || y > h) break;
      if (i < s.length) continue;
      if (s.length >= maxStrokePoints || _hisPts >= maxPoints) break;
      s.pts.add(x);
      s.pts.add(y);
      _hisPts++;
    }
    return s.pts.isNotEmpty;
  }

  /// ناقصنا شي: منطلب نسخة كاملة (مرة كل ٣ ثواني بالكتير).
  void _gap() {
    final now = DateTime.now(), l = _lastAsked;
    if (l != null && now.difference(l).inSeconds < 3) return;
    _lastAsked = now;
    _ask = true;
    _schedule();
  }

  bool _cleared(BoardStroke s) => s.t < _clearT || (s.t == _clearT && s.by <= _clearBy);

  bool _applyClear(int t, int by) {
    if (t < _clearT || (t == _clearT && by <= _clearBy)) return false;
    _clearT = t;
    _clearBy = by;
    _clock = max(_clock, t);
    for (final s in _all.where(_cleared).toList()) {
      _remove(s);
    }
    return true;
  }

  void _remove(BoardStroke s) {
    _all.remove(s);
    if (s.mine) {
      _mine.remove(s.id);
      _myPts -= s.length;
      if (identical(_cur, s)) _cur = null;
    } else {
      _his.remove(s.id);
      _hisPts -= s.length;
      if (identical(_pen, s)) _pen = null;
    }
    removals++;
  }

  /// كل شي ظاهر، بالترتيب (للمقارنة بين الطرفين بالفحص).
  @visibleForTesting
  String get debugState => [
        for (final s in _all) '${s.t}.${s.by}#${s.id} ${s.color}/${s.width}/${s.done} ${s.pts.join(',')}',
      ].join('\n');

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _online = false;
    clearedByPeer.dispose();
    super.dispose();
  }
}

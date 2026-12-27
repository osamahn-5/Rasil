import 'dart:convert';

/// حالة لعبة إكس أو (المرحلة ٧.٢). القرار النهائي بأي حركة بـ GameRules.kt، وهون للعرض.
class XoGame {
  const XoGame({required this.iAmFirst, required this.moves, this.wins = 0, this.losses = 0});

  /// null إذا النص مش لعبة مفهومة.
  static XoGame? parse(Object? raw) {
    if (raw is! String) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['g'] != 'xo') return null;
      return XoGame(
        iAmFirst: m['f'] == true,
        moves: [for (final x in (m['m'] as List? ?? const [])) (x as num).toInt()],
        wins: (m['a'] as num?)?.toInt() ?? 0,
        losses: (m['b'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// الأول هو «إكس» دايماً.
  final bool iAmFirst;
  final List<int> moves;

  /// نتيجة الجولات يلي قبل هاي.
  final int wins;
  final int losses;

  static const _lines = [
    [0, 1, 2], [3, 4, 5], [6, 7, 8], //
    [0, 3, 6], [1, 4, 7], [2, 5, 8], //
    [0, 4, 8], [2, 4, 6],
  ];

  /// مين بالخانة: true = إكس، false = أو، null = فاضية.
  bool? at(int cell) {
    final i = moves.indexOf(cell);
    return i < 0 ? null : i.isEven;
  }

  /// الخط الرابح (فاضي إذا ما في).
  List<int> get winLine {
    for (final l in _lines) {
      final a = at(l[0]);
      if (a != null && a == at(l[1]) && a == at(l[2])) return l;
    }
    return const [];
  }

  bool get over => winLine.isNotEmpty || moves.length >= 9;

  bool get myTurn => !over && moves.length.isEven == iAmFirst;

  /// true = ربحت، false = خسرت، null = لسا أو تعادل.
  bool? get won => winLine.isEmpty ? null : at(winLine.first) == iAmFirst;

  int get myScore => wins + (won == true ? 1 : 0);
  int get theirScore => losses + (won == false ? 1 : 0);
}

import 'package:flutter/material.dart';

import '../../services/mt_game.dart';
import '../../theme/rasil_palette.dart';

/// قطع مشتركة بين شاشات «متخفّي» (المرحلة ٧.٢ب).

/// الفئات بترتيبها: المفتاح، الاسم، الأيقونة.
const mtCats = <(String, String, IconData)>[
  ('object', 'جماد', Icons.chair_outlined),
  ('country', 'بلاد', Icons.public_rounded),
  ('plant', 'نبات', Icons.local_florist_outlined),
  ('job', 'وظيفة', Icons.work_outline_rounded),
  ('history', 'شخصيات تاريخية', Icons.account_balance_outlined),
  ('famous', 'شخصيات مشهورة', Icons.star_outline_rounded),
  ('food', 'طعام', Icons.restaurant_rounded),
  ('animal', 'حيوان', Icons.pets_rounded),
];

String mtCatLabel(String? key) {
  for (final (k, l, _) in mtCats) {
    if (k == key) return l;
  }
  return 'منوّعة';
}

const mtIcon = Icons.theater_comedy_rounded;
const mtGoldDark = Color(0xFF8A5A00);
const mtGreen = Color(0xFF1E7A4B);
const mtRed = Color(0xFFA9443D);

/// «١٢» بأرقامنا.
String arNum(int n) => '$n'.replaceAllMapped(RegExp(r'\d'), (m) => String.fromCharCode(0x660 + int.parse(m[0]!)));

/// العدد مع المعدود: واحد، اثنان، ٣ إلى ١٠، ١١ وما فوق.
String _count(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  final r = n % 100;
  return '${arNum(n)} ${r >= 3 && r <= 10 ? few : many}';
}

String mtPlayers(int n) => n == 0 ? 'لا لاعبين' : _count(n, 'لاعب واحد', 'لاعبان', 'لاعبين', 'لاعباً');
String mtPoints(int n) => n == 0 ? 'بلا نقاط' : _count(n, 'نقطة واحدة', 'نقطتان', 'نقاط', 'نقطة');
String mtImposters(int n) => _count(n, 'متخفٍّ واحد', 'متخفّيان', 'متخفّين', 'متخفّياً');
String mtLaps(int n) => _count(n, 'لفة واحدة', 'لفتان', 'لفات', 'لفة');

/// «أحمد وخالد وسمير».
String mtNames(MtGame g, Iterable<int> who) => who.map((i) => g.players[i].title).join(' و');

/// شو المطلوب مني، بجملة.
String? mtMoveLabel(MtGame g) => switch (g.move) {
      MtMove.ask => 'دورك: اسأل ${g.target}',
      MtMove.answer => 'دورك: أجب ${g.asker}',
      MtMove.vote => 'دورك: من المتخفّي؟',
      MtMove.guess => 'فرصتك الأخيرة: ما الكلمة؟',
      null => null,
    };

/// بيني وبين لاعب بالجولة حظر: رسائلنا ما بتوصل لبعض، فالجولة ما بتمشي.
const mtBlocked = 'لا يمكنك اللعب في جولة فيها عضو حظرته. ألغِ الحظر أولاً.';

/// حالة الجولة بسطر واحد (للبطاقة).
String mtStatus(MtGame g) {
  final mine = mtMoveLabel(g);
  if (mine != null) return mine;
  return switch (g.phase) {
    MtPhase.lobby when g.why == 'sync' => 'جارٍ تجهيز الاتصال باللاعبين…',
    MtPhase.lobby => g.missing > 0
        ? 'ينقصنا ${mtPlayers(g.missing)} لنبدأ'
        : (g.isHost ? 'العدد مكتمل، ابدأ متى شئت' : 'بانتظار ${g.hostName} ليبدأ'),
    MtPhase.ask when g.current == null => 'انتهت الأسئلة',
    MtPhase.ask => g.iAnswer
        ? '${g.asker} يسألك الآن'
        : g.iAsk
            ? 'بانتظار جواب ${g.target}'
            : '${g.asker} يسأل ${g.target}',
    MtPhase.vote => 'صوّت ${arNum(g.votedCount)} من ${arNum(g.activeCount)}',
    MtPhase.count => 'اكتمل التصويت، لحظة الكشف…',
    MtPhase.guess => 'الفرصة الأخيرة للمتخفّي',
    MtPhase.reveal => 'لحظة إعلان النتيجة…',
    MtPhase.done => mtWinner(g),
    MtPhase.closed => 'انتهت دون نتيجة',
  };
}

String mtWinner(MtGame g) => switch (g.civiliansWon) {
      true => 'فاز الأبرياء',
      false => g.imposters == 1 ? 'فاز المتخفّي' : 'فاز المتخفّون',
      null => 'انتهت الجولة',
    };

/// تنفيذ حركة. بيرجّع true إذا انقبلت.
typedef MtAct = Future<bool> Function(String act, {int? i, String? text, List<int>? nums, String? p, int? k});

const _colors = [
  Color(0xFF2C5BBB), Color(0xFFA9443D), Color(0xFF2E7D5B), Color(0xFF6F48C4), //
  Color(0xFF9A5C10), Color(0xFF0B7583), Color(0xFFA83A78), Color(0xFF4F5D75),
];

/// دائرة بأول حرف، ولون ثابت لكل لاعب بالجولة.
class MtAvatar extends StatelessWidget {
  const MtAvatar(this.game, this.index, {super.key, this.size = 40});

  final MtGame game;
  final int index;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = game.players[index];
    final letter = p.name.replaceAll(RegExp('[\u2066\u2069+\\s]'), '');
    return ExcludeSemantics(
      child: Opacity(
        opacity: p.left ? 0.45 : 1,
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.05),
          decoration: const BoxDecoration(shape: BoxShape.circle, color: RasilPalette.gold),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _colors[index % _colors.length],
              border: Border.all(color: Colors.white, width: size * 0.05),
            ),
            child: Center(
              child: Text(
                letter.isEmpty ? '؟' : letter.characters.first,
                textScaler: TextScaler.noScaling,
                style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w800, height: 1.15),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// هيكل كل مرحلة: محتوى بيتحرّك إذا طوّل، والزر الأساسي ثابت تحت (بيبيّن دايماً).
class MtView extends StatelessWidget {
  const MtView({super.key, required this.children, this.bottom = const []});

  final List<Widget> children;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 14), children: children)),
          if (bottom.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, w) in bottom.indexed) ...[if (i > 0) const SizedBox(height: 8), w],
                ],
              ),
            ),
        ],
      );
}

/// بطاقة بيضا.
class MtPanel extends StatelessWidget {
  const MtPanel({super.key, required this.child, this.gold = false, this.padding = const EdgeInsets.all(14)});

  final Widget child;
  final bool gold;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: gold ? const Color(0xFFFFF3D9) : Colors.white.withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: gold ? RasilPalette.gold : RasilPalette.cardBorder),
          boxShadow: RasilPalette.softShadow,
        ),
        child: child,
      );
}

/// سطر صغير بأيقونة (الفئة، اللفات…).
class MtTag extends StatelessWidget {
  const MtTag(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: RasilPalette.received, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: mtGoldDark),
            const SizedBox(width: 5),
            Flexible(
              child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: RasilPalette.navy)),
            ),
          ],
        ),
      );
}

/// عنوان وتحته سطر شرح، بالنص.
class MtTitle extends StatelessWidget {
  const MtTitle(this.title, {super.key, this.sub});

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      children: [
        Semantics(header: true, child: Text(title, textAlign: TextAlign.center, style: t.titleLarge)),
        if (sub != null) ...[
          const SizedBox(height: 4),
          Text(sub!, textAlign: TextAlign.center, style: t.bodyMedium),
        ],
      ],
    );
  }
}

/// انتظار هادي.
class MtWaiting extends StatelessWidget {
  const MtWaiting({super.key, required this.title, this.sub});

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            const SizedBox.square(
              dimension: 34,
              child: CircularProgressIndicator(strokeWidth: 3, color: RasilPalette.gold),
            ),
            const SizedBox(height: 18),
            MtTitle(title, sub: sub),
          ],
        ),
      );
}

/// سؤال تأكيد. true = نعم.
Future<bool> mtConfirm(BuildContext context, String title, String text, String yes, {bool danger = true}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(yes, style: danger ? const TextStyle(color: mtRed) : null),
          ),
        ],
      ),
    ) ??
    false;

/// طريقة اللعب (بالإعداد وبقائمة الجولة).
class MtHowTo extends StatelessWidget {
  const MtHowTo({super.key});

  static const steps = [
    'يعرف الجميع كلمة سرية، إلا المتخفّي.',
    'يختار التطبيق من يسأل من. اسألوا كتابةً أو بالصوت، ولا تذكروا الكلمة.',
    'بعد الأسئلة يصوّت كل لاعب على من يظنه المتخفّي.',
    'إذا انكشف المتخفّي، فله فرصة أخيرة: أن يعرف الكلمة من ١٠ خيارات.',
    'النقاط: ٣ لمتخفٍّ نجا، و٢ لمن انكشف وعرف الكلمة، ونقطة للبريء عن كل متخفٍّ صوّت عليه، وأخرى إذا فاز الأبرياء.',
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, s) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 22, child: Text(arNum(i + 1), style: t.titleSmall?.copyWith(color: mtGoldDark))),
                Expanded(child: Text(s, style: t.bodyMedium?.copyWith(color: RasilPalette.navy))),
              ],
            ),
          ),
      ],
    );
  }
}

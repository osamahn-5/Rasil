import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/messenger.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import 'mt_common.dart';

const mtBigGroup = 'هذه اللعبة للمجموعات التي لا تزيد على ٥٠ عضواً.';

/// بيفتح لعبة: رقمها، أو نص الخطأ للمستخدم.
Future<({String? id, String error})> openMt(String peer,
    {required List<String> cats, required int laps, required bool hint}) async {
  try {
    final id = await Messenger.instance.mtNew(peer, cats: cats, laps: laps, hint: hint);
    if (id != null) return (id: id, error: '');
  } on PlatformException catch (e) {
    // السبب بيوصل بالتفاصيل
    final error = switch ('${e.details ?? e.code}') {
      'big_group' => mtBigGroup,
      'too_many' => 'لديك جولات مفتوحة في هذه المجموعة. أنهِ إحداها أولاً.',
      'not_member' => 'لم تعد عضواً في هذه المجموعة.',
      'too_many' => 'لديك جولات مفتوحة لم تبدأ بعد. ابدأ إحداها أو أنهها أولاً.',
      'not_member' => 'لم تعد عضواً في هذه المجموعة.',
      _ => null,
    };
    if (error != null) return (id: null, error: error);
  } catch (_) {}
  return (id: null, error: 'تعذّر فتح اللعبة. حاول مجدداً.');
}

/// إعداد لعبة جديدة. بيرجّع رقمها.
Future<String?> showMtSetup(BuildContext context, String peer) => showModalBottomSheet<String>(
      context: context,
      backgroundColor: RasilPalette.creamTop,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => MtSetupSheet(peer: peer),
    );

class MtSetupSheet extends StatefulWidget {
  const MtSetupSheet({super.key, required this.peer});

  final String peer;

  @override
  State<MtSetupSheet> createState() => _MtSetupSheetState();
}

class _MtSetupSheetState extends State<MtSetupSheet> {
  final Set<String> _cats = {for (final (k, _, _) in mtCats) k};
  int _laps = 2;
  bool _hint = true;
  bool _how = false;
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    if (_busy || _cats.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final (:id, :error) = await openMt(widget.peer,
        cats: [for (final (k, _, _) in mtCats) if (_cats.contains(k)) k], laps: _laps, hint: _hint);
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop(id);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  void _toggle(String k) => setState(() => _cats.contains(k) ? _cats.remove(k) : _cats.add(k));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                children: [
                  Row(
                    children: [
                      const Icon(mtIcon, color: mtGoldDark, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('لعبة متخفّي', style: t.titleLarge),
                            Text('من ٣ إلى ١٦ لاعباً. من المتخفّي بينكم؟', style: t.bodyMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _how = !_how),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Row(
                        children: [
                          Text('كيف نلعب؟', style: t.titleSmall?.copyWith(color: RasilPalette.blueDeep)),
                          Icon(_how ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: RasilPalette.blueDeep),
                        ],
                      ),
                    ),
                  ),
                  if (_how) const MtHowTo(),
                  Text('فئات الكلمات', style: t.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [for (final (k, l, icon) in mtCats) _chip(k, l, icon, t)],
                  ),
                  if (_cats.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('اختر فئة واحدة على الأقل.', style: t.bodySmall?.copyWith(color: mtRed)),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('عدد اللفات', style: t.titleSmall),
                            Text('يسأل كل لاعب مرة في اللفة.', style: t.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      for (var n = 1; n <= 3; n++)
                        Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: _lap(n, t)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  MergeSemantics(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('تلميح للمتخفّي', style: t.titleSmall),
                              Text('يعرف شيئاً قريباً من الكلمة.', style: t.bodySmall),
                            ],
                          ),
                        ),
                        RasilSwitch(value: _hint, onChanged: (v) => setState(() => _hint = v)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_error!, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: mtRed)),
                    ),
                  RasilButton(
                    key: const Key('mt-open'),
                    label: _busy ? 'جارٍ الفتح…' : 'افتح اللعبة',
                    onPressed: _busy || _cats.isEmpty ? null : _open,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String k, String label, IconData icon, TextTheme t) {
    final on = _cats.contains(k);
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        key: Key('mt-cat-$k'),
        color: on ? RasilPalette.navy : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: on ? RasilPalette.navy : RasilPalette.gold)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _toggle(k),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: on ? RasilPalette.goldLight : RasilPalette.navy),
                const SizedBox(width: 7),
                Text(label, style: t.labelMedium?.copyWith(color: on ? Colors.white : RasilPalette.navy)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lap(int n, TextTheme t) {
    final on = n == _laps;
    return Semantics(
      button: true,
      selected: on,
      label: mtLaps(n),
      excludeSemantics: true,
      onTap: () => setState(() => _laps = n),
      child: Material(
        key: Key('mt-lap-$n'),
        color: on ? RasilPalette.navy : Colors.white,
        shape: CircleBorder(side: BorderSide(color: on ? RasilPalette.navy : RasilPalette.gold)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _laps = n),
          child: SizedBox.square(
            dimension: 46,
            child: Center(
              child: Text(arNum(n), style: t.titleMedium?.copyWith(color: on ? Colors.white : RasilPalette.navy)),
            ),
          ),
        ),
      ),
    );
  }
}

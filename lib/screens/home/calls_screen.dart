import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import '../more/walkie_screen.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({super.key});

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  bool _missedOnly = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final calls = _missedOnly
        ? kCalls.where((c) => c.kind == CallKind.missed).toList()
        : kCalls;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
      children: [
        Row(
          children: [
            Expanded(child: Text('المكالمات', style: text.headlineMedium)),
            RoundIconButton(
              icon: Icons.mic_rounded,
              tooltip: 'اللاسلكي',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const WalkieScreen()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final (i, label) in ['الكل', 'الفائتة'].indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: GestureDetector(
                  onTap: () => setState(() => _missedOnly = i == 1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient:
                          (i == 1) == _missedOnly ? RasilPalette.blueGradient : null,
                      color: (i == 1) == _missedOnly ? null : RasilPalette.cardFill,
                      border: Border.all(color: RasilPalette.cardBorder),
                    ),
                    child: Text(
                      label,
                      style: text.labelMedium?.copyWith(
                        color: (i == 1) == _missedOnly
                            ? Colors.white
                            : RasilPalette.navy,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        for (final c in calls)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              onTap: () => showRasilSnack(context, 'المكالمات الصوتية قريباً'),
              child: Row(
                children: [
                  Avatar(asset: c.avatar, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name, style: text.titleMedium),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              switch (c.kind) {
                                CallKind.incoming => Icons.call_received_rounded,
                                CallKind.outgoing => Icons.call_made_rounded,
                                CallKind.missed => Icons.call_missed_rounded,
                              },
                              size: 18,
                              color: c.kind == CallKind.missed
                                  ? RasilPalette.danger
                                  : RasilPalette.ok,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                c.duration.isEmpty
                                    ? c.when
                                    : '${c.when} · ${c.duration}',
                                style: text.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.call_rounded, color: RasilPalette.blueDeep),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

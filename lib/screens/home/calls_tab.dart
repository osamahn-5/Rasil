import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'home_shell.dart';

class CallsTab extends StatefulWidget {
  const CallsTab({super.key});

  @override
  State<CallsTab> createState() => _CallsTabState();
}

class _CallsTabState extends State<CallsTab> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final calls =
        _filter == 1 ? kCalls.where((c) => c.kind == CallKind.missed).toList() : kCalls;
    return ListView(
      padding: const EdgeInsets.only(bottom: kNavSpace),
      children: [
        const PageHeader(title: 'المكالمات', back: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RasilSegmented(
                options: const ['الكل', 'الفائتة'],
                index: _filter,
                expand: false,
                onChanged: (i) => setState(() => _filter = i),
              ),
              const SizedBox(height: 14),
              GlassCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < calls.length; i++) ...[
                      if (i > 0) const Divider(indent: 16, endIndent: 16),
                      _CallRow(call: calls[i]),
                    ],
                  ],
                ),
              ),
              if (calls.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(child: Text('لا توجد مكالمات', style: t.bodyLarge)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow({required this.call});

  final CallRecord call;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final missed = call.kind == CallKind.missed;
    final (dirIcon, dirText) = switch (call.kind) {
      CallKind.incoming => (Icons.call_received_rounded, 'واردة'),
      CallKind.outgoing => (Icons.call_made_rounded, 'صادرة'),
      CallKind.missed => (Icons.call_missed_rounded, 'فائتة'),
    };
    final sub = call.duration.isEmpty
        ? '$dirText، ${call.when}'
        : '$dirText، ${call.when} · ${call.duration}';
    return InkWell(
      onTap: () => showRasilSnack(context, 'المكالمات الصوتية قريباً'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Avatar(asset: call.avatar, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    call.name,
                    style: t.titleMedium?.copyWith(
                      color: missed ? const Color(0xFFA9443D) : RasilPalette.navy,
                    ),
                  ),
                  Row(
                    children: [
                      Icon(dirIcon,
                          size: 15,
                          color: missed ? const Color(0xFFA9443D) : RasilPalette.textSecondary),
                      const SizedBox(width: 4),
                      Flexible(child: Text(sub, style: t.bodySmall)),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.call_outlined, color: RasilPalette.blueDeep, size: 22),
          ],
        ),
      ),
    );
  }
}

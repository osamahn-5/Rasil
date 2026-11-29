import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  late final List<MessageRequest> _items = [...kRequests];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: RasilBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const BackCircle(),
                  const SizedBox(width: 14),
                  Text('طلبات المراسلة', style: text.headlineMedium),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'أشخاص ليسوا في جهات اتصالك أرسلوا لك رسالة.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 16),
              if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: Center(child: Text('لا توجد طلبات', style: text.titleMedium)),
                ),
              for (final r in _items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Avatar(asset: r.avatar, size: 54),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.name, style: text.titleMedium),
                                  Text(
                                    r.phone,
                                    textDirection: TextDirection.ltr,
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(r.text, style: text.bodyLarge),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: RasilButton(
                                label: 'قبول',
                                height: 48,
                                onPressed: () {
                                  setState(() => _items.remove(r));
                                  showRasilSnack(context, 'تم قبول الطلب');
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: RasilButton(
                                label: 'رفض',
                                kind: RasilButtonKind.ghost,
                                height: 48,
                                onPressed: () => setState(() => _items.remove(r)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              tooltip: 'حظر',
                              icon: const Icon(Icons.block_rounded, color: RasilPalette.danger),
                              onPressed: () {
                                setState(() => _items.remove(r));
                                showRasilSnack(context, 'تم الحظر');
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

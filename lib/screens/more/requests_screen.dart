import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  late final List<MessageRequest> _items = [...kRequests];

  void _act(MessageRequest r, String msg) {
    setState(() => _items.remove(r));
    showRasilSnack(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: 'طلبات المراسلة'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
            child: Text(
              'أشخاص ليسوا في جهات اتصالك يريدون مراسلتك. لن يعرفوا أنك قرأت رسائلهم قبل أن تقبل.',
              style: t.bodyLarge,
            ),
          ),
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(child: Text('لا توجد طلبات جديدة', style: t.bodyLarge)),
            ),
          for (final r in _items)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Avatar(asset: r.avatar, size: 50),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.name, style: t.titleMedium),
                              Text(r.phone,
                                  textDirection: TextDirection.ltr, style: t.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3EADC),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(r.text, style: t.bodyLarge),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: RasilButton(
                            label: 'قبول',
                            kind: RasilButtonKind.blue,
                            height: 44,
                            onPressed: () => _act(r, 'تم قبول الطلب'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RasilButton(
                            label: 'تجاهل',
                            kind: RasilButtonKind.slate,
                            height: 44,
                            onPressed: () => _act(r, 'تم تجاهل الطلب'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RasilButton(
                            label: 'حظر',
                            kind: RasilButtonKind.danger,
                            height: 44,
                            onPressed: () => _act(r, 'تم حظر المستخدم'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}


import 'package:flutter/material.dart';

import '../services/chat_store.dart';
import '../services/messenger.dart';
import '../theme/rasil_widgets.dart';

/// الدفعة ٤: اختيار مدة الرسائل المؤقتة بمحادثة (إيقاف / ٢٤ ساعة / ٧ أيام / ٩٠ يوماً).
/// الاختيار بينبعت للطرف التاني مشفّر، وبيطبّق على الرسائل الجديدة عند الاتنين.
Future<void> chooseDisappearing(BuildContext context, Contact c) async {
  final picked = await showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('الرسائل المؤقتة'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'عند التفعيل، تُحذف الرسائل الجديدة من الجهازين بعد المدة التي تختارها. '
            'لا يمنع ذلك الطرف الآخر من تصوير الشاشة أو حفظ نسخة.',
            style: TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        for (final s in ttlChoices)
          ListTile(
            key: Key('ttl-$s'),
            leading: Icon(
              s == c.ttl ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: Theme.of(ctx).colorScheme.primary,
            ),
            title: Text(ttlLabel(s)),
            onTap: () => Navigator.of(ctx).pop(s),
          ),
      ],
    ),
  );
  if (picked == null || picked == c.ttl || !context.mounted) return;
  final ok = await Messenger.instance.setDisappearing(c.peer, picked);
  if (!ok && context.mounted) showRasilSnack(context, 'تعذّر تغيير الإعداد.');
}

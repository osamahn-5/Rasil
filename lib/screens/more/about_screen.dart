import 'package:flutter/material.dart';

import '../../services/device.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';
import 'crypto_check_screen.dart';

/// «عن رَسيل»: الإصدار وملخّص قصير للخصوصية.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String? _version;

  @override
  void initState() {
    super.initState();
    appVersion().then((v) {
      if (v != null && mounted) setState(() => _version = '${v.name} (${v.build})');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: RasilPalette.navy, size: 22),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: t.bodyLarge)),
            ],
          ),
        );
    return RasilPage(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PageHeader(title: 'عن رَسيل'),
          // ضغطة مطوّلة على الشعار: «فحص التشفير»
          GestureDetector(
            onLongPress: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CryptoCheckScreen()),
            ),
            child: const Center(child: Wordmark(size: 52)),
          ),
          if (_version != null)
            Text('الإصدار $_version',
                textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: t.bodyMedium),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: GlassCard(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('خصوصيتك', style: t.titleMedium),
                  const SizedBox(height: 12),
                  point(Icons.lock_outline_rounded,
                      'رسائلك ومكالماتك ووسائطك مشفّرة من طرف إلى طرف، ولا يستطيع أحد غيرك وغير المستلم قراءتها، ولا حتى رَسيل.'),
                  point(Icons.alt_route_rounded,
                      'لا يرى الخادم إلا ما يلزم لتوصيل الرسالة: من أرسلها وإلى من ومتى، دون محتواها.'),
                  point(Icons.auto_delete_outlined,
                      'تُحذف الرسالة من الخادم فور تسليمها، أو بعد ٣٠ يوماً إن لم تُسلَّم.'),
                  point(Icons.cloud_off_outlined, 'تُحذف الصور والفيديو والرسائل الصوتية من الخادم بعد تنزيلها.'),
                  point(Icons.block_flipped, 'لا إعلانات ولا أدوات تحليل أو تتبّع.'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

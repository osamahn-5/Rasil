import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/chat_store.dart';
import '../../services/media_service.dart';
import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';

/// محتوى فقاعة الوسائط (الدفعة ٢): صورة، فيديو، أو رسالة صوتية.
class MediaContent extends StatelessWidget {
  const MediaContent({super.key, required this.m});

  final ChatMsg m;

  @override
  Widget build(BuildContext context) {
    final md = m.media!;
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: MediaService.instance.progress,
      builder: (context, prog, _) {
        final p = prog[m.id];
        return switch (md.kind) {
          MediaKind.voice => _Voice(m: m, md: md, progress: p),
          MediaKind.file => FileTile(m: m, md: md, progress: p),
          _ => _Visual(m: m, md: md, progress: p),
        };
      },
    );
  }
}

/// صورة أو فيديو.
class _Visual extends StatelessWidget {
  const _Visual({required this.m, required this.md, required this.progress});

  final ChatMsg m;
  final MediaInfo md;
  final double? progress;

  Future<void> _tap(BuildContext context) async {
    switch (md.state) {
      case MediaState.ready:
        if (md.kind == MediaKind.video) {
          final ok = await MediaService.instance.openVideo(m.id);
          if (!ok && context.mounted) showRasilSnack(context, 'تعذّر فتح الفيديو.');
        } else {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ImageViewer(id: m.id)));
        }
      case MediaState.remote:
        if (!m.mine) MediaService.instance.download(m.id);
      case MediaState.failed:
        if (m.mine) {
          MediaService.instance.upload(m.id);
        } else {
          showRasilSnack(context, 'لم يعد هذا الملف متوفراً.');
        }
      case MediaState.gone:
        showRasilSnack(context, 'هذا الملف غير موجود في النسخة الاحتياطية.');
      case MediaState.sending:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width * 0.62;
    final ready = md.state == MediaState.ready;
    Widget image;
    if (ready && md.kind == MediaKind.image) {
      image = _Decrypted(id: m.id, fallback: md.thumb);
    } else if (md.thumb != null) {
      image = Image.memory(md.thumb!, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.low);
    } else {
      image = Container(color: const Color(0xFF1E2A44));
    }
    return GestureDetector(
      onTap: () => _tap(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: width,
          child: AspectRatio(
            aspectRatio: md.aspect,
            child: Stack(
              fit: StackFit.expand,
              children: [
                image,
                if (!ready || md.kind == MediaKind.video)
                  Center(child: _Badge(md: md, mine: m.mine, progress: progress)),
                if (md.kind == MediaKind.video)
                  PositionedDirectional(
                    start: 8,
                    bottom: 6,
                    child: Text(
                      '${durLabel(md.duration)} · ${sizeLabel(md.size)}',
                      style: const TextStyle(color: Colors.white, fontSize: 11, shadows: [Shadow(blurRadius: 4)]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// الدائرة بنص الصورة/الفيديو: تنزيل، تقدّم، تشغيل، أو خطأ.
class _Badge extends StatelessWidget {
  const _Badge({required this.md, required this.mine, required this.progress});

  final MediaInfo md;
  final bool mine;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    Widget inner;
    if (progress != null) {
      inner = SizedBox(
        width: 30,
        height: 30,
        child: CircularProgressIndicator(
          value: progress! > 0.02 ? progress : null,
          strokeWidth: 3,
          color: Colors.white,
        ),
      );
    } else {
      inner = Icon(
        switch (md.state) {
          MediaState.ready => Icons.play_arrow_rounded,
          MediaState.remote => Icons.download_rounded,
          MediaState.failed => mine ? Icons.refresh_rounded : Icons.error_outline_rounded,
          MediaState.gone => Icons.error_outline_rounded,
          MediaState.sending => Icons.upload_rounded,
        },
        color: Colors.white,
        size: 30,
      );
    }
    return Container(
      width: 54,
      height: 54,
      decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
      alignment: Alignment.center,
      child: inner,
    );
  }
}

/// الصورة الحقيقية (مفكوكة بالذاكرة بس).
class _Decrypted extends StatefulWidget {
  const _Decrypted({required this.id, this.fallback});

  final String id;
  final Uint8List? fallback;

  @override
  State<_Decrypted> createState() => _DecryptedState();
}

class _DecryptedState extends State<_Decrypted> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    MediaService.instance.imageBytes(widget.id).then((b) {
      if (mounted && b != null) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes ?? widget.fallback;
    if (b == null) return Container(color: const Color(0xFF1E2A44));
    return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
  }
}

/// رسالة صوتية: تشغيل/إيقاف، شريط، ومدة.
class _Voice extends StatelessWidget {
  const _Voice({required this.m, required this.md, required this.progress});

  final ChatMsg m;
  final MediaInfo md;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final fg = m.mine ? Colors.white : RasilPalette.navy;
    final width = MediaQuery.sizeOf(context).width * 0.55;
    return ValueListenableBuilder<VoiceState>(
      valueListenable: MediaService.instance.voice,
      builder: (context, v, _) {
        final mineNow = v.id == m.id;
        final pos = mineNow ? v.position : Duration.zero;
        final total = mineNow && v.duration > Duration.zero ? v.duration : md.duration;
        final frac = total.inMilliseconds > 0 ? (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0) : 0.0;
        Widget button;
        if (progress != null) {
          button = SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: fg, value: progress! > 0.02 ? progress : null),
          );
        } else {
          button = Icon(
            switch (md.state) {
              MediaState.ready => mineNow && v.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              MediaState.remote => Icons.download_rounded,
              MediaState.failed => m.mine ? Icons.refresh_rounded : Icons.error_outline_rounded,
              MediaState.gone => Icons.error_outline_rounded,
              MediaState.sending => Icons.upload_rounded,
            },
            color: fg,
            size: 30,
          );
        }
        return SizedBox(
          width: width,
          child: Row(
            children: [
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  switch (md.state) {
                    case MediaState.ready:
                      MediaService.instance.toggleVoice(m.id);
                    case MediaState.remote:
                      MediaService.instance.download(m.id);
                    case MediaState.failed:
                      if (m.mine) {
                        MediaService.instance.upload(m.id);
                      } else {
                        showRasilSnack(context, 'لم يعد هذا الملف متوفراً.');
                      }
                    case MediaState.gone:
                      showRasilSnack(context, 'هذا الملف غير موجود في النسخة الاحتياطية.');
                    case MediaState.sending:
                      break;
                  }
                },
                child: Padding(padding: const EdgeInsets.all(4), child: button),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: m.mine ? const Color(0xFFF1C66E) : const Color(0xFF2F7BFF),
                        inactiveTrackColor: fg.withValues(alpha: 0.25),
                        thumbColor: m.mine ? const Color(0xFFF1C66E) : const Color(0xFF2F7BFF),
                      ),
                      child: Slider(
                        value: frac.toDouble(),
                        onChanged: mineNow
                            ? (x) => MediaService.instance.seekVoice(
                                Duration(milliseconds: (x * total.inMilliseconds).round()))
                            : null,
                      ),
                    ),
                    Text(
                      durLabel(mineNow && pos > Duration.zero ? pos : md.duration),
                      style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// الدفعة ٤: ملف أو مستند (PDF، Word، ZIP…): أيقونة بنوعه، اسمه وحجمه.
/// كبسة: تنزيل (إذا لسا ما نزل) أو فتح بتطبيق تاني.
class FileTile extends StatelessWidget {
  const FileTile({super.key, required this.m, required this.md, required this.progress});

  final ChatMsg m;
  final MediaInfo md;
  final double? progress;

  static IconData iconFor(String ext) => switch (ext) {
        'PDF' => Icons.picture_as_pdf_rounded,
        'DOC' || 'DOCX' || 'TXT' || 'RTF' || 'ODT' => Icons.description_rounded,
        'XLS' || 'XLSX' || 'CSV' || 'ODS' => Icons.table_chart_rounded,
        'PPT' || 'PPTX' || 'ODP' => Icons.slideshow_rounded,
        'ZIP' || 'RAR' || '7Z' || 'TAR' || 'GZ' => Icons.folder_zip_rounded,
        'APK' => Icons.android_rounded,
        'MP3' || 'M4A' || 'WAV' || 'OGG' || 'AAC' || 'FLAC' => Icons.audio_file_rounded,
        _ => Icons.insert_drive_file_rounded,
      };

  Future<void> _tap(BuildContext context) async {
    switch (md.state) {
      case MediaState.ready:
        final r = await MediaService.instance.openFile(m.id, md);
        if (!context.mounted) return;
        if (r == 'no_app') {
          showRasilSnack(context, 'لا يوجد تطبيق يفتح هذا النوع من الملفات. يمكنك حفظه في التنزيلات.');
        } else if (r != 'ok') {
          showRasilSnack(context, 'تعذّر فتح الملف.');
        }
      case MediaState.remote:
        if (!m.mine) MediaService.instance.download(m.id);
      case MediaState.failed:
        if (m.mine) {
          MediaService.instance.upload(m.id);
        } else {
          showRasilSnack(context, 'لم يعد هذا الملف متوفراً.');
        }
      case MediaState.gone:
        showRasilSnack(context, 'هذا الملف غير موجود في النسخة الاحتياطية.');
      case MediaState.sending:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = m.mine ? Colors.white : RasilPalette.navy;
    final ext = md.extLabel;
    final width = MediaQuery.sizeOf(context).width * 0.62;
    Widget badge;
    if (progress != null || md.state == MediaState.sending) {
      final v = progress;
      badge = SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: fg, value: v != null && v > 0.02 ? v : null),
      );
    } else {
      badge = Icon(
        switch (md.state) {
          MediaState.remote => Icons.download_rounded,
          MediaState.failed => m.mine ? Icons.refresh_rounded : Icons.error_outline_rounded,
          MediaState.gone => Icons.error_outline_rounded,
          _ => iconFor(ext),
        },
        color: fg,
        size: 26,
      );
    }
    final status = switch (md.state) {
      MediaState.remote => 'اضغط للتنزيل',
      MediaState.sending => 'جارٍ الرفع…',
      MediaState.failed => m.mine ? 'فشل الرفع، اضغط لإعادة المحاولة' : 'غير متوفر',
      MediaState.gone => 'غير متوفر',
      MediaState.ready => 'اضغط للفتح',
    };
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _tap(context),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fg.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: badge,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    md.name ?? 'ملف',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$ext · ${sizeLabel(md.size)} · $status',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// عرض صورة كاملة (تكبير وتصغير بالأصابع).
class ImageViewer extends StatelessWidget {
  const ImageViewer({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: FutureBuilder<Uint8List?>(
        future: MediaService.instance.imageBytes(id),
        builder: (context, snap) {
          final b = snap.data;
          if (b == null) {
            return snap.connectionState == ConnectionState.done
                ? const Center(child: Text('تعذّر فتح الصورة.', style: TextStyle(color: Colors.white)))
                : const Center(child: CircularProgressIndicator(color: Colors.white));
          }
          return InteractiveViewer(
            maxScale: 5,
            child: Center(child: Image.memory(b, fit: BoxFit.contain)),
          );
        },
      ),
    );
  }
}

/// قبل الإرسال: معاينة مع تعليق. بيرجّع التعليق (أو null = إلغاء).
class MediaPreviewScreen extends StatefulWidget {
  const MediaPreviewScreen({super.key, required this.media});

  final PreparedMedia media;

  @override
  State<MediaPreviewScreen> createState() => _MediaPreviewScreenState();
}

class _MediaPreviewScreenState extends State<MediaPreviewScreen> {
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.media;
    final thumb = p.raw['thumb'] as String?;
    Widget preview;
    if (p.kind == MediaKind.image) {
      preview = Image.file(File(p.path), fit: BoxFit.contain);
    } else if (p.kind == MediaKind.file) {
      final name = p.name.isEmpty ? 'ملف' : p.name;
      final i = name.lastIndexOf('.');
      final ext = i < 0 || name.length - i > 6 ? 'ملف' : name.substring(i + 1).toUpperCase();
      preview = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(FileTile.iconFor(ext), color: Colors.white, size: 84),
            const SizedBox(height: 16),
            Text(
              name,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text('$ext · ${sizeLabel(p.size)}', style: const TextStyle(color: Colors.white70, fontSize: 14)),
          ],
        ),
      );
    } else {
      preview = Stack(
        alignment: Alignment.center,
        children: [
          if (thumb != null) Positioned.fill(child: Image.memory(base64Decode(thumb), fit: BoxFit.contain)),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
            child: const Icon(Icons.videocam_rounded, color: Colors.white, size: 34),
          ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          switch (p.kind) {
            MediaKind.video => 'فيديو · ${durLabel(p.duration)} · ${sizeLabel(p.size)}',
            MediaKind.file => 'إرسال ملف',
            _ => sizeLabel(p.size),
          },
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
      ),
      body: Column(
        children: [
          Expanded(child: Center(child: preview)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _caption,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 1000,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'أضف تعليقاً...',
                        hintStyle: const TextStyle(color: Colors.white54),
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 50,
                    height: 50,
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RasilPalette.blueGradient),
                    child: IconButton(
                      tooltip: 'إرسال',
                      onPressed: () => Navigator.of(context).pop(_caption.text.trim()),
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                    ),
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

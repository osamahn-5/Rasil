import 'package:flutter/material.dart';

import '../../theme/rasil_palette.dart';
import '../../theme/rasil_widgets.dart';
import '../../widgets/common.dart';

class WalkieScreen extends StatefulWidget {
  const WalkieScreen({super.key});

  @override
  State<WalkieScreen> createState() => _WalkieScreenState();
}

class _WalkieScreenState extends State<WalkieScreen> {
  bool _talking = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: RasilBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    const BackCircle(),
                    const SizedBox(width: 14),
                    Text('اللاسلكي', style: text.headlineMedium),
                  ],
                ),
                const Spacer(),
                Text(
                  _talking ? 'جارٍ التحدث...' : 'اضغط مطولاً للتحدث',
                  style: text.titleMedium,
                ),
                const SizedBox(height: 24),
                GestureDetector(
                  onLongPressStart: (_) => setState(() => _talking = true),
                  onLongPressEnd: (_) => setState(() => _talking = false),
                  onTap: () => showRasilSnack(context, 'اضغط مطولاً للتحدث'),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: _talking ? 190 : 170,
                    height: _talking ? 190 : 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RasilPalette.goldGradient,
                      boxShadow: [
                        BoxShadow(
                          color: RasilPalette.goldDeep.withValues(alpha: _talking ? 0.7 : 0.4),
                          blurRadius: _talking ? 40 : 22,
                        ),
                      ],
                    ),
                    child: const Icon(Icons.mic_rounded, size: 80, color: RasilPalette.goldText),
                  ),
                ),
                const Spacer(),
                const LockNoteLight('قريباً: بث صوتي مباشر مشفّر'),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LockNoteLight extends StatelessWidget {
  const LockNoteLight(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.lock_rounded, size: 16, color: RasilPalette.gold),
        const SizedBox(width: 8),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

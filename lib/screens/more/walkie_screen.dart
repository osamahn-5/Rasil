import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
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
    final t = Theme.of(context).textTheme;
    return RasilPage(
      body: Column(
        children: [
          const PageHeader(title: 'اللاسلكي'),
          const SizedBox(height: 10),
          Avatar(asset: kOmar.bigAvatar, size: 92),
          const SizedBox(height: 8),
          Text(kOmar.name, style: t.titleLarge),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: RasilPalette.ok, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text('متصل ويستمع',
                  style: t.bodyMedium?.copyWith(color: const Color(0xFF239B5A))),
            ],
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Levels(on: _talking),
              const SizedBox(width: 18),
              GestureDetector(
                onLongPressStart: (_) => setState(() => _talking = true),
                onLongPressEnd: (_) => setState(() => _talking = false),
                onTap: () => showRasilSnack(context, 'اضغط مطولاً للتحدث'),
                child: AnimatedScale(
                  scale: _talking ? 1.06 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    width: 210,
                    height: 210,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const SweepGradient(
                        colors: [
                          Color(0xFFF6D58E),
                          Color(0xFFB07A2C),
                          Color(0xFFF1C978),
                          Color(0xFF9C6A22),
                          Color(0xFFF6D58E),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFDDA040).withValues(alpha: _talking ? 0.7 : 0.35),
                          blurRadius: _talking ? 40 : 24,
                        ),
                      ],
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment(-0.3, -0.4),
                          colors: [Color(0xFF4A5058), Color(0xFF1E2227)],
                        ),
                      ),
                      child: Icon(
                        Icons.mic_rounded,
                        size: 78,
                        color: _talking ? const Color(0xFFFFE29A) : const Color(0xFFE0B65E),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              _Levels(on: _talking),
            ],
          ),
          const Spacer(),
          Text(_talking ? 'جارٍ التحدث...' : 'اضغط مطولاً للتحدث', style: t.headlineMedium),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              'يعمل حتى على الإنترنت البطيء. اترك الزر لإرسال صوتك.',
              textAlign: TextAlign.center,
              style: t.bodyLarge,
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _Levels extends StatelessWidget {
  const _Levels({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    const colors = [
      Color(0xFFD9534F),
      Color(0xFFE67E22),
      Color(0xFFF1C40F),
      Color(0xFFB5D334),
      Color(0xFF7CCF3A),
      Color(0xFF2FBF71),
      Color(0xFF2FBF71),
      Color(0xFF2FBF71),
    ];
    return Column(
      children: [
        for (var i = 0; i < colors.length; i++)
          Container(
            width: 14,
            height: 6,
            margin: const EdgeInsets.symmetric(vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: (on || i >= 5) ? colors[i] : colors[i].withValues(alpha: 0.25),
            ),
          ),
      ],
    );
  }
}

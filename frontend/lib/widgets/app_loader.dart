import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The app's loading indicator: the RR Groups logo in a white circle, with a
/// gold ring sweeping round it and the logo gently pulsing.
///
/// Use it wherever a page or section is waiting for data, e.g.
/// `const Center(child: AppLoader())`. Small spinners inside buttons stay as
/// plain progress indicators.
class AppLoader extends StatefulWidget {
  const AppLoader({super.key, this.size = 64, this.message});

  /// Diameter of the whole loader, ring included.
  final double size;

  /// Optional line under the loader, e.g. "Loading collections…".
  final String? message;

  @override
  State<AppLoader> createState() => _AppLoaderState();
}

class _AppLoaderState extends State<AppLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final ring = math.max(2.5, size * 0.055);

    final loader = Semantics(
      label: widget.message ?? 'Loading',
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            // 0 → 1 → 0 once per turn, for the logo's breathing.
            final pulse = 1 - (2 * _controller.value - 1).abs();
            return Stack(
              alignment: Alignment.center,
              children: [
                // Faint full track, then the sweeping gold arc on top.
                CustomPaint(
                  size: Size.square(size),
                  painter: _RingPainter(
                    progress: _controller.value,
                    strokeWidth: ring,
                  ),
                ),
                Transform.scale(
                  scale: 0.94 + 0.06 * pulse,
                  child: child,
                ),
              ],
            );
          },
          child: Container(
            width: size - ring * 4,
            height: size - ring * 4,
            padding: EdgeInsets.all(size * 0.03),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: AppColors.kGold.withValues(alpha: 0.25),
                  blurRadius: size * 0.12,
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                'assets/images/logo_app_icon.png',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.account_balance_rounded,
                  color: AppColors.kGold,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.message == null) return loader;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        loader,
        const SizedBox(height: 12),
        Text(
          widget.message!,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: AppColors.kTextMuted),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.strokeWidth});

  final double progress;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(strokeWidth / 2);

    canvas.drawArc(
      arcRect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = AppColors.gold200.withValues(alpha: 0.45),
    );

    final start = progress * math.pi * 2 - math.pi / 2;
    const sweep = math.pi * 0.75;
    canvas.drawArc(
      arcRect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: sweep,
          colors: const [AppColors.gold200, AppColors.gold600],
          transform: GradientRotation(start),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.strokeWidth != strokeWidth;
}

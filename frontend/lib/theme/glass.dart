import 'dart:ui';
import 'package:flutter/material.dart';

import 'app_theme.dart';

/// The app-wide glass style, taken from the admin dashboard: frosted
/// translucent cards with a bright hairline edge, floating over a soft
/// background of coloured glows.
///
/// Use [AppGlass.decoration] where a screen builds its own card `Container`,
/// [GlassCard] for a ready-made card, and [GlassBackground] behind a page.
/// AppShell already puts [GlassBackground] behind every page it hosts.
class AppGlass {
  AppGlass._();

  static const double radius = 24;

  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// Card fill: white at 55% on the light theme (the dashboard's value),
  /// navy at 55% on the dark one.
  static Color fill(BuildContext context) => _isDark(context)
      ? AppColors.ink900.withValues(alpha: 0.55)
      : Colors.white.withValues(alpha: 0.55);

  /// The bright hairline round each card.
  static Color edge(BuildContext context) => _isDark(context)
      ? Colors.white.withValues(alpha: 0.12)
      : Colors.white.withValues(alpha: 0.65);

  /// A lighter tint for rows and header strips inside a glass card.
  static Color subtleFill(BuildContext context) => _isDark(context)
      ? Colors.white.withValues(alpha: 0.04)
      : Colors.white.withValues(alpha: 0.35);

  /// Decoration for a glass card. [border] replaces the white hairline when a
  /// card needs its own edge — an accent stripe, an error outline.
  static BoxDecoration decoration(
    BuildContext context, {
    double radius = AppGlass.radius,
    BoxBorder? border,
  }) {
    return BoxDecoration(
      color: fill(context),
      borderRadius: BorderRadius.circular(radius),
      border: border ?? Border.all(color: edge(context), width: 1.2),
    );
  }

  /// Shape for `Card` widgets — the same edge, for tables wrapped in a Card.
  static ShapeBorder cardShape(BuildContext context,
          {double radius = AppGlass.radius}) =>
      RoundedRectangleBorder(
        side: BorderSide(color: edge(context), width: 1.2),
        borderRadius: BorderRadius.circular(radius),
      );
}

/// A glass card: [AppGlass.decoration] around [child].
///
/// [blur] frosts whatever is behind the card. It is off by default: over the
/// already-soft [GlassBackground] it looks the same, and a blur per card is
/// expensive enough to make long lists stutter on low-end phones.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = AppGlass.radius,
    this.blur = 0,
    this.border,
    this.width = double.infinity,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final double blur;
  final BoxBorder? border;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: width,
      padding: padding,
      decoration:
          AppGlass.decoration(context, radius: radius, border: border),
      child: child,
    );
    final framed = blur <= 0
        ? card
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: card,
            ),
          );
    return margin == null ? framed : Padding(padding: margin!, child: framed);
  }
}

/// The page backdrop behind glass cards: the theme's background colour with
/// four soft glows — gold, blue, green and violet — in the corners.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glow = theme.brightness == Brightness.dark ? 0.6 : 1.0;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                      top: -60,
                      left: -40,
                      child: _GlowOrb(
                          220, AppColors.kGold.withValues(alpha: 0.35 * glow))),
                  Positioned(
                      top: 220,
                      right: -60,
                      child: _GlowOrb(
                          200, AppColors.kInfo.withValues(alpha: 0.28 * glow))),
                  Positioned(
                      bottom: 100,
                      left: -50,
                      child: _GlowOrb(240,
                          AppColors.kSuccess.withValues(alpha: 0.22 * glow))),
                  Positioned(
                      bottom: -40,
                      right: -30,
                      child: _GlowOrb(
                          180,
                          const Color(0xFF7C3AED)
                              .withValues(alpha: 0.22 * glow))),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb(this.size, this.color);

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

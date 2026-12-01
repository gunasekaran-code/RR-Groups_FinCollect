import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/material.dart';

/// Screen-size classes shared by the whole app, so the shell and every page
/// switch layouts at the same widths.
enum ScreenSize { mobile, tablet, desktop }

class Responsive {
  Responsive._();

  /// Below this a screen is a phone.
  static const double tabletMin = 600;

  /// From this width the drawer becomes a permanent sidebar.
  static const double desktopMin = 1024;

  /// Page content stops growing past this on very wide monitors, so tables
  /// and cards don't stretch into long thin strips.
  static const double maxContentWidth = 1440;

  /// Width of the permanent sidebar on desktop.
  static const double sidebarWidth = 272;

  static ScreenSize sizeForWidth(double width) {
    if (width >= desktopMin) return ScreenSize.desktop;
    if (width >= tabletMin) return ScreenSize.tablet;
    return ScreenSize.mobile;
  }

  static ScreenSize of(BuildContext context) =>
      sizeForWidth(MediaQuery.sizeOf(context).width);

  static bool isMobile(BuildContext context) => of(context) == ScreenSize.mobile;
  static bool isTablet(BuildContext context) => of(context) == ScreenSize.tablet;
  static bool isDesktop(BuildContext context) =>
      of(context) == ScreenSize.desktop;

  /// Picks a value for the current screen size; [tablet] falls back to
  /// [mobile] and [desktop] to [tablet] when left out.
  static T value<T>(
    BuildContext context, {
    required T mobile,
    T? tablet,
    T? desktop,
  }) {
    switch (of(context)) {
      case ScreenSize.mobile:
        return mobile;
      case ScreenSize.tablet:
        return tablet ?? mobile;
      case ScreenSize.desktop:
        return desktop ?? tablet ?? mobile;
    }
  }

  /// Side padding for page content.
  static double pagePadding(BuildContext context) =>
      value(context, mobile: 12.0, tablet: 20.0, desktop: 28.0);

  /// Whether page changes should cross-fade instead of sliding: on the web
  /// and on desktop apps, where the shell (sidebar and top bar) stays put and
  /// only the page should appear to change.
  static bool get fadesBetweenPages =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;
}

/// Page change as a short cross-fade. The page underneath and the one coming
/// in share the same sidebar and top bar, so those look perfectly still while
/// the page content fades from one to the other.
class FadeThroughPageTransitionsBuilder extends PageTransitionsBuilder {
  const FadeThroughPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    );
  }
}

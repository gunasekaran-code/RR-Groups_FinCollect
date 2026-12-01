import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'responsive.dart';

/// FinCollect design tokens — RR Groups palette.
/// Gold-on-navy fintech identity: metallic gold accent, crest-navy ink.
class AppColors {
  AppColors._();

  // ---------------------------------------------------------------------
  // TYPOGRAPHY — font families, weights, sizes, line heights
  // ---------------------------------------------------------------------
  static const String fontFamily = 'PlusJakartaSans';
  static const String headingFont = 'PlusJakartaSans';
  static const String subtitleFont = 'Inter';

  // ---------------------------------------------------------------------
  // BRAND — GOLD RAMP (buttons, active nav, accents, highlights)
  // ---------------------------------------------------------------------
    static  const goldColor = Color(0xFFC59B27);
  static const Color gold50 = Color(0xFFFDF8EC);
  static const Color gold100 = Color(0xFFFAEDC4);
  static const Color gold200 = Color(0xFFF3DA88);
  static const Color gold300 = Color(0xFFEAC765);
  static const Color gold400 = Color(0xFFDCAA3C);
  static const Color gold500 = Color(0xFFC3901F);
  static const Color gold600 = Color(0xFFA87615); 
  static const Color gold700 = Color(0xFF8A5F13);
  static const Color gold800 = Color(0xFF6B4A12);
  static const Color gold900 = Color(0xFF4A3306);
  static const Color gold950 = Color(0xFF2E1F04);

  // ---------------------------------------------------------------------
  // INK — NAVY RAMP (text, surfaces, borders, dark panels)
  // ---------------------------------------------------------------------
  static const Color ink50 = Color(0xFFF7F8FB);
  static const Color ink100 = Color(0xFFEEF0F6);
  static const Color ink200 = Color(0xFFDBE0EB);
  static const Color ink300 = Color(0xFFB6BFD6);
  static const Color ink400 = Color(0xFF8891B3);
  static const Color ink500 = Color(0xFF5F6890);
  static const Color ink600 = Color(0xFF454E70);
  static const Color ink700 = Color(0xFF2F3654);
  static const Color ink800 = Color(0xFF1A2038);
  static const Color ink900 = Color(0xFF0D1226); // ink-900 · signature
  static const Color ink950 = Color(0xFF050813);

  // ---------------------------------------------------------------------
  // SEMANTIC / STATUS — kept separate from the gold accent
  // ---------------------------------------------------------------------
  static const Color emerald = Color(0xFF10B981); // Paid · success
  static const Color rose = Color(0xFFF43F5E); // Overdue · error
  static const Color amber = Color(0xFFF59E0B); // Partial · pending
  static const Color violet = Color(0xFF8B5CF6); // Chit · feature
  static const Color cyan = Color(0xFF06B6D4); // Info · feature

  // ---------------------------------------------------------------------
  // SEMANTIC ALIASES — how it maps onto the app's existing token names
  // Accent = brand-600. Body text = ink-900, muted = ink-500.
  // Page ground = ink-50. Dark panels run ink-800 → ink-950.
  // ---------------------------------------------------------------------
  static const Color kGold = gold600;
  static const Color kGoldDark = gold700;
  static const Color kGoldLight = gold300;

  static const Color kBackground = ink50;
  static const Color kSurface = Color(0xFFFFFFFF);
  static const Color kBorder = ink200;

  static const Color kTextDark = ink900;
  static const Color kTextMuted = ink500;

  // static const Color kSuccess = emerald;
  // static const Color kWarning = amber;
  // static const Color kDanger = rose;
  // static const Color kInfo = cyan;

    static const Color kSuccess = Color(0xFF16A34A);
  static const Color kWarning = Color(0xFFD97706);
  static const Color kDanger = Color(0xFFDC2626);
  static const Color kInfo = Color(0xFF2563EB);

  // Dark-panel tokens (sidebars, headers, chart cards, etc.)
  static const Color kPanelDark = ink900;
  static const Color kPanelDarkAlt = ink800;
  static const Color kPanelDarkBorder = ink700;
  static const Color kTextOnDark = ink50;
  static const Color kTextOnDarkMuted = ink300;
}

/// Shortcuts to the current theme's colours, so widgets pick them from
/// [AppTheme.light] / [AppTheme.dark] instead of hard-coding their own.
extension AppThemeColors on BuildContext {
  ThemeData get _theme => Theme.of(this);

  bool get isDarkMode => _theme.brightness == Brightness.dark;

  /// Body text colour.
  Color get textStrong =>
      _theme.textTheme.bodyLarge?.color ?? _theme.colorScheme.onSurface;

  /// Muted text and icon colour.
  Color get textSubtle =>
      _theme.textTheme.bodySmall?.color ?? _theme.colorScheme.onSurfaceVariant;

  /// Thin borders and dividers.
  Color get hairline => _theme.dividerTheme.color ?? _theme.dividerColor;

  /// Light fill for chips, hovers and secondary buttons.
  Color get subtleFill => _theme.scaffoldBackgroundColor;

  /// Brand accent (gold) and the colour drawn on top of it.
  Color get accent => _theme.colorScheme.primary;
  Color get onAccent => _theme.colorScheme.onPrimary;

  /// Soft accent tint for selected rows and highlight boxes.
  Color get accentTint =>
      _theme.colorScheme.primary.withValues(alpha: isDarkMode ? 0.22 : 0.12);
}

class AppTheme {
  AppTheme._();

  // Plus Jakarta Sans → Inter → system-ui fallback stack. Both fonts are
  // bundled in pubspec.yaml (assets/fonts/).
  static const String fontFamily = 'PlusJakartaSans';
  static const List<String> fontFamilyFallback = ['Inter', 'system-ui'];

  // Hex codes / figures use a tabular-nums monospace stack.
  static const String monoFontFamily = 'RobotoMono';
  static const List<String> monoFontFamilyFallback = ['SFMono-Regular', 'monospace'];

  // Apple's own system font (San Francisco). These leading-dot names aren't
  // bundled font files — they're resolved straight off the device by
  // iOS/macOS's CoreText, the same way a native app gets San Francisco for
  // free. They mean nothing on other platforms, so only apply them behind
  // [isApplePlatform]; elsewhere the font-matcher would just fall through
  // to whatever's next, but there's no reason to ask it to.
  static const String appleTextFontFamily = '.SF Pro Text';
  static const String appleDisplayFontFamily = '.SF Pro Display';

  static bool get isApplePlatform =>
      !kIsWeb && (Platform.isIOS || Platform.isMacOS);

  /// Wraps [child] with Apple's system font on iOS/macOS, unchanged
  /// elsewhere. Use this around a screen (e.g. `Scaffold(...)`) that should
  /// read like a native iPhone screen — every `Text`/`TextFormField` inside
  /// that doesn't set its own `fontFamily` picks it up automatically.
  static Widget withAppleFont(BuildContext context, Widget child) {
    if (!isApplePlatform) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: appleTextFontFamily),
        primaryTextTheme:
            theme.primaryTextTheme.apply(fontFamily: appleTextFontFamily),
      ),
      child: child,
    );
  }

  /// On the web and desktop, pages cross-fade so the sidebar and top bar —
  /// the same on both pages — stay still and only the page changes. Phones
  /// keep their platform's usual transitions.
  static PageTransitionsTheme get _pageTransitions {
    if (!Responsive.fadesBetweenPages) return const PageTransitionsTheme();
    const fade = FadeThroughPageTransitionsBuilder();
    return const PageTransitionsTheme(builders: {
      TargetPlatform.android: fade,
      TargetPlatform.iOS: fade,
      TargetPlatform.macOS: fade,
      TargetPlatform.windows: fade,
      TargetPlatform.linux: fade,
      TargetPlatform.fuchsia: fade,
    });
  }

  static ThemeData get light {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.kBackground,
      fontFamily: fontFamily,
      pageTransitionsTheme: _pageTransitions,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.kGold,
        primary: AppColors.kGold,
        secondary: AppColors.kGoldDark,
        surface: AppColors.kSurface,
        error: AppColors.kDanger,
        brightness: Brightness.light,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.kSurface,
        foregroundColor: AppColors.kTextDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AppColors.kTextDark),
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: AppColors.kTextDark),
        bodyMedium: TextStyle(color: AppColors.kTextDark),
        bodySmall: TextStyle(color: AppColors.kTextMuted),
      ).apply(fontFamily: fontFamily),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.kGold,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.kTextDark,
          side: const BorderSide(color: AppColors.kBorder),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.kSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.kBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.kBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.kGold, width: 1.5),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.kBorder, thickness: 1),
      // Glass cards and tables, matching lib/theme/glass.dart.
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.55),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(
              color: Colors.white.withValues(alpha: 0.65), width: 1.2),
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor:
            WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.35)),
      ),
    );
  }

  static ThemeData get dark {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.ink950,
      fontFamily: fontFamily,
      pageTransitionsTheme: _pageTransitions,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.kGold,
        primary: AppColors.kGold,
        secondary: AppColors.kGoldLight,
        surface: AppColors.ink900,
        onSurface: AppColors.kTextOnDark,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        outline: AppColors.kPanelDarkBorder,
        error: AppColors.kDanger,
        brightness: Brightness.dark,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.ink900,
        foregroundColor: AppColors.kTextOnDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AppColors.kTextOnDark),
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: AppColors.kTextOnDark),
        bodyMedium: TextStyle(color: AppColors.kTextOnDark),
        bodySmall: TextStyle(color: AppColors.kTextOnDarkMuted),
      ).apply(fontFamily: fontFamily),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.kGold,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.ink900,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.kPanelDarkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.kPanelDarkBorder),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.kPanelDarkBorder, thickness: 1),
      // Glass cards and tables, matching lib/theme/glass.dart.
      cardTheme: CardThemeData(
        color: AppColors.ink900.withValues(alpha: 0.55),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(
              color: Colors.white.withValues(alpha: 0.12), width: 1.2),
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor:
            WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.04)),
      ),
    );
  }
}

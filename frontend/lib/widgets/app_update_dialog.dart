import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:upgrader/upgrader.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/Promotional Popup/promotional_popup.dart';
import '../theme/glass_toast.dart';

/// Checks the store for a newer build and, if one exists, shows a
/// mandatory "Update Notice" popup (sliding up from the bottom) that
/// cannot be dismissed.
class AppUpdateChecker {
  AppUpdateChecker._();

  static const String _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.cloudhawk.rrgroups';
  static const String _marketUrl =
      'market://details?id=com.cloudhawk.rrgroups';

  static final Upgrader _upgrader = Upgrader(
    durationUntilAlertAgain: Duration.zero,
  );
  static bool _upgraderInitialized = false;

  static const String _appStatus = String.fromEnvironment('APP_STATUS');

  static bool _prompting = false;
  static bool _isDialogShowing = false;

  static bool get isDialogShowing => _isDialogShowing;

  /// Returns true when a newer version is published on the store.
  /// Any failure (offline, web, store lookup error) counts as "no update"
  /// so the user is never locked out of the app.
  static Future<bool> isUpdateAvailable() async {
    // Test switch: `--dart-define=APP_STATUS=update` always shows the popup,
    // on any platform (including Chrome, which has no store to check).
    if (_appStatus == 'update') return true;
    if (kIsWeb) return false;
    try {
      if (!_upgraderInitialized) {
        _upgraderInitialized = true;
        await _upgrader.initialize().timeout(const Duration(seconds: 8));
      } else {
        await _upgrader.updateVersionInfo().timeout(const Duration(seconds: 8));
      }
      return _upgrader.isUpdateAvailable();
    } catch (_) {
      _upgraderInitialized = false;
      return false;
    }
  }

  static Future<void> _openStore() async {
    final url = _upgrader.currentAppStoreListingURL;
    final primaryUri =
        Uri.parse(url == null || url.isEmpty ? _playStoreUrl : url);
    try {
      final launched =
          await launchUrl(primaryUri, mode: LaunchMode.externalApplication);
      if (launched) return;
    } catch (_) {}

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await launchUrl(
          Uri.parse(_marketUrl),
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {}
    }
  }

  /// Shows the blocking update popup responsive to screen size.
  static Future<void> showUpdateDialog(BuildContext context) async {
    if (_isDialogShowing) return;
    final targetContext = ToastService.navigatorKey.currentContext ?? context;
    if (!targetContext.mounted) return;
    _isDialogShowing = true;
    try {
      await showGeneralDialog<void>(
        context: targetContext,
        useRootNavigator: true,
        barrierDismissible: false,
        barrierLabel: 'Update Notice',
        barrierColor:
            Colors.black.withOpacity(0.65), // slightly darker for contrast
        transitionDuration: const Duration(
            milliseconds: 600), // Increased for smoother animation
        pageBuilder: (context, _, __) {
          final isMobile = MediaQuery.sizeOf(context).width < 600;
          return PopScope(
            canPop: false,
            child: SafeArea(
              // We disable bottom safe area on mobile so the card flushes against the edge seamlessly
              bottom: !isMobile,
              child: Align(
                alignment: isMobile ? Alignment.bottomCenter : Alignment.center,
                child: SingleChildScrollView(
                  // No bottom padding on mobile guarantees 0 gap to the bottom edge
                  padding: isMobile
                      ? const EdgeInsets.only(top: 24)
                      : const EdgeInsets.all(24),
                  child:
                      _UpdateDialogCard(onUpdate: _openStore, isMobile: isMobile),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (context, animation, _, child) {
          // Always slide from the very bottom (Offset(0, 1)) to the final position
          final slide = Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuart, // Buttery smooth deceleration
            reverseCurve: Curves.easeInQuart,
          ));

          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: slide,
              child: child,
            ),
          );
        },
      );
    } finally {
      _isDialogShowing = false;
    }
  }

  /// Checks the store and, if a newer build exists, shows the update popup
  /// on top of [context]. Safe to call every time a dashboard opens or resumes:
  /// it does nothing while the popup is already up, and re-shows it if ever
  /// removed while an update is still required.
  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_prompting || _isDialogShowing) return;
    _prompting = true;
    try {
      if (!await isUpdateAvailable()) return;
      if (!context.mounted) return;
      await showActivePromoPopup(context);
      while (context.mounted) {
        if (!await isUpdateAvailable()) return;
        if (!context.mounted) return;
        await showUpdateDialog(context);
        if (!context.mounted) return;
        await Future.delayed(const Duration(milliseconds: 300));
      }
    } finally {
      _prompting = false;
    }
  }
}

/// Wraps a dashboard so that, once it is on screen after login (or when the
/// app resumes from background), a newer Play Store version brings up the
/// mandatory update popup from the bottom.
class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Let the dashboard's own page transition finish first.
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      AppUpdateChecker.checkAndPrompt(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AppUpdateChecker.checkAndPrompt(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _UpdateDialogCard extends StatelessWidget {
  const _UpdateDialogCard({required this.onUpdate, required this.isMobile});

  final VoidCallback onUpdate;
  final bool isMobile;

  // Gold Palette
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

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safeBottom = isMobile ? MediaQuery.paddingOf(context).bottom : 0.0;

    // Mobile takes full width (no gap). Web/Tablet is max 420px centered.
    final w = isMobile ? size.width : 420.0.clamp(240.0, size.width - 48.0);
    
    const rocketHeight = 140.0;
    const rocketRise = 60.0;
    const headerHeight = 110.0;
    final radius = isMobile ? 32.0 : 24.0;
    
    // Only round top corners on mobile edge-to-edge
    final borderRadius = isMobile 
        ? BorderRadius.vertical(top: Radius.circular(radius))
        : BorderRadius.circular(radius);

    return SizedBox(
      width: w,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: rocketRise),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                boxShadow: [
                  BoxShadow(
                    color: gold900.withOpacity(0.2),
                    blurRadius: 40,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Material(
                color: Colors.white,
                borderRadius: borderRadius,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: double.infinity,
                      height: headerHeight,
                      child: CustomPaint(painter: _HeaderPainter()),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 28, 32, 28),
                      child: Column(
                        children: [
                          const Text(
                            'Update Notice',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 24.0,
                              fontWeight: FontWeight.w800,
                              color: gold900,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'For more features and a better user '
                            'experience, upgrade your app please.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16.0,
                              height: 1.45,
                              color: gold800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, thickness: 1, color: gold100),
                    InkWell(
                      onTap: onUpdate,
                      child: SizedBox(
                        width: double.infinity,
                        height: 64.0 + safeBottom, // Includes notch height
                        child: Padding(
                          padding: EdgeInsets.only(bottom: safeBottom),
                          child: const Center(
                            child: Text(
                              'Go to update',
                              style: TextStyle(
                                fontSize: 18.0,
                                fontWeight: FontWeight.w700,
                                color: gold600,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            child: ExcludeSemantics(
              child: Image.asset(
                'assets/images/rocket.png',
                height: rocketHeight,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gold header with a glowing dome and white clouds along the bottom edge.
class _HeaderPainter extends CustomPainter {
  const _HeaderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    canvas.clipRect(rect);

    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_UpdateDialogCard.gold600, _UpdateDialogCard.gold400],
        ).createShader(rect),
    );

    final domeRadius = w * 0.6;
    final domeCenter = Offset(w / 2, h * 0.42 + domeRadius);
    canvas.drawCircle(
      domeCenter,
      domeRadius,
      Paint()
        ..shader = const RadialGradient(
          colors: [_UpdateDialogCard.gold200, _UpdateDialogCard.gold400],
        ).createShader(Rect.fromCircle(center: domeCenter, radius: domeRadius)),
    );

    const puffs = [
      [0.20, 0.000, 0.055],
      [0.30, 0.015, 0.085],
      [0.42, 0.000, 0.065],
      [0.50, 0.000, 0.060],
      [0.60, 0.020, 0.095],
      [0.72, 0.000, 0.075],
      [0.81, 0.000, 0.045],
    ];
    final white = Paint()..color = Colors.white;
    for (final p in puffs) {
      canvas.drawCircle(Offset(p[0] * w, h - p[1] * w), p[2] * w, white);
    }
    canvas.drawCircle(Offset(0.335 * w, h - 0.135 * w), 0.02 * w, white);
    canvas.drawCircle(Offset(0.69 * w, h - 0.12 * w), 0.011 * w, white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'responsive.dart';

/// Confirmation prompt that adapts to the screen size:
/// - Mobile: full-width bottom sheet that slides up, full-width buttons.
/// - Tablet / Web / Desktop: centered card with a max width that fades and
///   scales in, buttons aligned to the right.
class AppConfirmDialog {
  AppConfirmDialog._();

  static Future<bool?> show({
    required BuildContext context,
    required String title,
    required String message,
    String cancelLabel = 'Cancel',
    String confirmLabel = 'Delete',
    Color confirmButtonColor = AppColors.kDanger,
  }) {
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss Confirmation',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return const SizedBox.shrink();
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final isMobile = Responsive.isMobile(context);
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );

        final content = _ConfirmDialogContent(
          title: title,
          message: message,
          cancelLabel: cancelLabel,
          confirmLabel: confirmLabel,
          confirmButtonColor: confirmButtonColor,
          isMobile: isMobile,
        );

        if (isMobile) {
          // Bottom sheet style on phones.
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: content,
            ),
          );
        }

        // Centered dialog on tablet, web and desktop.
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.value(
                      context,
                      mobile: double.infinity,
                      tablet: 440.0,
                      desktop: 480.0,
                    ),
                  ),
                  child: content,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ConfirmDialogContent extends StatelessWidget {
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final Color confirmButtonColor;
  final bool isMobile;

  const _ConfirmDialogContent({
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.confirmButtonColor,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    final padding = isMobile
        ? EdgeInsets.only(
            top: 28,
            left: 24,
            right: 24,
            // Keep clear of the iOS home indicator.
            bottom: media.padding.bottom + 24,
          )
        : const EdgeInsets.fromLTRB(28, 28, 28, 24);

    final borderRadius = isMobile
        ? const BorderRadius.vertical(top: Radius.circular(24))
        : BorderRadius.circular(20);

    return Material(
      color: Colors.transparent,
      child: Container(
        width: double.infinity,
        // Never taller than ~85% of the screen (e.g. phone in landscape);
        // the message scrolls if it's long.
        constraints: BoxConstraints(maxHeight: media.size.height * 0.85),
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.kSurface,
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isMobile ? 0.08 : 0.14),
              blurRadius: isMobile ? 20 : 32,
              offset: isMobile ? const Offset(0, -4) : const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isMobile) ...[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.kTextMuted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: isMobile ? 20 : 21,
                      fontWeight: FontWeight.bold,
                      color: AppColors.kTextDark,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: cancelLabel,
                  icon: const Icon(Icons.close, color: AppColors.kTextMuted),
                  onPressed: () => Navigator.pop(context, false),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.kTextMuted,
                    height: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            isMobile ? _mobileButtons(context) : _wideButtons(context),
          ],
        ),
      ),
    );
  }

  /// Phones: two equal full-width buttons.
  Widget _mobileButtons(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _cancelButton(context)),
        const SizedBox(width: 16),
        Expanded(child: _confirmButton(context)),
      ],
    );
  }

  /// Tablet / web: compact buttons aligned to the right.
  Widget _wideButtons(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.end,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 120),
            child: _cancelButton(context),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 120),
            child: _confirmButton(context),
          ),
        ],
      ),
    );
  }

  EdgeInsets get _buttonPadding => isMobile
      ? const EdgeInsets.symmetric(vertical: 16)
      : const EdgeInsets.symmetric(vertical: 14, horizontal: 24);

  Widget _cancelButton(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: _buttonPadding,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      onPressed: () => Navigator.pop(context, false),
      child: Text(
        cancelLabel,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _confirmButton(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: confirmButtonColor,
        foregroundColor: Colors.white,
        padding: _buttonPadding,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      onPressed: () => Navigator.pop(context, true),
      child: Text(
        confirmLabel,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}

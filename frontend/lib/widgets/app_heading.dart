import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The standard page introduction shown under the top bar on every screen:
///
/// ```
///  Customers                        ← top bar (AppShell): short page name
///  ───────────────────────────────
///  DIRECTORY                        ← [eyebrow]  Plus Jakarta Sans, UPPER CASE
///  Customer Directory               ← [title]    Plus Jakarta Sans, Title Case
///  Manage customer profiles and…    ← [subtitle] Inter, as written
/// ```
///
/// The [title] should describe the page rather than repeat the top bar's
/// name ("Customer Directory", not "Customers").
///
/// [eyebrow] is shown in upper case and [title] in Title Case ("Upper Camel
/// Case"), keeping short acronyms such as KYC or GST as they are.
/// The title scales with the screen width (phone → tablet → web). Optional
/// [actions] (refresh, export, "add" buttons…) sit to the right of the
/// heading on wide screens and wrap underneath it on phones.
class AppHeading extends StatelessWidget {
  /// Small category label above the title, e.g. "Directory".
  final String eyebrow;

  /// Descriptive page title, e.g. "Customer Directory".
  final String title;

  /// One line describing what the page is for.
  final String? subtitle;

  /// Buttons shown beside (wide) or below (narrow) the heading.
  final List<Widget> actions;

  /// Space added below the heading. Defaults to the gap the reference
  /// screens use before their first card.
  final double bottomSpacing;

  const AppHeading({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.bottomSpacing = 24,
  });

  /// Words kept lower-case inside a title ("Buy Gold & Silver",
  /// "Feedback and Remarks"), except as the first word.
  static const Set<String> _minorWords = {
    'a', 'an', 'and', 'or', 'of', 'the', 'to', 'for', 'in', 'on', 'at', 'by', '&',
  };

  /// "buy gold & silver" / "BUY GOLD & SILVER" → "Buy Gold & Silver".
  /// In mixed-case text, all-caps words of up to 4 letters (KYC, GST) are
  /// treated as acronyms and left alone; fully upper-case text has no way to
  /// mark acronyms, so every word is converted.
  static String titleCase(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    final allCaps = text == text.toUpperCase();
    return [
      for (var i = 0; i < words.length; i++)
        _titleWord(words[i], isFirst: i == 0, keepAcronyms: !allCaps),
    ].join(' ');
  }

  static String _titleWord(String word,
      {required bool isFirst, required bool keepAcronyms}) {
    if (word.isEmpty) return word;
    final letters = word.replaceAll(RegExp(r'[^A-Za-z]'), '');
    final isAcronym = keepAcronyms &&
        letters.isNotEmpty &&
        letters.length <= 4 &&
        letters == letters.toUpperCase();
    if (isAcronym) return word;
    final lower = word.toLowerCase();
    if (!isFirst && _minorWords.contains(lower)) return lower;
    final i = lower.indexOf(RegExp(r'[a-z]'));
    if (i < 0) return word;
    return lower.substring(0, i) + lower[i].toUpperCase() + lower.substring(i + 1);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isWide = width >= 720;
        final titleSize = width < 360
            ? 22.0
            : width < 600
                ? 24.0
                : width < 1024
                    ? 26.0
                    : 28.0;

        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              eyebrow.trim().toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: AppColors.headingFont,
                color: AppColors.kTextMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              titleCase(title),
              style: TextStyle(
                fontFamily: AppColors.headingFont,
                color: AppColors.kTextDark,
                fontSize: titleSize,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                height: 1.2,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: TextStyle(
                  fontFamily: AppColors.subtitleFont,
                  color: AppColors.kTextMuted,
                  fontSize: width < 600 ? 14 : 15,
                  fontWeight: FontWeight.w400,
                  height: 1.45,
                ),
              ),
            ],
          ],
        );

        Widget content = heading;
        if (actions.isNotEmpty) {
          final actionBar = Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: isWide ? WrapAlignment.end : WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
          content = isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 16),
                    Flexible(child: actionBar),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: 16),
                    actionBar,
                  ],
                );
        }

        return Padding(
          padding: EdgeInsets.only(bottom: bottomSpacing),
          child: content,
        );
      },
    );
  }
}

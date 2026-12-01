import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../routes/app_routes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_heading.dart';
import '../../theme/glass_toast.dart';
import '../../theme/locale_controller.dart';
import '../../theme/theme_controller.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../models/user_role.dart';
import '../../services/session_service.dart';
import '../../services/auth_api_service.dart';
import '../../services/api_client.dart' as api show ApiException;
import '../../services/notification_settings_service.dart';
import '../../screens/help/contact_support_screen.dart';
import '../../screens/help/faq_screen.dart';
import '../../widgets/user_avatar.dart';
import '../../theme/glass.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _paymentReminders = true;
  bool _groupUpdates = true;
  String? _settingsId;
  bool _savingPaymentReminders = false;
  bool _savingGroupUpdates = false;
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  bool get _darkMode => ThemeController.mode.value == ThemeMode.dark;

  @override
  void initState() {
    super.initState();
    _loadNotificationSettings();
  }

  Future<void> _loadNotificationSettings() async {
    try {
      final s = await NotificationSettingsService.instance.fetch();
      if (!mounted || s == null) return;
      setState(() {
        _settingsId = s.id;
        _paymentReminders = s.paymentReminders;
        _groupUpdates = s.groupUpdates;
      });
    } catch (_) {
      // Keep defaults; the next toggle will retry against the server.
    }
  }

  Future<void> _togglePaymentReminders(bool value) async {
    final l10n = AppLocalizations.of(context);
    final previous = _paymentReminders;
    setState(() {
      _paymentReminders = value;
      _savingPaymentReminders = true;
    });
    try {
      final saved = await NotificationSettingsService.instance
          .setPaymentReminders(_settingsId, value);
      if (!mounted) return;
      setState(() {
        _settingsId = saved.id ?? _settingsId;
        _paymentReminders = saved.paymentReminders;
      });
      ToastService.show(
        title: saved.paymentReminders
            ? l10n.paymentRemindersOn
            : l10n.paymentRemindersOff,
        message: saved.paymentReminders
            ? l10n.paymentRemindersOnMsg
            : l10n.paymentRemindersOffMsg,
        type: saved.paymentReminders ? ToastType.success : ToastType.warning,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _paymentReminders = previous);
      _showSaveError(e, l10n);
    } finally {
      if (mounted) setState(() => _savingPaymentReminders = false);
    }
  }

  Future<void> _toggleGroupUpdates(bool value) async {
    final l10n = AppLocalizations.of(context);
    final previous = _groupUpdates;
    setState(() {
      _groupUpdates = value;
      _savingGroupUpdates = true;
    });
    try {
      final saved = await NotificationSettingsService.instance
          .setGroupUpdates(_settingsId, value);
      if (!mounted) return;
      setState(() {
        _settingsId = saved.id ?? _settingsId;
        _groupUpdates = saved.groupUpdates;
      });
      ToastService.show(
        title: saved.groupUpdates ? l10n.groupUpdatesOn : l10n.groupUpdatesOff,
        message: saved.groupUpdates
            ? l10n.groupUpdatesOnMsg
            : l10n.groupUpdatesOffMsg,
        type: saved.groupUpdates ? ToastType.success : ToastType.warning,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _groupUpdates = previous);
      _showSaveError(e, l10n);
    } finally {
      if (mounted) setState(() => _savingGroupUpdates = false);
    }
  }

  void _showSaveError(Object e, AppLocalizations l10n) {
    ToastService.show(
      title: l10n.notificationSettingFailed,
      message: e is api.ApiException ? e.message : null,
      type: ToastType.error,
    );
  }

  void _notify(String label, AppLocalizations l10n) {
    ToastService.show(
      title: label,
      message: l10n.connectBackendToEnable,
      type: ToastType.info,
    );
  }

  void _openLanguagePicker() {
    final l10n = AppLocalizations.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      // Full width on phones; centred and capped on tablets / web.
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (ctx) {
        return _LanguageSheet(
          title: l10n.selectLanguage,
          current: LocaleController.locale.value,
          onSelected: (locale) async {
            if (locale != LocaleController.locale.value) {
              LocaleController.setForUser(
                SessionService.instance.currentUser?.userId ?? '',
                locale,
              );
            }
            // Let the selection animation play before the sheet closes.
            await Future.delayed(const Duration(milliseconds: 220));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
        );
      },
    );
  }

  Future<void> _confirmLogout() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: ctx.hairline),
        ),
        title: Text(
          l10n.logout,
          style: TextStyle(
            color: ctx.textStrong,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        content: Text(
          l10n.confirmLogoutQuestion,
          style: TextStyle(color: ctx.textSubtle, height: 1.5, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              l10n.cancel,
              style: TextStyle(
                color: ctx.textSubtle,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: AppColors.kDanger.withValues(alpha: 0.1),
              foregroundColor: AppColors.kDanger,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.logout,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      SessionService.instance.logout();
      await AuthApiService.instance.logout();
      _notify(l10n.loggedOut, l10n);
      if (mounted) {
        Navigator.of(context)
            .pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final notifications = _Section(
      title: l10n.notifications,
      children: [
        _SwitchTile(
          icon: Icons.payments_outlined,
          label: l10n.paymentReminders,
          value: _paymentReminders,
          onChanged: _savingPaymentReminders ? null : _togglePaymentReminders,
        ),
        _SwitchTile(
          icon: Icons.groups_outlined,
          label: l10n.groupUpdates,
          value: _groupUpdates,
          onChanged: _savingGroupUpdates ? null : _toggleGroupUpdates,
        ),
      ],
    );

    final preferences = _Section(
      title: l10n.preferences,
      children: [
        _SettingsTile(
          icon: Icons.language_outlined,
          label: l10n.language,
          trailingText: LocaleController.labelFor(
            LocaleController.locale.value,
          ),
          onTap: _openLanguagePicker,
        ),
        _SwitchTile(
          icon: Icons.dark_mode_outlined,
          label: l10n.darkMode,
          value: _darkMode,
          onChanged: (v) {
            ThemeController.mode.value = v ? ThemeMode.dark : ThemeMode.light;
            setState(() {});
          },
        ),
      ],
    );

    final help = _Section(
      title: l10n.help,
      children: [
        _SettingsTile(
          icon: Icons.support_agent_outlined,
          label: l10n.contactSupport,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ContactSupportScreen()),
          ),
        ),
        _SettingsTile(
          icon: Icons.help_outline_rounded,
          label: l10n.faq,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const FaqScreen()),
          ),
        ),
      ],
    );

    return AppShell(
      currentRoute: AppRoutes.settings,
      title: l10n.settings,
      body: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final gutter = width < 600 ? 16.0 : 24.0;
        final twoColumns = width >= 900;

        return ListView(
          padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 36),
          physics: const BouncingScrollPhysics(),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: AppHeading(
                        eyebrow: l10n.phSettingsEyebrow,
                        title: l10n.phSettingsTitle,
                        subtitle: l10n.phSettingsSubtitle,
                        bottomSpacing: 20,
                      ),
                    ),
                    _buildProfileCard(context, l10n),
                    const SizedBox(height: 28),
                    if (twoColumns)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                notifications,
                                const SizedBox(height: 24),
                                help,
                              ],
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(child: preferences),
                        ],
                      )
                    else ...[
                      notifications,
                      const SizedBox(height: 24),
                      preferences,
                      const SizedBox(height: 24),
                      help,
                    ],
                    const SizedBox(height: 32),
                    Align(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: _buildLogoutButton(context, l10n),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FutureBuilder<PackageInfo>(
                      future: _packageInfo,
                      builder: (context, snap) {
                        final info = snap.data;
                        if (info == null) return const SizedBox.shrink();
                        return Text(
                          'Version ${info.version} (${info.buildNumber})',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.textSubtle,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// Minimal glass profile card with a subtle gold avatar ring.
  Widget _buildProfileCard(BuildContext context, AppLocalizations l10n) {
    final user = SessionService.instance.currentUser;
    final name = user?.name.trim() ?? '';

    return Container(
      decoration: AppGlass.decoration(context, radius: 20),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => Navigator.of(context).pushNamed(AppRoutes.profile),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: context.accent.withValues(alpha: 0.75),
                      width: 1.5,
                    ),
                  ),
                  child: UserAvatar(
                    user: user,
                    radius: 28,
                    backgroundColor: context.isDarkMode
                        ? AppColors.ink800
                        : AppColors.ink100,
                    textStyle: TextStyle(
                      color: context.textStrong,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isNotEmpty ? name : l10n.profile,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: context.textStrong,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (user != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          user.role.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: context.textSubtle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: context.isDarkMode
                        ? Colors.white.withValues(alpha: 0.05)
                        : AppColors.ink50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.editProfile,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.textStrong,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: context.textSubtle,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutButton(BuildContext context, AppLocalizations l10n) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _confirmLogout,
        borderRadius: BorderRadius.circular(14),
        hoverColor: AppColors.kDanger.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.kDanger.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.kDanger.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.logout_rounded,
                size: 18,
                color: AppColors.kDanger,
              ),
              const SizedBox(width: 8),
              Text(
                l10n.logout,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.kDanger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Native-script glyph and English name shown on each language card.
const Map<String, (String glyph, String englishName)> _languageMeta = {
  'en': ('A', 'English'),
  'hi': ('अ', 'Hindi'),
  'ta': ('த', 'Tamil'),
};

/// Minimal bottom sheet for picking the app language. Spans the full width
/// on phones; on tablets / web the sheet itself is capped by the
/// `constraints` passed to `showModalBottomSheet` and centred.
class _LanguageSheet extends StatefulWidget {
  final String title;
  final Locale current;
  final ValueChanged<Locale> onSelected;

  const _LanguageSheet({
    required this.title,
    required this.current,
    required this.onSelected,
  });

  @override
  State<_LanguageSheet> createState() => _LanguageSheetState();
}

class _LanguageSheetState extends State<_LanguageSheet> {
  late Locale _selected = widget.current;

  void _pick(Locale locale) {
    setState(() => _selected = locale);
    widget.onSelected(locale);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isWide = media.size.width >= 600;
    final hPad = isWide ? 24.0 : 20.0;

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewPadding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: context.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 14, hPad - 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: context.textStrong,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: Icon(Icons.close_rounded,
                      color: context.textSubtle, size: 22),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 20),
              children: [
                for (final option in LocaleController.supported.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _LanguageCard(
                      nativeName: option.key,
                      locale: option.value,
                      selected: option.value == _selected,
                      onTap: () => _pick(option.value),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageCard extends StatelessWidget {
  final String nativeName;
  final Locale locale;
  final bool selected;
  final VoidCallback onTap;

  const _LanguageCard({
    required this.nativeName,
    required this.locale,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final meta = _languageMeta[locale.languageCode];
    final glyph = meta?.$1 ?? nativeName.characters.first;
    final englishName = meta?.$2;
    final accent = context.accent;
    const duration = Duration(milliseconds: 200);
    final radius = BorderRadius.circular(14);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: radius,
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.45)
                  : context.hairline,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.subtleFill,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  glyph,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: selected ? accent : context.textSubtle,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      nativeName,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: context.textStrong,
                      ),
                    ),
                    if (englishName != null && englishName != nativeName) ...[
                      const SizedBox(height: 2),
                      Text(
                        englishName,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.textSubtle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
                child: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  key: ValueKey(selected),
                  size: 22,
                  color: selected ? accent : context.hairline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Minimal settings section: subtle uppercase label above a clean glass card.
class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: context.textSubtle,
              letterSpacing: 1.2,
            ),
          ),
        ),
        Container(
          decoration: AppGlass.decoration(context, radius: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 52, right: 16),
                    child: Divider(height: 1, color: context.hairline),
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Clean navigation row with neutral icon and optional pill value.
class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? trailingText;
  final VoidCallback onTap;

  const _SettingsTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailingText,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
          child: Row(
            children: [
              Icon(icon, size: 20, color: context.textSubtle),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: context.textStrong,
                  ),
                ),
              ),
              if (trailingText != null) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.isDarkMode
                        ? Colors.white.withValues(alpha: 0.06)
                        : AppColors.ink100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    trailingText!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.textSubtle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: context.textSubtle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean toggle row with gold accent reserved strictly for the active switch.
class _SwitchTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwitchTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: Row(
        children: [
          Icon(icon, size: 20, color: context.textSubtle),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: context.textStrong,
              ),
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: context.accent,
            activeThumbColor: Colors.white,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
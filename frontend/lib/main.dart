import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'l10n/generated/app_localizations.dart';
import 'models/user_role.dart';
import 'routes/app_routes.dart';
import 'widgets/app_update_dialog.dart';
import 'services/connectivity_service.dart';
import 'services/http_client_factory.dart';
import 'services/push_notification_service.dart';
import 'services/session_service.dart';
import 'services/session_http_client.dart';
import 'services/branding_service.dart';
import 'theme/app_theme.dart';
import 'theme/glass_toast.dart';
import 'theme/theme_controller.dart';
import 'theme/locale_controller.dart';
import 'screens/splash/splash_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/dashboard/admin_dashboard.dart';
import 'screens/dashboard/agent_dashboard.dart';
import 'screens/dashboard/customer_dashboard.dart';
import 'screens/customers/customers_screen.dart';
import 'screens/loans/loans_screen.dart';
import 'screens/account_book/account_book_page.dart';
import 'screens/repayment/repayment_schedule_screen.dart';
import 'screens/Payment_History/Payment_History.dart';
import 'screens/collections/collections_screen.dart';
import 'screens/overdue/overdue_screen.dart';
import 'screens/route_map/route_map_screen.dart';
import 'screens/chit_groups/chit_groups_screen.dart';
import 'screens/reports/reports_screen.dart';
import 'screens/notifications/notifications_screen.dart';
import 'screens/user_management/user_management_screen.dart';
import 'screens/handover/cash_handover.dart';
import 'screens/funds/funds_screen.dart';
import 'screens/agent_collection/agent_collection_screen.dart';
import 'screens/Promotional Popup/promotional_popup.dart';
import 'screens/Recycle Bin/recycle_bin_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/settings/profile_page.dart';
import 'widgets/app_shell.dart';
import 'screens/agent/agent_page.dart';
import 'package:upgrader/upgrader.dart';

Future<void> main() {
  // Every request the app makes goes through SessionAwareHttpClient, so an
  // expired token is caught once here instead of in each API service. The
  // binding and runApp have to be inside the zone for the top-level `http`
  // helpers used by those services to pick the client up.
  return http.runWithClient(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      SessionService.instance.onSessionExpired = () async {
        final navigator = ToastService.navigatorKey.currentState;
        navigator?.pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
      };
      // Startup work must never keep runApp from running: an exception or a
      // hang here would leave the app stuck on the white launch screen.
      try {
        await SessionService.instance
            .restoreFromStorage()
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
      ConnectivityService.instance.start();
      runApp(const FinCollectApp());
      // Non-critical startup work runs after the first frame renders so slow
      // networks or notification permission setup never delay app launch.
      unawaited(
        BrandingService.instance
            .initialize()
            .timeout(const Duration(seconds: 5))
            .catchError((_) {}),
      );
      unawaited(
        PushNotificationService.instance
            .initialize()
            .timeout(const Duration(seconds: 5))
            .then((_) {
              if (SessionService.instance.currentUser != null) {
                PushNotificationService.instance.onSignedIn();
              }
            })
            .catchError((_) {}),
      );
    },
    () => SessionAwareHttpClient(createPlatformHttpClient()),
  );
}

class FinCollectApp extends StatelessWidget {
  const FinCollectApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.mode,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<Locale>(
          valueListenable: LocaleController.locale,
          builder: (context, locale, __) {
            return MaterialApp(
              navigatorKey: ToastService.navigatorKey,
              onGenerateTitle: (context) =>
                  AppLocalizations.of(context).appTitle,
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: themeMode,

              // --- Localization wiring ---
              locale: locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,

              // initialRoute: AppRoutes.login,
              initialRoute: AppRoutes.splash,
              onGenerateRoute: _onGenerateRoute,
            );
          },
        );
      },
    );
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    Widget page;
    final currentRole = SessionService.instance.currentUser?.role;

    switch (settings.name) {
      case AppRoutes.splash:
        page = const SplashScreen();
        break;
      case AppRoutes.login:
        page = const LoginScreen();
        break;
      case AppRoutes.dashboard:
        // After login (or a saved session) the dashboard checks the Play
        // Store and slides up the update popup if a newer build exists.
        page = _guarded(
          AppUpdateGate(child: _dashboardForRole(currentRole)),
          UserRole.values,
        );
        break;
      case AppRoutes.customers:
        page = _guarded(const CustomersScreen(), UserRole.values);
        break;
      case AppRoutes.loans:
        page = _guarded(const LoansScreen(), UserRole.values);
        break;
      case AppRoutes.repayment:
        page = _guarded(const RepaymentScheduleScreen(), UserRole.values);
        break;
      case AppRoutes.paymentHistory:
        page = _guarded(const PaymentHistoryScreen(), UserRole.values);
        break;
      case AppRoutes.collections:
        page = _guarded(
          SessionService.instance.currentUser?.role == UserRole.agent
              ? const AgentCollectionScreen()
              : const CollectionsScreen(),
          const [UserRole.owner, UserRole.admin, UserRole.agent],
        );
        break;
      case AppRoutes.overdue:
        page = _guarded(const OverdueScreen(), UserRole.values);
        break;
      case AppRoutes.agent:
        page = _guarded(const AgentManagementScreen(),
            const [UserRole.owner, UserRole.admin]);
        break;
      case AppRoutes.agentCollection:
        page = _guarded(const AgentCollectionScreen(), const [UserRole.agent]);
        break;
      case AppRoutes.accountBook:
        page = _guarded(const AccountBookScreen(), const [UserRole.admin]);
        break;
      case AppRoutes.routeMap:
        page = _guarded(const RouteMapScreen(),
            const [UserRole.owner, UserRole.admin, UserRole.agent]);
        break;
      case AppRoutes.chitGroups:
        page = _guarded(const ChitGroupsScreen(), const [
          UserRole.owner,
          UserRole.admin,
          UserRole.agent,
          UserRole.customer
        ]);
        break;
      case AppRoutes.reports:
        page = _guarded(
            const ReportsScreen(), const [UserRole.owner, UserRole.admin]);
        break;
      case AppRoutes.notifications:
        page = _guarded(const NotificationsScreen(), UserRole.values);
        break;
      case AppRoutes.userManagement:
        page = _guarded(const UserManagementScreen(),
            const [UserRole.owner, UserRole.admin]);
        break;
      case AppRoutes.promotionalPopup:
        page = _guarded(
            const PromoPopupScreen(), UserRole.values);
        break;
      case AppRoutes.recycleBin:
        page = _guarded(
            const RecycleBinScreen(), const [UserRole.owner, UserRole.admin]);
        break;
      case AppRoutes.settings:
        page = _guarded(
            const SettingsScreen(), const [
              UserRole.owner, 
              UserRole.admin, 
              UserRole.agent, 
              UserRole.customer]);
        break;
      case AppRoutes.profile:
        page = _guarded(
          const AppShell(
            currentRoute: AppRoutes.profile,
            title: 'Profile',
            body: ProfilePage(showScaffold: false),
          ),
          UserRole.values,
        );
        break;
      case AppRoutes.handover:
        page = _guarded(const CashHandoverScreen(), UserRole.values);
        break;
      case AppRoutes.funds:
        page = _guarded(const FundsScreen(), UserRole.values);
        break;
      default:
        page = const LoginScreen();
    }

    return MaterialPageRoute(builder: (_) => page, settings: settings);
  }

  /// Redirects to Login if nobody is signed in, or to Dashboard if the
  /// signed-in role isn't allowed on this page.
  Widget _guarded(Widget page, List<UserRole> allowedRoles) {
    final user = SessionService.instance.currentUser;
    if (user == null) return const LoginScreen();
    if (!allowedRoles.contains(user.role)) return _dashboardForRole(user.role);
    return page;
  }

  Widget _dashboardForRole(UserRole? role) {
    switch (role) {
      case UserRole.customer:
        return const CustomerDashboardScreen();
      case UserRole.agent:
        return const AgentDashboardScreen();
      case UserRole.owner:
      case UserRole.admin:
      case null:
        return const DashboardScreen();
    }
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fincollect/l10n/generated/app_localizations.dart';
import 'package:fincollect/models/app_user.dart';
import 'package:fincollect/models/user_role.dart';
import 'package:fincollect/services/session_service.dart';
import 'package:fincollect/theme/app_theme.dart';
import 'package:fincollect/theme/glass_toast.dart';
import 'package:fincollect/widgets/app_drawer.dart';
import 'package:fincollect/widgets/app_navbar.dart';
import 'package:fincollect/screens/dashboard/admin_dashboard.dart';
import 'package:fincollect/screens/customers/customers_screen.dart';
import 'package:fincollect/screens/loans/loans_screen.dart';
import 'package:fincollect/screens/account_book/account_book_page.dart';
import 'package:fincollect/screens/repayment/repayment_schedule_screen.dart';
import 'package:fincollect/screens/Payment_History/Payment_History.dart';
import 'package:fincollect/screens/collections/collections_screen.dart';
import 'package:fincollect/screens/overdue/overdue_screen.dart';
import 'package:fincollect/screens/chit_groups/chit_groups_screen.dart';
import 'package:fincollect/screens/reports/reports_screen.dart';
import 'package:fincollect/screens/notifications/notifications_screen.dart';
import 'package:fincollect/screens/user_management/user_management_screen.dart';
import 'package:fincollect/screens/handover/cash_handover.dart';
import 'package:fincollect/screens/funds/funds_screen.dart';
import 'package:fincollect/screens/Recycle Bin/recycle_bin_screen.dart';
import 'package:fincollect/screens/settings/settings_screen.dart';
import 'package:fincollect/screens/agent/agent_page.dart';

final _server = MockClient((req) async =>
    http.Response(jsonEncode([]), 200, headers: {'content-type': 'application/json'}));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);

  final screens = <String, Widget Function()>{
    'Dashboard': () => const DashboardScreen(),
    'Customers': () => const CustomersScreen(),
    'Loans': () => const LoansScreen(),
    'Account Book': () => const AccountBookScreen(),
    'Repayment': () => const RepaymentScheduleScreen(),
    'Payment History': () => const PaymentHistoryScreen(),
    'Collections': () => const CollectionsScreen(),
    'Overdue': () => const OverdueScreen(),
    'Chit Groups': () => const ChitGroupsScreen(),
    'Reports': () => const ReportsScreen(),
    'Notifications': () => const NotificationsScreen(),
    'User Management': () => const UserManagementScreen(),
    'Cash Handover': () => const CashHandoverScreen(),
    'Funds': () => const FundsScreen(),
    'Recycle Bin': () => const RecycleBinScreen(),
    'Settings': () => const SettingsScreen(),
    'Agents': () => const AgentManagementScreen(),
  };
  const sizes = {'phone': Size(390, 844), 'tablet': Size(820, 1180), 'desktop': Size(1440, 900)};

  for (final size in sizes.entries) {
    for (final entry in screens.entries) {
      testWidgets('${entry.key} @ ${size.key}', (t) async {
        t.view.physicalSize = size.value;
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        SessionService.instance.currentUser =
            const AppUser(userId: 'u1', name: 'Admin User', role: UserRole.admin);
        final orig = FlutterError.onError;
        FlutterError.onError = (d) {
          final text = d.toString();
          final loc = RegExp(r'lib/[^:\s]+\.dart:\d+').allMatches(text).map((m) => m.group(0)).toSet();
          debugPrint('OVERFLOW AT ${loc.join(", ")} :: ${d.exceptionAsString().split("\n").first}');
          orig?.call(d);
        };
        addTearDown(() => FlutterError.onError = orig);
        await t.runAsync(() => http.runWithClient(() async {
              await t.pumpWidget(MaterialApp(
                navigatorKey: ToastService.navigatorKey,
                theme: AppTheme.light,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: entry.value(),
              ));
              await Future.delayed(const Duration(milliseconds: 300));
            }, () => _server));
        await t.pump(const Duration(milliseconds: 500));
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(milliseconds: 500));
        final err = t.takeException();
        if (err is FlutterError) {
          debugPrint('OVERFLOW DETAIL: ${err.diagnostics.map((d) => d.toString()).where((l) => l.contains('.dart') || l.contains('Row') || l.contains('Column')).take(6).join(' || ')}');
        }
        expect(err, isNull);
        final desktop = size.key == 'desktop';
        expect(find.byWidgetPredicate((w) => w is AppDrawer && w.embedded),
            desktop ? findsOneWidget : findsNothing, reason: 'sidebar');
        expect(find.byType(AppBottomNav), desktop ? findsNothing : findsOneWidget, reason: 'bottom bar');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      });
    }
  }
}

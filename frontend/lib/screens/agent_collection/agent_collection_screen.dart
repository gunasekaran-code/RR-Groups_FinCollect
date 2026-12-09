import 'package:flutter/material.dart';
import '../../routes/app_routes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_heading.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../theme/glass_toast.dart';
import '../../models/agent_collection.dart';
import '../../services/agent_collection_api_service.dart';
import '../../services/api_client.dart';
import '../../services/report_service.dart';
import '../../models/report_model.dart';
import '../../models/loan_record.dart';
import '../../models/repayment_installment.dart';
import '../collections/collections_screen.dart' show DueTodaySheet, DueTodayLine;
import '../../services/session_service.dart';
import '../../models/payment_history.dart';
import '../../utils/location_launcher.dart';
import '../../screens/agent_collection/agent_collection_detail_screen.dart';
import '../../widgets/collect_payment_sheet.dart';
import '../../widgets/responsive_stat_grid.dart';
import '../../theme/glass.dart';
import '../../widgets/app_loader.dart';

const Color _kGold = Color(0xFFA9791F);
const Color _kGoldTint = Color(0xFFFBF3E1);

class AgentCollectionScreen extends StatefulWidget {
  const AgentCollectionScreen({super.key});

  @override
  State<AgentCollectionScreen> createState() => _AgentCollectionScreenState();
}

class _AgentCollectionScreenState extends State<AgentCollectionScreen> {
  bool _isLoading = true;
  String? _loadError;
  List<AgentCustomerGroup> _groups = [];
  List<PaymentHistoryItem> _todaysCollections = [];
  DueTodaySheet _dueSheet = DueTodaySheet(const []);
  double _todayTotal = 0;
  int _todayCount = 0;
  double _weekTotal = 0;
  int _weekCount = 0;
  double _monthTotal = 0;
  int _monthCount = 0;
  double _totalOutstanding = 0;
  String _query = '';

  // Keyed by "customerId|loanId" so it survives the list reload after a
  // collection is recorded (the API returns fresh group objects each time).
  final Map<String, double> _collectedTodayByGroup = {};

  int get _collectedToday => _collectedTodayByGroup.length;

  String _groupKey(AgentCustomerGroup group) =>
      '${group.customerId}|${group.loanId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      // Calendar week starts on Sunday (matches Admin Collections KPI).
      final weekStart =
          todayStart.subtract(Duration(days: todayStart.weekday % 7));
      final monthStart = DateTime(now.year, now.month, 1);

      final user = SessionService.instance.currentUser;
      final agentId = user?.userId;
      final userName = user?.name ?? '';

      final groupsFuture =
          AgentCollectionApiService.fetchAssignedCollectionGroups();
      final dueOutstandingFuture = _loadDueAndOutstanding(now, agentId);
      final kpiStatsFuture = _loadCollectionKpiStats(
        agentId: agentId,
        userName: userName,
        todayStart: todayStart,
        tomorrow: tomorrow,
        weekStart: weekStart,
        monthStart: monthStart,
      );

      final groups = await groupsFuture;
      final dueAndOutstanding = await dueOutstandingFuture;
      final kpiStats = await kpiStatsFuture;

      if (!mounted) return;
      setState(() {
        _groups = groups;
        _dueSheet = dueAndOutstanding.dueSheet;
        _totalOutstanding = dueAndOutstanding.totalOutstanding;
        _todaysCollections = kpiStats.todaysItems;
        _todayTotal = kpiStats.todayTotal;
        _todayCount = kpiStats.todayCount;
        _weekTotal = kpiStats.weekTotal;
        _weekCount = kpiStats.weekCount;
        _monthTotal = kpiStats.monthTotal;
        _monthCount = kpiStats.monthCount;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _isLoading = false;
      });
      ToastService.show(
        title: 'Failed to load collections',
        message: e.toString(),
        type: ToastType.error,
      );
    }
  }

  AgentPerformanceEntry? _findAgentReportRow(
      AgentReport report, String? agentId, String userName) {
    if (agentId != null && agentId.isNotEmpty) {
      for (final entry in report.agents) {
        if (entry.id == agentId) return entry;
      }
    }
    final normName = userName.trim().toLowerCase();
    if (normName.isNotEmpty) {
      for (final entry in report.agents) {
        if (entry.name.trim().toLowerCase() == normName) return entry;
      }
    }
    return null;
  }

  DateTime? _parseRowDate(Map<String, dynamic> row) {
    for (final key in const [
      'collection_date',
      'collected_date',
      'paid_date',
      'created_at',
    ]) {
      final raw = row[key]?.toString().trim() ?? '';
      if (raw.isEmpty) continue;
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed;
    }
    return null;
  }

  Future<
      ({
        double todayTotal,
        int todayCount,
        double weekTotal,
        int weekCount,
        double monthTotal,
        int monthCount,
        List<PaymentHistoryItem> todaysItems,
      })> _loadCollectionKpiStats({
    required String? agentId,
    required String userName,
    required DateTime todayStart,
    required DateTime tomorrow,
    required DateTime weekStart,
    required DateTime monthStart,
  }) async {
    if (agentId == null || agentId.isEmpty) {
      return (
        todayTotal: 0.0,
        todayCount: 0,
        weekTotal: 0.0,
        weekCount: 0,
        monthTotal: 0.0,
        monthCount: 0,
        todaysItems: const <PaymentHistoryItem>[],
      );
    }

    Future<AgentPerformanceEntry?> safeAgentStat(
        DateTime start, DateTime end) async {
      try {
        final report =
            await ReportService.instance.fetchAgentReport(start: start, end: end);
        return _findAgentReportRow(report, agentId, userName);
      } catch (_) {
        return null;
      }
    }

    Future<List<Map<String, dynamic>>> safeAgentRows() async {
      try {
        return await ApiClient.instance.list('collections', query: {
          'agent_id': 'eq.$agentId',
          'order': 'collection_date.desc,created_at.desc',
        });
      } catch (_) {
        return const [];
      }
    }

    final results = await Future.wait([
      safeAgentStat(todayStart, todayStart),
      safeAgentStat(weekStart, todayStart),
      safeAgentStat(monthStart, todayStart),
      safeAgentRows(),
    ]);

    final todayReport = results[0] as AgentPerformanceEntry?;
    final weekReport = results[1] as AgentPerformanceEntry?;
    final monthReport = results[2] as AgentPerformanceEntry?;
    final rawRows = results[3] as List<Map<String, dynamic>>;

    double todayTotal = 0;
    int todayCount = 0;
    double weekTotal = 0;
    int weekCount = 0;
    double monthTotal = 0;
    int monthCount = 0;
    final todaysItems = <PaymentHistoryItem>[];
    final seenIds = <String>{};

    for (final row in rawRows) {
      final id = (row['id'] ?? '').toString();
      if (id.isNotEmpty && !seenIds.add(id)) continue;
      final item = PaymentHistoryItem.fromJson(row);
      final parsedDate = item.collectedDate ?? _parseRowDate(row);
      if (parsedDate == null) continue;
      final d = DateTime(parsedDate.year, parsedDate.month, parsedDate.day);
      if (!d.isBefore(todayStart) && d.isBefore(tomorrow)) {
        todayTotal += item.amount;
        todayCount++;
        todaysItems.add(item);
      }
      if (!d.isBefore(weekStart) && !d.isAfter(todayStart)) {
        weekTotal += item.amount;
        weekCount++;
      }
      if (d.year == todayStart.year && d.month == todayStart.month) {
        monthTotal += item.amount;
        monthCount++;
      }
    }

    return (
      todayTotal: todayReport?.collSum ?? todayTotal,
      todayCount: todayReport?.collCount ?? todayCount,
      weekTotal: weekReport?.collSum ?? weekTotal,
      weekCount: weekReport?.collCount ?? weekCount,
      monthTotal: monthReport?.collSum ?? monthTotal,
      monthCount: monthReport?.collCount ?? monthCount,
      todaysItems: todaysItems,
    );
  }

  /// "To Collect Today" (`Due now`, including overdue + penalties) and
  /// `OUTSTANDING COLLECTION` (`SUM(loans.outstanding_balance)`) for the
  /// signed-in agent.
  Future<({DueTodaySheet dueSheet, double totalOutstanding})>
      _loadDueAndOutstanding(DateTime now, String? agentId) async {
    final today = DueTodaySheet.dayKey(now);
    final results = await Future.wait([
      ApiClient.instance.list('loans', query: {
        'status': 'in.(active,overdue)',
        if (agentId != null && agentId.isNotEmpty)
          'assigned_agent': 'eq.$agentId',
      }),
      ApiClient.instance.list('repayment_schedule',
          query: {'status': 'neq.paid', 'due_date': 'lte.$today'}),
      ApiClient.instance
          .list('collections', query: {'collection_date': 'eq.$today'}),
    ]);
    final collectedToday = <String, double>{};
    for (final row in results[2]) {
      final loanId = row['loan_id']?.toString() ?? '';
      if (loanId.isEmpty) continue;
      collectedToday[loanId] = (collectedToday[loanId] ?? 0) +
          (double.tryParse(row['collection_amount']?.toString() ?? '') ?? 0);
    }
    final loans = results[0].map(LoanRecord.fromJson).toList();
    double totalOutstanding = 0;
    for (final loan in loans) {
      if (loan.outstandingBalance > 0) {
        totalOutstanding += loan.outstandingBalance;
      }
    }
    final dueSheet = DueTodaySheet.build(
      loans: loans,
      schedules: results[1].map(RepaymentInstallment.fromJson),
      collectedTodayByLoan: collectedToday,
      now: now,
    );
    return (dueSheet: dueSheet, totalOutstanding: totalOutstanding);
  }

  AgentCustomerGroup? _groupForLoan(String loanId) {
    for (final g in _groups) {
      if (g.loanId == loanId) return g;
    }
    return null;
  }

  List<AgentCustomerGroup> get _filteredGroups =>
      _groups.where((g) => g.matchesQuery(_query)).toList();

  double get _todaysCollectionsTotal =>
      _todaysCollections.fold(0.0, (sum, item) => sum + item.amount);

  void _openDetail(AgentCustomerGroup group) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AgentCollectionDetailScreen(
          group: group,
          onReload: _load,
        ),
      ),
    );
    // The detail screen keeps its own local state but the underlying data
    // may have changed (payments recorded), so refresh the list on return.
    _load();
  }

  void _showCollectSheet(AgentCustomerGroup group) {
    final isMonthlyInterest = group.collectionType == LoanCollectionType.monthlyInterest;
    final overdueDueCount = group.overdueDueCount;
    final hasOverdueDues = overdueDueCount > 0;
    final dueAmount = hasOverdueDues ? group.overdueDueAmount : group.totalDue;
    final dueCount = hasOverdueDues ? overdueDueCount : group.items.length;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      builder: (context) => CollectPaymentSheet(
        customerName: group.customerName,
        loanCollectionType: group.collectionType,
        // Monthly-interest loans don't have a single "due amount" — show
        // the loan number instead, matching the loan-type-specific info
        // box the sheet renders for that type.
        subtitleLabel: isMonthlyInterest ? 'Monthly Interest Loan' : 'Due Amount',
        subtitleValue: isMonthlyInterest
            ? (group.loanNumbers.isNotEmpty
                ? group.loanNumbers.first
                : group.loanId)
            : AgentCollectionItem.formatAmount(dueAmount),
          prefillAmount: dueAmount,
        installmentAmount: group.items.isNotEmpty
            ? group.items.first.installmentAmount
            : null,
        dueAmount: dueAmount,
        // Already gated by loan type inside the model (0 for daily /
        // monthly-interest loans), so no extra check needed here.
        penaltyAmount: group.totalPenalty,
        outstandingBalance: group.totalOutstanding,
        dueCount: dueCount,
        onSubmit: (amount, method, date, notes, paymentType, penalty) =>
            _collectForGroup(
                group, amount, method, date, notes, paymentType, penalty),
      ),
    );
  }

  Future<void> _collectForGroup(
    AgentCustomerGroup group,
    double amount,
    String method,
    DateTime date,
    String? notes,
    String paymentType,
    double penaltyAmount,
  ) async {
    try {
      final createdCount = await AgentCollectionApiService.collectForCustomer(
        group: group,
        amount: amount,
        paymentMethod: method,
        collectionDate: date,
        notes: notes,
        paymentType: paymentType,
        penaltyAmount: penaltyAmount,
      );
      if (!mounted) return;
      final now = DateTime.now();
      final isToday = date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
      setState(() {
        if (isToday) {
          final key = _groupKey(group);
          _collectedTodayByGroup[key] =
              (_collectedTodayByGroup[key] ?? 0) + amount;
        }
      });
      final summary = createdCount == 1
          ? '1 installment recorded'
          : '$createdCount installments recorded';
      ToastService.show(
        title: 'Collection saved',
        message: '${group.uniqueName} • $summary',
        type: ToastType.success,
      );
      await _load();
    } catch (e) {
      ToastService.show(
        title: 'Collection failed',
        message: '${group.uniqueName}: $e',
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppShell(
      currentRoute: AppRoutes.collections,
      title: 'Collections',
      // Center & ConstrainedBox make the UI fully responsive on Tablets/Web
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: _isLoading
              ? const Center(child: AppLoader())
              : _loadError != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 48, color: scheme.error),
                          const SizedBox(height: 16),
                          Text('Failed to load collections',
                              style: TextStyle(
                                  color: scheme.error,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16)),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(_loadError!,
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: scheme.onSurfaceVariant)),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 24, vertical: 12),
                            ),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: _kGold,
                      child: _buildList(),
                    ),
        ),
      ),
    );
  }

  Widget _buildList() {
    final filtered = _filteredGroups;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: filtered.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _buildHeader();
        final group = filtered[index - 1];
        return _CustomerGroupCard(
          group: group,
          collectedTodayAmount: _collectedTodayByGroup[_groupKey(group)],
          onTap: () => _openDetail(group),
          onCollect: () => _showCollectSheet(group),
          onVisit: () => openCustomerLocation(context, group),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppHeading(
            eyebrow: AppLocalizations.of(context).phMyRouteEyebrow,
            title: AppLocalizations.of(context).phMyCollectionsTitle,
            subtitle:
                '${_groups.length} customers assigned • $_collectedToday collected today',
            bottomSpacing: 20,
          ),
          _buildKpiGrid(),
          const SizedBox(height: 20),
          _buildToCollectToday(),
          const SizedBox(height: 16),
          _buildTodaysCollections(),
          const SizedBox(height: 20),
          _buildSearchBar(),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            child: _query.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 12, left: 4),
                    child: Text(
                      '${_filteredGroups.length} result(s) for "$_query"',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.kTextMuted),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (_filteredGroups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _query.isEmpty ? Icons.inbox_outlined : Icons.search_off,
                      size: 64,
                      color: AppColors.kTextMuted.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _query.isEmpty
                          ? 'No collections assigned'
                          : 'No customers match "$_query"',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.kTextMuted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _receiptCountLabel(int count, String suffix) =>
      '$count receipt${count == 1 ? '' : 's'} $suffix';

  Widget _buildKpiGrid() {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = ResponsiveStatGrid.columnsFor(
        4,
        constraints.maxWidth,
        minTileWidth: 155,
      );
      final cardWidth = (constraints.maxWidth - 12 * (columns - 1)) / columns;
      final horizontalLayout = cardWidth >= 225;

      return ResponsiveStatGrid(
        minTileWidth: 155,
        children: [
          _AgentKpiCard(
            horizontalLayout: horizontalLayout,
            label: 'TODAY COLLECTION',
            value: AgentCollectionItem.formatAmount(_todayTotal),
            subtitle: _receiptCountLabel(_todayCount, 'today'),
            subtitleColor: AppColors.kSuccess,
            icon: Icons.account_balance_wallet_outlined,
            iconColor: AppColors.kSuccess,
            iconBg: const Color(0xFFE7F7EE),
          ),
          _AgentKpiCard(
            horizontalLayout: horizontalLayout,
            label: 'WEEKLY COLLECTION',
            value: AgentCollectionItem.formatAmount(_weekTotal),
            subtitle: _receiptCountLabel(_weekCount, 'this week'),
            icon: Icons.date_range_outlined,
            iconColor: AppColors.kWarning,
            iconBg: const Color(0xFFFFF3DC),
          ),
          _AgentKpiCard(
            horizontalLayout: horizontalLayout,
            label: 'MONTHLY COLLECTION',
            value: AgentCollectionItem.formatAmount(_monthTotal),
            subtitle: _receiptCountLabel(_monthCount, 'this month'),
            icon: Icons.calendar_month_outlined,
            iconColor: const Color(0xFF7C3AED),
            iconBg: const Color(0xFFF1EAFE),
          ),
          _AgentKpiCard(
            horizontalLayout: horizontalLayout,
            label: 'OUTSTANDING COLLECTION',
            value: AgentCollectionItem.formatAmount(_totalOutstanding),
            valueColor: AppColors.kDanger,
            subtitle:
                'Due now: ${AgentCollectionItem.formatAmount(_dueSheet.remaining)}',
            subtitleColor: AppColors.kDanger,
            icon: Icons.error_outline_rounded,
            iconColor: AppColors.kDanger,
            iconBg: const Color(0xFFFEE2E2),
          ),
        ],
      );
    });
  }

  Widget _buildToCollectToday() {
    final sheet = _dueSheet;
    return _SummarySection(
      title: 'To Collect Today',
      total: AgentCollectionItem.formatAmount(sheet.remaining),
      subtitle:
          '${sheet.customers} customer${sheet.customers == 1 ? '' : 's'} • '
          '${AgentCollectionItem.formatAmount(sheet.overdueTotal)} in arrears'
          '${sheet.settled > 0 ? ' • ${sheet.settled} settled' : ''}',
      child: sheet.lines.isEmpty
          ? const _SummaryEmptyState(label: 'No pending collections')
          : Column(
              children: sheet.lines.map((line) {
                final group = _groupForLoan(line.loanId);
                return _TodayDueRow(
                  line: line,
                  group: group,
                  onCollect: group == null || line.settled
                      ? null
                      : () => _showCollectSheet(group),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildTodaysCollections() {
    return _SummarySection(
      title: "Today's Collections",
      total: AgentCollectionItem.formatAmount(_todaysCollectionsTotal),
      subtitle:
          '${_todaysCollections.length} receipt${_todaysCollections.length == 1 ? '' : 's'}',
      child: _todaysCollections.isEmpty
          ? const _SummaryEmptyState(label: 'No collections recorded today')
          : Column(
              children: _todaysCollections
                  .map((item) => _TodayCollectionRow(item: item))
                  .toList(),
            ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          )
        ],
      ),
      child: TextField(
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          hintText: 'Search by name or Loan ID',
          hintStyle: TextStyle(color: AppColors.kTextMuted.withValues(alpha: 0.8)),
          prefixIcon: const Icon(Icons.search, color: AppColors.kTextMuted),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, color: AppColors.kTextMuted),
                  onPressed: () => setState(() => _query = ''),
                )
              : null,
          filled: true,
          fillColor: AppColors.kSurface,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _kGold, width: 1.5),
          ),
        ),
      ),
    );
  }
}

class _AgentKpiCard extends StatelessWidget {
  final bool horizontalLayout;
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final Color? valueColor;
  final Color? subtitleColor;

  const _AgentKpiCard({
    required this.horizontalLayout,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    this.valueColor,
    this.subtitleColor,
  });

  @override
  Widget build(BuildContext context) {
    final labelWidget = Text(
      label,
      softWrap: true,
      style: TextStyle(
        color: AppColors.kTextMuted,
        fontSize: horizontalLayout ? 10.5 : 10,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.25,
      ),
    );

    final valueWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        value,
        maxLines: 1,
        style: TextStyle(
          color: valueColor ?? AppColors.kTextDark,
          fontSize: horizontalLayout ? 18 : 17,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    final subtitleWidget = Text(
      subtitle,
      softWrap: true,
      style: TextStyle(
        color: subtitleColor ?? AppColors.kTextMuted,
        fontSize: horizontalLayout ? 11 : 10.5,
        height: 1.25,
        fontWeight: FontWeight.w500,
      ),
    );

    Widget iconBox(double size, double iconSize, double radius) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Icon(icon, color: iconColor, size: iconSize),
        );

    if (!horizontalLayout) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: AppGlass.decoration(context, radius: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: labelWidget),
                const SizedBox(width: 6),
                iconBox(28, 15, 8),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                valueWidget,
                const SizedBox(height: 2),
                subtitleWidget,
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppGlass.decoration(context, radius: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          iconBox(38, 18, 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                labelWidget,
                const SizedBox(height: 4),
                valueWidget,
                const SizedBox(height: 2),
                subtitleWidget,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummarySection extends StatelessWidget {
  final String title;
  final String total;
  final String subtitle;
  final Widget child;

  const _SummarySection({
    required this.title,
    required this.total,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppGlass.decoration(context, radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              Text(total,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(color: AppColors.kTextMuted)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _SummaryEmptyState extends StatelessWidget {
  final String label;
  const _SummaryEmptyState({required this.label});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(label,
              style: const TextStyle(color: AppColors.kTextMuted)),
        ),
      );
}

class _TodayDueRow extends StatelessWidget {
  final DueTodayLine line;
  final AgentCustomerGroup? group;
  final VoidCallback? onCollect;

  const _TodayDueRow({required this.line, this.group, this.onCollect});

  static String _dueInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final status = line.settled
        ? 'Paid today'
        : [
            if (line.overdueCount > 0) 'Overdue - ${line.overdueCount}',
            if (line.dueTodayCount > 0) 'Today - ${line.dueTodayCount}',
          ].join(' • ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: _kGold,
            child: Text(group?.initials ?? _dueInitials(line.customerName),
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.customerName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  [
                    line.loanNumber,
                    if (group != null) group!.displayLoanType,
                  ].join(' • '),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.kTextMuted),
                ),
                const SizedBox(height: 5),
                Text(status,
                    style: TextStyle(
                        fontSize: 12,
                        color: line.settled
                            ? AppColors.kSuccess
                            : line.overdueCount > 0
                                ? AppColors.kDanger
                                : AppColors.kWarning)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(AgentCollectionItem.formatAmount(line.remaining),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              ElevatedButton(
                onPressed: onCollect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kGold,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 36),
                ),
                child: const Text('Collect'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayCollectionRow extends StatelessWidget {
  final PaymentHistoryItem item;
  const _TodayCollectionRow({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: _kGold,
            child: Text(_initials(item.customerName),
                style: const TextStyle(color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.customerName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text('${item.displayReceipt} • ${item.displayMode}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.kTextMuted)),
              ],
            ),
          ),
          Text(item.formattedAmount,
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

class _CustomerGroupCard extends StatefulWidget {
  final AgentCustomerGroup group;
  final double? collectedTodayAmount;
  final VoidCallback onTap;
  final VoidCallback onCollect;
  final VoidCallback onVisit;

  const _CustomerGroupCard({
    required this.group,
    this.collectedTodayAmount,
    required this.onTap,
    required this.onCollect,
    required this.onVisit,
  });

  @override
  State<_CustomerGroupCard> createState() => _CustomerGroupCardState();
}

class _CustomerGroupCardState extends State<_CustomerGroupCard> {
  bool _isHovered = false;

  bool get _isPaidToday => widget.collectedTodayAmount != null;
  String get _statusLabel => _isPaidToday ? 'Paid' : widget.group.statusLabel;

  Color get _statusColor {
    if (_isPaidToday) return AppColors.kSuccess;
    switch (widget.group.status) {
      case AgentCollectionStatus.overdue:
        return AppColors.kDanger;
      case AgentCollectionStatus.dueToday:
        return AppColors.kWarning;
      default:
        return AppColors.kSuccess;
    }
  }

  Color get _statusBg {
    if (_isPaidToday) return const Color(0xFFE7F7EE);
    switch (widget.group.status) {
      case AgentCollectionStatus.overdue:
        return const Color(0xFFFDEBEC);
      case AgentCollectionStatus.dueToday:
        return const Color(0xFFFFF3DC);
      default:
        return const Color(0xFFE7F7EE);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        decoration: AppGlass.decoration(context, radius: 16),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: widget.onTap,
                splashColor: _kGold.withValues(alpha: 0.1),
                highlightColor: _kGold.withValues(alpha: 0.05),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _kGoldTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              widget.group.initials,
                              style: const TextStyle(
                                  color: _kGold,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(widget.group.customerName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                        color: AppColors.kTextDark)),
                                const SizedBox(height: 4),
                                Text(
                                    widget.group.loanNumbers.isNotEmpty
                                        ? widget.group.loanNumbers.first
                                        : widget.group.loanId,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        color: AppColors.kTextMuted)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: _statusBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _statusLabel,
                              style: TextStyle(
                                color: _statusColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _InfoBox(
                                label: 'EMI',
                                value: AgentCollectionItem.formatAmount(
                                    widget.group.items.first.installmentAmount)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _InfoBox(
                                label: 'Total Due',
                                value: AgentCollectionItem.formatAmount(
                                    widget.group.totalDueWithPenalty)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _InfoBox(
                                label: 'Next Due',
                                value: AgentCollectionItem.formatDate(
                                    widget.group.nearestDueDate)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Icon(Icons.phone_outlined,
                              size: 16, color: AppColors.kTextMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.group.contactPhone?.isNotEmpty == true
                                  ? widget.group.contactPhone!
                                  : 'Contact on file',
                              style: const TextStyle(
                                  fontSize: 13, color: AppColors.kTextMuted),
                            ),
                          ),
                        ],
                      ),
                      if (_isPaidToday) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE7F7EE),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: AppColors.kSuccess.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.check_circle,
                                  size: 18, color: AppColors.kSuccess),
                              const SizedBox(width: 10),
                              Text(
                                '${AgentCollectionItem.formatAmount(widget.collectedTodayAmount!)} collected today',
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.kSuccess),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: widget.onCollect,
                        style: ButtonStyle(
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.hovered)
                                ? const Color(0xFF90651A)
                                : _kGold,
                          ),
                          foregroundColor:
                              WidgetStateProperty.all(Colors.white),
                          elevation: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.hovered)
                                  ? 4
                                  : 0),
                          padding: WidgetStateProperty.all(
                              const EdgeInsets.symmetric(vertical: 14)),
                          shape: WidgetStateProperty.all(RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                        ),
                        icon: const Icon(Icons.currency_rupee, size: 18),
                        label: const Text('Collect',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.onVisit,
                        style: ButtonStyle(
                          foregroundColor:
                              WidgetStateProperty.all(AppColors.kTextDark),
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.hovered)
                                ? AppColors.kBorder.withValues(alpha: 0.3)
                                : Colors.transparent,
                          ),
                          side: WidgetStateProperty.all(
                              const BorderSide(color: AppColors.kBorder)),
                          padding: WidgetStateProperty.all(
                              const EdgeInsets.symmetric(vertical: 14)),
                          shape: WidgetStateProperty.all(RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                        ),
                        icon: const Icon(Icons.location_on_outlined, size: 18),
                        label: const Text('Visit',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  final String label;
  final String value;
  const _InfoBox({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.kBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.kBorder.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.kTextMuted)),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.kTextDark,
                  letterSpacing: -0.3)),
        ],
      ),
    );
  }
}
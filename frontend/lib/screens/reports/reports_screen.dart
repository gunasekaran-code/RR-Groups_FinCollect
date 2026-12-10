import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:intl/intl.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../routes/app_routes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_heading.dart';
import '../../models/report_model.dart';
import '../../services/report_service.dart';
import '../../theme/glass.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_date&time.dart';
import '../../widgets/responsive_stat_grid.dart';

String formatIndianCurrency(num value, {bool withSymbol = true}) {
  final isNegative = value < 0;
  final intVal = value.abs().round();
  final str = intVal.toString();

  String formatted;
  if (str.length <= 3) {
    formatted = str;
  } else {
    final lastThree = str.substring(str.length - 3);
    final rest = str.substring(0, str.length - 3);
    final buffer = StringBuffer();
    for (int i = 0; i < rest.length; i++) {
      final posFromEnd = rest.length - i;
      buffer.write(rest[i]);
      if (posFromEnd > 1 && posFromEnd % 2 == 1) {
        buffer.write(',');
      }
    }
    formatted = '${buffer.toString()},$lastThree';
  }

  return '${withSymbol ? '₹' : ''}${isNegative ? '-' : ''}$formatted';
}

String formatCompact(num value) {
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(0)}k';
  return value.round().toString();
}

String formatSlashDate(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

String formatBackendDate(String raw) {
  if (raw.isEmpty) return '';
  final datePart = raw.split(' ').first.split('T').first;
  final parsed = DateTime.tryParse(datePart);
  if (parsed == null) return raw;
  return formatSlashDate(parsed);
}

String formatBackendTime(String raw) {
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return '';
  return DateFormat('h:mm a').format(parsed);
}

enum ReportTab { daily, monthly, agent }

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ScrollController _scrollController =
      ScrollController(); // Fixes web scrollbar controller exceptions
  final ReportService _reportService = ReportService.instance;

  ReportTab _tab = ReportTab.daily;
  late DateTime _dailyDate;
  late DateTime _startDate;
  late DateTime _endDate;

  bool _isLoading = false;
  String? _errorMessage;

  DailyReport? _dailyReport;
  MonthlyReport? _monthlyReport;
  AgentReport? _agentReport;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _dailyDate = today;
    _startDate = DateTime(now.year, now.month, 1);
    _endDate = today;
    _loadData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      switch (_tab) {
        case ReportTab.daily:
          final report =
              await _reportService.fetchDailyReport(date: _dailyDate);
          if (!mounted) return;
          setState(() => _dailyReport = report);
          break;
        case ReportTab.monthly:
          final report = await _reportService.fetchMonthlyReport(
            start: _startDate,
            end: _endDate,
          );
          if (!mounted) return;
          setState(() => _monthlyReport = report);
          break;
        case ReportTab.agent:
          final report = await _reportService.fetchAgentReport(
            start: _startDate,
            end: _endDate,
          );
          if (!mounted) return;
          setState(() => _agentReport = report);
          break;
      }
    } on ReportApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() => _errorMessage = l10n.reportsGenericErrorMessage);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _changeTab(ReportTab t) {
    if (t == _tab) return;
    setState(() => _tab = t);
    _loadData();
  }

  Future<void> _pickDate({
    required bool isStart,
    bool isDaily = false,
  }) async {
    final initial = isDaily ? _dailyDate : (isStart ? _startDate : _endDate);
    final picked = await AppDateTimePicker.show(
      context: context,
      initial: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      mode: AppDateTimeMode.date,
    );
    if (picked == null) return;
    setState(() {
      if (isDaily) {
        _dailyDate = picked;
      } else if (isStart) {
        _startDate = picked;
        if (_startDate.isAfter(_endDate)) {
          _endDate = picked;
        }
      } else {
        _endDate = picked;
        if (_endDate.isBefore(_startDate)) {
          _startDate = DateTime(picked.year, picked.month, 1);
        }
      }
    });
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppShell(
      currentRoute: AppRoutes.reports,
      title: l10n.reportsScreenTitle,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWide = width >= 820;
          final hPad = width < 480 ? 12.0 : (isWide ? 24.0 : 16.0);

          return RefreshIndicator(
            onRefresh: _loadData,
            child: ListView(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
              children: [
                AppHeading(
                  eyebrow: l10n.phReportsEyebrow,
                  title: l10n.phReportsTitle,
                  subtitle: l10n.reportsSubtitle,
                  bottomSpacing: 16,
                ),
                _buildToolbar(isWide: isWide, l10n: l10n),
                if (_tab == ReportTab.daily) ...[
                  const SizedBox(height: 6),
                  Text(
                    l10n.reportsDailyHint,
                    style: const TextStyle(
                        color: AppColors.kTextMuted, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 18),
                _buildBody(l10n, width),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildToolbar({
    required bool isWide,
    required AppLocalizations l10n,
  }) {
    final tabs = _SegmentedTabs(
      selected: _tab,
      onChanged: _changeTab,
    );

    final refreshBtn = Material(
      color: AppColors.kSurface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: _isLoading ? null : _loadData,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.kBorder),
          ),
          child: const Icon(
            Icons.refresh_rounded,
            size: 18,
            color: AppColors.kTextDark,
          ),
        ),
      ),
    );

    Widget dateControls({required bool expandFields}) {
      if (_tab == ReportTab.daily) {
        final field = _DateField(
          date: _dailyDate,
          onTap: () => _pickDate(isStart: false, isDaily: true),
        );
        return Row(
          mainAxisSize: expandFields ? MainAxisSize.max : MainAxisSize.min,
          children: [
            const Icon(Icons.calendar_today_outlined,
                size: 18, color: AppColors.kTextMuted),
            const SizedBox(width: 8),
            if (expandFields)
              Expanded(child: field)
            else
              SizedBox(width: 140, child: field),
            const SizedBox(width: 8),
            refreshBtn,
          ],
        );
      }

      final startField = _DateField(
        date: _startDate,
        onTap: () => _pickDate(isStart: true),
      );
      final endField = _DateField(
        date: _endDate,
        onTap: () => _pickDate(isStart: false),
      );
      return Row(
        mainAxisSize: expandFields ? MainAxisSize.max : MainAxisSize.min,
        children: [
          const Icon(Icons.calendar_today_outlined,
              size: 18, color: AppColors.kTextMuted),
          const SizedBox(width: 8),
          if (expandFields)
            Expanded(child: startField)
          else
            SizedBox(width: 132, child: startField),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(Icons.arrow_forward,
                size: 16, color: AppColors.kTextMuted),
          ),
          if (expandFields)
            Expanded(child: endField)
          else
            SizedBox(width: 132, child: endField),
          const SizedBox(width: 8),
          refreshBtn,
        ],
      );
    }

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: tabs,
          ),
          const Spacer(),
          dateControls(expandFields: false),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tabs,
        const SizedBox(height: 12),
        dateControls(expandFields: true),
      ],
    );
  }

  Widget _buildBody(AppLocalizations l10n, double width) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 60),
        child: Center(child: AppLoader()),
      );
    }

    if (_errorMessage != null) {
      return _ErrorState(message: _errorMessage!, onRetry: _loadData);
    }

    switch (_tab) {
      case ReportTab.daily:
        if (_dailyReport == null) return const SizedBox.shrink();
        return _DailyReportSection(report: _dailyReport!, width: width);
      case ReportTab.monthly:
        if (_monthlyReport == null) return const SizedBox.shrink();
        return _MonthlyReportSection(report: _monthlyReport!, width: width);
      case ReportTab.agent:
        if (_agentReport == null) return const SizedBox.shrink();
        return _AgentPerformanceSection(report: _agentReport!, width: width);
    }
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      decoration: AppGlass.decoration(context, radius: 20),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40, color: AppColors.kTextMuted),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.kTextMuted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(l10n.reportsRetryButton),
          ),
        ],
      ),
    );
  }
}

class _SegmentedTabs extends StatelessWidget {
  const _SegmentedTabs({required this.selected, required this.onChanged});
  final ReportTab selected;
  final ValueChanged<ReportTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EFE8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tabButton(context, ReportTab.daily, l10n.reportsTabDaily),
            _tabButton(context, ReportTab.monthly, l10n.reportsTabMonthly),
            _tabButton(context, ReportTab.agent, l10n.reportsTabAgent),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(BuildContext context, ReportTab tab, String label) {
    final isSelected = tab == selected;
    return Expanded(
      child: InkWell(
        onTap: () => onChanged(tab),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.kSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? AppColors.kTextDark : AppColors.kTextMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.kSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.kBorder),
        ),
        child: Text(
          formatSlashDate(date),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.kTextDark, fontSize: 14),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.count,
    required this.child,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppGlass.decoration(context, radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Row(
              children: [
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.kTextDark,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FE),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Color(0xFF7C3AED),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(padding: const EdgeInsets.all(18), child: child),
        ],
      ),
    );
  }
}

class _EmptyMini extends StatelessWidget {
  const _EmptyMini(
      {required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFF1EFE8),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 28, color: AppColors.kTextMuted),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.kTextDark),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.kTextMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _ReportKpiData {
  const _ReportKpiData({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.valueColor,
  });

  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final Color valueColor;
}

class _ReportKpiGrid extends StatelessWidget {
  const _ReportKpiGrid({required this.items});
  final List<_ReportKpiData> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = ResponsiveStatGrid.columnsFor(
        items.length,
        constraints.maxWidth,
        minTileWidth: 160,
      );
      final cardWidth = (constraints.maxWidth - 12 * (columns - 1)) / columns;
      final compact = cardWidth < 210;

      return ResponsiveStatGrid(
        minTileWidth: 160,
        children: items
            .map((item) => _ReportKpiCard(data: item, compact: compact))
            .toList(),
      );
    });
  }
}

class _ReportKpiCard extends StatelessWidget {
  const _ReportKpiCard({required this.data, required this.compact});
  final _ReportKpiData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final labelText = Text(
      data.label,
      softWrap: true,
      style: TextStyle(
        color: AppColors.kTextMuted,
        fontSize: compact ? 10 : 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        height: 1.25,
      ),
    );

    final valueText = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        data.value,
        maxLines: 1,
        style: TextStyle(
          color: data.valueColor,
          fontSize: compact ? 19 : 22,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    final subText = Text(
      data.subtitle,
      softWrap: true,
      style: TextStyle(
        color: AppColors.kTextMuted,
        fontSize: compact ? 10.5 : 11.5,
        height: 1.25,
      ),
    );

    final iconBadge = Container(
      width: compact ? 32 : 40,
      height: compact ? 32 : 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: data.iconBg,
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
      ),
      child: Icon(data.icon, color: data.iconColor, size: compact ? 17 : 20),
    );

    if (compact) {
      return Container(
        padding: const EdgeInsets.all(13),
        decoration: AppGlass.decoration(context, radius: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: labelText),
                const SizedBox(width: 8),
                iconBadge,
              ],
            ),
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                valueText,
                const SizedBox(height: 2),
                subText,
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppGlass.decoration(context, radius: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                labelText,
                const SizedBox(height: 6),
                valueText,
                const SizedBox(height: 4),
                subText,
              ],
            ),
          ),
          const SizedBox(width: 12),
          iconBadge,
        ],
      ),
    );
  }
}

class _DailyReportSection extends StatelessWidget {
  const _DailyReportSection({required this.report, required this.width});
  final DailyReport report;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = report.summary;
    final collections = report.collections;
    final fundPayments = report.fundPayments;
    final newLoans = report.newLoans;
    final useTable = width >= 640;

    final kpis = [
      _ReportKpiData(
        label: 'COLLECTED',
        value: formatIndianCurrency(s.totalCollected),
        subtitle:
            '${s.collectionCount} ${s.collectionCount == 1 ? 'collection' : 'collections'}',
        icon: Icons.account_balance_wallet_outlined,
        iconBg: const Color(0xFFDCFCE7),
        iconColor: AppColors.kSuccess,
        valueColor: AppColors.kSuccess,
      ),
      _ReportKpiData(
        label: 'FUND PAYMENTS',
        value: formatIndianCurrency(s.totalFundCollected),
        subtitle:
            '${s.fundPaymentCount} ${s.fundPaymentCount == 1 ? 'payment' : 'payments'}',
        icon: Icons.credit_card_outlined,
        iconBg: const Color(0xFFEDE9FE),
        iconColor: const Color(0xFF7C3AED),
        valueColor: const Color(0xFF7C3AED),
      ),
      _ReportKpiData(
        label: 'DISBURSED',
        value: formatIndianCurrency(s.totalDisbursed),
        subtitle:
            '${s.newLoanCount} new ${s.newLoanCount == 1 ? 'loan' : 'loans'}',
        icon: Icons.currency_rupee_rounded,
        iconBg: const Color(0xFFFEF3C7),
        iconColor: AppColors.kWarning,
        valueColor: AppColors.kWarning,
      ),
      _ReportKpiData(
        label: 'OVERDUE',
        value: '${s.overdueCount}',
        subtitle: 'active overdue loans',
        icon: Icons.warning_amber_rounded,
        iconBg: const Color(0xFFFEE2E2),
        iconColor: AppColors.kDanger,
        valueColor: AppColors.kDanger,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportKpiGrid(items: kpis),
        const SizedBox(height: 16),
        _SectionCard(
          icon: Icons.account_balance_wallet_outlined,
          iconColor: AppColors.kInfo,
          title: l10n.reportsTodaysCollectionsTitle,
          count: collections.length,
          child: collections.isEmpty
              ? _EmptyMini(
                  icon: Icons.account_balance_wallet_outlined,
                  title: l10n.reportsNoCollectionsTodayTitle,
                  message: l10n.reportsNoCollectionsTodayMessage,
                )
              : useTable
                  ? _buildCollectionsTable(collections)
                  : _buildCollectionsMobileList(collections),
        ),
        if (fundPayments.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SectionCard(
            icon: Icons.credit_card_outlined,
            iconColor: const Color(0xFF7C3AED),
            title: 'Fund Payments Today',
            count: fundPayments.length,
            child: useTable
                ? _buildFundPaymentsTable(fundPayments)
                : _buildFundPaymentsMobileList(fundPayments),
          ),
        ],
        const SizedBox(height: 16),
        _SectionCard(
          icon: Icons.currency_rupee_rounded,
          iconColor: const Color(0xFF7C3AED),
          title: l10n.reportsNewLoansTodayTitle,
          count: newLoans.length,
          child: newLoans.isEmpty
              ? _EmptyMini(
                  icon: Icons.description_outlined,
                  title: l10n.reportsNoNewLoansTodayTitle,
                  message: l10n.reportsNoNewLoansTodayMessage,
                )
              : useTable
                  ? _buildNewLoansTable(newLoans)
                  : _buildNewLoansMobileList(newLoans),
        ),
      ],
    );
  }

  Widget _methodPill(String method) {
    final text = method.trim().isEmpty ? 'cash' : method.trim().toLowerCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF3FA),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.kTextDark,
        ),
      ),
    );
  }

  Widget _buildCollectionsTable(List<CollectionEntry> collections) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 46,
            dataRowMaxHeight: 56,
            columnSpacing: 24,
            headingTextStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.kTextMuted,
              letterSpacing: 0.4,
            ),
            columns: const [
              DataColumn(label: Text('CUSTOMER')),
              DataColumn(label: Text('LOAN')),
              DataColumn(label: Text('AMOUNT')),
              DataColumn(label: Text('METHOD')),
              DataColumn(label: Text('AGENT')),
            ],
            rows: collections
                .map(
                  (c) => DataRow(
                    cells: [
                      DataCell(Text(c.customerName,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(c.loanNumber.isEmpty ? '—' : c.loanNumber)),
                      DataCell(Text(
                        formatIndianCurrency(c.collectionAmount),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.kSuccess),
                      )),
                      DataCell(_methodPill(c.paymentMethod)),
                      DataCell(Text(
                          (c.agentName?.trim().isNotEmpty == true)
                              ? c.agentName!
                              : '—')),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      );
    });
  }

  Widget _buildCollectionsMobileList(List<CollectionEntry> collections) {
    return Column(
      children: [
        for (var i = 0; i < collections.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(collections[i].customerName,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (collections[i].loanNumber.isNotEmpty)
                            Text(collections[i].loanNumber,
                                style: const TextStyle(
                                    color: AppColors.kTextMuted, fontSize: 12)),
                          _methodPill(collections[i].paymentMethod),
                          if (collections[i].agentName?.trim().isNotEmpty == true)
                            Text(collections[i].agentName!,
                                style: const TextStyle(
                                    color: AppColors.kTextMuted, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatIndianCurrency(collections[i].collectionAmount),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: AppColors.kSuccess),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatBackendTime(collections[i].createdAt),
                      style: const TextStyle(
                          color: AppColors.kTextMuted, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFundPaymentsTable(List<FundPaymentEntry> rows) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 46,
            dataRowMaxHeight: 56,
            columnSpacing: 24,
            headingTextStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.kTextMuted,
              letterSpacing: 0.4,
            ),
            columns: const [
              DataColumn(label: Text('CUSTOMER')),
              DataColumn(label: Text('FUND')),
              DataColumn(label: Text('AMOUNT')),
              DataColumn(label: Text('METHOD')),
              DataColumn(label: Text('AGENT')),
            ],
            rows: rows
                .map(
                  (f) => DataRow(
                    cells: [
                      DataCell(Text(f.customerName,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(f.fundNumber.isEmpty ? '—' : f.fundNumber)),
                      DataCell(Text(
                        formatIndianCurrency(f.amount),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF7C3AED)),
                      )),
                      DataCell(_methodPill(f.paymentMethod)),
                      DataCell(Text(
                          (f.agentName?.trim().isNotEmpty == true)
                              ? f.agentName!
                              : '—')),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      );
    });
  }

  Widget _buildFundPaymentsMobileList(List<FundPaymentEntry> rows) {
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rows[i].customerName,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (rows[i].fundNumber.isNotEmpty)
                            Text('${rows[i].fundNumber} • W${rows[i].weekNo}',
                                style: const TextStyle(
                                    color: AppColors.kTextMuted, fontSize: 12)),
                          _methodPill(rows[i].paymentMethod),
                          if (rows[i].agentName?.trim().isNotEmpty == true)
                            Text(rows[i].agentName!,
                                style: const TextStyle(
                                    color: AppColors.kTextMuted, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
                Text(
                  formatIndianCurrency(rows[i].amount),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: Color(0xFF7C3AED)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildNewLoansTable(List<NewLoanEntry> newLoans) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 46,
            dataRowMaxHeight: 56,
            columnSpacing: 24,
            headingTextStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.kTextMuted,
              letterSpacing: 0.4,
            ),
            columns: const [
              DataColumn(label: Text('CUSTOMER')),
              DataColumn(label: Text('LOAN NO.')),
              DataColumn(label: Text('AMOUNT')),
              DataColumn(label: Text('TYPE')),
              DataColumn(label: Text('AGENT')),
            ],
            rows: newLoans
                .map(
                  (l) => DataRow(
                    cells: [
                      DataCell(Text(l.customerName,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(l.loanNumber)),
                      DataCell(Text(
                        formatIndianCurrency(l.loanAmount),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.kTextDark),
                      )),
                      DataCell(_methodPill(l.loanType)),
                      DataCell(Text(
                          (l.agentName?.trim().isNotEmpty == true)
                              ? l.agentName!
                              : '—')),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      );
    });
  }

  Widget _buildNewLoansMobileList(List<NewLoanEntry> newLoans) {
    return Column(
      children: [
        for (var i = 0; i < newLoans.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(newLoans[i].customerName,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 4),
                      Text(
                        '${newLoans[i].loanNumber} • ${newLoans[i].loanType}'
                        '${(newLoans[i].agentName?.trim().isNotEmpty == true) ? ' • ${newLoans[i].agentName}' : ''}',
                        style: const TextStyle(
                            color: AppColors.kTextMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatIndianCurrency(newLoans[i].loanAmount),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.kTextDark),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MonthlyReportSection extends StatelessWidget {
  const _MonthlyReportSection({required this.report, required this.width});
  final MonthlyReport report;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = report.summary;
    final twoColCharts = width >= 860;

    final kpis = [
      _ReportKpiData(
        label: l10n.reportsMetricDisbursement.toUpperCase(),
        value: formatIndianCurrency(s.disbursement),
        subtitle: 'loan principal disbursed',
        icon: Icons.account_balance_wallet_outlined,
        iconBg: const Color(0xFFDCEAFE),
        iconColor: AppColors.kInfo,
        valueColor: AppColors.kInfo,
      ),
      _ReportKpiData(
        label: l10n.reportsMetricInterest.toUpperCase(),
        value: formatIndianCurrency(s.interest),
        subtitle: 'interest in range',
        icon: Icons.trending_up_rounded,
        iconBg: const Color(0xFFDCFCE7),
        iconColor: AppColors.kSuccess,
        valueColor: AppColors.kSuccess,
      ),
      _ReportKpiData(
        label: l10n.reportsMetricCollectionTotal.toUpperCase(),
        value: formatIndianCurrency(s.collected),
        subtitle:
            '${s.collectionCount} ${s.collectionCount == 1 ? 'collection' : 'collections'}',
        icon: Icons.currency_rupee_rounded,
        iconBg: const Color(0xFFEDE9FE),
        iconColor: const Color(0xFF7C3AED),
        valueColor: const Color(0xFF7C3AED),
      ),
      _ReportKpiData(
        label: l10n.reportsMetricNewCustomers.toUpperCase(),
        value: '${s.newCustomers}',
        subtitle: '${s.activeLoans} active · ${s.overdueLoans} overdue',
        icon: Icons.people_alt_outlined,
        iconBg: const Color(0xFFFEF3C7),
        iconColor: AppColors.kWarning,
        valueColor: AppColors.kWarning,
      ),
    ];

    final trendCard = _ChartCard(
      title: l10n.reportsCollectionsTrendTitle,
      subtitle: l10n.reportsLastNMonths(report.collectionTrend.length),
      child: _SimpleLineChart(points: report.collectionTrend),
    );
    final disbursementCard = _ChartCard(
      title: l10n.reportsLoanDisbursementTitle,
      subtitle: l10n.reportsByMonth,
      child: _SimpleBarChart(
          points: report.disbursementTrend, valueFormatter: formatCompact),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportKpiGrid(items: kpis),
        const SizedBox(height: 16),
        if (twoColCharts)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: trendCard),
              const SizedBox(width: 16),
              Expanded(child: disbursementCard),
            ],
          )
        else ...[
          trendCard,
          const SizedBox(height: 16),
          disbursementCard,
        ],
      ],
    );
  }
}

class _AgentPerformanceSection extends StatelessWidget {
  const _AgentPerformanceSection({required this.report, required this.width});
  final AgentReport report;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final agents = report.agents;
    final useTable = width >= 640;
    final twoColBody = width >= 980;

    final totalSum = agents.fold<double>(0, (sum, a) => sum + a.collSum);
    final totalCount = agents.fold<int>(0, (sum, a) => sum + a.collCount);
    final totalAssigned = agents.fold<int>(0, (sum, a) => sum + a.assigned);
    final totalOverdue = agents.fold<int>(0, (sum, a) => sum + a.overdueLoans);
    final avgEfficiency = agents.isEmpty
        ? 0
        : (agents.fold<int>(0, (sum, a) => sum + a.efficiency) / agents.length)
            .round();

    final kpis = [
      _ReportKpiData(
        label: 'TOTAL AGENTS',
        value: '${agents.length}',
        subtitle: 'active field agents',
        icon: Icons.groups_outlined,
        iconBg: const Color(0xFFDCEAFE),
        iconColor: AppColors.kInfo,
        valueColor: AppColors.kInfo,
      ),
      _ReportKpiData(
        label: 'TOTAL COLLECTED',
        value: formatIndianCurrency(totalSum),
        subtitle: '$totalCount ${totalCount == 1 ? 'collection' : 'collections'}',
        icon: Icons.account_balance_wallet_outlined,
        iconBg: const Color(0xFFDCFCE7),
        iconColor: AppColors.kSuccess,
        valueColor: AppColors.kSuccess,
      ),
      _ReportKpiData(
        label: 'ASSIGNED CUSTOMERS',
        value: '$totalAssigned',
        subtitle: 'across all agents',
        icon: Icons.people_alt_outlined,
        iconBg: const Color(0xFFEDE9FE),
        iconColor: const Color(0xFF7C3AED),
        valueColor: const Color(0xFF7C3AED),
      ),
      _ReportKpiData(
        label: 'AVG EFFICIENCY',
        value: '$avgEfficiency%',
        subtitle: '$totalOverdue overdue loans',
        icon: Icons.speed_rounded,
        iconBg: const Color(0xFFFEF3C7),
        iconColor: AppColors.kWarning,
        valueColor: AppColors.kWarning,
      ),
    ];

    final performanceCard = _SectionCard(
      icon: Icons.people_alt_outlined,
      iconColor: AppColors.kInfo,
      title: l10n.reportsAgentPerformanceTitle,
      count: agents.length,
      child: agents.isEmpty
          ? _EmptyMini(
              icon: Icons.people_alt_outlined,
              title: l10n.reportsNoAgentDataTitle,
              message: l10n.reportsNoAgentDataMessage,
            )
          : useTable
              ? _buildAgentTable(l10n, agents)
              : _buildAgentMobileList(agents),
    );

    final chartCard = _ChartCard(
      title: l10n.reportsCollectionsByAgentTitle,
      subtitle: l10n.reportsTotalAmountCollected,
      child: _SimpleBarChart(
          points: report.chart, valueFormatter: formatCompact),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportKpiGrid(items: kpis),
        const SizedBox(height: 16),
        if (twoColBody)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: performanceCard),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: chartCard),
            ],
          )
        else ...[
          performanceCard,
          const SizedBox(height: 16),
          chartCard,
        ],
      ],
    );
  }

  Widget _efficiencyPill(int efficiency) {
    final good = efficiency >= 50;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: good ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$efficiency%',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: good ? AppColors.kSuccess : AppColors.kWarning,
        ),
      ),
    );
  }

  Widget _buildAgentTable(
      AppLocalizations l10n, List<AgentPerformanceEntry> agents) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 46,
            dataRowMaxHeight: 56,
            columnSpacing: 24,
            headingTextStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.kTextMuted,
              letterSpacing: 0.3,
            ),
            dataTextStyle:
                const TextStyle(fontSize: 14, color: AppColors.kTextDark),
            columns: [
              DataColumn(label: Text(l10n.reportsColumnAgent)),
              DataColumn(label: Text(l10n.reportsColumnAssigned)),
              DataColumn(label: Text(l10n.reportsColumnCollected)),
              const DataColumn(label: Text('OVERDUE')),
              DataColumn(label: Text(l10n.reportsColumnEfficiency)),
            ],
            rows: agents
                .map(
                  (a) => DataRow(
                    cells: [
                      DataCell(Text(a.name,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text('${a.assigned}')),
                      DataCell(Text(
                        '${a.collCount} / ${formatIndianCurrency(a.collSum)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.kSuccess),
                      )),
                      DataCell(Text(
                        '${a.overdueLoans}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: a.overdueLoans > 0
                              ? AppColors.kDanger
                              : AppColors.kTextMuted,
                        ),
                      )),
                      DataCell(_efficiencyPill(a.efficiency)),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      );
    });
  }

  Widget _buildAgentMobileList(List<AgentPerformanceEntry> agents) {
    return Column(
      children: [
        for (var i = 0; i < agents.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: const Color(0xFFEDE9FE),
                  child: Text(
                    agents[i].name.isNotEmpty
                        ? agents[i].name[0].toUpperCase()
                        : 'A',
                    style: const TextStyle(
                      color: Color(0xFF7C3AED),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(agents[i].name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(
                        '${agents[i].assigned} customers · ${agents[i].overdueLoans} overdue',
                        style: const TextStyle(
                            color: AppColors.kTextMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatIndianCurrency(agents[i].collSum),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.kSuccess,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${agents[i].collCount} receipts  ',
                          style: const TextStyle(
                              color: AppColors.kTextMuted, fontSize: 11),
                        ),
                        _efficiencyPill(agents[i].efficiency),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard(
      {required this.title, required this.subtitle, required this.child});
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppGlass.decoration(context, radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.kTextDark)),
          Text(subtitle,
              style:
                  const TextStyle(fontSize: 12, color: AppColors.kTextMuted)),
          const SizedBox(height: 16),
          SizedBox(height: 180, width: double.infinity, child: child),
        ],
      ),
    );
  }
}

class _SimpleLineChart extends StatelessWidget {
  const _SimpleLineChart({required this.points});
  final List<MonthPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      final l10n = AppLocalizations.of(context);
      return Center(
          child: Text(l10n.reportsNoData,
              style: const TextStyle(color: AppColors.kTextMuted)));
    }
    return CustomPaint(
      painter: _LineChartPainter(points: points),
      child: Container(),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.points});
  final List<MonthPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    const bottomAxisHeight = 20.0;
    final chartHeight = size.height - bottomAxisHeight;
    final maxVal =
        points.map((p) => p.value).fold<double>(0, (a, b) => a > b ? a : b);
    final safeMax = maxVal <= 0 ? 1 : maxVal;
    final stepX =
        points.length > 1 ? size.width / (points.length - 1) : size.width;

    final linePath = Path();
    final fillPath = Path();
    final dotOffsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final x = stepX * i;
      final y = chartHeight - (points[i].value / safeMax) * chartHeight;
      dotOffsets.add(Offset(x, y));
      if (i == 0) {
        linePath.moveTo(x, y);
        fillPath.moveTo(x, chartHeight);
        fillPath.lineTo(x, y);
      } else {
        linePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(stepX * (points.length - 1), chartHeight);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppColors.kInfo.withValues(alpha: 0.25),
          AppColors.kInfo.withValues(alpha: 0.0)
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, chartHeight));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = AppColors.kInfo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, linePaint);

    final dotPaint = Paint()..color = AppColors.kInfo;
    for (final o in dotOffsets) {
      canvas.drawCircle(o, 3, dotPaint);
    }

    final basePaint = Paint()
      ..color = AppColors.kBorder
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(0, chartHeight), Offset(size.width, chartHeight), basePaint);

    const textStyle = TextStyle(color: AppColors.kTextMuted, fontSize: 10);
    double lastRight = -double.infinity;
    for (int i = 0; i < points.length; i++) {
      final tp = TextPainter(
        text: TextSpan(text: points[i].label, style: textStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout();

      final maxX = (size.width - tp.width).clamp(0.0, size.width);
      final x = (stepX * i - tp.width / 2).clamp(0.0, maxX).toDouble();
      if (i > 0 && i < points.length - 1 && x < lastRight + 6) {
        continue;
      }
      tp.paint(canvas, Offset(x, chartHeight + 4));
      lastRight = x + tp.width;
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.points != points;
}

class _SimpleBarChart extends StatelessWidget {
  const _SimpleBarChart({required this.points, required this.valueFormatter});
  final List<MonthPoint> points;
  final String Function(num) valueFormatter;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      final l10n = AppLocalizations.of(context);
      return Center(
          child: Text(l10n.reportsNoData,
              style: const TextStyle(color: AppColors.kTextMuted)));
    }
    final maxVal =
        points.map((p) => p.value).fold<double>(0, (a, b) => a > b ? a : b);
    final safeMax = maxVal <= 0 ? 1 : maxVal;

    return LayoutBuilder(
      builder: (context, constraints) {
        const minBarWidth = 60.0;
        final neededWidth = points.length * minBarWidth;
        final chartWidth = neededWidth > constraints.maxWidth
            ? neededWidth
            : constraints.maxWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: chartWidth,
            height: constraints.maxHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: points.map((p) {
                final heightFraction = (p.value / safeMax).clamp(0.02, 1.0);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            valueFormatter(p.value),
                            maxLines: 1,
                            style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.kTextMuted,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: heightFraction,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 36),
                                child: Container(
                                  decoration: const BoxDecoration(
                                    color: AppColors.kInfo,
                                    borderRadius: BorderRadius.vertical(
                                        top: Radius.circular(6)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          p.label,
                          style: const TextStyle(
                              fontSize: 10, color: AppColors.kTextMuted),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}
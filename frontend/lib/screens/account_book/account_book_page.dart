import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../routes/app_routes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_heading.dart';
import '../../theme/glass_toast.dart';
import '../../theme/confirm_dialog.dart';
import '../../models/account_ledger_model.dart';
import '../../services/account_ledger_service.dart';
import '../../l10n/generated/app_localizations.dart';
import 'calculator_entry_screen.dart';
import '../../theme/glass.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';
import 'account_book_excel_export.dart';

String localizedTabLabel(String key, AppLocalizations l10n) {
  switch (key) {
    case 'All Entries':
      return l10n.accountTabAllEntries;
    case 'Cash In Hand':
      return l10n.accountTabCashInHand;
    case 'Outstanding Lent':
      return l10n.accountTabOutstandingLent;
    default:
      return key;
  }
}

/// Module filter chip definitions — icon + the module key each row's
/// `module` field is matched against ('loan' | 'fund' | 'chit' | 'ledger').
class _ModuleFilterDef {
  final String key;
  final IconData icon;
  const _ModuleFilterDef(this.key, this.icon);
}

const List<_ModuleFilterDef> _moduleFilterDefs = [
  _ModuleFilterDef('all', Icons.apps_outlined),
  _ModuleFilterDef('loan', Icons.account_balance_outlined),
  _ModuleFilterDef('fund', Icons.account_balance_wallet_outlined),
  _ModuleFilterDef('chit', Icons.groups_2_outlined),
  _ModuleFilterDef('ledger', Icons.receipt_long_outlined),
];

String localizedModuleLabel(String key, AppLocalizations l10n) {
  switch (key) {
    case 'loan':
      return l10n.accountModuleLoans;
    case 'fund':
      return l10n.accountModuleFunds;
    case 'chit':
      return l10n.accountModuleChit;
    case 'ledger':
      return l10n.accountModuleCustom;
    default:
      return l10n.accountModuleAll;
  }
}

/// Accent color for a module's badge/chip — kept in one place so the
/// "Module" table column and the filter chips agree.
Color _moduleColor(String module) {
  switch (module) {
    case 'loan':
      return const Color(0xFF2563EB);
    case 'fund':
      return const Color(0xFF4F46E5);
    case 'chit':
      return const Color(0xFF7C3AED);
    default:
      return const Color(0xFFB45309);
  }
}

Color _moduleBackgroundColor(String module) {
  switch (module) {
    case 'loan':
      return const Color(0xFFEFF6FF);
    case 'fund':
      return const Color(0xFFEEF2FF);
    case 'chit':
      return const Color(0xFFF5F3FF);
    default:
      return const Color(0xFFFFFBEB);
  }
}

class AccountBookScreen extends StatefulWidget {
  const AccountBookScreen({super.key});

  @override
  State<AccountBookScreen> createState() => _AccountBookScreenState();
}

class _AccountBookScreenState extends State<AccountBookScreen> {
  final AccountLedgerService _service = AccountLedgerService();

  String _searchQuery = '';
  String _selectedTab = 'All Entries';
  final Set<String> _selectedModules = <String>{};
  final Set<String> _selectedCollectors = <String>{};
  final Set<String> _selectedTypes = <String>{};
  DateTime? _fromDateTime;
  DateTime? _toDateTime;
  String _datePreset = 'all';

  final List<String> _tabs = [
    'All Entries',
    'Cash In Hand',
    'Outstanding Lent',
  ];

  /// Every transaction loaded from the server, newest created first.
  /// Search, tabs, module filter and paging all work on this in memory.
  List<AccountLedgerEntry> _transactions = [];

  /// [_transactions] after search, tab and module — rebuilt only when one of
  /// those or the data changes, not on every redraw.
  List<AccountLedgerEntry> _filtered = const [];

  final Set<String> _selectedEntryIds = <String>{};
  bool _isLoading = true;

  /// True while the rows after the first chunk are still arriving.
  bool _isLoadingMore = false;
  String? _errorMessage;
  AccountLedgerSummary? _summary;
  bool _isSummaryLoading = true;
  String? _summaryError;

  // Paging. Only one page of rows is ever built: a DataTable lays out every
  // row it is given, and 500 at once is what made phones lag. 0 = All.
  static const List<int> _pageSizes = [25, 50, 100, 0];
  int _pageSize = 25;
  int _pageIndex = 0;
  int _loadSeq = 0;
  Timer? _searchDebounce;
  final TextEditingController _searchController = TextEditingController();
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _service.dispose();
    super.dispose();
  }

  // ==========================================
  // DATA LOADING
  // ==========================================
  Future<void> _loadEntries() async {
    final seq = ++_loadSeq;
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _errorMessage = null;
    });
    _refreshSummary();

    try {
      // The first chunk goes on screen as soon as it arrives; the rest of the
      // book keeps loading behind it.
      await _service.fetchAllTransactions(onChunk: (rows, done) {
        if (!mounted || seq != _loadSeq) return false;
        final entries = _newestFirst(rows);
        setState(() {
          _transactions = entries;
          if (done) {
            _selectedEntryIds.removeWhere((key) =>
                !entries.any((entry) => entry.selectionKey == key));
          }
          _isLoading = false;
          _isLoadingMore = !done;
          _refilter();
        });
        return true;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      final hadRows = _transactions.isNotEmpty && !_isLoading;
      setState(() {
        if (!hadRows) _errorMessage = e.toString();
        _isLoading = false;
        _isLoadingMore = false;
      });
      if (hadRows) {
        ToastService.show(
          title: 'Some transactions did not load',
          message: '${e.toString()} Tap refresh to try again.',
          type: ToastType.error,
        );
      }
    }
  }

  /// Newest created first — the order the book has always been shown in.
  /// Rows with the same time keep the server's order.
  static List<AccountLedgerEntry> _newestFirst(List<AccountLedgerEntry> rows) {
    final indexed = rows.indexed.toList();
    indexed.sort((a, b) {
      final aDate = a.$2.createdAt ?? DateTime(2000);
      final bDate = b.$2.createdAt ?? DateTime(2000);
      final byDate = bDate.compareTo(aDate);
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
    return [for (final (_, entry) in indexed) entry];
  }

  // Each row's searchable text, lower-cased once rather than per keystroke.
  static final Expando<String> _searchTextCache = Expando<String>();

  static String _searchTextOf(AccountLedgerEntry tx) {
    final collector = (tx.collector ?? '').trim();
    final loanNo = (tx.loanNumber ?? '').trim();
    return _searchTextCache[tx] ??= [
      tx.title,
      tx.category,
      tx.notes ?? '',
      if (loanNo.isNotEmpty) loanNo,
      if (collector.isNotEmpty) ...[
        collector,
        'collector:$collector',
        'collector: $collector',
      ],
      tx.module,
      tx.moduleLabel,
      tx.typeLabel,
      tx.displayDate,
    ].map((field) => field.toLowerCase()).join('\u0000');
  }

  /// Rebuilds [_filtered] from search, tab and module, and keeps the page in
  /// range. Call inside setState.
  void _refilter() {
    final terms = _searchQuery
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    _filtered = _transactions.where((tx) {
      if (terms.isNotEmpty) {
        final haystack = _searchTextOf(tx);
        for (final term in terms) {
          if (!haystack.contains(term)) return false;
        }
      }

      if (_selectedTab == 'Cash In Hand' && tx.section != 'Cash In Hand') {
        return false;
      }
      if (_selectedTab == 'Outstanding Lent' &&
          tx.section != 'Outstanding Lent') {
        return false;
      }

      if (_selectedModules.isNotEmpty &&
          !_selectedModules.contains(tx.module)) {
        return false;
      }

      if (_selectedCollectors.isNotEmpty) {
        final collector = (tx.collector ?? '').trim().toLowerCase();
        final matchesCollector = _selectedCollectors
            .any((selected) => selected.toLowerCase() == collector);
        if (!matchesCollector) return false;
      }

      if (_selectedTypes.isNotEmpty &&
          !_selectedTypes.contains(tx.entryType)) {
        return false;
      }

      if (_fromDateTime != null || _toDateTime != null) {
        final dt = tx.effectiveDateTime;
        if (dt == null) return false;
        if (_fromDateTime != null && dt.isBefore(_fromDateTime!)) return false;
        if (_toDateTime != null && dt.isAfter(_toDateTime!)) return false;
      }
      return true;
    }).toList();
    if (_pageIndex > _pageCount - 1) _pageIndex = _pageCount - 1;
  }

  List<String> get _collectorOptions {
    final seen = <String>{};
    for (final tx in _transactions) {
      final name = (tx.collector ?? '').trim();
      if (name.isNotEmpty) seen.add(name);
    }
    return seen.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  List<String> get _typeOptions {
    final seen = <String>{};
    for (final tx in _transactions) {
      if (tx.entryType.isNotEmpty) seen.add(tx.entryType);
    }
    for (final key in LedgerEntryType.labels.keys) {
      seen.add(key);
    }
    return seen.toList()
      ..sort((a, b) =>
          LedgerEntryType.labelFor(a).compareTo(LedgerEntryType.labelFor(b)));
  }

  int get _pageCount => _pageSize <= 0 || _filtered.isEmpty
      ? 1
      : (_filtered.length + _pageSize - 1) ~/ _pageSize;

  /// The rows on the current page — the only ones the table builds.
  List<AccountLedgerEntry> get _pageItems {
    if (_pageSize <= 0) return _filtered;
    final start = (_pageIndex * _pageSize).clamp(0, _filtered.length);
    final end = (start + _pageSize).clamp(0, _filtered.length);
    return _filtered.sublist(start, end);
  }

  void _goToPage(int index) {
    setState(() => _pageIndex = index);
  }

  void _changePageSize(int? size) {
    if (size == null || size == _pageSize) return;
    if (size <= 0 || _pageSize <= 0) {
      setState(() {
        _pageSize = size;
        _pageIndex = 0;
      });
      return;
    }
    // Stay on the page that holds the first row currently shown.
    final firstRow = _pageIndex * _pageSize;
    setState(() {
      _pageSize = size;
      _pageIndex = firstRow ~/ size;
    });
  }

  /// A new tab or module: start again from the first page.
  void _applyFilter(VoidCallback change) {
    setState(() {
      change();
      _pageIndex = 0;
      _refilter();
    });
  }

  void _onSearchChanged(String value) {
    _searchQuery = value;
    _searchDebounce?.cancel();
    // Filter once typing pauses, not on every keystroke.
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _pageIndex = 0;
        _refilter();
      });
    });
  }

  /// Puts a created or edited entry into the list without reloading it all.
  void _applySavedEntry(AccountLedgerEntry savedEntry) {
    setState(() {
      final idx = _transactions.indexWhere((t) => t.id == savedEntry.id);
      if (idx != -1) {
        _transactions[idx] = savedEntry;
      } else {
        _transactions.insert(0, savedEntry);
        _pageIndex = 0;
      }
      _refilter();
    });
  }

  Future<void> _refreshSummary() async {
    if (!mounted) return;
    setState(() {
      _isSummaryLoading = true;
      _summaryError = null;
    });

    try {
      final summary = await _service.fetchSummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _isSummaryLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _summaryError = e.toString();
        _isSummaryLoading = false;
      });
    }
  }

  List<AccountLedgerEntry> get _selectablePageItems =>
      _pageItems.where((tx) => tx.id.isNotEmpty).toList();

  bool get _allVisibleSelected {
    final selectable = _selectablePageItems;
    return selectable.isNotEmpty &&
        selectable
            .every((entry) => _selectedEntryIds.contains(entry.selectionKey));
  }

  void _toggleSelectAll() {
    setState(() {
      if (_allVisibleSelected) {
        _selectedEntryIds.removeAll(
            _selectablePageItems.map((entry) => entry.selectionKey));
      } else {
        _selectedEntryIds.addAll(
            _selectablePageItems.map((entry) => entry.selectionKey));
      }
    });
  }

  // Dynamic Button Label based on Active Tab
  String _addButtonLabel(AppLocalizations l10n) {
    if (_selectedTab == 'Cash In Hand') {
      return l10n.accountAddCashEntryButton;
    } else if (_selectedTab == 'Outstanding Lent') {
      return l10n.accountAddMoneyLentButton;
    }
    return l10n.accountAddEntryButton;
  }

  void _openCalculatorEntry() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => CalculatorQuickEntryScreen(
        service: _service,
        currentCashInHand: _summary?.cashInHand ?? 0,
        onSaved: (savedEntry) {
          _applySavedEntry(savedEntry);
          _refreshSummary();
          ToastService.show(
            title: 'Entry saved',
            message: 'Cash entry was added to the Account Book.',
            type: ToastType.success,
          );
        },
      ),
    ));
  }

  // ==========================================
  // CREATE / EDIT
  // ==========================================
  void _showAddEntryDialog({AccountLedgerEntry? existingEntry}) {
    final l10n = AppLocalizations.of(context);
    final defaultType = _selectedTab == 'Outstanding Lent'
        ? LedgerEntryType.moneyLent
        : LedgerEntryType.cashIn;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (context) => _buildGlobalSheetFrame(
        child: AddLedgerEntrySheet(
          service: _service,
          existingEntry: existingEntry,
          initialEntryType: defaultType,
          onSaved: (savedEntry) {
            _applySavedEntry(savedEntry);
            _refreshSummary();
            ToastService.show(
              title: existingEntry != null
                  ? l10n.accountEntryUpdatedTitle
                  : l10n.accountEntrySavedTitle,
              message: existingEntry != null
                  ? l10n.accountEntryUpdatedMessage
                  : l10n.accountEntrySavedMessage,
              type: ToastType.success,
            );
          },
        ),
      ),
    );
  }

// ==========================================
  // DELETE
  // ==========================================
  Future<void> _handleDelete(AccountLedgerEntry entry) async {
    // Replaced default showDialog with AppConfirmDialog
    final l10n = AppLocalizations.of(context);
    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: l10n.deleteEntry,
      message: l10n.accountDeleteConfirmMessage(entry.title),
      confirmLabel: l10n.delete,
      confirmButtonColor: AppColors.kDanger,
    );

    if (confirmed != true) return;

    final previous = List<AccountLedgerEntry>.from(_transactions);
    setState(() {
      _transactions.removeWhere((t) => t.id == entry.id);
      _refilter();
    });

    try {
      await _service.deleteTransactions([
        (table: entry.sourceTable, id: entry.id),
      ]);
      await _refreshSummary();
      if (!mounted) return;
      ToastService.show(
        title: l10n.accountEntryDeletedTitle,
        message: l10n.accountEntryDeletedMessage,
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _transactions = previous;
        _refilter();
      });
      ToastService.show(
        title: AppLocalizations.of(context).accountDeleteFailedTitle,
        message: e.toString(),
        type: ToastType.error,
      );
    }
  }

  Future<void> _handleDeleteSelected() async {
    final selected = _transactions
        .where((entry) => _selectedEntryIds.contains(entry.selectionKey))
        .toList();
    if (selected.isEmpty) return;

    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: 'Delete selected entries?',
      message:
          '${selected.length} selected account-book entries will be moved to the Recycle Bin.',
      confirmLabel: 'Delete all',
      confirmButtonColor: AppColors.kDanger,
    );
    if (confirmed != true) return;

    final previous = List<AccountLedgerEntry>.from(_transactions);
    setState(() {
      _transactions.removeWhere(
          (entry) => _selectedEntryIds.contains(entry.selectionKey));
      _selectedEntryIds.clear();
      _refilter();
    });

    try {
      await _service.deleteTransactions(selected
          .map((entry) => (table: entry.sourceTable, id: entry.id))
          .toList());
      await _refreshSummary();
      if (!mounted) return;
      ToastService.show(
        title: 'Entries deleted',
        message: 'Selected entries were moved to the Recycle Bin.',
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _transactions = previous;
        _refilter();
      });
      ToastService.show(
        title: AppLocalizations.of(context).accountDeleteFailedTitle,
        message: e.toString(),
        type: ToastType.error,
      );
    }
  }

  Widget _buildGlobalSheetFrame({required Widget child}) {
    final double keyboardPadding = MediaQuery.of(context).viewInsets.bottom;
    final double maxSheetHeight = MediaQuery.of(context).size.height * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardPadding),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 20,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppShell(
      currentRoute: AppRoutes.accountBook,
      title: l10n.accountBook,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 700;
          final horizontalPadding = isNarrow ? 12.0 : 24.0;

          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics()),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      horizontalPadding, 16, horizontalPadding, 0),
                  child: AppHeading(
                    eyebrow: l10n.phAccountBookEyebrow,
                    title: l10n.phAccountBookTitle,
                    subtitle: l10n.accountBookSubtitle,
                    bottomSpacing: 4,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      _buildNetBalanceSummary(l10n),
                      const SizedBox(height: 16),
                      _buildCashInHandCard(l10n),
                      const SizedBox(height: 16),
                      _buildOutstandingMoneyCard(l10n),
                      const SizedBox(height: 24),
                      _buildFilterAndControlCard(isNarrow, l10n),
                      const SizedBox(height: 16),
                      _buildModuleFilterRow(l10n),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildContentArea(isNarrow, l10n),
                const SizedBox(height: 32),
              ],
            ),
          );
        },
      ),
    );
  }

// ==========================================
// NET BALANCE SUMMARY CARD
// NOTE: these totals combine loan/chit/fund data from elsewhere in the app;
// only the "refresh" action here also re-syncs the ledger list below.
// ==========================================

  Widget _buildNetBalanceSummary(AppLocalizations l10n) {
    final summary = _summary;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.primary.withValues(alpha: 0.92),
              AppColors.kGoldDark.withValues(alpha: 0.92),
            ],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: AppColors.kGold.withOpacity(0.35),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ==========================================
            // HEADER
            // ==========================================
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.savings_outlined,
                      color: AppColors.kGoldLight,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.accountNetBalanceSummaryTitle,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(
                    Icons.refresh,
                    color: AppColors.kGoldLight,
                    size: 21,
                  ),
                  tooltip: 'Refresh',
                  onPressed: _loadEntries,
                ),
              ],
            ),

            const SizedBox(height: 4),

            const Text(
              'Overview of your current financial position',
              style: TextStyle(
                color: AppColors.kTextOnDarkMuted,
                fontSize: 12,
              ),
            ),

            const SizedBox(height: 16),

            // ==========================================
            // CASH IN HAND
            // ==========================================
            _buildDarkSummaryBox(
              l10n.accountCashInHandLabel,
              _summaryAmount(summary?.cashInHand),
            ),

            const SizedBox(height: 12),

            // ==========================================
            // OUTSTANDING MONEY LENT
            // ==========================================
            _buildDarkSummaryBox(
              l10n.accountOutstandingLabel,
              _summaryAmount(summary?.outstandingMoneyLent),
            ),

            const SizedBox(height: 16),

            // ==========================================
            // NET BALANCE
            // ==========================================
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.kGold.withOpacity(0.25),
                    AppColors.kGoldDark.withOpacity(0.15),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.kGold.withOpacity(0.5),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.emoji_events_outlined,
                            color: AppColors.kGoldLight,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            l10n.accountNetBalanceLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _summaryAmount(summary?.netBalance),
                        style: const TextStyle(
                          color: AppColors.gold50,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),

                  // ==========================================
                  // STATUS BADGE
                  // ==========================================
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: AppColors.kGold.withOpacity(0.35),
                      ),
                    ),
                    child: Text(
                      _isSummaryLoading
                          ? l10n.accountUpdatingBadge
                          : l10n.accountLiveBadge,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: AppColors.kGoldLight,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ==========================================
            // ERROR MESSAGE
            // ==========================================
            if (_summaryError != null) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    color: AppColors.kGoldLight,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.accountSummaryRefreshError(_summaryError!),
                      style: const TextStyle(
                        color: AppColors.kTextOnDarkMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDarkSummaryBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.kGold.withOpacity(0.28),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.kGold.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.account_balance_wallet_outlined,
              color: AppColors.kGoldLight,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.kTextOnDarkMuted,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    color: AppColors.gold50,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // CASH IN HAND CARD
  // ==========================================
  Widget _buildCashInHandCard(AppLocalizations l10n) {
    final summary = _summary;
    final hasFullStream =
        !_isLoading && !_isLoadingMore && _errorMessage == null;
    double? customCashDisplay = summary?.otherCashNet ?? summary?.customCashNet;
    String? customCashNote;

    if (hasFullStream) {
      var cashInCount = 0;
      var cashInTotal = 0.0;
      var officeExpenseTotal = 0.0;

      for (final tx in _transactions) {
        if (tx.sourceTable != 'account_ledger') continue;
        if ((tx.entryType == LedgerEntryType.cashIn ||
                tx.entryType == LedgerEntryType.capitalInjection) &&
            tx.module != 'chit') {
          cashInCount++;
          cashInTotal += tx.amount;
        } else if (tx.entryType == LedgerEntryType.officeExpense) {
          officeExpenseTotal += tx.amount;
        }
      }

      if (cashInCount > 0 || officeExpenseTotal > 0) {
        customCashDisplay = cashInTotal - officeExpenseTotal;
        final netFormatted = NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 2,
        ).format(customCashDisplay);
        final inFormatted = NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        ).format(cashInTotal);
        final expenseFormatted = NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        ).format(officeExpenseTotal);
        customCashNote =
            'Cash In ($cashInCount): $inFormatted − Office Expenses: $expenseFormatted • Net: $netFormatted';
      }
    }

    return _buildWhiteCard(
      title: localizedTabLabel('Cash In Hand', l10n),
      subtitle: l10n.accountCashInHandSubtitle,
      amount: _summaryAmount(summary?.cashInHand),
      accentColor: const Color(0xFF10B981),
      icon: Icons.account_balance_wallet_outlined,
      children: [
        _buildBreakdownItem(l10n.accountBreakdownLoanCollection,
            _summaryAmount(summary?.loanCollections), Colors.teal),
        _buildBreakdownItem(l10n.accountBreakdownFundDeposits,
            _summaryAmount(summary?.fundDeposits), Colors.purple),
        _buildBreakdownItem(l10n.accountBreakdownChitCollection,
            _summaryAmount(summary?.chitCollected), Colors.blue),
        _buildBreakdownItem(
          l10n.accountBreakdownCustomCashNet,
          _summaryAmount(customCashDisplay),
          Colors.orange,
          isPositive: (customCashDisplay ?? 0) >= 0,
          note: customCashNote,
        ),
      ],
    );
  }

  // ==========================================
  // OUTSTANDING MONEY CARD
  // ==========================================
  Widget _buildOutstandingMoneyCard(AppLocalizations l10n) {
    final summary = _summary;
    return _buildWhiteCard(
      title: l10n.accountOutstandingMoneyTitle,
      subtitle: l10n.accountOutstandingMoneySubtitle,
      amount: _summaryAmount(summary?.outstandingMoneyLent),
      accentColor: const Color(0xFF2563EB),
      icon: Icons.account_balance_outlined,
      children: [
        _buildBreakdownItem(l10n.accountBreakdownLoanOutstanding,
            _summaryAmount(summary?.totalLoanOutstanding), Colors.blue),
        _buildBreakdownItem(l10n.accountBreakdownChitPending,
            _summaryAmount(summary?.chitPendingAmount), Colors.indigo,
            note: l10n.accountBreakdownChitPendingNote),
        _buildBreakdownItem(l10n.accountBreakdownFundPending,
            _summaryAmount(summary?.fundPendingAmount), Colors.purple),
        _buildBreakdownItem(l10n.accountBreakdownCustomMoneyLent,
            _summaryAmount(summary?.customLentNet), Colors.orange),
      ],
    );
  }

  // Negative amounts (Cash In Hand and Net Balance are explicitly allowed to
  // go negative — see AccountLedger::getRealtimeSummary()) always carry a
  // minus sign so a shortfall reads as a shortfall. Positive amounts are
  // shown plain, with no "+" — only the negative case needs a sign at all.
  String _summaryAmount(double? amount) {
    if (_isSummaryLoading || amount == null) return '—';
    final formatted = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    ).format(amount.abs());
    return amount < 0 ? '-$formatted' : formatted;
  }

  Widget _buildWhiteCard({
    required String title,
    required String subtitle,
    required String amount,
    required Color accentColor,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppGlass.decoration(context, radius: 16, border: Border(left: BorderSide(color: accentColor, width: 4))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(icon, color: accentColor, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          Text(subtitle,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Text(amount,
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: accentColor)),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildBreakdownItem(String title, String amount, Color color,
      {bool isPositive = false, String? note}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.trip_origin, size: 10, color: color),
                  const SizedBox(width: 8),
                  Text(title,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87)),
                ],
              ),
              Text(amount,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isPositive ? Colors.green : Colors.black87)),
            ],
          ),
          // Explains why this line isn't part of the card's header total —
          // e.g. Chit Pending is future member contributions, not money the
          // business itself disbursed, so it's excluded from "money lent".
          if (note != null) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 18),
              child: Text(note,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.grey.shade500,
                      fontStyle: FontStyle.italic)),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // FILTER TABS & SEARCH BAR CONTAINER
  // ==========================================
  Widget _buildFilterAndControlCard(bool isNarrow, AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppGlass.decoration(context, radius: 16),
      child: Column(
        children: [
          // Filter Tabs Box
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF2F7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _tabs.map((tab) {
                  final isSelected = _selectedTab == tab;

                  IconData icon = Icons.menu_book_outlined;
                  if (tab.contains('Cash In Hand')) {
                    icon = Icons.account_balance_wallet_outlined;
                  } else if (tab.contains('Outstanding Lent')) {
                    icon = Icons.account_balance_outlined;
                  }

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      onTap: () {
                        if (_selectedTab != tab) {
                          _applyFilter(() => _selectedTab = tab);
                        }
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  )
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon,
                                size: 16,
                                color: isSelected
                                    ? const Color(0xFF1E293B)
                                    : Colors.black54),
                            const SizedBox(width: 8),
                            Text(
                              localizedTabLabel(tab, l10n),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFF1E293B)
                                    : Colors.black,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Search, Multi-Select Filters & Dynamic Add Entry Button
          _buildSearchAndAddControls(isNarrow, l10n),
          const SizedBox(height: 10),
          // Date & Time Filter Bar
          _buildDateTimeFilterBar(isNarrow),
        ],
      ),
    );
  }

  Widget _buildSearchAndAddControls(bool isNarrow, AppLocalizations l10n) {
    final searchField = TextField(
      controller: _searchController,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search, size: 20, color: Colors.black45),
        suffixIcon: _searchQuery.trim().isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18, color: Colors.black45),
                onPressed: () {
                  _searchController.clear();
                  _searchDebounce?.cancel();
                  setState(() {
                    _searchQuery = '';
                    _pageIndex = 0;
                    _refilter();
                  });
                },
              )
            : null,
        hintText: l10n.accountSearchHint,
        hintStyle: const TextStyle(fontSize: 13, color: Colors.black38),
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      onChanged: _onSearchChanged,
    );

    final addButton = ElevatedButton.icon(
      onPressed: () => _showAddEntryDialog(),
      icon: const Icon(Icons.add, size: 18, color: Colors.white),
      label: Text(
        _addButtonLabel(l10n),
        style: const TextStyle(
            color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: _selectedTab == 'Outstanding Lent'
            ? const Color(0xFF0284C7)
            : const Color(0xFFB8860B),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );

    final collectorPicker = AppDropdown<String>.multi(
      selectedValues: _selectedCollectors,
      dense: true,
      prefixIcon: Icons.person_search_outlined,
      allLabel: 'All Collectors',
      multiSummary: (count) => '$count Collectors',
      items: [
        for (final name in _collectorOptions)
          DropdownMenuItem(
            value: name,
            child: Text(name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onMultiChanged: (selected) => _applyFilter(() {
        _selectedCollectors
          ..clear()
          ..addAll(selected);
      }),
    );

    final typePicker = AppDropdown<String>.multi(
      selectedValues: _selectedTypes,
      dense: true,
      prefixIcon: Icons.tune_outlined,
      allLabel: 'All Types',
      multiSummary: (count) => '$count Types',
      items: [
        for (final type in _typeOptions)
          DropdownMenuItem(
            value: type,
            child: Text(LedgerEntryType.labelFor(type),
                overflow: TextOverflow.ellipsis),
          ),
      ],
      onMultiChanged: (selected) => _applyFilter(() {
        _selectedTypes
          ..clear()
          ..addAll(selected);
      }),
    );

    final exportButton = OutlinedButton.icon(
      onPressed: (_isLoading || _isExporting) ? null : _handleExportExcel,
      icon: _isExporting
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_outlined, size: 18),
      label: Text(
        l10n.reportsExportExcelButton,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF0F766E),
        side: const BorderSide(color: Color(0xFF0F766E)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackControls = isNarrow || constraints.maxWidth < 980;
        if (stackControls) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchField,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: collectorPicker),
                  const SizedBox(width: 8),
                  Expanded(child: typePicker),
                ],
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: exportButton),
                const SizedBox(width: 8),
                Expanded(child: addButton),
                if (_selectedEntryIds.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _buildBulkDeleteButton(),
                ],
              ]),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: searchField),
            const SizedBox(width: 10),
            SizedBox(width: 185, child: collectorPicker),
            const SizedBox(width: 10),
            SizedBox(width: 155, child: typePicker),
            const SizedBox(width: 10),
            exportButton,
            const SizedBox(width: 10),
            addButton,
            if (_selectedEntryIds.isNotEmpty) ...[
              const SizedBox(width: 8),
              _buildBulkDeleteButton(),
            ],
          ],
        );
      },
    );
  }

  Widget _buildDateTimeFilterBar(bool isNarrow) {
    final dtFmt = DateFormat('dd MMM yyyy, hh:mm a');
    final hasRange = _fromDateTime != null || _toDateTime != null;

    Widget presetChip(String key, String label) {
      final selected = _datePreset == key;
      return InkWell(
        onTap: () => _applyDatePreset(key),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color:
                selected ? const Color(0xFF1E293B) : const Color(0xFFEFF2F7),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : Colors.black87,
            ),
          ),
        ),
      );
    }

    Widget datePickerChip({
      required String placeholder,
      required DateTime? value,
      required VoidCallback onTap,
    }) {
      final active = value != null;
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFFFFBEB) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? const Color(0xFFB8860B) : Colors.grey.shade300,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 15,
                color: active ? const Color(0xFFB8860B) : Colors.black54,
              ),
              const SizedBox(width: 6),
              Text(
                active ? dtFmt.format(value) : placeholder,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? const Color(0xFF92400E) : Colors.black54,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        const Text(
          'Date & Time:',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.black54,
          ),
        ),
        presetChip('all', 'All Dates'),
        presetChip('today', 'Today'),
        presetChip('week', 'This Week'),
        presetChip('month', 'This Month'),
        datePickerChip(
          placeholder: 'From Date & Time',
          value: _fromDateTime,
          onTap: () => _pickDateTimeBoundary(isFrom: true),
        ),
        datePickerChip(
          placeholder: 'To Date & Time',
          value: _toDateTime,
          onTap: () => _pickDateTimeBoundary(isFrom: false),
        ),
        if (hasRange)
          TextButton.icon(
            onPressed: () => _applyDatePreset('all'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.clear, size: 15),
            label: const Text('Clear Dates', style: TextStyle(fontSize: 12)),
          ),
      ],
    );
  }

  void _applyDatePreset(String key) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day, 0, 0, 0);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    _applyFilter(() {
      _datePreset = key;
      switch (key) {
        case 'today':
          _fromDateTime = todayStart;
          _toDateTime = todayEnd;
          break;
        case 'week':
          _fromDateTime =
              todayStart.subtract(Duration(days: todayStart.weekday % 7));
          _toDateTime = todayEnd;
          break;
        case 'month':
          _fromDateTime = DateTime(now.year, now.month, 1, 0, 0, 0);
          _toDateTime = todayEnd;
          break;
        default:
          _fromDateTime = null;
          _toDateTime = null;
          break;
      }
    });
  }

  Future<void> _pickDateTimeBoundary({required bool isFrom}) async {
    final now = DateTime.now();
    final initial = isFrom
        ? (_fromDateTime ?? DateTime(now.year, now.month, now.day, 0, 0))
        : (_toDateTime ?? DateTime(now.year, now.month, now.day, 23, 59));
    final picked = await AppDateTimePicker.show(
      context: context,
      initial: initial,
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
      mode: AppDateTimeMode.dateTime,
      minuteStep: 1,
      title: isFrom ? 'From Date & Time' : 'To Date & Time',
    );
    if (picked == null || !mounted) return;
    _applyFilter(() {
      _datePreset = 'custom';
      if (isFrom) {
        _fromDateTime = DateTime(
            picked.year, picked.month, picked.day, picked.hour, picked.minute);
      } else {
        _toDateTime = DateTime(picked.year, picked.month, picked.day,
            picked.hour, picked.minute, 59);
      }
    });
  }

  Future<void> _handleExportExcel() async {
    final l10n = AppLocalizations.of(context);
    final rowsToExport = List<AccountLedgerEntry>.from(_filtered);
    if (rowsToExport.isEmpty) {
      ToastService.show(
        title: 'Nothing to export',
        message: 'No Account Book entries match the current filters.',
        type: ToastType.warning,
      );
      return;
    }

    setState(() => _isExporting = true);
    try {
      final savedPath = await exportAccountBookToExcel(
        entries: rowsToExport,
        selectedTab: _selectedTab,
        selectedModules: _selectedModules,
        selectedCollectors: _selectedCollectors,
        selectedTypes: _selectedTypes,
        fromDateTime: _fromDateTime,
        toDateTime: _toDateTime,
        searchQuery: _searchQuery,
      );
      if (!mounted) return;
      final suffix = savedPath != null && savedPath.isNotEmpty
          ? ' ($savedPath)'
          : '';
      ToastService.show(
        title: l10n.reportsExportCompleteTitle,
        message:
            'Downloaded ${rowsToExport.length} filtered entr${rowsToExport.length == 1 ? 'y' : 'ies'}$suffix',
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      ToastService.show(
        title: l10n.reportsExportFailedTitle,
        message: e.toString(),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Widget _buildBulkDeleteButton() {
    return IconButton.filled(
      onPressed: _handleDeleteSelected,
      tooltip: 'Delete selected entries',
      style: IconButton.styleFrom(backgroundColor: AppColors.kDanger),
      icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white),
    );
  }

  // ==========================================
  // MODULE FILTER ROW — All Modules / Loans / Funds / Chit Groups / Custom
  // ==========================================
  Widget _buildModuleFilterRow(AppLocalizations l10n) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(
          l10n.accountFilterModuleLabel,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.black54,
          ),
        ),
        for (final def in _moduleFilterDefs) _buildModuleChip(def, l10n),
      ],
    );
  }

  Widget _buildModuleChip(_ModuleFilterDef def, AppLocalizations l10n) {
    final isSelected = def.key == 'all'
        ? _selectedModules.isEmpty
        : _selectedModules.contains(def.key);
    return InkWell(
      onTap: () {
        _applyFilter(() {
          if (def.key == 'all') {
            _selectedModules.clear();
          } else if (_selectedModules.contains(def.key)) {
            _selectedModules.remove(def.key);
          } else {
            _selectedModules.add(def.key);
          }
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF1E293B) : const Color(0xFFEFF2F7),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(def.icon,
                size: 15, color: isSelected ? Colors.white : Colors.black54),
            const SizedBox(width: 6),
            Text(
              localizedModuleLabel(def.key, l10n),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isSelected ? Colors.white : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // TABLE / LOADING / ERROR / EMPTY STATE AREA
  // ==========================================
  Widget _buildContentArea(bool isNarrow, AppLocalizations l10n) {
    final horizontalPadding = isNarrow ? 12.0 : 24.0;

    if (_isLoading) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 48),
          decoration: AppGlass.decoration(context, radius: 16),
          child: const Center(child: AppLoader()),
        ),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
          decoration: AppGlass.decoration(context, radius: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline,
                  size: 36, color: Colors.redAccent),
              const SizedBox(height: 12),
              Text(
                l10n.accountLoadFailedTitle,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadEntries,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    final list = _pageItems;

    if (list.isEmpty) {
      final hasFilter = _transactions.isNotEmpty &&
          (_searchQuery.trim().isNotEmpty ||
              _selectedTab != 'All Entries' ||
              _selectedModules.isNotEmpty ||
              _selectedCollectors.isNotEmpty ||
              _selectedTypes.isNotEmpty ||
              _fromDateTime != null ||
              _toDateTime != null);
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
          decoration: AppGlass.decoration(context, radius: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  hasFilter
                      ? Icons.search_off_outlined
                      : Icons.menu_book_outlined,
                  size: 36,
                  color: const Color(0xFF6366F1),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                hasFilter
                    ? 'No Matching Entries'
                    : l10n.accountEmptyStateTitle,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasFilter
                    ? (_searchQuery.trim().isNotEmpty
                        ? 'No entries matched "${_searchQuery.trim()}". Check the spelling (e.g. "Ragul") or clear filters.'
                        : 'No entries matched the selected tab/module filters.')
                    : l10n.accountEmptyStateBody,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12, color: Colors.black54, height: 1.4),
              ),
              if (hasFilter) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    _searchController.clear();
                    _searchDebounce?.cancel();
                    setState(() {
                      _searchQuery = '';
                      _selectedTab = 'All Entries';
                      _selectedModules.clear();
                      _selectedCollectors.clear();
                      _selectedTypes.clear();
                      _fromDateTime = null;
                      _toDateTime = null;
                      _datePreset = 'all';
                      _pageIndex = 0;
                      _refilter();
                    });
                  },
                  icon: const Icon(Icons.clear, size: 16),
                  label: const Text('Clear Filters'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return _buildTransactionsTable(isNarrow, list, l10n);
  }

  Widget _buildTransactionsTable(
      bool isNarrow, List<AccountLedgerEntry> items, AppLocalizations l10n) {
    final table = DataTable(
      showCheckboxColumn: true,
      onSelectAll: (_) => _toggleSelectAll(),
      columnSpacing: isNarrow ? 20 : 32,
      horizontalMargin: 24,
      headingRowColor: WidgetStateProperty.all(AppGlass.subtleFill(context)),
      dataRowMinHeight: 60,
      // Rows size to whatever the fetched row actually needs. A fixed cap
      // clipped the entries whose title wraps to two lines AND carry two
      // lines of reference notes — about 72px of content in a 68px row.
      dataRowMaxHeight: double.infinity,
      headingTextStyle: const TextStyle(
        color: Colors.black54,
        fontWeight: FontWeight.bold,
        fontSize: 12,
      ),
      columns: [
        DataColumn(label: Text(l10n.accountColDate)),
        DataColumn(label: Text(l10n.accountColTitleReference)),
        DataColumn(label: Text(l10n.accountColModule)),
        DataColumn(label: Text(l10n.accountColCategory)),
        DataColumn(label: Text(l10n.accountColSection)),
        DataColumn(label: Text(l10n.accountColType)),
        DataColumn(label: Text(l10n.accountColAmount)),
        DataColumn(label: Text(l10n.accountColStatusActions)),
      ],
      rows: items.map((tx) {
        return DataRow(
          selected: _selectedEntryIds.contains(tx.selectionKey),
          onSelectChanged: tx.id.isNotEmpty
              ? (selected) => setState(() {
                    if (selected == true) {
                      _selectedEntryIds.add(tx.selectionKey);
                    } else {
                      _selectedEntryIds.remove(tx.selectionKey);
                    }
                  })
              : null,
          cells: [
            DataCell(Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tx.displayDate,
                    style:
                        const TextStyle(color: Colors.black54, fontSize: 13)),
                if (tx.displayTime.isNotEmpty)
                  Text(tx.displayTime,
                      style: const TextStyle(
                          color: Colors.black38, fontSize: 11)),
              ],
            )),
            DataCell(Container(
              width: 240,
              // DataTable pads cells horizontally only, so a row sized to its
              // content would otherwise run edge to edge. This keeps the gap
              // above and below even, whether the entry needs one line or four.
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Colors.black87),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if ((tx.notes ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      tx.notes!,
                      style: const TextStyle(
                          fontSize: 11.5, color: Colors.black45),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            )),
            DataCell(Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _moduleBackgroundColor(tx.module),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _moduleColor(tx.module), width: 1),
              ),
              child: Text(
                tx.moduleLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: _moduleColor(tx.module),
                ),
              ),
            )),
            DataCell(Text(tx.category,
                style: const TextStyle(color: Colors.black, fontSize: 13))),
            DataCell(Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  tx.section == 'Cash In Hand'
                      ? Icons.account_balance_wallet_outlined
                      : Icons.account_balance_outlined,
                  size: 14,
                  color: tx.section == 'Cash In Hand'
                      ? const Color(0xFF10B981)
                      : const Color(0xFF2563EB),
                ),
                const SizedBox(width: 4),
                Text(
                  localizedTabLabel(tx.section, l10n),
                  style: TextStyle(
                    fontSize: 13,
                    color: tx.section == 'Cash In Hand'
                        ? const Color(0xFF10B981)
                        : const Color(0xFF2563EB),
                  ),
                ),
              ],
            )),
            DataCell(Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                tx.typeLabel.toUpperCase(),
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF15803D)),
              ),
            )),
            DataCell(Text(
              tx.displayAmount,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: tx.isPositive ? const Color(0xFF16A34A) : Colors.red,
              ),
            )),
            DataCell(
              tx.isCustom
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          color: Colors.black54,
                          onPressed: () =>
                              _showAddEntryDialog(existingEntry: tx),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          color: const Color(0xFFEF4444),
                          onPressed: () => _handleDelete(tx),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFF16A34A)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_circle_outline,
                                  size: 13, color: Color(0xFF16A34A)),
                              const SizedBox(width: 4),
                              Text(
                                l10n.accountLiveSyncedBadge,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF16A34A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          color: const Color(0xFFEF4444),
                          onPressed: () => _handleDelete(tx),
                        ),
                      ],
                    ),
            ),
          ],
        );
      }).toList(),
    );

    final scrollController = ScrollController();

    return Card(
      margin: EdgeInsets.symmetric(horizontal: isNarrow ? 12.0 : 24.0),
      color: AppGlass.fill(context),
      elevation: 0,
      shape: AppGlass.cardShape(context, radius: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Thin bar while the rest of the book is still loading behind the
          // rows already shown.
          SizedBox(
            height: 3,
            child: _isLoadingMore
                ? const LinearProgressIndicator(
                    color: Color(0xFFB8860B),
                    backgroundColor: Color(0xFFFDF6E3),
                  )
                : null,
          ),
          Scrollbar(
            controller: scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: isNarrow ? 760 : 980),
                child: table,
              ),
            ),
          ),
          _buildFilteredTotalsBar(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: _buildPager(items.length, l10n),
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredTotalsBar() {
    var totalInflow = 0.0;
    var totalOutflow = 0.0;
    for (final tx in _filtered) {
      if (tx.isPositive) {
        totalInflow += tx.amount;
      } else {
        totalOutflow += tx.amount;
      }
    }
    final netTotal = totalInflow - totalOutflow;
    final fmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    );
    String signedFmt(double v) =>
        '${v < 0 ? '-' : ''}${fmt.format(v.abs())}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F3),
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.summarize_outlined,
                  size: 16, color: Color(0xFFB8860B)),
              const SizedBox(width: 6),
              Text(
                'Filtered Total (${_filtered.length} ${_filtered.length == 1 ? 'entry' : 'entries'})',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Inflow: + ${fmt.format(totalInflow)}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF16A34A),
                ),
              ),
              Text(
                'Outflow: - ${fmt.format(totalOutflow)}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFDC2626),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: netTotal >= 0
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Total: ${signedFmt(netTotal)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: netTotal >= 0
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB91C1C),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Showing 51-100 of 1,234" plus rows-per-page and page navigation.
  Widget _buildPager(int shownCount, AppLocalizations l10n) {
    final firstRow = _pageSize <= 0 ? 0 : _pageIndex * _pageSize;
    final total = _filtered.length;
    final canGoBack = _pageSize > 0 && _pageIndex > 0;
    final canGoForward = _pageSize > 0 && _pageIndex < _pageCount - 1;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Text(
          l10n.accountShowingCount(
            total == 0 ? 0 : firstRow + 1,
            firstRow + shownCount,
            total,
          ),
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        if (_isLoadingMore)
          Text(
            'Loading all transactions… ${_transactions.length} so far',
            style: const TextStyle(fontSize: 12, color: Color(0xFFB8860B)),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.table_rows_outlined,
                size: 16, color: Colors.black45),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Rows per page',
              child: SizedBox(
                width: 84,
                child: AppDropdown<int>(
                  dense: true,
                  value: _pageSize,
                  items: [
                    for (final size in _pageSizes)
                      DropdownMenuItem(
                        value: size,
                        child: Text(size == 0 ? 'All' : '$size'),
                      ),
                  ],
                  onChanged: _changePageSize,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _pagerButton(Icons.first_page, 'First page',
                canGoBack ? () => _goToPage(0) : null),
            _pagerButton(Icons.chevron_left, 'Previous page',
                canGoBack ? () => _goToPage(_pageIndex - 1) : null),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '${_pageIndex + 1} / $_pageCount',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ),
            _pagerButton(Icons.chevron_right, 'Next page',
                canGoForward ? () => _goToPage(_pageIndex + 1) : null),
            _pagerButton(Icons.last_page, 'Last page',
                canGoForward ? () => _goToPage(_pageCount - 1) : null),
          ],
        ),
      ],
    );
  }

  Widget _pagerButton(IconData icon, String tooltip, VoidCallback? onPressed) {
    return IconButton(
      icon: Icon(icon, size: 20),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      color: Colors.black87,
      onPressed: onPressed,
    );
  }
}

// ==========================================
// ADD / EDIT LEDGER ENTRY SHEET FORM
// ==========================================
class AddLedgerEntrySheet extends StatefulWidget {
  final AccountLedgerService service;
  final AccountLedgerEntry? existingEntry;
  final String initialEntryType;
  final ValueChanged<AccountLedgerEntry> onSaved;

  const AddLedgerEntrySheet({
    super.key,
    required this.service,
    required this.initialEntryType,
    required this.onSaved,
    this.existingEntry,
  });

  @override
  State<AddLedgerEntrySheet> createState() => _AddLedgerEntrySheetState();
}

class _AddLedgerEntrySheetState extends State<AddLedgerEntrySheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _categoryController;
  late final TextEditingController _dateController;
  late final TextEditingController _notesController;

  late String _selectedEntryType;
  bool _isSaving = false;

  bool get _isEditMode => widget.existingEntry != null;

  // ---- Quick Calculator (shown only in Edit mode) ----
  bool _showCalculator = false;
  String _calcDisplay = '0';
  String _calcExpression = '';
  double _calcAccumulator = 0;
  String? _calcPendingOperator;
  bool _calcWaitingForOperand = false;
  bool _calcJustEvaluated = false;

  /// The calculator's amount box, which can also be typed into directly.
  final TextEditingController _calcDisplayController =
      TextEditingController(text: '0');
  final FocusNode _calcFocusNode = FocusNode();

  double get _calcValue => double.tryParse(_calcDisplay) ?? 0;

  /// What the preview line shows: the running expression plus whatever is
  /// currently on the display (e.g. "10 +" while typing → "10 + 10" once
  /// the second number is entered → "10 + 10 =" after equals).
  String get _calcPreview =>
      _calcExpression.isEmpty ? _calcDisplay : '$_calcExpression $_calcDisplay';

  @override
  void initState() {
    super.initState();
    final existing = widget.existingEntry;

    _titleController = TextEditingController(text: existing?.title ?? '');
    _amountController = TextEditingController(
      text: existing == null ? '' : existing.amount.toStringAsFixed(2),
    );
    if (existing != null) {
      _calcDisplay = _formatCalcResult(existing.amount);
      _calcDisplayController.text = _calcDisplay;
    }
    // Redraw so the amount box's border shows when it is being edited.
    _calcFocusNode.addListener(() {
      if (mounted) setState(() {});
    });
    _categoryController =
        TextEditingController(text: existing?.category ?? 'Capital');
    _dateController = TextEditingController(
      text: _formatForField(existing?.entryDate ?? DateTime.now()),
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _selectedEntryType = existing?.entryType ?? widget.initialEntryType;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _categoryController.dispose();
    _dateController.dispose();
    _notesController.dispose();
    _calcDisplayController.dispose();
    _calcFocusNode.dispose();
    super.dispose();
  }

  String _formatForField(DateTime date) =>
      DateFormat('dd/MM/yyyy').format(date);

  DateTime? _parseField(String value) {
    final parts = value.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    try {
      return DateTime(year, month, day);
    } catch (_) {
      return null;
    }
  }

  String _formatCalcResult(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e12) {
      return v.toInt().toString();
    }
    return v
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  double _calcOp(double a, double b, String op) {
    switch (op) {
      case '+':
        return a + b;
      case '−':
        return a - b;
      case '×':
        return a * b;
      case '÷':
        return b == 0 ? 0 : a / b;
      default:
        return b;
    }
  }

  /// Mirrors [_calcDisplay] into the Amount field and the calculator's own
  /// amount box.
  void _syncCalcFields() {
    _amountController.text = _calcDisplay;
    if (_calcDisplayController.text != _calcDisplay) {
      _calcDisplayController.value = TextEditingValue(
        text: _calcDisplay,
        selection: TextSelection.collapsed(offset: _calcDisplay.length),
      );
    }
  }

  /// Tapping the amount box selects the number when it isn't one being
  /// typed (a result after "=", or the first number after an operator), so
  /// typing replaces it — the same as pressing a digit key would.
  void _calcFocusDisplay() {
    _calcFocusNode.requestFocus();
    if (_calcJustEvaluated || _calcWaitingForOperand) {
      _calcDisplayController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _calcDisplayController.text.length,
      );
    }
  }

  /// The amount box was edited by typing.
  void _calcTyped(String raw) {
    // Digits and one decimal point; no leading zeros.
    var text = raw.replaceAll(RegExp(r'[^0-9.]'), '');
    final dot = text.indexOf('.');
    if (dot != -1) {
      text = text.substring(0, dot + 1) +
          text.substring(dot + 1).replaceAll('.', '');
    }
    text = text.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (text.startsWith('.')) text = '0$text';

    setState(() {
      if (_calcJustEvaluated) {
        // Editing a result starts a new calculation from it.
        _calcExpression = '';
        _calcAccumulator = 0;
        _calcPendingOperator = null;
        _calcJustEvaluated = false;
      }
      _calcWaitingForOperand = false;
      _calcDisplay = text.isEmpty ? '0' : text;
      _syncCalcFields();
    });
  }

  /// ⌫ — removes the last digit of the number on the display.
  void _calcBackspace() {
    // Right after an operator nothing has been typed yet for the second
    // number, so there is nothing to remove.
    if (_calcWaitingForOperand && !_calcJustEvaluated) return;
    setState(() {
      if (_calcJustEvaluated) {
        // Trimming a result starts a new calculation from it.
        _calcExpression = '';
        _calcAccumulator = 0;
        _calcPendingOperator = null;
        _calcJustEvaluated = false;
        _calcWaitingForOperand = false;
      }
      final trimmed = _calcDisplay.length > 1
          ? _calcDisplay.substring(0, _calcDisplay.length - 1)
          : '';
      _calcDisplay = (trimmed.isEmpty || trimmed == '-') ? '0' : trimmed;
      _syncCalcFields();
    });
  }

  void _calcInputDigit(String digit) {
    setState(() {
      if (_calcJustEvaluated) {
        _calcExpression = '';
        _calcAccumulator = 0;
        _calcPendingOperator = null;
        _calcJustEvaluated = false;
        _calcDisplay = digit;
        _calcWaitingForOperand = false;
      } else if (_calcWaitingForOperand) {
        _calcDisplay = digit;
        _calcWaitingForOperand = false;
      } else {
        _calcDisplay = _calcDisplay == '0' ? digit : '$_calcDisplay$digit';
      }
      _syncCalcFields();
    });
  }

  void _calcInputDecimal() {
    setState(() {
      if (_calcJustEvaluated) {
        _calcExpression = '';
        _calcAccumulator = 0;
        _calcPendingOperator = null;
        _calcJustEvaluated = false;
        _calcDisplay = '0.';
        _calcWaitingForOperand = false;
      } else if (_calcWaitingForOperand) {
        _calcDisplay = '0.';
        _calcWaitingForOperand = false;
      } else if (!_calcDisplay.contains('.')) {
        _calcDisplay = '$_calcDisplay.';
      }
      _syncCalcFields();
    });
  }

  void _calcClear() {
    setState(() {
      _calcDisplay = '0';
      _calcExpression = '';
      _calcAccumulator = 0;
      _calcPendingOperator = null;
      _calcWaitingForOperand = false;
      _calcJustEvaluated = false;
      _syncCalcFields();
    });
  }

  void _calcOperator(String op) {
    final input = _calcValue;
    setState(() {
      if (_calcPendingOperator != null && !_calcWaitingForOperand) {
        _calcAccumulator =
            _calcOp(_calcAccumulator, input, _calcPendingOperator!);
        _calcDisplay = _formatCalcResult(_calcAccumulator);
      } else {
        _calcAccumulator = input;
      }
      _calcExpression = '${_formatCalcResult(_calcAccumulator)} $op';
      _calcPendingOperator = op;
      _calcWaitingForOperand = true;
      _calcJustEvaluated = false;
      _syncCalcFields();
    });
  }

  void _calcEquals() {
    if (_calcPendingOperator == null) return;
    final input = _calcValue;
    final fullExpression = '$_calcExpression $_calcDisplay';
    final result = _calcOp(_calcAccumulator, input, _calcPendingOperator!);
    setState(() {
      _calcExpression = '$fullExpression =';
      _calcDisplay = _formatCalcResult(result);
      _calcAccumulator = result;
      _calcPendingOperator = null;
      _calcWaitingForOperand = true;
      _calcJustEvaluated = true;
      _syncCalcFields();
    });
  }

  // Open Down-to-Up Stylish Custom Dropdown Sheet
  void _openEntryTypePicker() {
    final l10n = AppLocalizations.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF4A4A4A), // Dark Grey backdrop as shown in image
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Group 1: Cash In Hand
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    localizedTabLabel('Cash In Hand', l10n),
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                _buildPickerOption(LedgerEntryType.cashIn),
                _buildPickerOption(LedgerEntryType.capitalInjection),
                _buildPickerOption(LedgerEntryType.officeExpense),
                _buildPickerOption(LedgerEntryType.cashOut),

                const SizedBox(height: 12),

                // Group 2: Outstanding Lent
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    localizedTabLabel('Outstanding Lent', l10n),
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                _buildPickerOption(LedgerEntryType.moneyLent),
                _buildPickerOption(LedgerEntryType.activeDebtAdjustment),
                _buildPickerOption(LedgerEntryType.overdueDebtAdjustment),
                _buildPickerOption(LedgerEntryType.debtRecovered),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPickerOption(String typeCode) {
    final isSelected = _selectedEntryType == typeCode;
    return InkWell(
      onTap: () {
        setState(() => _selectedEntryType = typeCode);
        Navigator.pop(context);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: isSelected
                  ? const Icon(Icons.check, color: Colors.white, size: 20)
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                LedgerEntryType.labelFor(typeCode),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    final l10n = AppLocalizations.of(context);
    if (_titleController.text.trim().isEmpty) {
      ToastService.show(
        title: l10n.accountMissingTitleTitle,
        message: l10n.accountMissingTitleMessage,
        type: ToastType.error,
      );
      return;
    }

    final parsedDate = _parseField(_dateController.text);
    if (_dateController.text.trim().isNotEmpty && parsedDate == null) {
      ToastService.show(
        title: l10n.accountInvalidDateTitle,
        message: l10n.accountInvalidDateMessage,
        type: ToastType.error,
      );
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;

    final entry = AccountLedgerEntry(
      id: widget.existingEntry?.id ?? '',
      entryType: _selectedEntryType,
      title: _titleController.text.trim(),
      amount: amount,
      category: _categoryController.text.trim().isEmpty
          ? 'General'
          : _categoryController.text.trim(),
      entryDate: parsedDate,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
    );

    setState(() => _isSaving = true);

    try {
      final saved = _isEditMode
          ? await widget.service.updateEntry(entry)
          : await widget.service.createEntry(entry);

      widget.onSaved(saved);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      ToastService.show(
        title: _isEditMode
            ? l10n.accountUpdateFailedTitle
            : l10n.accountSaveFailedTitle,
        message: e.toString(),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isEditMode
                    ? l10n.accountEditEntryTitle
                    : l10n.accountAddEntryTitle,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close, color: Colors.black45),
                onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Title
          _buildLabel(l10n.accountEntryTitleLabel),
          const SizedBox(height: 6),
          TextField(
            controller: _titleController,
            enabled: !_isSaving,
            decoration: _inputDecoration(l10n.accountEntryTitleHint),
          ),
          const SizedBox(height: 16),

          // Responsive Row for Type & Amount
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 500;
              final typeField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildLabel(l10n.accountEntryTypeLabel),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _isSaving ? null : _openEntryTypePicker,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              LedgerEntryType.labelFor(_selectedEntryType),
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.black87),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.unfold_more,
                              size: 18, color: Colors.black54),
                        ],
                      ),
                    ),
                  ),
                ],
              );

              final amountField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildLabel(l10n.accountAmountLabel),
                      if (_isEditMode)
                        InkWell(
                          onTap: () => setState(
                              () => _showCalculator = !_showCalculator),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _showCalculator
                                      ? Icons.calculate
                                      : Icons.calculate_outlined,
                                  size: 13,
                                  color: const Color(0xFFB8860B),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _showCalculator
                                      ? 'Hide calculator'
                                      : 'Show calculator',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFB8860B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _amountController,
                    enabled: !_isSaving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: _inputDecoration(l10n.accountAmountHint),
                  ),
                ],
              );

              if (isNarrow) {
                return Column(
                  children: [
                    typeField,
                    const SizedBox(height: 16),
                    amountField,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: typeField),
                  const SizedBox(width: 16),
                  Expanded(child: amountField),
                ],
              );
            },
          ),

          if (_isEditMode && _showCalculator) ...[
            const SizedBox(height: 12),
            _buildQuickCalculator(),
          ],
          const SizedBox(height: 16),

          // Responsive Row for Category & Date

          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 500;
              final catField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildLabel(l10n.accountCategoryLabel),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _categoryController,
                    enabled: !_isSaving,
                    decoration: _inputDecoration(''),
                  ),
                ],
              );

              final dateField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildLabel(l10n.accountEntryDateLabel),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _dateController,
                    enabled: !_isSaving,
                    decoration: _inputDecoration(l10n.accountEntryDateHint),
                  ),
                ],
              );

              if (isNarrow) {
                return Column(
                  children: [
                    catField,
                    const SizedBox(height: 16),
                    dateField,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: catField),
                  const SizedBox(width: 16),
                  Expanded(child: dateField),
                ],
              );
            },
          ),

          const SizedBox(height: 16),

          // Notes
          _buildLabel(l10n.accountNotesLabel),
          const SizedBox(height: 6),
          TextField(
            controller: _notesController,
            enabled: !_isSaving,
            maxLines: 3,
            decoration: _inputDecoration(l10n.accountNotesHint),
          ),

          const SizedBox(height: 24),

          // Action Buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: _isSaving ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  side: BorderSide(color: Colors.grey.shade300),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  l10n.cancel,
                  style: const TextStyle(color: Colors.black87),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _handleSave,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline,
                        size: 18, color: Colors.white),
                label: Text(
                  _isEditMode
                      ? l10n.accountUpdateEntryButton
                      : l10n.accountSaveEntryButton,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC2A675), // Gold/Tan tone
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.bold,
        color: Colors.black54,
      ),
    );
  }

  Widget _buildQuickCalculator() {
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.calculate_outlined,
                      size: 14, color: Color(0xFFB8860B)),
                  SizedBox(width: 6),
                  Text(
                    'Quick Calculator',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.black54),
                  ),
                ],
              ),
              InkWell(
                onTap: _calcClear,
                child: const Text(
                  'Clear',
                  style: TextStyle(fontSize: 11, color: Color(0xFFB8860B)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Expression preview: shows each key press, e.g. "10 + 10" then
          // "10 + 10 =" once equals is pressed.
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              _calcPreview,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          // Amount box: tap to type the amount, ⌫ removes the last digit.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _calcFocusNode.hasFocus
                    ? const Color(0xFFB8860B)
                    : Colors.grey.shade300,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    // The whole box, not just the digits, opens editing.
                    behavior: HitTestBehavior.opaque,
                    onTap: _calcFocusDisplay,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const Text('₹ ', style: _calcDisplayStyle),
                        Flexible(
                          child: IntrinsicWidth(
                            child: TextField(
                              controller: _calcDisplayController,
                              focusNode: _calcFocusNode,
                              enabled: !_isSaving,
                              textAlign: TextAlign.right,
                              style: _calcDisplayStyle,
                              // cursorColor: const Color(0xFFB8860B),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.]')),
                              ],
                              // Every border spelled out: left null, the app
                              // theme's rounded input borders draw an outline
                              // around the number.
                              decoration: const InputDecoration(
                                hintText: '0',
                                isCollapsed: true,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                errorBorder: InputBorder.none,
                                focusedErrorBorder: InputBorder.none,
                              ),
                              onTap: _calcFocusDisplay,
                              onChanged: _calcTyped,
                              onSubmitted: (_) => _calcFocusNode.unfocus(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.backspace_outlined, size: 20),
                  color: const Color(0xFFB8860B),
                  tooltip: 'Delete last digit',
                  visualDensity: VisualDensity.compact,
                  onPressed: _isSaving ? null : _calcBackspace,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _calcRow(['7', '8', '9', '÷']),
          const SizedBox(height: 6),
          _calcRow(['4', '5', '6', '×']),
          const SizedBox(height: 6),
          _calcRow(['1', '2', '3', '−']),
          const SizedBox(height: 6),
          _calcRow(['0', '.', '=', '+']),
        ],
      ),
    );
  }

  static const TextStyle _calcDisplayStyle = TextStyle(
      fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B));

  Widget _calcRow(List<String> keys) {
    return Row(children: keys.map(_calcKey).toList());
  }

  Widget _calcKey(String label) {
    final isOperator = ['÷', '×', '−', '+'].contains(label);
    final isEquals = label == '=';

    final VoidCallback onTap;
    switch (label) {
      case '.':
        onTap = _calcInputDecimal;
        break;
      case '=':
        onTap = _calcEquals;
        break;
      case '÷':
      case '×':
      case '−':
      case '+':
        onTap = () => _calcOperator(label);
        break;
      default:
        onTap = () => _calcInputDigit(label);
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (isOperator || isEquals)
                  ? const Color(0xFFB8860B)
                  : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: (isOperator || isEquals) ? Colors.white : Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: Colors.black38),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
    );
  }
}

import 'package:intl/intl.dart';

class LedgerEntryType {
  static const cashIn = 'cash_in';
  static const capitalInjection = 'capital';
  static const officeExpense = 'expense';
  static const cashOut = 'cash_out';

  static const moneyLent = 'lent_out';
  static const activeDebtAdjustment = 'lent_active';
  static const overdueDebtAdjustment = 'lent_overdue';
  static const debtRecovered = 'lent_collected';

  static const cashInHandTypes = {
    cashIn,
    capitalInjection,
    officeExpense,
    cashOut,
  };

  static const outstandingLentTypes = {
    moneyLent,
    activeDebtAdjustment,
    overdueDebtAdjustment,
    debtRecovered,
  };

  static const negativeTypes = {
    officeExpense,
    cashOut,
    moneyLent,
    debtRecovered, // money recovered leaves "outstanding", handled per-section
  };

  static const Map<String, String> labels = {
    cashIn: 'Cash In',
    capitalInjection: 'Capital Injection',
    officeExpense: 'Office Expense',
    cashOut: 'Cash Out',
    moneyLent: 'Money Lent',
    activeDebtAdjustment: 'Active Debt Adjustment',
    overdueDebtAdjustment: 'Overdue Debt Adjustment',
    debtRecovered: 'Debt Recovered',
  };

  static String labelFor(String type) => labels[type] ?? type;

  static bool isCashInHand(String type) => cashInHandTypes.contains(type);

  static String normalize(String type) {
    switch (type) {
      case 'capital_injection':
        return capitalInjection;
      case 'office_expense':
        return officeExpense;
      case 'money_lent':
        return moneyLent;
      case 'active_debt_adjustment':
        return activeDebtAdjustment;
      case 'overdue_debt_adjustment':
        return overdueDebtAdjustment;
      case 'debt_recovered':
        return debtRecovered;
      default:
        return type;
    }
  }
}

class AccountLedgerEntry {
  final String id;
  final String entryType;
  final String title;
  final double amount;
  final String category;
  final DateTime? entryDate;
  final String? notes;
  final String? collector;
  final String? loanNumber;
  final DateTime? createdAt;

  /// Which part of the app this row came from: 'loan' | 'fund' | 'chit' |
  /// 'ledger'. Populated by the backend's unified transaction stream
  /// (account_book.php?action=stream); derived from the category when a
  /// plain account_ledger row is echoed back without it (e.g. right after
  /// creating/updating a custom entry).
  final String module;

  /// True for rows that live in `account_ledger` (created/edited/deleted
  /// here). False for rows streamed live from `collections`/`fund_payments`
  /// — those are read-only receipts owned by the Loan/Fund screens.
  final bool isCustom;
  final String sourceTable;

  const AccountLedgerEntry({
    required this.id,
    required this.entryType,
    required this.title,
    required this.amount,
    this.category = 'General',
    this.entryDate,
    this.notes,
    this.collector,
    this.loanNumber,
    this.createdAt,
    this.module = 'ledger',
    this.isCustom = true,
    this.sourceTable = 'account_ledger',
  });

  String get section => LedgerEntryType.isCashInHand(entryType)
      ? 'Cash In Hand'
      : 'Outstanding Lent';
  bool get isPositive => !LedgerEntryType.negativeTypes.contains(entryType);
  String get typeLabel => LedgerEntryType.labelFor(entryType);
  String get moduleLabel => module.toUpperCase();
  String get displayAmount {
    final formatted = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    ).format(amount);
    return '${isPositive ? '+' : '-'} $formatted';
  }
  DateTime? get effectiveDateTime {
    if (entryDate != null && createdAt != null) {
      final sameDay = entryDate!.year == createdAt!.year &&
          entryDate!.month == createdAt!.month &&
          entryDate!.day == createdAt!.day;
      return sameDay ? createdAt : entryDate;
    }
    return entryDate ?? createdAt;
  }

  String get displayDate =>
      entryDate == null ? '' : DateFormat('d MMM yyyy').format(entryDate!);

  String get displayTime {
    final dt = createdAt;
    if (dt == null) return '';
    return DateFormat('hh:mm a').format(dt);
  }

  String get displayDateTime {
    final d = displayDate;
    final t = displayTime;
    if (d.isEmpty) return t;
    if (t.isEmpty) return d;
    return '$d, $t';
  }

  String get selectionKey => '$sourceTable:$id';

  factory AccountLedgerEntry.fromJson(Map<String, dynamic> json) {
    final category = json['category']?.toString() ?? 'General';
    final notes = json['notes']?.toString();
    return AccountLedgerEntry(
      id: json['id']?.toString() ?? '',
      entryType: LedgerEntryType.normalize(
        (json['entry_type'] ?? json['txn_type'])?.toString() ??
            LedgerEntryType.cashIn,
      ),
      title: json['title']?.toString() ?? '',
      amount: _toDouble(json['amount']),
      category: category,
      entryDate: _toDate(json['entry_date'] ?? json['txn_date']),
      notes: notes,
      collector: _collectorFromJson(json, notes),
      loanNumber: json['loan_number']?.toString(),
      createdAt: _toDate(json['created_at']),
      module: json['module']?.toString() ?? _deriveModule(category),
      isCustom: _toBool(json['is_custom'], defaultValue: true),
      sourceTable: json['source_table']?.toString() ?? 'account_ledger',
    );
  }

  static String? _collectorFromJson(
      Map<String, dynamic> json, String? notes) {
    final direct =
        (json['collector'] ?? json['agent_name'])?.toString().trim();
    if (direct != null && direct.isNotEmpty) return direct;
    if (notes != null && notes.isNotEmpty) {
      final match = RegExp(r'(?:Collector|Agent):\s*([^|\n]+)',
              caseSensitive: false)
          .firstMatch(notes);
      final extracted = match?.group(1)?.trim();
      if (extracted != null && extracted.isNotEmpty) return extracted;
    }
    return null;
  }

  /// Mirrors the backend's CASE-based module tagging for account_ledger
  /// rows echoed back without a 'module' key (fresh create/update replies).
  static String _deriveModule(String category) {
    final c = category.toLowerCase();
    if (c.contains('chit')) return 'chit';
    if (c.contains('fund')) return 'fund';
    if (c.contains('loan')) return 'loan';
    return 'ledger';
  }

  static bool _toBool(dynamic v, {required bool defaultValue}) {
    if (v == null) return defaultValue;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
    return defaultValue;
  }

  Map<String, dynamic> toCreateJson() {
    return {
      'entry_type': entryType,
      'title': title,
      'amount': amount,
      'category': category,
      'entry_date': entryDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(entryDate!),
      'notes': notes,
    };
  }

  Map<String, dynamic> toUpdateJson() {
    return {
      'id': id,
      ...toCreateJson(),
    };
  }

  AccountLedgerEntry copyWith({
    String? entryType,
    String? title,
    double? amount,
    String? category,
    DateTime? entryDate,
    String? notes,
    String? collector,
    String? loanNumber,
  }) {
    return AccountLedgerEntry(
      id: id,
      entryType: entryType ?? this.entryType,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      entryDate: entryDate ?? this.entryDate,
      notes: notes ?? this.notes,
      collector: collector ?? this.collector,
      loanNumber: loanNumber ?? this.loanNumber,
      createdAt: createdAt,
      module: module,
      isCustom: isCustom,
      sourceTable: sourceTable,
    );
  }

  static double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  static DateTime? _toDate(dynamic v) {
    if (v == null) return null;
    final s = v.toString();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s);
  }
}


class AccountLedgerSummary {
  const AccountLedgerSummary({
    required this.loanCollections,
    required this.fundDeposits,
    required this.chitCollected,
    required this.customCashIn,
    required this.otherCashIn,
    required this.customCashOut,
    required this.otherCashOut,
    required this.chitPayouts,
    required this.fundPayouts,
    required this.cashInHand,
    required this.totalLoanOutstanding,
    required this.chitPendingAmount,
    required this.fundPendingAmount,
    required this.customLentNet,
    required this.outstandingMoneyLent,
    required this.netBalance,
  });

  final double loanCollections;
  final double fundDeposits;
  final double chitCollected;
  final double customCashIn;
  final double otherCashIn;
  final double customCashOut;
  final double otherCashOut;
  final double chitPayouts;
  final double fundPayouts;
  final double cashInHand;
  final double totalLoanOutstanding;
  final double chitPendingAmount;
  final double fundPendingAmount;
  final double customLentNet;
  final double outstandingMoneyLent;
  final double netBalance;

  double get customCashNet => customCashIn - customCashOut;
  double get otherCashNet => otherCashIn - otherCashOut;

  factory AccountLedgerSummary.fromJson(Map<String, dynamic> json) {
    final customCashIn = _value(json, 'customCashIn');
    final chitCollected = _value(json, 'chitCollected');
    final customCashOut = _value(json, 'customCashOut');
    final chitPayouts = _value(json, 'chitPayouts');
    final fundPayouts = _value(json, 'fundPayouts');
    final hasOtherIn =
        json.containsKey('otherCashIn') || json.containsKey('other_cash_in');
    final hasOtherOut =
        json.containsKey('otherCashOut') || json.containsKey('other_cash_out');

    return AccountLedgerSummary(
      loanCollections: _value(json, 'loanCollections'),
      fundDeposits: _value(json, 'fundDeposits'),
      chitCollected: chitCollected,
      customCashIn: customCashIn,
      otherCashIn: hasOtherIn
          ? _value(json, 'otherCashIn')
          : customCashIn - chitCollected,
      customCashOut: customCashOut,
      otherCashOut: hasOtherOut
          ? _value(json, 'otherCashOut')
          : customCashOut - chitPayouts - fundPayouts,
      chitPayouts: chitPayouts,
      fundPayouts: fundPayouts,
      cashInHand: _value(json, 'cashInHand'),
      totalLoanOutstanding: _value(json, 'totalLoanOutstanding'),
      chitPendingAmount: _value(json, 'chitPendingAmount'),
      fundPendingAmount: _value(json, 'fundPendingAmount'),
      customLentNet: _value(json, 'customLentNet'),
      outstandingMoneyLent: _value(json, 'outstandingMoneyLent'),
      netBalance: _value(json, 'netBalance'),
    );
  }

  static double _value(Map<String, dynamic> json, String key) {
    // Accept snake_case too, which keeps the app tolerant of proxy/API
    // serializers that convert the PHP response field names.
    final snakeKey = key.replaceAllMapped(
      RegExp(r'[A-Z]'),
      (match) => '_${match.group(0)!.toLowerCase()}',
    );
    final value = json[key] ?? json[snakeKey];
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }
}

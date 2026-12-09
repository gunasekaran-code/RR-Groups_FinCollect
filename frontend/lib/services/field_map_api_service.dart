import '../models/agent_collection.dart';
import '../models/agent_map_point.dart';
import '../models/customer.dart';
import '../models/loan_record.dart';
import '../models/repayment_installment.dart';
import 'agent_api_service.dart';
import 'api_client.dart';
import 'customer_api_service.dart';
import 'session_service.dart';

class AgentRouteResult {
  final AgentRouteSummary summary;
  final List<AgentStop> stops;
  const AgentRouteResult({required this.summary, required this.stops});
}

class AdminAgentMapResult {
  final AdminAgentMapSummary summary;
  final List<AgentMapPoint> agents;
  const AdminAgentMapResult({required this.summary, required this.agents});
}

class FieldMapApiService {
  FieldMapApiService._();
  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static double _r2(double n) => (n * 100).roundToDouble() / 100;

  static Future<AgentRouteResult> fetchAgentRoute() async {
    final user = SessionService.instance.currentUser;
    final agentId = user?.userId ?? '';
    final now = DateTime.now();
    final today = _dayKey(now);

    final results = await Future.wait([
      ApiClient.instance.list('loans', query: {
        'status': 'in.(active,overdue)',
        if (agentId.isNotEmpty) 'assigned_agent': 'eq.$agentId',
      }),
      ApiClient.instance.list('repayment_schedule',
          query: {'status': 'neq.paid', 'due_date': 'lte.$today'}),
      ApiClient.instance
          .list('collections', query: {'collection_date': 'eq.$today'}),
      CustomerApiService().fetchAll(),
      _fetchTodayCollectionStats(agentId),
    ]);

    final loans =
        (results[0] as List<Map<String, dynamic>>).map(LoanRecord.fromJson).toList();
    final schedules = (results[1] as List<Map<String, dynamic>>)
        .map(RepaymentInstallment.fromJson);
    final todayCollectionRows = results[2] as List<Map<String, dynamic>>;
    final customers = results[3] as List<Customer>;
    final todayStats = results[4] as _TodayStats;

    final customerById = <String, Customer>{
      for (final c in customers)
        if (c.id.isNotEmpty) c.id: c,
    };

    final openByLoan = <String, List<RepaymentInstallment>>{};
    for (final row in schedules) {
      if (row.loanId.isEmpty || row.status == 'paid' || row.balance <= 0) {
        continue;
      }
      openByLoan.putIfAbsent(row.loanId, () => []).add(row);
    }

    final collectedTodayByLoan = <String, double>{};
    for (final row in todayCollectionRows) {
      final loanId = row['loan_id']?.toString() ?? '';
      if (loanId.isEmpty) continue;
      collectedTodayByLoan[loanId] =
          (collectedTodayByLoan[loanId] ?? 0) + _toDouble(row['collection_amount']);
    }

    final stopEntries = <({AgentStop stop, String? oldestDue})>[];
    var completedCount = 0;

    for (final loan in loans) {
      final status = loan.status.toLowerCase();
      if (status != 'active' && status != 'overdue') continue;

      var dueToday = 0.0;
      var overdueAmt = 0.0;
      var rowPenalty = 0.0;
      var dueCount = 0;
      var overdueCount = 0;
      String? oldestDue;

      for (final row in openByLoan[loan.id] ?? const <RepaymentInstallment>[]) {
        final due = row.dueDate == null ? '' : _dayKey(row.dueDate!);
        if (due.isEmpty || due.compareTo(today) > 0) continue;
        rowPenalty += row.penaltyAmount;
        if (due == today) {
          dueToday += row.balance;
          dueCount++;
        } else {
          overdueAmt += row.balance;
          overdueCount++;
        }
        if (oldestDue == null || due.compareTo(oldestDue) < 0) oldestDue = due;
      }

      final type = parseLoanCollectionType(loan.collectionType);
      final appliesPenalty = type == LoanCollectionType.weekly ||
          type == LoanCollectionType.monthlyEmi ||
          type == LoanCollectionType.monthlyInterest;
      final penalty = appliesPenalty
          ? (loan.penaltyAmount != 0 ? loan.penaltyAmount : rowPenalty)
          : 0.0;
      final remaining = _r2(dueToday + overdueAmt + penalty);
      final collectedToday = _r2(collectedTodayByLoan[loan.id] ?? 0);

      if (remaining <= 0 && collectedToday <= 0) continue;
      if (remaining <= 0) {
        completedCount++;
        continue;
      }

      final customerId = loan.customerId ?? '';
      final customer = customerById[customerId];
      final code = loan.loanNumber.trim().isNotEmpty
          ? loan.loanNumber.trim()
          : ((customer?.customerId.trim().isNotEmpty ?? false)
              ? customer!.customerId
              : loan.id);
      final isOverdue = overdueCount > 0 || overdueAmt > 0 || penalty > 0;

      stopEntries.add((
        stop: AgentStop(
          customerId: customerId.isNotEmpty ? customerId : loan.id,
          code: code,
          name: loan.customerName,
          mobile: customer?.mobile,
          address: customer?.address,
          latitude: customer?.latitude,
          longitude: customer?.longitude,
          pendingAmount: remaining,
          penaltyAmount: _r2(penalty),
          overdue: isOverdue,
          itemCount: dueCount + overdueCount,
        ),
        oldestDue: oldestDue,
      ));
    }

    stopEntries.sort((a, b) {
      if (a.stop.overdue != b.stop.overdue) return a.stop.overdue ? -1 : 1;
      final ao = a.oldestDue;
      final bo = b.oldestDue;
      if (ao != null && bo != null && ao != bo) return ao.compareTo(bo);
      final byAmount = b.stop.pendingAmount.compareTo(a.stop.pendingAmount);
      if (byAmount != 0) return byAmount;
      return a.stop.name.compareTo(b.stop.name);
    });

    final stops = stopEntries.map((e) => e.stop).toList();
    final pendingAmount =
        _r2(stops.fold<double>(0, (sum, s) => sum + s.pendingAmount));
    final penaltyAmount =
        _r2(stops.fold<double>(0, (sum, s) => sum + s.penaltyAmount));

    return AgentRouteResult(
      summary: AgentRouteSummary(
        remaining: stops.length,
        completedToday: completedCount,
        pendingAmount: pendingAmount,
        penaltyAmount: penaltyAmount,
        collectedToday: todayStats.amount,
      ),
      stops: stops,
    );
  }
  static Future<AdminAgentMapResult> fetchAdminAgentMap() async {
    final agentsFuture = AgentApiService.instance.getAgents();
    final customersFuture = CustomerApiService().fetchAll();
    final loansFuture = ApiClient.instance.list('loans');

    final rawAgents = await agentsFuture;
    final customers = await customersFuture;
    final loans = await loansFuture;

    final agentsOnly = rawAgents.where(
      (row) => (row['role']?.toString().toLowerCase() ?? '') == 'agent',
    );

    final customersByAgent = <String, List<Customer>>{};
    for (final c in customers) {
      final agentId = c.assignedAgent;
      if (agentId == null || agentId.isEmpty) continue;
      customersByAgent.putIfAbsent(agentId, () => []).add(c);
    }

    final pendingByAgent = <String, double>{};
    for (final loan in loans) {
      final agentId = loan['assigned_agent']?.toString();
      if (agentId == null || agentId.isEmpty) continue;
      final status = (loan['status']?.toString() ?? '').toLowerCase();
      if (status == 'closed') continue;
      final balance = _toDouble(loan['outstanding_balance']);
      pendingByAgent[agentId] = (pendingByAgent[agentId] ?? 0) + balance;
    }

    final points = agentsOnly.map((row) {
      final id = row['id'].toString();
      final assigned = customersByAgent[id] ?? const <Customer>[];
      final withCoords = assigned
          .where((c) => _isValidLatLng(c.latitude, c.longitude))
          .toList();

      double? lat;
      double? lng;
      if (withCoords.isNotEmpty) {
        lat = withCoords.map((c) => c.latitude!).reduce((a, b) => a + b) /
            withCoords.length;
        lng = withCoords.map((c) => c.longitude!).reduce((a, b) => a + b) /
            withCoords.length;
      }

      return AgentMapPoint(
        id: id,
        fullName: (row['full_name'] ?? row['name'] ?? 'Unnamed').toString(),
        mobile: (row['mobile'] ?? '').toString(),
        email: (row['email'] ?? '').toString(),
        status: (row['status'] ?? 'active').toString(),
        customerCount: assigned.length,
        activeCount:
            assigned.where((c) => c.loanStatus.toLowerCase() == 'active').length,
        overdueCount: assigned
            .where((c) => c.loanStatus.toLowerCase() == 'overdue')
            .length,
        pendingAmount: pendingByAgent[id] ?? 0,
        latitude: lat,
        longitude: lng,
      );
    }).toList();
    points.sort((a, b) {
      final aPriority = a.isActive || a.pendingAmount > 0;
      final bPriority = b.isActive || b.pendingAmount > 0;
      if (aPriority != bPriority) return aPriority ? -1 : 1;
      return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    });

    final customersMapped = customers
        .where((c) =>
            (c.assignedAgent?.isNotEmpty ?? false) &&
            _isValidLatLng(c.latitude, c.longitude))
        .length;

    return AdminAgentMapResult(
      summary: AdminAgentMapSummary(
        totalAgents: points.length,
        activeAgents: points.where((a) => a.isActive).length,
        customersMapped: customersMapped,
        pendingAmount: pendingByAgent.values.fold(0, (a, b) => a + b),
      ),
      agents: points,
    );
  }

  static Future<_TodayStats> _fetchTodayCollectionStats(
      String agentId) async {
    if (agentId.isEmpty) return const _TodayStats(count: 0, amount: 0);
    final rows = await ApiClient.instance
        .list('collections', query: {'agent_id': 'eq.$agentId'});
    final today = DateTime.now();
    bool isToday(dynamic raw) {
      if (raw == null) return false;
      final parsed = DateTime.tryParse(raw.toString());
      if (parsed == null) return false;
      return parsed.year == today.year &&
          parsed.month == today.month &&
          parsed.day == today.day;
    }

    var count = 0;
    var amount = 0.0;
    for (final row in rows) {
      if (!isToday(row['collection_date'] ?? row['created_at'])) continue;
      count++;
      amount += _toDouble(row['collection_amount'] ?? row['amount']);
    }
    return _TodayStats(count: count, amount: amount);
  }
}

class _TodayStats {
  final int count;
  final double amount;
  const _TodayStats({required this.count, required this.amount});
}

bool _isValidLatLng(double? lat, double? lng) {
  if (lat == null || lng == null) return false;
  if (!lat.isFinite || !lng.isFinite) return false;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
  if (lat == 0 && lng == 0) return false;
  return true;
}

double _toDouble(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

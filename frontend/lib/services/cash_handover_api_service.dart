import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/cash_handover.dart';
import '../models/user_role.dart';
import 'method_override_http.dart';
import 'session_service.dart';

class HandoverAgentOption {
  final String id;
  final String name;
  final bool active;

  const HandoverAgentOption({
    required this.id,
    required this.name,
    required this.active,
  });
}

/// Talks to the existing PHP REST endpoint at /rest.php?table=handovers.
/// The backend exposes generic CRUD for the handovers table, so this service
/// reads the rows and derives the summary/settlement view on the Flutter side.
class CashHandoverApiService {
  static String get _restEndpoint => '${ApiConfig.normalizedBaseUrl}/rest.php';

  static Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (SessionService.instance.token != null &&
            SessionService.instance.token!.isNotEmpty)
          'Authorization': 'Bearer ${SessionService.instance.token}',
      };

  static Uri _uri(String resource, [Map<String, String>? query]) {
    return Uri.parse(_restEndpoint).replace(
      queryParameters: {
        'table': resource,
        ...?query,
      },
    );
  }

  static Never _throwFromResponse(http.Response res) {
    String message = 'Request failed (${res.statusCode})';
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] != null) {
        message = body['error'].toString();
      }
    } catch (_) {
      // leave default message
    }
    throw Exception(message);
  }

  static String? _currentUserId() {
    final user = SessionService.instance.currentUser;
    return user?.userId.trim().isNotEmpty == true ? user!.userId.trim() : null;
  }

  static bool get _isAdmin =>
      SessionService.instance.currentUser?.role == UserRole.admin ||
      SessionService.instance.currentUser?.role == UserRole.owner;

  static Map<String, String>? _handoverScopeQuery() {
    if (_isAdmin) return null;
    final userId = _currentUserId();
    if (userId == null) return {'agent_id': 'eq.__no_user__'};
    return {'agent_id': 'eq.$userId'};
  }

  // Same scoping rule as handovers, applied to the `collections` table —
  // an agent only ever sees what they themselves collected.
  static Map<String, String>? _collectionsScopeQuery() => _handoverScopeQuery();

  static double _rowDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static bool _isSameDay(DateTime? a, DateTime b) =>
      a != null && a.year == b.year && a.month == b.month && a.day == b.day;

  static List<Map<String, dynamic>> _decodeRows(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwFromResponse(res);
    }

    final body = jsonDecode(res.body);
    if (body is List) {
      return body.cast<Map<String, dynamic>>();
    }
    if (body is Map && body['data'] is List) {
      return (body['data'] as List).cast<Map<String, dynamic>>();
    }
    if (body is Map<String, dynamic>) {
      return [body];
    }
    return [];
  }

  static Future<List<HandoverAgentOption>> fetchActiveAgents() async {
    final res = await http.get(
      _uri('profiles', {'role': 'eq.agent', 'status': 'eq.active'}),
      headers: _headers,
    );
    if (res.statusCode != 200) _throwFromResponse(res);

    final rows = _decodeRows(res);
    final currentUserId = _currentUserId();
    final agents = rows
        .map(
          (row) => HandoverAgentOption(
            id: row['id']?.toString() ?? '',
            name: row['full_name']?.toString() ??
                row['name']?.toString() ??
                'Unknown Agent',
            active: (row['status']?.toString() ?? '').toLowerCase() == 'active',
          ),
        )
        .where((a) => a.id.isNotEmpty)
        .where(
            (a) => _isAdmin || currentUserId == null || a.id == currentUserId)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return agents;
  }

  /// Total collected — and pending-to-hand-over — is what an agent actually
  /// received from customers, so it has to be read from `collections`
  /// (payments as they happen), not from `handovers` (only what's since been
  /// settled to the office). Mixing them up previously made "Total
  /// Collected" equal handover records instead of real collections, and made
  /// "Pending" mean "unverified handover rows" instead of the real
  /// collected-minus-handed-over gap.
  static String _normName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static String _compactName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), '').toLowerCase();

  static bool _isPlaceholderName(String name) {
    final norm = _normName(name);
    return norm.isEmpty || norm == 'unassigned' || norm == 'direct';
  }

  static Future<HandoverSummary> fetchSummary() async {
    final handoverRows = await _listRows();
    final handovers = handoverRows.map(HandoverRecord.fromJson).toList();
    final totalHandedOver = handovers
        .where((row) => row.verified)
        .fold<double>(0, (sum, row) => sum + row.totalAmount);

    final collections = await _fetchCollectionTotals(handovers: handovers);

    // An agent counts as "still pending" when what they've collected exceeds
    // what they've handed over and had verified — not merely because one
    // handover record happens to be sitting unverified.
    final handedOverByAgent = <String, double>{};
    for (final row in handovers) {
      if (!row.verified) continue;
      handedOverByAgent[row.agentId] =
          (handedOverByAgent[row.agentId] ?? 0) + row.totalAmount;
    }
    var agentsWithPending = 0;
    var totalPending = 0.0;
    // Only agents who actually owe cash (collected > handed over) count toward
    // totalPending; over-settled agents must not reduce others' pending cash.
    for (final e in collections.byAgent.entries) {
      final pending = e.value - (handedOverByAgent[e.key] ?? 0);
      if (pending > 0.01) agentsWithPending++;
      if (pending > 0) totalPending += pending;
    }

    return HandoverSummary(
      totalCollected: collections.total,
      totalHandedOver: totalHandedOver,
      totalPending: totalPending,
      agentsWithPending: agentsWithPending,
      todayCollected: collections.todayTotal,
      cashCollected: collections.cash,
      onlineCollected: collections.online,
      todayCashCollected: collections.todayCash,
      todayOnlineCollected: collections.todayOnline,
    );
  }

  static Future<List<AgentSettlement>> fetchSettlements() async {
    final handoverRows = await _listRows();
    final handovers = handoverRows.map(HandoverRecord.fromJson).toList();
    final handedOverByAgent = <String, double>{};
    final agentNames = <String, String>{};
    for (final row in handovers) {
      agentNames[row.agentId] = row.agentName;
      if (row.verified) {
        handedOverByAgent[row.agentId] =
            (handedOverByAgent[row.agentId] ?? 0) + row.totalAmount;
      }
    }

    final collections = await _fetchCollectionTotals(handovers: handovers);
    collections.agentNames
        .forEach((id, name) => agentNames.putIfAbsent(id, () => name));

    final agentIds = {...collections.byAgent.keys, ...handedOverByAgent.keys};

    return agentIds.map((id) {
      return AgentSettlement(
        agentId: id,
        agentName: agentNames[id] ?? 'Unknown Agent',
        collected: collections.byAgent[id] ?? 0,
        handedOver: handedOverByAgent[id] ?? 0,
      );
    }).toList()
      ..sort((a, b) => a.agentName.compareTo(b.agentName));
  }

  /// Reads the `collections`, `chit_payments` and `fund_payments` tables and
  /// aggregates them into overall, method (cash vs. online) and per-agent
  /// totals in one pass.
  ///
  /// Collector attribution reconciles `agent_name` against staff `profiles`
  /// first so collections recorded by an admin (e.g. "RR Groups") on a loan
  /// or fund assigned to an agent — which historically carried the loan's
  /// `agent_id` or omitted `agent_id` — are credited to the actual collector
  /// rather than the loan/fund owner. Rows without an `agent_id` are still
  /// bucketed by `agent_name` (or `Unassigned`) so settlement rows reconcile
  /// with [totalCollected].
  static Future<_CollectionTotals> _fetchCollectionTotals({
    List<HandoverRecord> handovers = const [],
  }) async {
    final results = await Future.wait([
      _listCollectionRows(),
      _listChitPaymentRows(),
      _listFundPaymentRows(),
      _fetchStaffDirectory(),
    ]);
    final loanRows = results[0] as List<Map<String, dynamic>>;
    final chitRows = results[1] as List<Map<String, dynamic>>;
    final fundRows = results[2] as List<Map<String, dynamic>>;
    final staff = results[3] as _StaffDirectory;

    final handoverByNormName = <String, ({String id, String name})>{};
    final handoverByCompactName = <String, ({String id, String name})>{};
    final handoverNamesById = <String, String>{};
    for (final h in handovers) {
      if (h.agentId.isNotEmpty && h.agentName.trim().isNotEmpty) {
        handoverNamesById.putIfAbsent(h.agentId, () => h.agentName.trim());
      }
      if (!_isPlaceholderName(h.agentName) && h.agentId.isNotEmpty) {
        final entry = (id: h.agentId, name: h.agentName.trim());
        handoverByNormName.putIfAbsent(_normName(h.agentName), () => entry);
        handoverByCompactName.putIfAbsent(
            _compactName(h.agentName), () => entry);
      }
    }

    final currentUserId = _currentUserId();
    final now = DateTime.now();

    double total = 0, cash = 0, online = 0;
    double todayTotal = 0, todayCash = 0, todayOnline = 0;
    final byAgent = <String, double>{};
    final agentNames = <String, String>{};

    ({String id, String name}) resolveCollector(Map<String, dynamic> row) {
      final rawId = (row['agent_id'] ?? '').toString().trim();
      final rawName = (row['agent_name'] ?? '').toString().trim();
      final hasName = !_isPlaceholderName(rawName);

      if (hasName) {
        final norm = _normName(rawName);
        final compact = _compactName(rawName);
        final staffMatch =
            staff.byNormName[norm] ?? staff.byCompactName[compact];
        if (staffMatch != null) return staffMatch;

        final handoverMatch =
            handoverByNormName[norm] ?? handoverByCompactName[compact];
        if (handoverMatch != null) return handoverMatch;

        if (rawId.isNotEmpty) {
          final profileName = staff.nameById[rawId];
          if (profileName != null &&
              _compactName(profileName) != compact) {
            return (id: 'name:$compact', name: rawName);
          }
          return (id: rawId, name: profileName ?? rawName);
        }
        return (id: 'name:$compact', name: rawName);
      }

      if (rawId.isNotEmpty) {
        return (
          id: rawId,
          name: staff.nameById[rawId] ??
              handoverNamesById[rawId] ??
              'Unknown Agent',
        );
      }
      return (id: '__unassigned__', name: 'Unassigned');
    }

    void processRow(
        Map<String, dynamic> row, String amountKey, String dateKey) {
      final amount = _rowDouble(row[amountKey]);
      if (amount == 0) return;

      final collector = resolveCollector(row);
      if (!_isAdmin &&
          (currentUserId == null || collector.id != currentUserId)) {
        return;
      }

      final isCash =
          (row['payment_method'] ?? '').toString().toLowerCase() == 'cash';
      final date = DateTime.tryParse(
          row[dateKey]?.toString() ?? row['created_at']?.toString() ?? '');

      total += amount;
      if (isCash) {
        cash += amount;
      } else {
        online += amount;
      }
      if (_isSameDay(date, now)) {
        todayTotal += amount;
        if (isCash) {
          todayCash += amount;
        } else {
          todayOnline += amount;
        }
      }
      byAgent[collector.id] = (byAgent[collector.id] ?? 0) + amount;
      if (collector.name.isNotEmpty) {
        agentNames.putIfAbsent(collector.id, () => collector.name);
      }
    }

    for (final row in loanRows) {
      processRow(row, 'collection_amount', 'collection_date');
    }
    for (final row in chitRows) {
      processRow(row, 'amount', 'payment_date');
    }
    for (final row in fundRows) {
      processRow(row, 'amount', 'payment_date');
    }

    return _CollectionTotals(
      total: total,
      cash: cash,
      online: online,
      todayTotal: todayTotal,
      todayCash: todayCash,
      todayOnline: todayOnline,
      byAgent: byAgent,
      agentNames: agentNames,
    );
  }

  static Future<_StaffDirectory> _fetchStaffDirectory() async {
    try {
      final res = await http.get(
        _uri('profiles', {'select': 'id,full_name,role'}),
        headers: _headers,
      );
      if (res.statusCode != 200) return const _StaffDirectory.empty();
      final rows = _decodeRows(res);
      final nameById = <String, String>{};
      final byNormName = <String, ({String id, String name})>{};
      final byCompactName = <String, ({String id, String name})>{};
      for (final row in rows) {
        final role = (row['role'] ?? '').toString().trim().toLowerCase();
        if (role == 'customer') continue;
        final id = (row['id'] ?? '').toString().trim();
        final name = (row['full_name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        nameById[id] = name;
        final entry = (id: id, name: name);
        byNormName.putIfAbsent(_normName(name), () => entry);
        byCompactName.putIfAbsent(_compactName(name), () => entry);
      }
      return _StaffDirectory(
        nameById: nameById,
        byNormName: byNormName,
        byCompactName: byCompactName,
      );
    } catch (_) {
      return const _StaffDirectory.empty();
    }
  }

  static Future<List<Map<String, dynamic>>> _listCollectionRows() async {
    final res = await http.get(
      _uri('collections', _collectionsScopeQuery()),
      headers: _headers,
    );
    if (res.statusCode != 200) _throwFromResponse(res);
    return _decodeRows(res);
  }

  static Future<List<Map<String, dynamic>>> _listChitPaymentRows() async {
    try {
      final res = await http.get(
        _uri('chit_payments', _collectionsScopeQuery()),
        headers: _headers,
      );
      if (res.statusCode != 200) return [];
      return _decodeRows(res);
    } catch (_) {
      return [];
    }
  }

  /// Fund deposits recorded without any collector identity (`agent_id` and
  /// `agent_name` both missing) fall back to the fund's assigned agent — legacy
  /// deposits before `funds.php?action=collect` often left both blank. Rows
  /// that already carry a collector `agent_name` (e.g. an admin settling in
  /// full) must NOT be reassigned to the fund's owner. Agent-level filtering is
  /// applied after collector reconciliation in [_fetchCollectionTotals].
  static Future<List<Map<String, dynamic>>> _listFundPaymentRows() async {
    try {
      final res = await http.get(_uri('fund_payments'), headers: _headers);
      if (res.statusCode != 200) return [];
      var rows = _decodeRows(res);

      bool missingCollector(Map<String, dynamic> row) =>
          (row['agent_id'] ?? '').toString().trim().isEmpty &&
          _isPlaceholderName((row['agent_name'] ?? '').toString());
      if (rows.any(missingCollector)) {
        final owners = await _fundOwners();
        rows = rows.map((row) {
          final owner =
              missingCollector(row) ? owners[row['fund_id']?.toString()] : null;
          if (owner == null) return row;
          return {
            ...row,
            'agent_id': owner.id,
            'agent_name': owner.name,
          };
        }).toList();
      }

      return rows;
    } catch (_) {
      return [];
    }
  }

  /// fund id → its assigned agent, for attributing deposits that carry no
  /// `agent_id` of their own.
  static Future<Map<String, HandoverAgentOption>> _fundOwners() async {
    final res = await http.get(
      _uri('funds', {'select': 'id,assigned_agent,agent_name'}),
      headers: _headers,
    );
    if (res.statusCode != 200) return const {};
    final owners = <String, HandoverAgentOption>{};
    for (final row in _decodeRows(res)) {
      final fundId = row['id']?.toString() ?? '';
      final agentId = row['assigned_agent']?.toString().trim() ?? '';
      if (fundId.isEmpty || agentId.isEmpty) continue;
      owners[fundId] = HandoverAgentOption(
        id: agentId,
        name: row['agent_name']?.toString() ?? '',
        active: true,
      );
    }
    return owners;
  }

  static Future<List<HandoverRecord>> fetchHistory({int? limit}) async {
    final rows = await _listRows();
    final records = rows.map(HandoverRecord.fromJson).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    if (limit != null && limit > 0) {
      return records.take(limit).toList();
    }
    return records;
  }

  static Future<HandoverRecord> createHandover(HandoverRecord record) async {
    final res = await http.post(
      _uri('handovers'),
      headers: _headers,
      body: jsonEncode(record.toCreateJson()),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throwFromResponse(res);
    }

    final rows = _decodeRows(res);
    final row = rows.isNotEmpty ? rows.first : <String, dynamic>{};
    return HandoverRecord.fromJson(row);
  }

  static Future<HandoverRecord> verifyHandover(String id) async {
    final res = await postWithMethodOverride(
      _uri('handovers', {'id': id}),
      method: 'PATCH',
      headers: _headers,
      body: jsonEncode({
        'status': 'verified',
        if (SessionService.instance.currentUser?.userId.isNotEmpty == true)
          'received_by': SessionService.instance.currentUser!.userId,
      }),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throwFromResponse(res);
    }

    final rows = _decodeRows(res);
    final row = rows.isNotEmpty ? rows.first : <String, dynamic>{};
    return HandoverRecord.fromJson(row);
  }

  static Future<HandoverRecord> updateHandover(HandoverRecord record) async {
    final res = await postWithMethodOverride(
      _uri('handovers', {'id': record.id}),
      method: 'PATCH',
      headers: _headers,
      body: jsonEncode(record.toUpdateJson()),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throwFromResponse(res);
    }

    final rows = _decodeRows(res);
    final row = rows.isNotEmpty ? rows.first : <String, dynamic>{};
    return HandoverRecord.fromJson(row);
  }

  static Future<void> deleteHandover(String id) async {
    final res = await postWithMethodOverride(
      _uri('handovers', {'id': id}),
      method: 'DELETE',
      headers: _headers,
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      _throwFromResponse(res);
    }
  }

  static Future<List<Map<String, dynamic>>> _listRows() async {
    final res = await http.get(
      _uri('handovers', _handoverScopeQuery()),
      headers: _headers,
    );
    if (res.statusCode != 200) _throwFromResponse(res);
    return _decodeRows(res);
  }
}

/// Aggregated `collections` figures — internal to this service, consumed by
/// [CashHandoverApiService.fetchSummary] and
/// [CashHandoverApiService.fetchSettlements] so both read the same numbers.
class _CollectionTotals {
  final double total;
  final double cash;
  final double online;
  final double todayTotal;
  final double todayCash;
  final double todayOnline;
  final Map<String, double> byAgent;
  final Map<String, String> agentNames;

  const _CollectionTotals({
    required this.total,
    required this.cash,
    required this.online,
    required this.todayTotal,
    required this.todayCash,
    required this.todayOnline,
    required this.byAgent,
    required this.agentNames,
  });
}

class _StaffDirectory {
  final Map<String, String> nameById;
  final Map<String, ({String id, String name})> byNormName;
  final Map<String, ({String id, String name})> byCompactName;

  const _StaffDirectory({
    required this.nameById,
    required this.byNormName,
    required this.byCompactName,
  });

  const _StaffDirectory.empty()
      : nameById = const {},
        byNormName = const {},
        byCompactName = const {};
}

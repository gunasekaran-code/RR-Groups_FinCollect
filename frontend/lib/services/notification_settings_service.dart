import 'api_client.dart';

/// The two notification switches on the Settings screen, as stored in the
/// single-row `settings` table on the server.
class NotificationSettings {
  final String? id;
  final bool paymentReminders;
  final bool groupUpdates;

  const NotificationSettings({
    required this.id,
    required this.paymentReminders,
    required this.groupUpdates,
  });

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    return NotificationSettings(
      id: json['id']?.toString(),
      paymentReminders: _asBool(json['auto_reminders_enabled'], true),
      groupUpdates: _asBool(json['group_updates_enabled'], true),
    );
  }

  /// MySQL TINYINT(1) arrives as 1/0, "1"/"0" or true/false depending on
  /// the driver — accept all of them.
  static bool _asBool(dynamic v, bool fallback) {
    if (v == null) return fallback;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().trim().toLowerCase();
    if (s == '1' || s == 'true') return true;
    if (s == '0' || s == 'false') return false;
    return fallback;
  }
}

/// Reads and writes the Payment Reminders / Group Updates switches through
/// the existing `/settings` endpoint (GET for everyone, PATCH for admins and
/// staff). Column names match `backend/schema.sql`.
class NotificationSettingsService {
  NotificationSettingsService._();
  static final NotificationSettingsService instance =
      NotificationSettingsService._();

  static const String _table = 'settings';
  static const String _paymentRemindersColumn = 'auto_reminders_enabled';
  static const String _groupUpdatesColumn = 'group_updates_enabled';

  final ApiClient _api = ApiClient.instance;

  Future<NotificationSettings?> fetch() async {
    final rows = await _api.list(_table);
    if (rows.isEmpty) return null;
    return NotificationSettings.fromJson(rows.first);
  }

  Future<NotificationSettings> setPaymentReminders(String? id, bool enabled) =>
      _save(id, {_paymentRemindersColumn: enabled ? 1 : 0});

  Future<NotificationSettings> setGroupUpdates(String? id, bool enabled) =>
      _save(id, {_groupUpdatesColumn: enabled ? 1 : 0});

  Future<NotificationSettings> _save(
      String? id, Map<String, dynamic> body) async {
    // The server upserts the single settings row on POST, so it works even
    // before the row id is known (e.g. the initial fetch failed).
    final row = (id == null || id.isEmpty)
        ? await _api.create(_table, body)
        : await _api.update(_table, 'eq.$id', body);
    return NotificationSettings.fromJson(row);
  }
}

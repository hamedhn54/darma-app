import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../data/darma_database.dart';

class LoanReminderConfig {
  const LoanReminderConfig({
    this.enabled = true,
    this.daysBefore = const [7, 3, 1],
    this.time = '09:00',
    this.remindOnDueDay = true,
    this.remindDailyWhenOverdue = false,
  });

  final bool enabled;
  final List<int> daysBefore;
  final String time;
  final bool remindOnDueDay;
  final bool remindDailyWhenOverdue;

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'daysBefore': daysBefore,
        'time': time,
        'remindOnDueDay': remindOnDueDay,
        'remindDailyWhenOverdue': remindDailyWhenOverdue,
      };

  factory LoanReminderConfig.fromJson(Map<String, Object?> json) {
    final days = (json['daysBefore'] as List?)
        ?.whereType<num>()
        .map((value) => value.toInt())
        .where((value) => value > 0 && value <= 365)
        .toSet()
        .toList()
      ?..sort((a, b) => b.compareTo(a));
    return LoanReminderConfig(
      enabled: json['enabled'] as bool? ?? true,
      daysBefore: days ?? const [7, 3, 1],
      time: _validTime(json['time'] as String?),
      remindOnDueDay: json['remindOnDueDay'] as bool? ?? true,
      remindDailyWhenOverdue: json['remindDailyWhenOverdue'] as bool? ?? false,
    );
  }
}

class GlobalReminderSettings {
  const GlobalReminderSettings({
    this.enabled = true,
    this.defaultDaysBefore = const [7, 3, 1],
    this.defaultTime = '09:00',
    this.remindOnDueDay = true,
    this.remindDailyWhenOverdue = false,
    this.counterpartyReminders = true,
    this.dailyActivityReminder = true,
    this.dailyActivityTime = '20:00',
  });

  final bool enabled;
  final List<int> defaultDaysBefore;
  final String defaultTime;
  final bool remindOnDueDay;
  final bool remindDailyWhenOverdue;
  final bool counterpartyReminders;
  final bool dailyActivityReminder;
  final String dailyActivityTime;

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'defaultDaysBefore': defaultDaysBefore,
        'defaultTime': defaultTime,
        'remindOnDueDay': remindOnDueDay,
        'remindDailyWhenOverdue': remindDailyWhenOverdue,
        'counterpartyReminders': counterpartyReminders,
        'dailyActivityReminder': dailyActivityReminder,
        'dailyActivityTime': dailyActivityTime,
      };

  factory GlobalReminderSettings.fromJson(Map<String, Object?> json) {
    final days = (json['defaultDaysBefore'] as List?)
        ?.whereType<num>()
        .map((value) => value.toInt())
        .where((value) => value > 0 && value <= 365)
        .toSet()
        .toList()
      ?..sort((a, b) => b.compareTo(a));
    return GlobalReminderSettings(
      enabled: json['enabled'] as bool? ?? true,
      defaultDaysBefore: days ?? const [7, 3, 1],
      defaultTime: _validTime(json['defaultTime'] as String?),
      remindOnDueDay: json['remindOnDueDay'] as bool? ?? true,
      remindDailyWhenOverdue: json['remindDailyWhenOverdue'] as bool? ?? false,
      counterpartyReminders: json['counterpartyReminders'] as bool? ?? true,
      dailyActivityReminder: json['dailyActivityReminder'] as bool? ?? true,
      dailyActivityTime: json['dailyActivityTime'] == null
          ? '20:00'
          : _validTime(json['dailyActivityTime'] as String?),
    );
  }

  LoanReminderConfig get loanDefaults => LoanReminderConfig(
        enabled: true,
        daysBefore: defaultDaysBefore,
        time: defaultTime,
        remindOnDueDay: remindOnDueDay,
        remindDailyWhenOverdue: remindDailyWhenOverdue,
      );

  GlobalReminderSettings copyWith({
    bool? enabled,
    List<int>? defaultDaysBefore,
    String? defaultTime,
    bool? remindOnDueDay,
    bool? remindDailyWhenOverdue,
    bool? counterpartyReminders,
    bool? dailyActivityReminder,
    String? dailyActivityTime,
  }) =>
      GlobalReminderSettings(
        enabled: enabled ?? this.enabled,
        defaultDaysBefore: defaultDaysBefore ?? this.defaultDaysBefore,
        defaultTime: defaultTime ?? this.defaultTime,
        remindOnDueDay: remindOnDueDay ?? this.remindOnDueDay,
        remindDailyWhenOverdue:
            remindDailyWhenOverdue ?? this.remindDailyWhenOverdue,
        counterpartyReminders:
            counterpartyReminders ?? this.counterpartyReminders,
        dailyActivityReminder:
            dailyActivityReminder ?? this.dailyActivityReminder,
        dailyActivityTime: dailyActivityTime ?? this.dailyActivityTime,
      );
}

String _validTime(String? value) {
  if (value != null && RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
    return value;
  }
  return '09:00';
}

class LoanNotificationService {
  LoanNotificationService._();
  static final instance = LoanNotificationService._();

  static const _settingsKey = 'darma.notification.settings.v1';
  static const _loanConfigPrefix = 'darma.notification.loan.';
  static const _loanIdsPrefix = 'darma.notification.loan_ids.';
  static const _counterpartyIdsKey = 'darma.notification.counterparty_ids';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  SharedPreferences? _preferences;

  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Keep the timezone database default if the device does not expose an ID.
    }
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_darma'),
        ),
      );
    } catch (_) {
      // Keep reminders usable if a build omitted the dedicated status icon.
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('ic_darma_launcher'),
        ),
      );
    }
    _preferences = await SharedPreferences.getInstance();
    _initialized = true;
  }

  Future<SharedPreferences> get _prefs async {
    if (!_initialized) await initialize();
    return _preferences!;
  }

  Future<bool> requestPermission() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  Future<void> showTestNotification() async {
    await initialize();
    await _plugin.show(
      923001,
      'اعلان‌های دارما فعال هستند',
      'زمان‌بندی یادآوری‌های مالی روی این گوشی آماده است.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'darma_reminders',
          'یادآوری‌های دارما',
          channelDescription: 'یادآوری اقساط و سررسیدهای مالی',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  Future<GlobalReminderSettings> loadSettings() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return const GlobalReminderSettings();
    try {
      return GlobalReminderSettings.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const GlobalReminderSettings();
    }
  }

  Future<void> saveSettings(GlobalReminderSettings settings) async {
    final prefs = await _prefs;
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
    await syncAllReminders();
  }

  Future<LoanReminderConfig> loadLoanConfig(int loanId) async {
    final prefs = await _prefs;
    final raw = prefs.getString('$_loanConfigPrefix$loanId');
    if (raw == null) return (await loadSettings()).loanDefaults;
    try {
      return LoanReminderConfig.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return (await loadSettings()).loanDefaults;
    }
  }

  Future<void> saveLoanConfig(int loanId, LoanReminderConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(
        '$_loanConfigPrefix$loanId', jsonEncode(config.toJson()));
  }

  static const _dailyActivityIdsKey = 'darma.notification.daily_activity_ids';

  Future<void> syncDailyActivityReminder() async {
    try {
      await initialize();
      final settings = await loadSettings();
      await _cancelTracked(_dailyActivityIdsKey);
      if (!settings.enabled || !settings.dailyActivityReminder) return;

      final transactions = await DarmaDatabase.instance.getTransactions();
      final activeDates = <String>{};
      for (final transaction in transactions) {
        final raw = transaction['recorded_at'] as String?;
        if (raw == null) continue;
        final date = DateTime.tryParse(raw)?.toLocal();
        if (date == null) continue;
        activeDates.add(
          '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}',
        );
      }

      final parts = settings.dailyActivityTime.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      final now = DateTime.now();
      final ids = <int>[];
      // Keep a rolling 60-day queue so the reminder continues while DARMA
      // is not opened for several weeks. Opening the app refreshes the queue.
      for (var offset = 0; offset < 60; offset++) {
        final day =
            DateTime(now.year, now.month, now.day).add(Duration(days: offset));
        final key = '${day.year.toString().padLeft(4, '0')}-'
            '${day.month.toString().padLeft(2, '0')}-'
            '${day.day.toString().padLeft(2, '0')}';
        if (activeDates.contains(key)) continue;
        final target = DateTime(day.year, day.month, day.day, hour, minute);
        if (!target.isAfter(now)) continue;
        final id = _notificationId('daily-activity:$key');
        if (await _schedule(
          id,
          'یادآوری فعالیت روزانه دارما',
          'امروز هنوز گردش یا تراکنشی ثبت نکرده‌اید؛ اگر فعالیت مالی داشته‌اید، آن را در دارما ثبت کنید.',
          target,
          'daily-activity:$key',
        )) {
          ids.add(id);
        }
      }
      await _saveTracked(_dailyActivityIdsKey, ids);
    } catch (_) {
      // Daily activity reminders must not interrupt accounting workflows.
    }
  }

  Future<void> clearUserSchedules() async {
    await initialize();
    await _plugin.cancelAll();
    final prefs = await _prefs;
    final keys = prefs
        .getKeys()
        .where((key) =>
            key.startsWith(_loanConfigPrefix) ||
            key.startsWith(_loanIdsPrefix) ||
            key == _counterpartyIdsKey ||
            key == _dailyActivityIdsKey ||
            key == _plannedEventIdsKey)
        .toList();
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  Future<void> syncAllReminders() async {
    try {
      await initialize();
      final prefs = await _prefs;
      final settings = await loadSettings();
      if (!settings.enabled) {
        await _plugin.cancelAll();
        return;
      }

      final loans = await DarmaDatabase.instance.getLoans(includeClosed: true);
      final activeIds = loans
          .where((loan) => loan['status'] == 'active')
          .map((loan) => (loan['id'] as num).toInt())
          .toSet();
      for (final key in prefs
          .getKeys()
          .where((key) => key.startsWith(_loanIdsPrefix))
          .toList()) {
        final id = int.tryParse(key.substring(_loanIdsPrefix.length));
        if (id != null &&
            !loans.any((loan) => (loan['id'] as num).toInt() == id)) {
          await _cancelTracked(key);
        }
      }

      for (final key in prefs
          .getKeys()
          .where((key) => key.startsWith(_loanConfigPrefix))
          .toList()) {
        final id = int.tryParse(key.substring(_loanConfigPrefix.length));
        if (id != null &&
            !loans.any((loan) => (loan['id'] as num).toInt() == id)) {
          await prefs.remove(key);
          await _cancelTracked('$_loanIdsPrefix$id');
        }
      }

      final allInstallments = await DarmaDatabase.instance
          .getLoanInstallmentsOverview(status: 'all');
      for (final loan in loans) {
        final loanId = (loan['id'] as num).toInt();
        final idsKey = '$_loanIdsPrefix$loanId';
        await _cancelTracked(idsKey);
        if (!activeIds.contains(loanId)) continue;
        final config = await loadLoanConfig(loanId);
        if (!config.enabled) continue;
        final rows = allInstallments.where((row) =>
            (row['loan_id'] as num).toInt() == loanId &&
            ((row['remaining_amount'] as num?)?.toInt() ?? 0) > 0);
        final ids = <int>[];
        for (final row in rows) {
          final due = DateTime.tryParse(row['due_date'] as String? ?? '');
          if (due == null) continue;
          final installmentId = (row['id'] as num).toInt();
          final title = loan['title'] as String? ?? 'وام';
          final no = (row['installment_no'] as num?)?.toInt() ?? 0;
          await _scheduleDateReminders(
            keyPrefix: 'loan:$loanId:installment:$installmentId',
            title: 'یادآوری قسط دارما',
            bodyPrefix: 'قسط $no وام «$title»',
            dueDate: due,
            daysBefore: config.daysBefore,
            time: config.time,
            dueDay: config.remindOnDueDay,
            overdueDaily: config.remindDailyWhenOverdue,
            payload: 'loan:$loanId:$installmentId',
            trackedIds: ids,
          );
        }
        await _saveTracked(idsKey, ids);
      }

      const creditPurchaseIdsKey = 'credit_purchase_reminder_ids';
      await _cancelTracked(creditPurchaseIdsKey);
      final creditInstallments =
          await DarmaDatabase.instance.getCreditPurchaseInstallments();
      final creditIds = <int>[];
      for (final row in creditInstallments) {
        final remaining = (row['remaining_amount'] as num?)?.toInt() ?? 0;
        if (remaining <= 0) continue;
        final due = DateTime.tryParse(row['due_date'] as String? ?? '');
        if (due == null) continue;
        final installmentId = (row['id'] as num).toInt();
        final purchaseId = (row['purchase_id'] as num).toInt();
        final no = (row['installment_no'] as num?)?.toInt() ?? 0;
        final purchaseTitle =
            row['purchase_title'] as String? ?? 'خرید اعتباری';
        final platformName = row['platform_name'] as String? ?? 'پلتفرم';
        await _scheduleDateReminders(
          keyPrefix: 'credit_purchase:$purchaseId:installment:$installmentId',
          title: 'یادآوری قسط خرید اعتباری',
          bodyPrefix: 'قسط $no خرید «$purchaseTitle» از $platformName',
          dueDate: due,
          daysBefore: settings.defaultDaysBefore,
          time: settings.defaultTime,
          dueDay: settings.remindOnDueDay,
          overdueDaily: settings.remindDailyWhenOverdue,
          payload: 'credit_purchase:$purchaseId:$installmentId',
          trackedIds: creditIds,
        );
      }
      await _saveTracked(creditPurchaseIdsKey, creditIds);

      await _cancelTracked(_counterpartyIdsKey);
      if (settings.counterpartyReminders) {
        final people = await DarmaDatabase.instance.getPeople();
        final ids = <int>[];
        for (final person in people) {
          final personId = (person['id'] as num).toInt();
          final items =
              await DarmaDatabase.instance.getCounterpartyItems(personId);
          for (final item in items) {
            final remaining = (item['remaining_amount'] as num?)?.toInt() ?? 0;
            final rawDue = item['due_date'] as String?;
            if (remaining <= 0 ||
                rawDue == null ||
                item['status'] == 'settled') {
              continue;
            }
            final due = DateTime.tryParse(rawDue);
            if (due == null) continue;
            final itemId = (item['id'] as num).toInt();
            final direction = item['direction'] as String? ?? 'payable';
            final personName = person['full_name'] as String? ?? 'شخص';
            final itemTitle = item['title'] as String? ?? 'پرونده مالی';
            await _scheduleDateReminders(
              keyPrefix: 'person:$personId:item:$itemId',
              title: direction == 'payable'
                  ? 'سررسید بدهی به شخص'
                  : 'سررسید طلب از شخص',
              bodyPrefix: '«$itemTitle» • $personName',
              dueDate: due,
              daysBefore: settings.defaultDaysBefore,
              time: settings.defaultTime,
              dueDay: settings.remindOnDueDay,
              overdueDaily: settings.remindDailyWhenOverdue,
              payload: 'person:$personId:$itemId',
              trackedIds: ids,
            );
          }
        }
        await _saveTracked(_counterpartyIdsKey, ids);
      }
      await syncPlannedFinancialEventReminders();
      await syncDailyActivityReminder();
    } catch (_) {
      // Reminder failures must never interrupt accounting operations or app startup.
    }
  }

  static const _plannedEventIdsKey = 'darma.notification.planned_event_ids';

  Future<void> syncPlannedFinancialEventReminders() async {
    await initialize();
    final settings = await loadSettings();
    await _cancelTracked(_plannedEventIdsKey);
    if (!settings.enabled) return;
    final now = DateTime.now();
    final rows = await DarmaDatabase.instance.getPlannedFinancialEvents(
      startDate: DateTime(now.year, now.month, now.day),
      endDate:
          DateTime(now.year, now.month, now.day).add(const Duration(days: 180)),
    );
    final ids = <int>[];
    for (final event in rows) {
      if ((event['reminder_enabled'] as num?)?.toInt() != 1 ||
          event['occurrence_status'] != 'planned') {
        continue;
      }
      final date = DateTime.tryParse(event['occurrence_date'] as String? ?? '');
      if (date == null) continue;
      final days = (event['reminder_days_before'] as num?)?.toInt() ?? 1;
      final targetDate = DateTime(date.year, date.month, date.day)
          .subtract(Duration(days: days));
      final today = DateTime(now.year, now.month, now.day);
      final hour = int.parse(settings.defaultTime.split(':')[0]);
      final minute = int.parse(settings.defaultTime.split(':')[1]);
      var target = DateTime(
          targetDate.year, targetDate.month, targetDate.day, hour, minute);
      // If the lead-time date/time has already passed, retain a reminder
      // on the due date instead of silently dropping this occurrence.
      if (!target.isAfter(now)) {
        target = DateTime(date.year, date.month, date.day, hour, minute);
        if (!target.isAfter(now) &&
            date.year == today.year &&
            date.month == today.month &&
            date.day == today.day) {
          target = now.add(const Duration(minutes: 1));
        }
      }
      final key = 'planned:${event['occurrence_key']}';
      final id = _notificationId(key);
      final direction = event['direction'] == 'income' ? 'دریافت' : 'پرداخت';
      if (await _schedule(
          id,
          'یادآوری برنامه مالی',
          '$direction «${event['title']}» به مبلغ ${event['amount']} ریال',
          target,
          'planned:${event['occurrence_key']}')) {
        ids.add(id);
      }
    }
    await _saveTracked(_plannedEventIdsKey, ids);
  }

  Future<void> _scheduleDateReminders({
    required String keyPrefix,
    required String title,
    required String bodyPrefix,
    required DateTime dueDate,
    required List<int> daysBefore,
    required String time,
    required bool dueDay,
    required bool overdueDaily,
    required String payload,
    required List<int> trackedIds,
  }) async {
    final parts = time.split(':');
    final hour = int.parse(parts[0]);
    final minute = int.parse(parts[1]);
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    for (final days in daysBefore.toSet()) {
      if (days <= 0) continue;
      final targetDate = due.subtract(Duration(days: days));
      final target = DateTime(
          targetDate.year, targetDate.month, targetDate.day, hour, minute);
      final id = _notificationId('$keyPrefix:before:$days');
      if (await _schedule(id, title,
          '$bodyPrefix تا $days روز دیگر سررسید می‌شود.', target, payload)) {
        trackedIds.add(id);
      }
    }
    if (dueDay) {
      final target = DateTime(due.year, due.month, due.day, hour, minute);
      final id = _notificationId('$keyPrefix:due');
      if (await _schedule(
          id, title, '$bodyPrefix امروز سررسید دارد.', target, payload)) {
        trackedIds.add(id);
      }
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (overdueDaily && due.isBefore(today)) {
      var first = DateTime(now.year, now.month, now.day, hour, minute);
      if (!first.isAfter(now)) first = first.add(const Duration(days: 1));
      final id = _notificationId('$keyPrefix:overdue-daily');
      if (await _schedule(id, 'یادآوری قسط معوق دارما',
          '$bodyPrefix هنوز تسویه نشده است.', first, payload,
          repeatDaily: true)) {
        trackedIds.add(id);
      }
    }
  }

  Future<bool> _schedule(
    int id,
    String title,
    String body,
    DateTime when,
    String payload, {
    bool repeatDaily = false,
  }) async {
    if (!when.isAfter(DateTime.now())) return false;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime(
          tz.local, when.year, when.month, when.day, when.hour, when.minute),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'darma_reminders',
          'یادآوری‌های دارما',
          channelDescription: 'یادآوری اقساط و سررسیدهای مالی',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
      matchDateTimeComponents: repeatDaily ? DateTimeComponents.time : null,
    );
    return true;
  }

  int _notificationId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  Future<void> _cancelTracked(String key) async {
    final prefs = await _prefs;
    final ids = prefs.getStringList(key) ?? const <String>[];
    for (final raw in ids) {
      final id = int.tryParse(raw);
      if (id != null) await _plugin.cancel(id);
    }
    await prefs.remove(key);
  }

  Future<void> _saveTracked(String key, List<int> ids) async {
    final prefs = await _prefs;
    await prefs.setStringList(
        key, ids.toSet().map((id) => id.toString()).toList());
  }
}

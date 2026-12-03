import 'package:flutter_test/flutter_test.dart';
import 'package:darma/services/loan_notification_service.dart';

void main() {
  group('LoanReminderConfig', () {
    test('normalizes reminder days and falls back to a valid time', () {
      final config = LoanReminderConfig.fromJson({
        'enabled': true,
        'daysBefore': [1, 7, 7, 0, -2, 14],
        'time': '27:75',
        'remindOnDueDay': false,
        'remindDailyWhenOverdue': true,
      });

      expect(config.enabled, isTrue);
      expect(config.daysBefore, [14, 7, 1]);
      expect(config.time, '09:00');
      expect(config.remindOnDueDay, isFalse);
      expect(config.remindDailyWhenOverdue, isTrue);
    });

    test('round-trips an individual loan reminder plan', () {
      const original = LoanReminderConfig(
        enabled: false,
        daysBefore: [14, 3],
        time: '08:25',
        remindOnDueDay: true,
        remindDailyWhenOverdue: true,
      );

      final restored = LoanReminderConfig.fromJson(original.toJson());

      expect(restored.toJson(), original.toJson());
    });
  });

  group('GlobalReminderSettings', () {
    test('enables daily activity reminder with a default evening time', () {
      final settings = GlobalReminderSettings.fromJson({});

      expect(settings.dailyActivityReminder, isTrue);
      expect(settings.dailyActivityTime, '20:00');
    });

    test('round-trips daily activity reminder preferences', () {
      const original = GlobalReminderSettings(
        dailyActivityReminder: false,
        dailyActivityTime: '21:35',
      );
      final restored = GlobalReminderSettings.fromJson(original.toJson());
      expect(restored.dailyActivityReminder, isFalse);
      expect(restored.dailyActivityTime, '21:35');
    });

    test('provides safe defaults for a fresh installation', () {
      final settings = GlobalReminderSettings.fromJson({});

      expect(settings.enabled, isTrue);
      expect(settings.defaultDaysBefore, [7, 3, 1]);
      expect(settings.defaultTime, '09:00');
      expect(settings.remindOnDueDay, isTrue);
      expect(settings.remindDailyWhenOverdue, isFalse);
      expect(settings.counterpartyReminders, isTrue);
    });
  });
}

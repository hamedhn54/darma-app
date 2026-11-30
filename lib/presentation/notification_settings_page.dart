import 'package:flutter/material.dart';

import '../services/loan_notification_service.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  GlobalReminderSettings _settings = const GlobalReminderSettings();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await LoanNotificationService.instance.loadSettings();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _loading = false;
    });
  }

  String _digits(String value) {
    const english = '0123456789';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      value = value.replaceAll(english[i], persian[i]);
    }
    return value;
  }

  Future<void> _pickTime() async {
    final parts = _settings.defaultTime.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
      helpText: 'ساعت پیش‌فرض اعلان‌ها',
    );
    if (picked == null) return;
    setState(() {
      _settings = _settings.copyWith(
        defaultTime:
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
      );
    });
  }

  Future<void> _pickDailyActivityTime() async {
    final parts = _settings.dailyActivityTime.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      helpText: 'ساعت یادآوری ثبت فعالیت روزانه',
    );
    if (picked == null) return;
    setState(() => _settings = _settings.copyWith(
      dailyActivityTime: '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
    ));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await LoanNotificationService.instance.saveSettings(_settings);
    bool permissionGranted = true;
    if (_settings.enabled && _settings.dailyActivityReminder) {
      permissionGranted = await LoanNotificationService.instance.requestPermission();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(permissionGranted
          ? 'تنظیمات اعلان‌ها ذخیره و زمان‌بندی شد'
          : 'تنظیمات ذخیره شد؛ برای نمایش اعلان‌ها مجوز دارما را در تنظیمات گوشی فعال کنید')),
    );
  }

  Future<void> _requestPermission() async {
    final granted =
        await LoanNotificationService.instance.requestPermission();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(granted
            ? 'مجوز اعلان‌ها فعال است'
            : 'مجوز اعلان‌ها داده نشد؛ از تنظیمات گوشی آن را فعال کنید'),
      ),
    );
  }

  Future<void> _test() async {
    try {
      final granted =
          await LoanNotificationService.instance.requestPermission();
      if (!granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('برای نمایش اعلان آزمایشی باید مجوز اعلان را فعال کنید')),
        );
        return;
      }
      await LoanNotificationService.instance.showTestNotification();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اعلان آزمایشی ارسال شد')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ارسال اعلان آزمایشی ناموفق بود: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تنظیمات اعلان‌ها')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Icon(Icons.notifications_active_outlined,
                          color: scheme.primary, size: 25),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text('یادآوری‌های مالی دارما',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w900)),
                      ),
                    ]),
                    const SizedBox(height: 7),
                    Text(
                      'اعلان‌ها روی همین گوشی زمان‌بندی می‌شوند و برای کارکردن به اینترنت نیاز ندارند.',
                      style: TextStyle(
                          fontSize: 11,
                          height: 1.7,
                          color: scheme.onSurfaceVariant),
                    ),
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('فعال بودن همه اعلان‌ها'),
                      subtitle: const Text('کلید اصلی اعلان‌های دارما'),
                      value: _settings.enabled,
                      onChanged: (value) => setState(() =>
                          _settings = _settings.copyWith(enabled: value)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('پیش‌فرض اعلان اقساط',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 5),
                    Text(
                      'این تنظیمات برای اقساط وام‌ها، خریدهای اعتباری و سررسیدهای مالی استفاده می‌شود.',
                      style: TextStyle(
                          fontSize: 10,
                          height: 1.6,
                          color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    const Text('چند روز قبل از سررسید',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [1, 3, 5, 7, 14, 30].map((day) {
                        final selected =
                            _settings.defaultDaysBefore.contains(day);
                        return FilterChip(
                          label: Text('${_digits(day.toString())} روز قبل'),
                          selected: selected,
                          onSelected: (value) {
                            final days =
                                _settings.defaultDaysBefore.toSet();
                            if (value) {
                              days.add(day);
                            } else {
                              days.remove(day);
                            }
                            final sorted = days.toList()
                              ..sort((a, b) => b.compareTo(a));
                            setState(() => _settings =
                                _settings.copyWith(defaultDaysBefore: sorted));
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 9),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.schedule_rounded),
                      title: const Text('ساعت پیش‌فرض اعلان'),
                      subtitle: Text(_digits(_settings.defaultTime)),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: _pickTime,
                    ),
                    const Divider(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('اعلان در روز سررسید'),
                      value: _settings.remindOnDueDay,
                      onChanged: (value) => setState(() => _settings =
                          _settings.copyWith(remindOnDueDay: value)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('یادآوری روزانه اقساط معوق'),
                      subtitle: const Text(
                          'تا زمان پرداخت یا تسویه قسط ادامه پیدا می‌کند'),
                      value: _settings.remindDailyWhenOverdue,
                      onChanged: (value) => setState(() => _settings =
                          _settings.copyWith(remindDailyWhenOverdue: value)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Icon(Icons.event_available_outlined,
                          color: scheme.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('یادآوری ثبت فعالیت روزانه',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ]),
                    const SizedBox(height: 5),
                    Text(
                      'اگر تا ساعت تعیین‌شده در یک روز هیچ گردش یا تراکنشی ثبت نشده باشد، دارما در نوار اعلان گوشی یادآوری می‌کند.',
                      style: TextStyle(
                          fontSize: 10,
                          height: 1.7,
                          color: scheme.onSurfaceVariant),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('یادآوری روزانه فعال باشد'),
                      subtitle: const Text('در روزهای بدون ثبت فعالیت مالی'),
                      value: _settings.dailyActivityReminder,
                      onChanged: (value) => setState(() => _settings =
                          _settings.copyWith(dailyActivityReminder: value)),
                    ),
                    if (_settings.dailyActivityReminder)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.access_time),
                        title: const Text('ساعت بررسی و یادآوری'),
                        subtitle: Text(_digits(_settings.dailyActivityTime)),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _pickDailyActivityTime,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 12),
            Card(
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 15, vertical: 5),
                secondary: Icon(Icons.people_alt_outlined,
                    color: scheme.primary),
                title: const Text('یادآوری سررسید طلب و بدهی اشخاص',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text(
                    'برای پرونده‌های دارای تاریخ سررسید و مانده باز'),
                value: _settings.counterpartyReminders,
                onChanged: (value) => setState(() => _settings =
                    _settings.copyWith(counterpartyReminders: value)),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: const Text('ذخیره و اعمال تنظیمات'),
            ),
            OutlinedButton.icon(
              onPressed: _requestPermission,
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('بررسی / فعال‌سازی مجوز اعلان گوشی'),
            ),
            OutlinedButton.icon(
              onPressed: _test,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('ارسال اعلان آزمایشی'),
            ),
            const SizedBox(height: 8),
            Text(
              'نکته: بعضی گوشی‌ها برای صرفه‌جویی باتری اجرای اعلان‌های زمان‌بندی‌شده را محدود می‌کنند. در صورت تأخیر اعلان، محدودیت باتری برنامه را در تنظیمات گوشی بررسی کنید.',
              style: TextStyle(
                  fontSize: 10,
                  height: 1.7,
                  color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

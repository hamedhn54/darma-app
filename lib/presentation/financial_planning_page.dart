import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';
import 'widgets/amount_calculator.dart';
import 'widgets/recent_account_picker.dart';
import '../services/loan_notification_service.dart';

String _faDigits(String value) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  return value.replaceAllMapped(
      RegExp(r'[0-9]'), (m) => digits[int.parse(m[0]!)]);
}

String _jalaliLabel(DateTime date) {
  final j = Jalali.fromDateTime(date);
  return '${_faDigits(j.year.toString())}/${_faDigits(j.month.toString().padLeft(2, '0'))}/${_faDigits(j.day.toString().padLeft(2, '0'))}';
}

class FinancialCalendarPage extends StatefulWidget {
  const FinancialCalendarPage({super.key});
  @override
  State<FinancialCalendarPage> createState() => _FinancialCalendarPageState();
}

class _FinancialCalendarPageState extends State<FinancialCalendarPage> {
  Jalali month = Jalali.now();
  DateTime selected = DateTime.now();
  bool loading = true;
  List<Map<String, Object?>> events = [];
  String eventFilter = 'all';
  final money = NumberFormat('#,###', 'en_US');
  static const monthNames = [
    'فروردین',
    'اردیبهشت',
    'خرداد',
    'تیر',
    'مرداد',
    'شهریور',
    'مهر',
    'آبان',
    'آذر',
    'دی',
    'بهمن',
    'اسفند'
  ];
  static const weekdays = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    final start = Jalali(month.year, month.month, 1).toDateTime();
    final next = month.month == 12
        ? Jalali(month.year + 1, 1, 1).toDateTime()
        : Jalali(month.year, month.month + 1, 1).toDateTime();
    final end = next.subtract(const Duration(days: 1));
    final rows = await DarmaDatabase.instance
        .getFinancialCalendarEvents(startDate: start, endDate: end);
    final planned = await DarmaDatabase.instance
        .getPlannedFinancialEvents(startDate: start, endDate: end);
    if (!mounted) return;
    final plannedRows = planned
        .map((e) => <String, Object?>{
              ...e,
              'base_event_date': e['event_date'],
              'event_date': e['occurrence_date'],
              'event_type': 'planned',
              'event_status': e['occurrence_status'] == 'completed'
                  ? 'انجام‌شده'
                  : e['occurrence_status'] == 'skipped'
                      ? 'لغوشده'
                      : 'برنامه‌ریزی‌شده',
              'source_id': e['id'],
            })
        .toList();
    setState(() {
      events = [...rows, ...plannedRows]..sort((a, b) =>
          (a['event_date'] as String).compareTo(b['event_date'] as String));
      loading = false;
    });
  }

  void shift(int delta) {
    var year = month.year;
    var monthNumber = month.month + delta;
    while (monthNumber < 1) {
      monthNumber += 12;
      year--;
    }
    while (monthNumber > 12) {
      monthNumber -= 12;
      year++;
    }
    final value = Jalali(year, monthNumber, 1);
    setState(() {
      month = value;
      selected = Jalali(value.year, value.month, 1).toDateTime();
    });
    load();
  }

  List<Map<String, Object?>> get selectedEvents => events.where((e) {
        final date = DateTime.tryParse(e['event_date'] as String? ?? '');
        final sameDay = date != null &&
            date.year == selected.year &&
            date.month == selected.month &&
            date.day == selected.day;
        if (!sameDay) return false;
        if (eventFilter == 'all') return true;
        if (eventFilter == 'planned') return e['event_type'] == 'planned';
        if (eventFilter == 'installments') {
          return e['event_type'] == 'loan_installment' ||
              e['event_type'] == 'credit_installment';
        }
        if (eventFilter == 'people') return e['event_type'] == 'counterparty';
        if (eventFilter == 'transactions') {
          return e['event_type'] == 'transaction';
        }
        return true;
      }).toList();

  Future<void> _editPlannedEvent({Map<String, Object?>? event}) async {
    final title = TextEditingController(text: event?['title'] as String? ?? '');
    final amount = TextEditingController(
        text: event == null ? '' : formatPersianNumber(event['amount']));
    final note = TextEditingController(text: event?['note'] as String? ?? '');
    DateTime date = DateTime.tryParse(event?['base_event_date'] as String? ??
            event?['event_date'] as String? ??
            '') ??
        selected;
    String direction = event?['direction'] as String? ?? 'expense';
    String recurrence = event?['recurrence'] as String? ?? 'none';
    bool reminder = (event?['reminder_enabled'] as num?)?.toInt() != 0;
    int reminderDays = (event?['reminder_days_before'] as num?)?.toInt() ?? 1;
    final key = GlobalKey<FormState>();
    if (!mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialog) => AlertDialog(
                  title: Text(event == null
                      ? 'برنامه مالی جدید'
                      : 'ویرایش برنامه مالی'),
                  content: SizedBox(
                      width: 420,
                      child: SingleChildScrollView(
                          child: Form(
                              key: key,
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextFormField(
                                        controller: title,
                                        decoration: const InputDecoration(
                                            labelText: 'عنوان رویداد'),
                                        validator: (v) =>
                                            v == null || v.trim().isEmpty
                                                ? 'عنوان الزامی است'
                                                : null),
                                    const SizedBox(height: 10),
                                    AmountCalculatorField(
                                        controller: amount,
                                        label: 'مبلغ (ریال)',
                                        validator: (v) =>
                                            parseLocalizedInteger(v ?? '') <= 0
                                                ? 'مبلغ معتبر وارد کنید'
                                                : null),
                                    const SizedBox(height: 10),
                                    SegmentedButton<String>(
                                        segments: const [
                                          ButtonSegment(
                                              value: 'expense',
                                              label: Text('پرداخت'),
                                              icon: Icon(Icons.north_east)),
                                          ButtonSegment(
                                              value: 'income',
                                              label: Text('دریافت'),
                                              icon: Icon(Icons.south_west))
                                        ],
                                        selected: {
                                          direction
                                        },
                                        onSelectionChanged: (v) => setDialog(
                                            () => direction = v.first)),
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                        onPressed: () async {
                                          final picked = await showDatePicker(
                                              context: ctx,
                                              initialDate: date,
                                              firstDate: DateTime(2000),
                                              lastDate: DateTime(2100));
                                          if (picked != null) {
                                            setDialog(() => date = picked);
                                          }
                                        },
                                        icon: const Icon(Icons.event),
                                        label: Text(
                                            'تاریخ: ${_jalaliLabel(date)}')),
                                    const SizedBox(height: 10),
                                    DropdownButtonFormField<String>(
                                        initialValue: recurrence,
                                        decoration: const InputDecoration(
                                            labelText: 'تکرار'),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'none',
                                              child: Text('بدون تکرار')),
                                          DropdownMenuItem(
                                              value: 'weekly',
                                              child: Text('هفتگی')),
                                          DropdownMenuItem(
                                              value: 'monthly',
                                              child: Text('ماهانه')),
                                          DropdownMenuItem(
                                              value: 'yearly',
                                              child: Text('سالانه')),
                                        ],
                                        onChanged: (v) => setDialog(
                                            () => recurrence = v ?? 'none')),
                                    SwitchListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('یادآوری اعلان'),
                                        value: reminder,
                                        onChanged: (v) =>
                                            setDialog(() => reminder = v)),
                                    if (reminder)
                                      DropdownButtonFormField<int>(
                                          initialValue: reminderDays,
                                          decoration: const InputDecoration(
                                              labelText:
                                                  'چند روز قبل یادآوری شود؟'),
                                          items: List.generate(
                                              31,
                                              (i) => DropdownMenuItem(
                                                  value: i,
                                                  child: Text(i == 0
                                                      ? 'روز سررسید'
                                                      : '$i روز قبل'))),
                                          onChanged: (v) => setDialog(
                                              () => reminderDays = v ?? 1)),
                                    TextFormField(
                                        controller: note,
                                        decoration: const InputDecoration(
                                            labelText: 'یادداشت (اختیاری)')),
                                  ])))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed: () {
                          if (key.currentState!.validate()) {
                            Navigator.pop(ctx, true);
                          }
                        },
                        child: const Text('ذخیره'))
                  ],
                )));
    if (saved == true) {
      try {
        final value = parseLocalizedInteger(amount.text);
        if (event == null) {
          await DarmaDatabase.instance.createPlannedFinancialEvent(
              title: title.text,
              amount: value,
              direction: direction,
              eventDate: date,
              recurrence: recurrence,
              reminderEnabled: reminder,
              reminderDaysBefore: reminderDays,
              note: note.text);
        } else {
          await DarmaDatabase.instance.updatePlannedFinancialEvent(
              id: event['id'] as int,
              title: title.text,
              amount: value,
              direction: direction,
              eventDate: date,
              recurrence: recurrence,
              reminderEnabled: reminder,
              reminderDaysBefore: reminderDays,
              note: note.text);
        }
        if (reminder) {
          await LoanNotificationService.instance.requestPermission();
        }
        await LoanNotificationService.instance.syncAllReminders();
        await load();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
    }
    title.dispose();
    amount.dispose();
    note.dispose();
  }

  Future<void> _changePlannedStatus(
      Map<String, Object?> event, String status) async {
    await DarmaDatabase.instance.setPlannedFinancialEventOccurrenceStatus(
      eventId: event['id'] as int,
      occurrenceDate: DateTime.parse(event['event_date'] as String),
      status: status,
    );
    await LoanNotificationService.instance.syncAllReminders();
    await load();
  }

  Future<void> _deletePlannedEvent(Map<String, Object?> event) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('حذف رویداد'),
              content: Text('«${event['title']}» حذف شود؟'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('انصراف')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('حذف'))
              ],
            ));
    if (ok == true) {
      await DarmaDatabase.instance
          .deletePlannedFinancialEvent(event['id'] as int);
      await LoanNotificationService.instance.syncAllReminders();
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final firstWeekday =
        (Jalali(month.year, month.month, 1).toDateTime().weekday + 1) % 7;
    final days = month.monthLength;
    final cells = ((firstWeekday + days + 6) ~/ 7) * 7;
    return Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('تقویم مالی'), actions: [
            IconButton(
                tooltip: 'پیش‌بینی جریان نقدی',
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const FinancialCashflowPage())),
                icon: const Icon(Icons.insights_outlined))
          ]),
          floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _editPlannedEvent(),
              icon: const Icon(Icons.add),
              label: const Text('رویداد جدید')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      Row(children: [
                        IconButton(
                            onPressed: () => shift(-1),
                            icon: const Icon(Icons.chevron_right)),
                        Expanded(
                            child: Center(
                                child: Text(
                                    '${monthNames[month.month - 1]} ${_faDigits(month.year.toString())}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 17)))),
                        IconButton(
                            onPressed: () => shift(1),
                            icon: const Icon(Icons.chevron_left)),
                        TextButton(
                            onPressed: () {
                              final now = Jalali.now();
                              setState(() {
                                month = now;
                                selected = now.toDateTime();
                              });
                              load();
                            },
                            child: const Text('امروز')),
                      ]),
                      const SizedBox(height: 8),
                      Row(
                          children: weekdays
                              .map((d) => Expanded(
                                  child: Center(
                                      child: Text(d,
                                          style: TextStyle(
                                              color: scheme.onSurfaceVariant,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700)))))
                              .toList()),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cells,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 7,
                                mainAxisSpacing: 5,
                                crossAxisSpacing: 5,
                                childAspectRatio: 1.05),
                        itemBuilder: (context, index) {
                          final day = index - firstWeekday + 1;
                          if (day < 1 || day > days) {
                            return const SizedBox.shrink();
                          }
                          final date =
                              Jalali(month.year, month.month, day).toDateTime();
                          final hasEvent = events.any((e) {
                            final d = DateTime.tryParse(
                                e['event_date'] as String? ?? '');
                            return d != null &&
                                d.year == date.year &&
                                d.month == date.month &&
                                d.day == date.day;
                          });
                          final active = selected.year == date.year &&
                              selected.month == date.month &&
                              selected.day == date.day;
                          return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(() => selected = date),
                              child: Container(
                                decoration: BoxDecoration(
                                    color: active
                                        ? scheme.primary.withValues(alpha: .18)
                                        : null,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                        color: active
                                            ? scheme.primary
                                            : scheme.outline
                                                .withValues(alpha: .25))),
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(_faDigits(day.toString()),
                                          style: TextStyle(
                                              fontWeight: active
                                                  ? FontWeight.w900
                                                  : FontWeight.w500,
                                              color: active
                                                  ? scheme.primary
                                                  : null)),
                                      const SizedBox(height: 3),
                                      if (hasEvent)
                                        Container(
                                            width: 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                                color: scheme.tertiary,
                                                shape: BoxShape.circle)),
                                    ]),
                              ));
                        },
                      ),
                    ]))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: Text('رویدادهای ${_jalaliLabel(selected)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 15))),
              Text('${_faDigits(selectedEvents.length.toString())} رویداد',
                  style:
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 11)),
            ]),
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final option in const [
                    ('all', 'همه'),
                    ('planned', 'برنامه‌ها'),
                    ('installments', 'اقساط'),
                    ('people', 'اشخاص'),
                    ('transactions', 'تراکنش‌ها')
                  ])
                    Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FilterChip(
                            label: Text(option.$2),
                            selected: eventFilter == option.$1,
                            onSelected: (_) =>
                                setState(() => eventFilter = option.$1))),
                ])),
            if (selectedEvents.isNotEmpty)
              Builder(builder: (context) {
                final counted = selectedEvents
                    .where((e) =>
                        e['event_type'] != 'planned' ||
                        e['event_status'] == 'برنامه‌ریزی‌شده')
                    .toList();
                final incoming = counted
                    .where((e) =>
                        e['direction'] == 'income' ||
                        e['direction'] == 'receivable')
                    .fold<int>(
                        0, (s, e) => s + ((e['amount'] as num?)?.toInt() ?? 0));
                final outgoing = counted.fold<int>(0, (s, e) {
                  final direction = e['direction'];
                  if (direction == 'expense' || direction == 'payable') {
                    return s + ((e['amount'] as num?)?.toInt() ?? 0);
                  }
                  if (direction == 'transfer') {
                    return s + ((e['fee'] as num?)?.toInt() ?? 0);
                  }
                  return s;
                });
                return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'دریافت: ${money.format(incoming)} ریال  •  پرداخت: ${money.format(outgoing)} ریال',
                        style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700)));
              }),
            if (loading)
              const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: CircularProgressIndicator()))
            else if (selectedEvents.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                      child: Text('برای این روز رویداد مالی ثبت نشده است')))
            else
              ...selectedEvents.map((e) {
                final type = e['event_type'] as String? ?? '';
                final direction = e['direction'] as String? ?? '';
                final isIncome =
                    direction == 'income' || direction == 'receivable';
                final isDone = e['event_status'] == 'انجام‌شده';
                final color = isDone
                    ? scheme.tertiary
                    : isIncome
                        ? Colors.green
                        : scheme.error;
                final date =
                    DateTime.tryParse(e['event_date'] as String? ?? '');
                return Card(
                    child: ListTile(
                  leading: CircleAvatar(
                      backgroundColor: color.withValues(alpha: .12),
                      child: Icon(
                          type == 'transaction'
                              ? Icons.receipt_long_outlined
                              : type.contains('installment')
                                  ? Icons.event_repeat_outlined
                                  : Icons.people_outline,
                          color: color)),
                  title: Text(e['title'] as String? ?? 'رویداد مالی',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 12)),
                  subtitle: Text(
                      '${date == null ? '' : _jalaliLabel(date)} • ${e['event_status'] ?? ''}',
                      style: TextStyle(
                          fontSize: 10, color: scheme.onSurfaceVariant)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                        '${money.format((e['amount'] as num?)?.toInt() ?? 0)} ریال',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: color)),
                    if (type == 'planned')
                      PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'edit') _editPlannedEvent(event: e);
                            if (v == 'complete') {
                              _changePlannedStatus(e, 'completed');
                            }
                            if (v == 'cancel') {
                              _changePlannedStatus(e, 'skipped');
                            }
                            if (v == 'delete') _deletePlannedEvent(e);
                          },
                          itemBuilder: (_) => [
                                const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('ویرایش برنامه مالی')),
                                const PopupMenuItem(
                                    value: 'complete',
                                    child: Text(
                                        'علامت‌گذاری این نوبت به‌عنوان انجام‌شده')),
                                const PopupMenuItem(
                                    value: 'cancel',
                                    child: Text('رد کردن این نوبت')),
                                const PopupMenuItem(
                                    value: 'delete', child: Text('حذف')),
                              ]),
                  ]),
                ));
              }),
            const SizedBox(height: 18),
            Text(
                'رویدادهای این تقویم از تراکنش‌ها، اقساط وام، خریدهای اعتباری و سررسید اشخاص استخراج می‌شوند.',
                style: TextStyle(
                    fontSize: 10, color: scheme.onSurfaceVariant, height: 1.7)),
          ]),
        ));
  }
}

class FinancialGoalsPage extends StatefulWidget {
  const FinancialGoalsPage({super.key});
  @override
  State<FinancialGoalsPage> createState() => _FinancialGoalsPageState();
}

class _FinancialGoalsPageState extends State<FinancialGoalsPage> {
  List<Map<String, Object?>> goals = [];
  List<Map<String, Object?>> accounts = [];
  Map<int, List<Map<String, Object?>>> contributionsByGoal = {};
  bool loading = true;
  final money = NumberFormat('#,###', 'en_US');
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    final values = await Future.wait([
      DarmaDatabase.instance.getFinancialGoals(),
      DarmaDatabase.instance.getTransactionAccounts('asset'),
    ]);
    final histories = await Future.wait(values[0].map((g) => DarmaDatabase
        .instance
        .getFinancialGoalContributions((g['id'] as num).toInt())));
    if (!mounted) return;
    setState(() {
      goals = values[0];
      accounts = values[1]
          .where((a) =>
              (a['child_count'] as num?)?.toInt() == 0 &&
              a['account_kind'] != null)
          .toList();
      contributionsByGoal = {
        for (var i = 0; i < values[0].length; i++)
          (values[0][i]['id'] as num).toInt(): histories[i]
      };
      loading = false;
    });
  }

  void message(String value) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(value)));

  Future<void> editGoal({Map<String, Object?>? goal}) async {
    final title = TextEditingController(text: goal?['title'] as String? ?? '');
    final amount = TextEditingController(
        text: goal == null ? '' : formatPersianNumber(goal['target_amount']));
    final note = TextEditingController(text: goal?['note'] as String? ?? '');
    DateTime? date = DateTime.tryParse(goal?['target_date'] as String? ?? '');
    int? accountId;
    if (goal != null && accounts.any((a) => a['id'] == goal['account_id'])) {
      accountId = goal['account_id'] as int?;
    }
    final formKey = GlobalKey<FormState>();
    bool accountError = false;
    final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialog) => AlertDialog(
                  title:
                      Text(goal == null ? 'هدف مالی جدید' : 'ویرایش هدف مالی'),
                  content: SizedBox(
                      width: 420,
                      child: SingleChildScrollView(
                          child: Form(
                              key: formKey,
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextFormField(
                                        controller: title,
                                        decoration: const InputDecoration(
                                            labelText: 'عنوان هدف'),
                                        validator: (v) =>
                                            v == null || v.trim().isEmpty
                                                ? 'عنوان را وارد کنید'
                                                : null),
                                    const SizedBox(height: 10),
                                    AmountCalculatorField(
                                        controller: amount,
                                        label: 'مبلغ هدف (ریال)',
                                        validator: (v) =>
                                            parseLocalizedInteger(v ?? '') <= 0
                                                ? 'مبلغ معتبر وارد کنید'
                                                : null),
                                    const SizedBox(height: 10),
                                    if (accountId != null)
                                      RecentAccountPicker(
                                          accounts: accounts,
                                          selectedId: accountId!,
                                          label: 'حساب اختصاصی هدف *',
                                          onChanged: (value) => setDialog(() {
                                                accountId = value;
                                                accountError = false;
                                              }))
                                    else
                                      OutlinedButton.icon(
                                          onPressed: () async {
                                            final value = await showModalBottomSheet<int>(
                                              context: ctx,
                                              showDragHandle: true,
                                              builder: (_) => const SizedBox.shrink(),
                                            );
                                            if (value != null) {
                                              setDialog(() => accountId = value);
                                            }
                                          },
                                          icon: const Icon(Icons.account_balance_wallet_outlined),
                                          label: const Text('انتخاب حساب اختصاصی هدف')),
                                    if (accountError)
                                      const Align(
                                        alignment: Alignment.centerRight,
                                        child: Padding(
                                          padding: EdgeInsets.only(top: 5),
                                          child: Text(
                                            'اتصال هدف به حساب بانکی، صندوق یا کیف پول الزامی است',
                                            style: TextStyle(color: Colors.red, fontSize: 11),
                                          ),
                                        ),
                                      ),
                                    if (goal != null &&
                                        goal['account_id'] == null &&
                                        ((goal['legacy_progress'] as num?)
                                                    ?.toInt() ??
                                                0) >
                                            0)
                                      Text(
                                          'مبلغ ثبت‌شده در نسخه قبلی: ${money.format((goal['legacy_progress'] as num).toInt())} ریال. این مبلغ تا زمان انتقال واقعی به حساب اختصاصی، موجودی قابل برداشت محسوب نمی‌شود.',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Theme.of(ctx)
                                                  .colorScheme
                                                  .error)),
                                    const SizedBox(height: 6),
                                    Text(
                                        'مبالغ تأمین مالی و برداشت از طریق انتقال واقعی به این حساب ثبت می‌شوند.',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Theme.of(ctx)
                                                .colorScheme
                                                .onSurfaceVariant)),
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                        onPressed: () async {
                                          final picked = await showDatePicker(
                                              context: ctx,
                                              initialDate:
                                                  date ?? DateTime.now(),
                                              firstDate: DateTime(2000),
                                              lastDate: DateTime(2100));
                                          if (picked != null) {
                                            setDialog(() => date = picked);
                                          }
                                        },
                                        icon: const Icon(Icons.event),
                                        label: Text(date == null
                                            ? 'تعیین مهلت هدف'
                                            : _jalaliLabel(date!))),
                                    TextFormField(
                                        controller: note,
                                        decoration: const InputDecoration(
                                            labelText: 'یادداشت (اختیاری)')),
                                  ])))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed: () {
                          if (!formKey.currentState!.validate()) return;
                          if (accountId == null) {
                            setDialog(() => accountError = true);
                            return;
                          }
                          Navigator.pop(ctx, true);
                        },
                        child: const Text('ذخیره'))
                  ],
                )));
    if (saved == true) {
      try {
        final target =
            int.parse(amount.text.replaceAll(',', '').replaceAll('٬', ''));
        if (goal == null) {
          await DarmaDatabase.instance.createFinancialGoal(
              title: title.text,
              targetAmount: target,
              targetDate: date,
              accountId: accountId,
              note: note.text);
        } else {
          await DarmaDatabase.instance.updateFinancialGoal(
              goalId: goal['id'] as int,
              title: title.text,
              targetAmount: target,
              targetDate: date,
              accountId: accountId,
              note: note.text);
        }
        await load();
      } catch (e) {
        message(e.toString().replaceFirst('Bad state: ', ''));
      }
    }
    title.dispose();
    amount.dispose();
    note.dispose();
  }

  Future<void> changeStatus(Map<String, Object?> goal, String status) async {
    await DarmaDatabase.instance
        .setFinancialGoalStatus(goal['id'] as int, status);
    await load();
  }

  Future<void> deleteGoal(Map<String, Object?> goal) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('حذف هدف'),
                content: Text('هدف «${goal['title']}» حذف شود؟'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('انصراف')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('حذف'))
                ]));
    if (ok == true) {
      try {
        await DarmaDatabase.instance.deleteFinancialGoal(goal['id'] as int);
        await load();
      } catch (e) {
        message(e.toString().replaceFirst('Bad state: ', ''));
      }
    }
  }

  Future<void> addContribution(Map<String, Object?> goal) async {
    final goalAccountId = goal['account_id'] as int?;
    if (goalAccountId == null) {
      message(
          'ابتدا هدف را ویرایش و به یک حساب بانکی، صندوق یا کیف پول متصل کنید.');
      return;
    }
    final sourceAccounts =
        (await DarmaDatabase.instance.getTransactionAccounts('asset'))
            .where((a) =>
                (a['child_count'] as num?)?.toInt() == 0 &&
                a['account_kind'] != null &&
                a['id'] != goalAccountId)
            .toList();
    if (sourceAccounts.isEmpty) {
      message('حساب مبدأ دیگری برای تأمین مالی تعریف نشده است.');
      return;
    }
    final amount = TextEditingController();
    final note = TextEditingController();
    DateTime date = DateTime.now();
    int sourceId = sourceAccounts.first['id'] as int;
    final key = GlobalKey<FormState>();
    if (!mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialog) => AlertDialog(
                  title: const Text('تأمین مالی هدف'),
                  content: Form(
                      key: key,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        AmountCalculatorField(
                            controller: amount,
                            label: 'مبلغ انتقال (ریال)',
                            validator: (v) =>
                                parseLocalizedInteger(v ?? '') <= 0
                                    ? 'مبلغ معتبر وارد کنید'
                                    : null),
                        const SizedBox(height: 10),
                        RecentAccountPicker(
                            accounts: sourceAccounts,
                            selectedId: sourceId,
                            label: 'حساب مبدأ',
                            onChanged: (value) =>
                                setDialog(() => sourceId = value)),
                        OutlinedButton.icon(
                            onPressed: () async {
                              final p = await showDatePicker(
                                  context: ctx,
                                  initialDate: date,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100));
                              if (p != null) setDialog(() => date = p);
                            },
                            icon: const Icon(Icons.event),
                            label: Text(_jalaliLabel(date))),
                        TextFormField(
                            controller: note,
                            decoration: const InputDecoration(
                                labelText: 'توضیح (اختیاری)')),
                        Text(
                            'مبلغ با یک انتقال واقعی از حساب مبدأ به حساب اختصاصی هدف منتقل می‌شود.',
                            style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(ctx)
                                    .colorScheme
                                    .onSurfaceVariant)),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed: () {
                          if (key.currentState!.validate()) {
                            Navigator.pop(ctx, true);
                          }
                        },
                        child: const Text('انتقال و ثبت'))
                  ],
                )));
    if (saved == true) {
      try {
        await DarmaDatabase.instance.addTransfer(
            title: 'تأمین مالی: ${goal['title'] as String}',
            amount:
                int.parse(amount.text.replaceAll(',', '').replaceAll('٬', '')),
            fromAccountId: sourceId,
            toAccountId: goalAccountId,
            transactionDate: date,
            note: note.text);
        message('تأمین مالی با انتقال واقعی ثبت شد.');
        await load();
      } catch (e) {
        message(e.toString().replaceFirst('Bad state: ', ''));
      }
    }
    amount.dispose();
    note.dispose();
  }

  Future<void> showContributionHistory(Map<String, Object?> goal) async {
    final rows = await DarmaDatabase.instance
        .getFinancialGoalContributions(goal['id'] as int);
    if (!mounted) return;
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text('تاریخچه تأمین مالی • ${goal['title']}'),
              content: SizedBox(
                  width: 420,
                  child: rows.isEmpty
                      ? const Text('هنوز سابقه‌ای ثبت نشده است')
                      : ListView(
                          shrinkWrap: true,
                          children: rows.map((r) {
                            final date = DateTime.tryParse(
                                r['contribution_date'] as String? ?? '');
                            final movement =
                                r['movement_type'] as String? ?? 'legacy';
                            final withdrawal = movement == 'withdrawal';
                            final label = movement == 'funding'
                                ? 'تأمین مالی'
                                : withdrawal
                                    ? 'برداشت از هدف'
                                    : 'سابقه قدیمی';
                            final sign = withdrawal ? '−' : '+';
                            return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                    withdrawal
                                        ? Icons.north_east
                                        : Icons.south_west,
                                    color: withdrawal
                                        ? Colors.orange
                                        : Colors.green),
                                title: Text(
                                    '$sign${money.format((r['amount'] as num).toInt())} ریال',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                    '$label • ${date == null ? '' : _jalaliLabel(date)} • ${r['source_account_name'] ?? r['counter_account_name'] ?? ''} ${r['note'] ?? ''}',
                                    style: const TextStyle(fontSize: 10)),
                                trailing: r['transaction_id'] == null
                                    ? IconButton(
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () async {
                                          await DarmaDatabase.instance
                                              .deleteFinancialGoalContribution(
                                                  r['id'] as int);
                                          if (ctx.mounted) Navigator.pop(ctx);
                                          await load();
                                          if (mounted) {
                                            showContributionHistory(goal);
                                          }
                                        })
                                    : const Icon(Icons.verified_outlined));
                          }).toList())),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('بستن'))
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = goals.where((g) => g['status'] == 'active').toList();
    final totalTarget =
        active.fold<int>(0, (s, g) => s + (g['target_amount'] as num).toInt());
    final totalProgress = active.fold<int>(
        0, (s, g) => s + (g['current_progress'] as num).toInt());
    return Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('اهداف مالی'), actions: [
            IconButton(onPressed: () => editGoal(), icon: const Icon(Icons.add))
          ]),
          floatingActionButton: FloatingActionButton.extended(
              onPressed: () => editGoal(),
              icon: const Icon(Icons.add),
              label: const Text('هدف جدید')),
          body: loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('نمای کلی اهداف فعال',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 10),
                                  Text(
                                      'پیشرفت ${money.format(totalProgress)} از ${money.format(totalTarget)} ریال',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12)),
                                  const SizedBox(height: 8),
                                  LinearProgressIndicator(
                                      value: totalTarget == 0
                                          ? 0
                                          : (totalProgress / totalTarget)
                                              .clamp(0, 1)
                                              .toDouble(),
                                      minHeight: 7),
                                  const SizedBox(height: 6),
                                  Text('${active.length} هدف فعال',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: scheme.onSurfaceVariant)),
                                ]))),
                    if (goals.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(32),
                          child:
                              Center(child: Text('هنوز هدف مالی ثبت نشده است')))
                    else
                      ...goals.map((g) {
                        final target = (g['target_amount'] as num).toInt();
                        final current = (g['current_progress'] as num).toInt();
                        final ratio = target == 0 ? 0.0 : current / target;
                        final status = g['status'] as String;
                        final date = DateTime.tryParse(
                            g['target_date'] as String? ?? '');
                        return Card(
                            child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(children: [
                                        Expanded(
                                            child: Text(g['title'] as String,
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 14))),
                                        PopupMenuButton<String>(
                                            onSelected: (v) {
                                              if (v == 'edit') {
                                                editGoal(goal: g);
                                              }
                                              if (v == 'contribute') {
                                                addContribution(g);
                                              }
                                              if (v == 'history') {
                                                showContributionHistory(g);
                                              }
                                              if (v == 'pause') {
                                                changeStatus(g, 'paused');
                                              }
                                              if (v == 'resume') {
                                                changeStatus(g, 'active');
                                              }
                                              if (v == 'complete') {
                                                changeStatus(g, 'completed');
                                              }
                                              if (v == 'delete') deleteGoal(g);
                                            },
                                            itemBuilder: (_) => [
                                                  const PopupMenuItem(
                                                      value: 'edit',
                                                      child:
                                                          Text('ویرایش هدف')),
                                                  const PopupMenuItem(
                                                      value: 'contribute',
                                                      child: Text(
                                                          'ثبت تأمین مالی')),
                                                  const PopupMenuItem(
                                                      value: 'history',
                                                      child: Text(
                                                          'تاریخچه تأمین مالی')),
                                                  if (status == 'active')
                                                    const PopupMenuItem(
                                                        value: 'pause',
                                                        child:
                                                            Text('توقف موقت')),
                                                  if (status == 'paused')
                                                    const PopupMenuItem(
                                                        value: 'resume',
                                                        child:
                                                            Text('فعال‌سازی')),
                                                  if (status != 'completed')
                                                    const PopupMenuItem(
                                                        value: 'complete',
                                                        child:
                                                            Text('تکمیل هدف')),
                                                  const PopupMenuItem(
                                                      value: 'delete',
                                                      child: Text('حذف')),
                                                ])
                                      ]),
                                      Text(
                                          '${money.format(current)} از ${money.format(target)} ریال',
                                          style: TextStyle(
                                              color: scheme.onSurfaceVariant,
                                              fontSize: 11)),
                                      if (g['account_id'] == null)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 5),
                                            child: Text(
                                                'این هدف هنوز حساب اختصاصی ندارد و در موجودی قابل برداشت محاسبه نمی‌شود. مبلغ قدیمی ثبت‌شده: ${money.format((g['legacy_progress'] as num?)?.toInt() ?? 0)} ریال',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    color: scheme.error))),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(
                                          value: ratio.clamp(0, 1).toDouble(),
                                          minHeight: 7,
                                          color: status == 'completed'
                                              ? scheme.tertiary
                                              : scheme.primary),
                                      const SizedBox(height: 7),
                                      Row(children: [
                                        Expanded(
                                            child: Text(
                                                '${(ratio * 100).toStringAsFixed(1)}٪ تحقق • ${g['account_name'] as String? ?? 'نیازمند اتصال حساب'}',
                                                style: const TextStyle(
                                                    fontSize: 10))),
                                        if (date != null)
                                          Text('مهلت: ${_jalaliLabel(date)}',
                                              style:
                                                  const TextStyle(fontSize: 10))
                                      ]),
                                      if (date != null &&
                                          date.isAfter(DateTime.now()) &&
                                          target > current)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 7),
                                            child: Builder(builder: (context) {
                                              final daysLeft = date
                                                  .difference(DateTime.now())
                                                  .inDays
                                                  .clamp(1, 36500);
                                              return Text(
                                                  'نیاز به تأمین ماهانه: ${money.format(((target - current) * 30 / daysLeft).ceil())} ریال • هفتگی: ${money.format(((target - current) * 7 / daysLeft).ceil())} ریال',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      color: scheme
                                                          .onSurfaceVariant));
                                            })),
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 9),
                                          child: Row(children: [
                                            for (final milestone in [
                                              25,
                                              50,
                                              75,
                                              100
                                            ])
                                              Expanded(
                                                  child: Column(children: [
                                                LinearProgressIndicator(
                                                    value:
                                                        ratio * 100 >= milestone
                                                            ? 1
                                                            : 0,
                                                    minHeight: 4,
                                                    color: ratio * 100 >=
                                                            milestone
                                                        ? scheme.tertiary
                                                        : scheme
                                                            .outlineVariant),
                                                const SizedBox(height: 3),
                                                Text('$milestone٪',
                                                    style: TextStyle(
                                                        fontSize: 9,
                                                        color: ratio * 100 >=
                                                                milestone
                                                            ? scheme.tertiary
                                                            : scheme
                                                                .onSurfaceVariant))
                                              ]))
                                          ])),
                                      if ((contributionsByGoal[
                                                  g['id'] as int] ??
                                              [])
                                          .isNotEmpty)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 6),
                                            child: Builder(builder: (context) {
                                              final rows = contributionsByGoal[
                                                      g['id'] as int] ??
                                                  [];
                                              final cutoff = DateTime.now()
                                                  .subtract(
                                                      const Duration(days: 90));
                                              final recent = rows.where((r) {
                                                final d = DateTime.tryParse(
                                                    r['contribution_date']
                                                            as String? ??
                                                        '');
                                                return d != null &&
                                                    !d.isBefore(cutoff) &&
                                                    !d.isAfter(DateTime.now());
                                              }).fold<int>(
                                                  0,
                                                  (s, r) =>
                                                      s +
                                                      (r['amount'] as num)
                                                          .toInt());
                                              final remaining =
                                                  (target - current)
                                                      .clamp(0, target);
                                              final estimateDays = recent > 0
                                                  ? (remaining * 90 / recent)
                                                      .ceil()
                                                  : 0;
                                              final forecastDate =
                                                  estimateDays > 0
                                                      ? DateTime.now().add(
                                                          Duration(
                                                              days:
                                                                  estimateDays))
                                                      : null;
                                              return Text(
                                                  '${rows.length} سابقه تأمین مالی • ${forecastDate == null ? 'برای پیش‌بینی، سابقه ۹۰ روزه لازم است' : 'زمان تقریبی تحقق با روند اخیر: ${_jalaliLabel(forecastDate)}'}',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      color: scheme
                                                          .onSurfaceVariant));
                                            })),
                                      if (status != 'active')
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 6),
                                            child: Text(
                                                status == 'paused'
                                                    ? 'متوقف‌شده'
                                                    : 'تکمیل‌شده',
                                                style: TextStyle(
                                                    color: scheme.tertiary,
                                                    fontSize: 10,
                                                    fontWeight:
                                                        FontWeight.w700))),
                                    ])));
                      }),
                  ])),
        ));
  }
}

class FinancialCashflowPage extends StatefulWidget {
  const FinancialCashflowPage({super.key});
  @override
  State<FinancialCashflowPage> createState() => _FinancialCashflowPageState();
}

class _FinancialCashflowPageState extends State<FinancialCashflowPage> {
  int days = 30;
  bool loading = true;
  Map<String, Object?> forecast = {};
  final money = NumberFormat('#,###', 'en_US');
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final result =
          await DarmaDatabase.instance.getFinancialCashflowForecast(days: days);
      if (!mounted) return;
      setState(() {
        forecast = result;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final daily =
        (forecast['daily'] as List? ?? const []).cast<Map<String, Object?>>();
    final events =
        (forecast['events'] as List? ?? const []).cast<Map<String, Object?>>();
    final incoming = events
        .where(
            (e) => e['direction'] == 'income' || e['direction'] == 'receivable')
        .fold<int>(0, (s, e) => s + ((e['amount'] as num?)?.toInt() ?? 0));
    final outgoing = events
        .where(
            (e) => e['direction'] != 'income' && e['direction'] != 'receivable')
        .fold<int>(0, (s, e) => s + ((e['amount'] as num?)?.toInt() ?? 0));
    final minimum = (forecast['minimum_balance'] as num?)?.toInt() ?? 0;
    final ending = (forecast['ending_balance'] as num?)?.toInt() ?? 0;
    return Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('پیش‌بینی جریان نقدی')),
          body: loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('بازه پیش‌بینی',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 10),
                                  SegmentedButton<int>(
                                      segments: const [
                                        ButtonSegment(
                                            value: 30, label: Text('۳۰ روز')),
                                        ButtonSegment(
                                            value: 60, label: Text('۶۰ روز')),
                                        ButtonSegment(
                                            value: 90, label: Text('۹۰ روز'))
                                      ],
                                      selected: {
                                        days
                                      },
                                      onSelectionChanged: (v) {
                                        setState(() => days = v.first);
                                        load();
                                      }),
                                  const SizedBox(height: 8),
                                  Text(
                                      'محاسبه بر اساس مانده حساب‌های نقدی و بانکی، اقساط، مطالبات و بدهی‌های سررسیددار و برنامه‌های ثبت‌شده انجام می‌شود.',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.onSurfaceVariant,
                                          height: 1.6)),
                                ]))),
                    const SizedBox(height: 8),
                    _metric(
                        'مانده فعلی حساب‌های نقدی',
                        '${money.format((forecast['opening_balance'] as num?)?.toInt() ?? 0)} ریال',
                        scheme.primary),
                    _metric('دریافتی‌های پیش‌بینی‌شده',
                        '${money.format(incoming)} ریال', Colors.green),
                    _metric('پرداختی‌های پیش‌بینی‌شده',
                        '${money.format(outgoing)} ریال', scheme.error),
                    _metric('مانده پایان دوره', '${money.format(ending)} ریال',
                        ending < 0 ? scheme.error : scheme.tertiary),
                    _metric(
                        'کمترین مانده پیش‌بینی‌شده',
                        '${money.format(minimum)} ریال',
                        minimum < 0 ? scheme.error : scheme.primary),
                    const SizedBox(height: 14),
                    const Text('روند مانده پیش‌بینی‌شده',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    ...daily.where((d) {
                      final date =
                          DateTime.tryParse(d['date'] as String? ?? '');
                      return date != null &&
                          (date.day == 1 ||
                              date.weekday == 6 ||
                              d == daily.first ||
                              d == daily.last);
                    }).map((d) {
                      final date =
                          DateTime.tryParse(d['date'] as String? ?? '');
                      final balance =
                          (d['projected_balance'] as num?)?.toInt() ?? 0;
                      return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(date == null ? '' : _jalaliLabel(date),
                              style: const TextStyle(fontSize: 12)),
                          trailing: Text('${money.format(balance)} ریال',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: balance < 0
                                      ? scheme.error
                                      : scheme.onSurface,
                                  fontSize: 12)));
                    }),
                    const Divider(),
                    const Text('رویدادهای اثرگذار بر جریان نقدی',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    if (events.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                              child: Text(
                                  'در این بازه رویداد مالی پیش‌بینی‌شده‌ای وجود ندارد')))
                    else
                      ...events.map((e) {
                        final date =
                            DateTime.tryParse(e['event_date'] as String? ?? '');
                        final income = e['direction'] == 'income' ||
                            e['direction'] == 'receivable';
                        return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                                income ? Icons.south_west : Icons.north_east,
                                color: income ? Colors.green : scheme.error),
                            title: Text(e['title'] as String? ?? 'رویداد مالی',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                            subtitle: Text(
                                date == null ? '' : _jalaliLabel(date),
                                style: const TextStyle(fontSize: 10)),
                            trailing: Text(
                                money.format(
                                    (e['amount'] as num?)?.toInt() ?? 0),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color:
                                        income ? Colors.green : scheme.error)));
                      }),
                    const SizedBox(height: 16),
                    Text(
                        'پیش‌بینی قطعی نیست و بر اساس تاریخ و مبلغ ثبت‌شده محاسبه می‌شود.',
                        style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                            height: 1.7)),
                  ])),
        ));
  }

  Widget _metric(String label, String value, Color color) => Card(
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
            Text(value,
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w900, color: color))
          ])));
}

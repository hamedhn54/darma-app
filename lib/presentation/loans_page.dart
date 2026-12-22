import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'widgets/darma_formatters.dart';
import 'widgets/darma_payment_form.dart';
import 'widgets/amount_calculator.dart';
import 'widgets/recent_account_picker.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import '../services/loan_notification_service.dart';

class LoansPage extends StatefulWidget {
  const LoansPage({super.key, this.openRegistration = false});
  final bool openRegistration;
  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  int tab = 0;
  bool busy = true;
  String filter = 'all';
  DateTime _selectedInstallmentMonth = DateTime.now();
  bool _showSelectedMonthInstallments = false;
  Map<String, Object?> summary = {};
  List<Map<String, Object?>> loans = [], installments = [];
  String fa(String s) {
    const a = '0123456789', b = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(a[i], b[i]);
    }
    return s;
  }

  String money(Object? n) => formatPersianNumber((n as num?)?.toInt() ?? 0);
  String date(Object? raw) {
    if (raw is! String) return '—';
    final d = DateTime.tryParse(raw);
    if (d == null) return '—';
    final j = Jalali.fromDateTime(d);
    return '${fa(j.year.toString())}/${fa(j.month.toString().padLeft(2, '0'))}/${fa(j.day.toString().padLeft(2, '0'))}';
  }

  DateTime _firstLoanDueDate(DateTime received, String period, int interval) {
    if (period == 'daily') return received.add(Duration(days: interval));
    final j = Jalali.fromDateTime(received);
    final monthIndex = j.month - 1 + interval;
    final year = j.year + monthIndex ~/ 12;
    final month = monthIndex % 12 + 1;
    final day = j.day.clamp(1, Jalali(year, month, 1).monthLength).toInt();
    return Jalali(year, month, day).toDateTime();
  }

  @override
  void initState() {
    super.initState();
    refresh();
    if (widget.openRegistration) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) addLoan();
      });
    }
  }

  Future<void> refresh() async {
    if (mounted) setState(() => busy = true);
    try {
      final results = await Future.wait<dynamic>([
        DarmaDatabase.instance.getLoanDashboard(month: _selectedInstallmentMonth),
        DarmaDatabase.instance.getLoans(),
        DarmaDatabase.instance.getLoanInstallmentsOverview(
          status: filter,
          month: _showSelectedMonthInstallments ? _selectedInstallmentMonth : null,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        summary = results[0] as Map<String, Object?>;
        loans = results[1] as List<Map<String, Object?>>;
        installments = results[2] as List<Map<String, Object?>>;
        busy = false;
      });

    } catch (e) {
      if (mounted) setState(() => busy = false);
      message(e.toString());
    }
  }

  void message(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('وام‌ها و تعهدات'), actions: [
        IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))
      ]),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: refresh,
              child: ListView(padding: const EdgeInsets.all(14), children: [
                SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('داشبورد')),
                      ButtonSegment(value: 1, label: Text('وام‌های من')),
                      ButtonSegment(value: 2, label: Text('اقساط'))
                    ],
                    selected: {tab},
                    onSelectionChanged: (v) => setState(() => tab = v.first)),
                const SizedBox(height: 12),
                if (tab == 0) dashboard(),
                if (tab == 1) loanList(),
                if (tab == 2) installmentList()
              ])),
      floatingActionButton: tab == 1
          ? FloatingActionButton.extended(
              onPressed: addLoan,
              icon: const Icon(Icons.add),
              label: const Text('ثبت وام'))
          : null);
  Widget metric(String t, String v, IconData i, {VoidCallback? onTap}) => Card(
      child: ListTile(
          onTap: onTap,
          leading: Icon(i, color: Theme.of(context).colorScheme.primary),
          title:
              Text(t, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          subtitle: Text(v,
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))));
  String get _selectedMonthLabel {
    final j = Jalali.fromDateTime(_selectedInstallmentMonth);
    const names = [
      'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
      'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'
    ];
    return 'اقساط ${names[j.month - 1]} ${fa(j.year.toString())}';
  }

  Future<void> _selectInstallmentMonth() async {
    final picked = await showDarmaJalaliDatePicker(
      context,
      initialDate: _selectedInstallmentMonth,
    );
    if (picked == null) return;
    setState(() {
      _selectedInstallmentMonth = DateTime(picked.year, picked.month, 1);
      _showSelectedMonthInstallments = true;
      filter = 'all';
      tab = 2;
    });
    await refresh();
  }

  Widget dashboard() {
    final n = summary['next_installment'] as Map<String, Object?>?;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      metric(
          'مجموع بدهی باقی‌مانده',
          '${money(summary['remaining_total'])} ریال',
          Icons.account_balance_wallet),
      Row(children: [
        Expanded(
            child: metric(
                'وام فعال',
                fa((summary['active_count'] ?? 0).toString()),
                Icons.account_balance)),
        Expanded(
            child: metric(
                _selectedMonthLabel,
                '${money(summary['month_amount'])} ریال',
                Icons.calendar_month,
                onTap: _selectInstallmentMonth))
      ]),
      metric(
          'تعداد اقساط باقی‌مانده ماه',
          '${fa((summary['month_count'] ?? 0).toString())} قسط',
          Icons.event_repeat),
      Row(children: [
        Expanded(
            child: Card(
                child: ListTile(
                    leading: const Icon(Icons.warning_amber_rounded,
                        color: Colors.red),
                    title: const Text('اقساط معوق'),
                    subtitle: Text(
                        '${fa((summary['overdue_count'] ?? 0).toString())} قسط'),
                    onTap: () async {
                      setState(() => tab = 2);
                      filter = 'overdue';
                      await refresh();
                    }))),
        Expanded(
            child: Card(
                child: ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('سررسید ۷ روز آینده'),
                    subtitle: Text(
                        '${fa((summary['due_soon_count'] ?? 0).toString())} قسط'),
                    onTap: () async {
                      setState(() => tab = 2);
                      filter = 'due_soon';
                      await refresh();
                    }))),
      ]),
      Card(
          child: ListTile(
              title: const Text('اولین قسط پرداخت‌نشده'),
              subtitle: Text(n == null
                  ? 'قسط پرداخت‌نشده‌ای وجود ندارد'
                  : '${n['loan_title'] as String} • ${date(n['due_date'])}'),
              trailing: n == null
                  ? null
                  : Text('${money(n['remaining_amount'])} ریال'))),
      const Text('خلاصه وام‌ها', style: TextStyle(fontWeight: FontWeight.w900)),
      if (loans.isEmpty)
        const Text('هنوز وامی ثبت نشده است')
      else
        ...loans.take(5).map(loanTile),
      TextButton(
          onPressed: () => setState(() => tab = 1),
          child: const Text('مشاهده همه وام‌ها'))
    ]);
  }

  Widget loanTile(Map<String, Object?> l) => Card(
          child: ListTile(
        onTap: () => details(l),
        title: Text(l['title'] as String,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
            '${fa(l['remaining_installments'].toString())} قسط مانده • پایان ${date(l['final_due_date'])}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${money(l['remaining_amount'])} ریال'),
              const SizedBox(height: 3),
              Text(
                'هر قسط: ${money(l['installment_amount'])} ریال',
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'edit') _editLoan(l);
                if (v == 'delete') _deleteLoan(l);
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('ویرایش مشخصات')),
                    PopupMenuItem(value: 'delete', child: Text('حذف وام')),
                  ]),
        ]),
      ));
  Widget loanList() => Column(children: [
        const Text('فهرست وام‌ها',
            style: TextStyle(fontWeight: FontWeight.w900)),
        if (loans.isEmpty)
          const Text('برای شروع وام جدید ثبت کنید')
        else
          ...loans.map(loanTile)
      ]);
  Widget installmentList() {
    final grouped = <int, List<Map<String, Object?>>>{};
    for (final item in installments) {
      final id = item['loan_id'] as int;
      grouped.putIfAbsent(id, () => []).add(item);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 4, runSpacing: 4, children: [
        chip('همه', 'all'),
        chip('سررسید امروز', 'due'),
        chip('معوق', 'overdue'),
        chip('۷ روز آینده', 'due_soon'),
        chip('آینده', 'upcoming'),
        chip('پرداخت ناقص', 'partial')
      ]),
      const SizedBox(height: 8),
      if (installments.isEmpty)
        const Center(
            child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('برای این فیلتر قسطی پیدا نشد'))),
      ...grouped.entries.map((entry) {
        final rows = entry.value;
        final total = rows.fold<int>(
            0, (sum, row) => sum + (row['remaining_amount'] as num).toInt());
        return Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              title: Text(rows.first['loan_title'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(
                  '${fa(rows.length.toString())} قسط در این فیلتر • مانده ${money(total)} ریال',
                  style: const TextStyle(fontSize: 11)),
              leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_wallet_outlined, size: 18)),
              children: rows
                  .map((i) => ListTile(
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        title: Text(
                            'قسط ${fa(i['installment_no'].toString())} • ${date(i['due_date'])}'),
                        subtitle: Text(
                            'اصل ${money(i['remaining_principal'])} • سود ${money(i['remaining_interest'])}'),
                        trailing: Text('${money(i['remaining_amount'])} ریال',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        onTap: () => pay(i),
                      ))
                  .toList(),
            ));
      }),
    ]);
  }

  Widget chip(String t, String v) => ChoiceChip(
      label: Text(t),
      selected: filter == v,
      onSelected: (_) async {
        setState(() => filter = v);
        await refresh();
      });
  Future<void> addLoan() async {
    final title = TextEditingController(),
        p = TextEditingController(),
        totalPayable = TextEditingController(),
        count = TextEditingController(),
        paid = TextEditingController(text: '0'),
        periodIntervalController = TextEditingController(text: '1');
    String kind = 'current', period = 'monthly';
    int step = 0;
    bool submitting = false;
    DateTime received = DateTime.now();
    DateTime first = _firstLoanDueDate(received, period, 1);
    bool firstDueManuallySet = false;
    DateTime? last;
    int? cash;
    GlobalReminderSettings reminderDefaults;
    try {
      reminderDefaults = await LoanNotificationService.instance.loadSettings();
    } catch (e) {
      reminderDefaults = const GlobalReminderSettings();
      message(
          'تنظیمات یادآوری بارگذاری نشد؛ فرم ثبت وام بدون تنظیمات قبلی باز می‌شود.');
    }
    bool reminderPermissionGranted = true;
    bool reminderEnabled = true;
    List<int> reminderDays = List<int>.from(reminderDefaults.defaultDaysBefore);
    String reminderTime = reminderDefaults.defaultTime;
    bool remindDueDay = reminderDefaults.remindOnDueDay;
    bool remindOverdue = reminderDefaults.remindDailyWhenOverdue;
    List<Map<String, Object?>> usable = [];
    try {
      final acc = await DarmaDatabase.instance.getTransactionAccounts('asset');
      usable = acc
          .where((x) =>
              x['child_count'] == 0 &&
              ((x['account_kind'] != null) || x['name'] == 'کیف پول نقدی'))
          .toList();
      if (usable.isNotEmpty) cash = usable.first['id'] as int;
    } catch (e) {
      message(
          'فهرست حساب‌های دریافت‌کننده بارگذاری نشد؛ فرم باز می‌شود، اما برای ثبت وام جدید باید حساب نقدی یا بانکی در دسترس باشد.');
    }
    if (!mounted) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (d) => StatefulBuilder(
          builder: (c, set) => Scaffold(
            appBar: AppBar(title: const Text('ثبت وام جدید')),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Card(
                        elevation: 0,
                        color: Theme.of(c).colorScheme.surfaceContainerHighest,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  for (var index = 0; index < 3; index++)
                                    Expanded(
                                      child: Container(
                                        margin: const EdgeInsets.symmetric(horizontal: 3),
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: index <= step
                                              ? Theme.of(c).colorScheme.primary
                                              : Theme.of(c).colorScheme.outlineVariant,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                ['مرحله ۱ از ۳ • اطلاعات وام', 'مرحله ۲ از ۳ • بازپرداخت و اقساط', 'مرحله ۳ از ۳ • تنظیمات و یادآوری'][step],
                                style: const TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (step == 0) ...[
                      TextField(
                          controller: title,
                          decoration:
                              const InputDecoration(labelText: 'عنوان وام')),
                      DropdownButtonFormField<String>(
                          initialValue: kind,
                          decoration:
                              const InputDecoration(labelText: 'وضعیت دریافت'),
                          items: const [
                            DropdownMenuItem(
                                value: 'current', child: Text('اکنون می‌گیرم')),
                            DropdownMenuItem(
                                value: 'existing',
                                child: Text('قبلاً گرفته‌ام'))
                          ],
                          onChanged: (v) => set(() => kind = v ?? kind)),
                      AmountCalculatorField(
                          controller: p,
                          label: 'اصل وام (ریال)',
                          onChanged: (_) => set(() {})),
                      AmountCalculatorField(
                          controller: totalPayable,
                          label: 'مبلغ قابل پرداخت (اصل و سود، ریال)',
                          helperText: 'سود کل به‌صورت خودکار از تفاضل مبلغ قابل پرداخت و اصل وام محاسبه می‌شود.',
                          onChanged: (_) => set(() {})),
                      Builder(builder: (_) {
                        final calculatedInterest =
                            parseLocalizedInteger(totalPayable.text) -
                                parseLocalizedInteger(p.text);
                        return Text(
                          'سود کل محاسبه‌شده: ${money(calculatedInterest < 0 ? 0 : calculatedInterest)} ریال',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700),
                        );
                      }),
                      ListTile(
                          title: const Text('تاریخ دریافت'),
                          subtitle: Text(date(received.toIso8601String())),
                          onTap: () async {
                            final x = await showDarmaJalaliDatePicker(c,
                                initialDate: received);
                            if (x != null) {
                              set(() {
                                received = x;
                                if (!firstDueManuallySet) {
                                  first = _firstLoanDueDate(
                                    received,
                                    period,
                                    parseLocalizedInteger(periodIntervalController.text)
                                        .clamp(1, 365)
                                        .toInt(),
                                  );
                                }
                              });
                            }
                          }),

                      ],
                      if (step == 1) ...[
                      DarmaNumericField(
                          controller: count,
                          keyboardType: TextInputType.number,
                          inputFormatters: [PersianAmountInputFormatter()],
                          decoration: const InputDecoration(
                              labelText: 'تعداد کل اقساط'),
                          onChanged: (_) => set(() {})),
                      Builder(builder: (_) {
                        final principal = parseLocalizedInteger(p.text);
                        final payable = parseLocalizedInteger(totalPayable.text);
                        final installments = parseLocalizedInteger(count.text);
                        final average = installments > 0 && payable >= principal
                            ? payable ~/ installments
                            : 0;
                        return Text(
                          average > 0
                              ? 'مبلغ هر یک از اقساط عادی: ${money(average)} ریال؛ باقیمانده در قسط آخر اعمال می‌شود.'
                              : 'با واردکردن مبلغ قابل پرداخت و تعداد اقساط، مبلغ اقساط خودکار محاسبه می‌شود.',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                        );
                      }),
                      DropdownButtonFormField<String>(
                          initialValue: period,
                          decoration:
                              const InputDecoration(labelText: 'دوره پرداخت'),
                          items: const [
                            DropdownMenuItem(
                                value: 'monthly', child: Text('ماهانه')),
                            DropdownMenuItem(
                                value: 'daily', child: Text('روزانه'))
                          ],
                          onChanged: (v) => set(() {
                            period = v ?? period;
                            if (!firstDueManuallySet) {
                              first = _firstLoanDueDate(received, period,
                                  parseLocalizedInteger(periodIntervalController.text).clamp(1, 365));
                            }
                          })),
                      DarmaNumericField(
                          controller: periodIntervalController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [PersianAmountInputFormatter()],
                          decoration: InputDecoration(
                              labelText: period == 'monthly'
                                  ? 'هر چند ماه یک‌بار؟'
                                  : 'هر چند روز یک‌بار؟'),
                          onChanged: (value) => set(() {
                            final interval = parseLocalizedInteger(value);
                            if (interval > 0 && !firstDueManuallySet) {
                              first = _firstLoanDueDate(received, period, interval);
                            }
                          })),
                      ListTile(
                          title: const Text('اولین سررسید'),
                          subtitle: Text(date(first.toIso8601String())),
                          onTap: () async {
                            final x = await showDarmaJalaliDatePicker(c,
                                initialDate: first);
                            if (x != null) {
                              set(() {
                                first = x;
                                firstDueManuallySet = true;
                              });
                            }
                          }),
                      if (kind == 'current' && usable.isNotEmpty && cash != null)
                        RecentAccountPicker(
                          accounts: usable,
                          selectedId: cash!,
                          label: 'حساب دریافت‌کننده',
                          onChanged: (v) => set(() => cash = v),
                        ),
                      if (kind == 'current' && usable.isEmpty)
                        const Padding(
                            padding: EdgeInsets.all(8),
                            child: Text(
                                'برای ثبت وام جدید، ابتدا یک حساب بانکی یا کیف پول نقدی تعریف کنید.',
                                style: TextStyle(
                                    color: Colors.red, fontSize: 12))),
                      if (kind == 'existing') ...[
                        DarmaNumericField(
                            controller: paid,
                            keyboardType: TextInputType.number,
                            inputFormatters: [PersianAmountInputFormatter()],
                            decoration: const InputDecoration(
                                labelText: 'اقساط پرداخت‌شده')),
                        ListTile(
                            title: const Text('تاریخ آخرین پرداخت'),
                            subtitle: Text(last == null
                                ? 'انتخاب نشده'
                                : date(last!.toIso8601String())),
                            onTap: () async {
                              final x = await showDarmaJalaliDatePicker(c,
                                  initialDate: DateTime.now());
                              if (x != null) set(() => last = x);
                            })
                      ],

                      ],
                      if (step == 2) ...[
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SwitchListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title:
                                            const Text('یادآوری اقساط این وام'),
                                        subtitle: const Text(
                                            'اعلان روی گوشی، حتی وقتی برنامه بسته است'),
                                        value: reminderEnabled,
                                        onChanged: (v) =>
                                            set(() => reminderEnabled = v)),
                                    if (reminderEnabled) ...[
                                      const Text(
                                          'چند روز قبل از سررسید اعلان بده؟',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold)),
                                      Wrap(
                                          spacing: 5,
                                          runSpacing: 3,
                                          children: [1, 3, 5, 7, 14, 30]
                                              .map((day) => FilterChip(
                                                  label: Text(
                                                      '${fa(day.toString())} روز قبل'),
                                                  selected: reminderDays
                                                      .contains(day),
                                                  onSelected: (v) {
                                                    set(() {
                                                      if (v) {
                                                        reminderDays.add(day);
                                                      } else {
                                                        reminderDays
                                                            .remove(day);
                                                      }
                                                      reminderDays =
                                                          reminderDays
                                                              .toSet()
                                                              .toList()
                                                            ..sort((a, b) =>
                                                                b.compareTo(a));
                                                    });
                                                  }))
                                              .toList()),
                                      ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: const Text('ساعت اعلان'),
                                          subtitle: Text(fa(reminderTime)),
                                          trailing: const Icon(Icons.schedule),
                                          onTap: () async {
                                            final parts =
                                                reminderTime.split(':');
                                            final picked = await showTimePicker(
                                                context: c,
                                                initialTime: TimeOfDay(
                                                    hour: int.parse(parts[0]),
                                                    minute:
                                                        int.parse(parts[1])));
                                            if (picked != null) {
                                              set(() => reminderTime =
                                                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
                                            }
                                          }),
                                      SwitchListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title:
                                              const Text('اعلان در روز سررسید'),
                                          value: remindDueDay,
                                          onChanged: (v) =>
                                              set(() => remindDueDay = v)),
                                      SwitchListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: const Text(
                                              'یادآوری روزانه در صورت معوق شدن'),
                                          value: remindOverdue,
                                          onChanged: (v) =>
                                              set(() => remindOverdue = v)),
                                    ],
                                  ]))),

                      ],
                      const Text(
                          'سود کل = مبلغ قابل پرداخت − اصل وام. مبلغ هر قسط بر اساس تعداد اقساط محاسبه می‌شود و باقیمانده در قسط آخر منظور خواهد شد.',
                          style: TextStyle(fontSize: 10, color: Colors.grey))
                ]),
              ),
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                      TextButton(
                          onPressed: step == 0
                              ? () => Navigator.pop(d, false)
                              : () => set(() => step--),
                          child: Text(step == 0 ? 'انصراف' : 'مرحله قبل')),
                      FilledButton(
                          onPressed: submitting ? null : step < 2
                              ? () {
                                  if (step == 0 && title.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(c).showSnackBar(
                                      const SnackBar(content: Text('عنوان وام را وارد کنید')),
                                    );
                                    return;
                                  }
                                  if (step == 1) {
                                    final principal = parseLocalizedInteger(p.text);
                                    final payable = parseLocalizedInteger(totalPayable.text);
                                    final installmentCount = parseLocalizedInteger(count.text);
                                    final totalDue = payable;
                                    final installmentAmount = installmentCount > 0
                                        ? totalDue ~/ installmentCount
                                        : 0;
                                    final invalidAmounts = principal <= 0 ||
                                        payable < principal ||
                                        installmentCount <= 0 ||
                                        totalDue < installmentCount ||
                                        installmentAmount <= 0 ||
                                        parseLocalizedInteger(periodIntervalController.text) <= 0;
                                    if (invalidAmounts) {
                                      ScaffoldMessenger.of(c).showSnackBar(
                                        const SnackBar(
                                          content: Text('مبلغ قابل پرداخت باید حداقل برابر اصل وام باشد و تعداد اقساط با مبلغ کل سازگار باشد.'),
                                        ),
                                      );
                                      return;
                                    }
                                  }
                                  set(() => step++);
                                }
                              : kind == 'current' && cash == null
                                  ? null
                                  : () async {
                                  set(() => submitting = true);
                                  try {
                                    final loanId = await DarmaDatabase
                                        .instance
                                        .createLoan(
                                            title: title.text,
                                            loanKind: kind,
                                            principalAmount:
                                                parseLocalizedInteger(p.text),
                                            totalInterest: parseLocalizedInteger(totalPayable.text) -
                                                parseLocalizedInteger(p.text),
                                            installmentAmount: parseLocalizedInteger(totalPayable.text) ~/
                                                parseLocalizedInteger(count.text),
                                            installmentCount:
                                                parseLocalizedInteger(
                                                    count.text),
                                            period: period,
                                            periodInterval: parseLocalizedInteger(
                                                periodIntervalController.text),
                                            receivedAt: received,
                                            firstDueDate: first,
                                            paidInstallments: kind == 'existing'
                                                ? parseLocalizedInteger(
                                                    paid.text)
                                                : 0,
                                            lastPaymentDate: last,
                                            receivingAccountId:
                                                kind == 'current'
                                                    ? cash
                                                    : null);
                                    try {
                                      await LoanNotificationService.instance
                                          .saveLoanConfig(
                                              loanId,
                                              LoanReminderConfig(
                                                enabled: reminderEnabled,
                                                daysBefore: reminderDays,
                                                time: reminderTime,
                                                remindOnDueDay: remindDueDay,
                                                remindDailyWhenOverdue:
                                                    remindOverdue,
                                              ),
                                          );
                                    } catch (_) {
                                      // Notification setup must never block a
                                      // loan that has already been saved.
                                      reminderPermissionGranted = false;
                                    }
                                    if (reminderEnabled &&
                                        reminderDefaults.enabled) {
                                      try {
                                        reminderPermissionGranted =
                                            await LoanNotificationService
                                                .instance
                                                .requestPermission();
                                      } catch (_) {
                                        reminderPermissionGranted = false;
                                      }
                                    }
                                    await LoanNotificationService.instance
                                        .syncAllReminders();
                                    await LoanNotificationService.instance.syncAllReminders();
                             if (d.mounted) Navigator.pop(d, true);
                                  } catch (e) {
                                    if (!c.mounted) return;
                                    set(() => submitting = false);
                                    ScaffoldMessenger.of(c).showSnackBar(
                                        SnackBar(content: Text(e.toString())));
                                  }
                                },
                          child: Text(step == 2 ? 'ثبت نهایی وام' : 'ادامه'))
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    title.dispose();
    p.dispose();
    totalPayable.dispose();
    count.dispose();
    paid.dispose();
    periodIntervalController.dispose();
    if (ok == true) {
      await refresh();
      message(reminderEnabled &&
              reminderDefaults.enabled &&
              !reminderPermissionGranted
          ? 'وام ثبت شد؛ برای دریافت اعلان، مجوز اعلان دارما را در تنظیمات گوشی فعال کنید'
          : 'وام ثبت شد');
    }
  }

  Future<void> details(Map<String, Object?> l) async {
    final id = l['id'] as int;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (d) => FutureBuilder<List<List<Map<String, Object?>>>>(
        future: Future.wait([
          DarmaDatabase.instance.getLoanInstallments(id),
          DarmaDatabase.instance.getLoanPayments(id),
        ]),
        builder: (c, s) {
          final rows = s.data == null ? <Map<String, Object?>>[] : s.data![0];
          final payments =
              s.data == null ? <Map<String, Object?>>[] : s.data![1];
          final total = (l['principal_amount'] as num).toInt() +
              (l['total_interest'] as num).toInt();
          final remaining = (l['remaining_amount'] as num?)?.toInt() ?? 0;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(l['title'] as String,
                style:
                    const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 8),
            Text('اصل وام: ${money(l['principal_amount'])} ریال'),
            Text('سود کل: ${money(l['total_interest'])} ریال'),
            Text('مجموع پرداختی: ${money(total - remaining)} ریال'),
            Text('مانده بدهی: ${money(remaining)} ریال',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(
                'اقساط پرداخت‌شده: ${fa((l['paid_installment_count'] ?? 0).toString())} • باقی‌مانده: ${fa((l['remaining_installments'] ?? 0).toString())}'),
            Text(
                'آخرین پرداخت: ${date(l['last_payment_date'])} • پایان برنامه: ${date(l['final_due_date'])}'),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(d);
                _editLoanReminders(l);
              },
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('تنظیم اعلان‌های این وام'),
            ),
            if ((l['status'] as String?) == 'active' && remaining > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(d);
                    _settleLoan(l);
                  },
                  icon: const Icon(Icons.done_all),
                  label: Text('تسویه کامل • ${money(remaining)} ریال'),
                ),
              ),
            const Divider(height: 24),
            const Text('برنامه اقساط',
                style: TextStyle(fontWeight: FontWeight.w900)),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                  'برای پرداخت زودتر از موعد، هر قسط پرداخت‌نشده را از فهرست زیر انتخاب کنید.',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
            ),
            if (s.connectionState == ConnectionState.waiting)
              const Center(child: CircularProgressIndicator()),
            ...rows.map((i) => Card(
                    child: ListTile(
                  title: Text(
                      'قسط ${i['installment_no']} • ${date(i['due_date'])}'),
                  subtitle: Text(
                      'اصل ${money(i['remaining_principal'])} • سود ${money(i['remaining_interest'])}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${money(i['remaining_amount'])} ریال'),
                    if (i['status'] != 'paid')
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'edit') _editInstallmentPlan(i);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                              value: 'edit', child: Text('تغییر مبلغ و سررسید'))
                        ],
                      )
                    else
                      const Icon(Icons.check_circle, color: Colors.green),
                  ]),
                  onTap: i['status'] == 'paid'
                      ? null
                      : () {
                          Navigator.pop(d);
                          pay(i);
                        },
                ))),
            const Divider(height: 24),
            const Text('تاریخچه پرداخت‌ها',
                style: TextStyle(fontWeight: FontWeight.w900)),
            if (payments.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('هنوز پرداختی ثبت نشده است.')),
            ...payments.map((p) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(
                            'قسط ${fa(p['installment_no'].toString())} • ${date(p['paid_at'])}'),
                        subtitle: Text(
                            'اصل ${money(p['principal_amount'])} • سود ${money(p['interest_amount'])} • تخفیف سود ${money(p['interest_discount_amount'] ?? 0)} • کارمزد ${money(p['fee_amount'])}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                                '${money((p['principal_amount'] as int) + (p['interest_amount'] as int) + (p['fee_amount'] as int))} ریال'),
                            IconButton(
                              tooltip: 'حذف پرداخت',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => _deleteLoanPayment(p, d),
                            ),
                          ],
                        ),
                      ),
                      FutureBuilder<List<Map<String, Object?>>>(
                        future: DarmaDatabase.instance
                            .getLoanPaymentAttachments(p['id'] as int),
                        builder: (context, attachments) {
                          if (!attachments.hasData ||
                              attachments.data!.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                              padding:
                                  const EdgeInsets.only(right: 42, bottom: 8),
                              child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: attachments.data!
                                      .map((a) => ActionChip(
                                          avatar: const Icon(Icons.open_in_new,
                                              size: 14),
                                          label: Text(a['file_name'] as String,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 10)),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _openAttachment(a)))
                                      .toList()));
                        },
                      ),
                    ])),
          ]);
        },
      ),
    );
  }

  Future<void> _deleteLoanPayment(
      Map<String, Object?> payment, BuildContext sheetContext) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('حذف پرداخت قسط'),
              content: Text(
                  'پرداخت ثبت‌شده به مبلغ ${money((payment['principal_amount'] as int) + (payment['interest_amount'] as int) + (payment['fee_amount'] as int))} ریال حذف شود؟ مبلغ به مانده قسط برمی‌گردد و سند حسابداری نیز حذف می‌شود.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('انصراف')),
                FilledButton.tonal(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('حذف پرداخت')),
              ],
            ));
    if (yes != true) return;
    try {
      final attachments = await DarmaDatabase.instance
          .getLoanPaymentAttachments(payment['id'] as int);
      await DarmaDatabase.instance.deleteLoanPayment(payment['id'] as int);
      await LoanNotificationService.instance.syncAllReminders();
      for (final attachment in attachments) {
        final file = File(attachment['file_path'] as String);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {/* Ledger deletion is already committed. */}
        }
      }
      if (sheetContext.mounted) Navigator.pop(sheetContext);
      await refresh();
      message('پرداخت حذف شد و مانده و وضعیت وام به‌روزرسانی شد.');
    } catch (error) {
      message(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _editLoanReminders(Map<String, Object?> loan) async {
    final loanId = loan['id'] as int;
    final current =
        await LoanNotificationService.instance.loadLoanConfig(loanId);
    bool enabled = current.enabled;
    List<int> days = List<int>.from(current.daysBefore);
    String time = current.time;
    bool dueDay = current.remindOnDueDay;
    bool overdue = current.remindDailyWhenOverdue;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('تنظیم یادآوری وام'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('اعلان‌های این وام فعال باشد'),
                  value: enabled,
                  onChanged: (v) => set(() => enabled = v),
                ),
                if (enabled) ...[
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('روزهای یادآوری قبل از سررسید',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [1, 3, 5, 7, 14, 30]
                        .map((day) => FilterChip(
                              label: Text('${fa(day.toString())} روز قبل'),
                              selected: days.contains(day),
                              onSelected: (selected) => set(() {
                                if (selected) {
                                  days.add(day);
                                } else {
                                  days.remove(day);
                                }
                                days = days.toSet().toList()
                                  ..sort((a, b) => b.compareTo(a));
                              }),
                            ))
                        .toList(),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ساعت اعلان'),
                    subtitle: Text(fa(time)),
                    trailing: const Icon(Icons.schedule),
                    onTap: () async {
                      final parts = time.split(':');
                      final picked = await showTimePicker(
                        context: c,
                        initialTime: TimeOfDay(
                          hour: int.parse(parts[0]),
                          minute: int.parse(parts[1]),
                        ),
                      );
                      if (picked != null) {
                        set(() => time =
                            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
                      }
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('اعلان در روز سررسید'),
                    value: dueDay,
                    onChanged: (v) => set(() => dueDay = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('یادآوری روزانه پس از معوق‌شدن'),
                    value: overdue,
                    onChanged: (v) => set(() => overdue = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('ذخیره تنظیمات'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await LoanNotificationService.instance.saveLoanConfig(
        loanId,
        LoanReminderConfig(
          enabled: enabled,
          daysBefore: days,
          time: time,
          remindOnDueDay: dueDay,
          remindDailyWhenOverdue: overdue,
        ),
      );
      await LoanNotificationService.instance.syncAllReminders();
      message('تنظیم اعلان‌های وام ذخیره شد');
    }
  }

  Future<void> _settleLoan(Map<String, Object?> loan) async {
    final loanId = loan['id'] as int;
    final remaining = (loan['remaining_amount'] as num?)?.toInt() ?? 0;
    if (remaining <= 0) {
      message('مانده‌ای برای تسویه وجود ندارد');
      return;
    }
    final accounts =
        await DarmaDatabase.instance.getTransactionAccounts('asset');
    final usable = accounts.where((x) => x['child_count'] == 0).toList();
    if (usable.isEmpty) {
      message('حساب بانکی یا نقدی معتبری برای پرداخت وجود ندارد');
      return;
    }
    int? cash = usable.first['id'] as int;
    final fee = TextEditingController(text: '0');
    final discount = TextEditingController(text: '0');
    DateTime paidAt = DateTime.now();
    if (!mounted) return;
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
            builder: (c, set) => AlertDialog(
                  title: const Text('تسویه کامل وام'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('مانده اصل و سود قراردادی: ${money(remaining)} ریال'),
                    const SizedBox(height: 8),
                    RecentAccountPicker(
                      accounts: usable,
                      selectedId: cash!,
                      label: 'حساب پرداخت‌کننده',
                      onChanged: (v) => set(() => cash = v),
                    ),
                    AmountCalculatorField(
                        controller: fee,
                        label: 'کارمزد تسویه (ریال)'),
                    AmountCalculatorField(
                        controller: discount,
                        label: 'تخفیف سود زودهنگام (اختیاری، ریال)',
                        onChanged: (_) => set(() {})),
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('تاریخ تسویه'),
                        subtitle: Text(date(paidAt.toIso8601String())),
                        onTap: () async {
                          final picked = await showDarmaJalaliDatePicker(c,
                              initialDate: paidAt);
                          if (picked != null) set(() => paidAt = picked);
                        }),
                    Text(
                        'مبلغ نهایی: ${money(remaining - parseLocalizedInteger(discount.text) + parseLocalizedInteger(fee.text))} ریال',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text(
                        'تخفیف فقط از سود باقیمانده کسر می‌شود؛ مبلغ آن را مطابق قرارداد دستی وارد کنید. اگر تخفیفی ندارید صفر بگذارید.',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed:
                            cash == null ? null : () => Navigator.pop(d, true),
                        child: const Text('ثبت تسویه')),
                  ],
                )));
    if (ok != true || cash == null) {
      fee.dispose();
      discount.dispose();
      return;
    }
    try {
      await DarmaDatabase.instance.settleLoanFull(
          loanId: loanId,
          financialAccountId: cash!,
          feeAmount: parseLocalizedInteger(fee.text),
          interestDiscountAmount: parseLocalizedInteger(discount.text),
          paidAt: paidAt);
      await LoanNotificationService.instance.syncAllReminders();
      await refresh();
      message('وام به‌طور کامل تسویه شد');
    } catch (e) {
      message(e.toString());
    } finally {
      fee.dispose();
      discount.dispose();
    }
  }

  Future<void> _deleteLoan(Map<String, Object?> loan) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: const Text('حذف وام'),
              content: Text(
                  'وام «${loan['title']}» حذف شود؟ در صورت نداشتن پرداخت قسط، سند دریافت اولیه نیز به‌صورت خودکار برگشت داده می‌شود.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(d, false),
                    child: const Text('انصراف')),
                FilledButton.tonal(
                    onPressed: () => Navigator.pop(d, true),
                    child: const Text('حذف')),
              ],
            ));
    if (ok != true) return;
    try {
      await DarmaDatabase.instance.deleteLoan(loan['id'] as int);
      await LoanNotificationService.instance.syncAllReminders();
      await refresh();
      message('وام حذف شد');
    } catch (e) {
      message(e.toString());
    }
  }

  Future<void> _editLoan(Map<String, Object?> loan) async {
    final title = TextEditingController(text: loan['title'] as String? ?? '');
    final principal = TextEditingController(
        text: formatPersianNumber(loan['principal_amount']));
    final totalPayable = TextEditingController(
      text: formatPersianNumber(
        (loan['principal_amount'] as num).toInt() +
            (loan['total_interest'] as num).toInt(),
      ),
    );
    final count = TextEditingController(
        text: formatPersianNumber(loan['installment_count']));
    final paid = TextEditingController(
        text: formatPersianNumber(loan['paid_installments']));
    final periodIntervalController = TextEditingController(
        text: formatPersianNumber(loan['period_interval'] ?? 1));
    final storedPeriod =
        loan['period_unit'] as String? ?? loan['period'] as String;
    String kind = loan['loan_kind'] as String,
        period = storedPeriod == 'weekly' ? 'daily' : storedPeriod;
    if (storedPeriod == 'weekly') periodIntervalController.text = '۷';
    DateTime received =
        DateTime.tryParse(loan['received_at'] as String? ?? '') ??
            DateTime.now();
    DateTime first =
        DateTime.tryParse(loan['first_due_date'] as String? ?? '') ??
            DateTime.now();
    DateTime? last =
        DateTime.tryParse(loan['last_payment_date'] as String? ?? '');
    bool firstDueManuallySet = false;
    bool submittingEdit = false;
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
            builder: (c, set) => AlertDialog(
                  title: const Text('ویرایش مشخصات وام'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: title,
                        decoration:
                            const InputDecoration(labelText: 'عنوان وام')),
                    AmountCalculatorField(
                        controller: principal,
                        label: 'اصل وام (ریال)',
                        onChanged: (_) => set(() {})),
                    AmountCalculatorField(
                        controller: totalPayable,
                        label: 'مبلغ قابل پرداخت (اصل و سود، ریال)',
                        onChanged: (_) => set(() {})),
                    Builder(builder: (_) {
                      final principalValue = parseLocalizedInteger(principal.text);
                      final payable = parseLocalizedInteger(totalPayable.text);
                      final countValue = parseLocalizedInteger(count.text);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'سود کل محاسبه‌شده: ${money((payable - principalValue).clamp(0, 1 << 62))} ریال',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                          if (countValue > 0 && payable >= principalValue)
                            Text(
                              'مبلغ هر قسط عادی: ${money(payable ~/ countValue)} ریال؛ باقیمانده در قسط آخر اعمال می‌شود.',
                              style: const TextStyle(fontSize: 11, color: Colors.grey),
                            ),
                        ],
                      );
                    }),
                    DarmaNumericField(
                        controller: count,
                        keyboardType: TextInputType.number,
                        inputFormatters: [PersianAmountInputFormatter()],
                        decoration:
                            const InputDecoration(labelText: 'تعداد اقساط'),
                        onChanged: (_) => set(() {})),
                    DarmaNumericField(
                        controller: paid,
                        keyboardType: TextInputType.number,
                        inputFormatters: [PersianAmountInputFormatter()],
                        decoration: const InputDecoration(
                            labelText: 'اقساط قبلاً پرداخت‌شده')),
                    DropdownButtonFormField<String>(
                        initialValue: kind,
                        decoration: const InputDecoration(labelText: 'نوع وام'),
                        items: const [
                          DropdownMenuItem(
                              value: 'current', child: Text('وام جدید')),
                          DropdownMenuItem(
                              value: 'existing', child: Text('وام قبلی')),
                        ],
                        onChanged: null),
                    DropdownButtonFormField<String>(
                        initialValue: period,
                        decoration:
                            const InputDecoration(labelText: 'دوره اقساط'),
                        items: const [
                          DropdownMenuItem(
                              value: 'monthly', child: Text('ماهانه')),
                          DropdownMenuItem(
                              value: 'daily', child: Text('روزانه')),
                        ],
                        onChanged: (v) => set(() {
                          period = v ?? period;
                          if (!firstDueManuallySet) {
                            first = _firstLoanDueDate(
                              received,
                              period,
                              parseLocalizedInteger(periodIntervalController.text)
                                  .clamp(1, 365)
                                  .toInt(),
                            );
                          }
                        })),
                    DarmaNumericField(
                        controller: periodIntervalController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [PersianAmountInputFormatter()],
                        decoration: InputDecoration(
                            labelText: period == 'monthly'
                                ? 'هر چند ماه یک‌بار؟'
                                : 'هر چند روز یک‌بار؟'),
                        onChanged: (value) => set(() {
                          final interval = parseLocalizedInteger(value);
                          if (interval > 0 && !firstDueManuallySet) {
                            first = _firstLoanDueDate(received, period, interval);
                          }
                        })),
                    ListTile(
                        title: const Text('تاریخ دریافت'),
                        subtitle: Text(date(received.toIso8601String())),
                        onTap: () async {
                          final x = await showDarmaJalaliDatePicker(c,
                              initialDate: received);
                          if (x != null) {
                            set(() {
                              received = x;
                              if (!firstDueManuallySet) {
                                first = _firstLoanDueDate(
                                  received,
                                  period,
                                  parseLocalizedInteger(periodIntervalController.text)
                                      .clamp(1, 365)
                                      .toInt(),
                                );
                              }
                            });
                          }
                        }),
                    ListTile(
                        title: const Text('اولین سررسید'),
                        subtitle: Text(date(first.toIso8601String())),
                        onTap: () async {
                          final x = await showDarmaJalaliDatePicker(c,
                              initialDate: first);
                          if (x != null) {
                            set(() {
                              first = x;
                              firstDueManuallySet = true;
                            });
                          }
                        }),
                    ListTile(
                        title: const Text('تاریخ آخرین پرداخت'),
                        subtitle: Text(last == null
                            ? 'انتخاب نشده'
                            : date(last!.toIso8601String())),
                        trailing: IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => set(() => last = null)),
                        onTap: () async {
                          final x = await showDarmaJalaliDatePicker(c,
                              initialDate: last ?? DateTime.now());
                          if (x != null) set(() => last = x);
                        }),
                    const Text(
                        'اگر وام سابقه پرداخت یا سند حسابداری داشته باشد، اصلاح مبالغ و برنامه اقساط مجاز نیست.',
                        style: TextStyle(fontSize: 10, color: Colors.grey)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed: submittingEdit ? null : () async {
                          set(() => submittingEdit = true);
                          try {
                            final payable = parseLocalizedInteger(totalPayable.text);
                            final principalValue = parseLocalizedInteger(principal.text);
                            final installmentCount = parseLocalizedInteger(count.text);
                            if (payable < principalValue ||
                                installmentCount <= 0 ||
                                payable < installmentCount) {
                              throw ArgumentError('مبلغ قابل پرداخت و تعداد اقساط معتبر نیست.');
                            }
                            await DarmaDatabase.instance.updateLoan(
                              loanId: loan['id'] as int,
                              title: title.text,
                              loanKind: kind,
                              principalAmount:
                                  parseLocalizedInteger(principal.text),
                              totalInterest: payable - principalValue,
                              installmentAmount: payable ~/ installmentCount,
                              installmentCount:
                                  parseLocalizedInteger(count.text),
                              period: period,
                              periodInterval: parseLocalizedInteger(
                                  periodIntervalController.text),
                              receivedAt: received,
                              firstDueDate: first,
                              paidInstallments:
                                  parseLocalizedInteger(paid.text),
                              lastPaymentDate: last,
                            );
                            await LoanNotificationService.instance.syncAllReminders();
                            if (d.mounted) Navigator.pop(d, true);
                          } catch (e) {
                            if (!c.mounted) return;
                            set(() => submittingEdit = false);
                            ScaffoldMessenger.of(c).showSnackBar(
                                SnackBar(content: Text(e.toString())));
                          }
                        },
                        child: const Text('ذخیره تغییرات')),
                  ],
                )));
    title.dispose();
    principal.dispose();
    totalPayable.dispose();
    count.dispose();
    paid.dispose();
    periodIntervalController.dispose();
    if (ok == true) {
      await refresh();
      message('مشخصات وام به‌روزرسانی شد');
    }
  }

  Future<void> _editInstallmentPlan(Map<String, Object?> installment) async {
    final principal = TextEditingController(
        text: formatPersianNumber(installment['principal_due']));
    final interest = TextEditingController(
        text: formatPersianNumber(installment['interest_due']));
    DateTime due =
        DateTime.tryParse(installment['due_date'] as String? ?? '') ??
            DateTime.now();
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
            builder: (c, set) => AlertDialog(
                  title: Text(
                      'ویرایش قسط ${fa(installment['installment_no'].toString())}'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    AmountCalculatorField(
                        controller: principal,
                        label: 'مبلغ اصل قسط (ریال)'),
                    AmountCalculatorField(
                        controller: interest,
                        label: 'مبلغ سود قسط (ریال)'),
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('سررسید قسط'),
                        subtitle: Text(date(due.toIso8601String())),
                        onTap: () async {
                          final picked = await showDarmaJalaliDatePicker(c,
                              initialDate: due);
                          if (picked != null) set(() => due = picked);
                        }),
                    const Text(
                        'برای حفظ جمع اصل و سود قرارداد، اختلاف مبلغ این قسط به آخرین قسط پرداخت‌نشده منتقل می‌شود. قسطی که سابقه پرداخت دارد قابل ویرایش نیست.',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: const Text('انصراف')),
                    FilledButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('ذخیره')),
                  ],
                )));
    if (ok == true) {
      try {
        await DarmaDatabase.instance.updateLoanInstallmentPlan(
          installmentId: installment['id'] as int,
          principalAmount: parseLocalizedInteger(principal.text),
          interestAmount: parseLocalizedInteger(interest.text),
          dueDate: due,
        );
        await LoanNotificationService.instance.syncAllReminders();
        await refresh();
        message('برنامه قسط به‌روزرسانی شد');
      } catch (e) {
        message(e.toString());
      }
    }
    principal.dispose();
    interest.dispose();
  }

  Future<void> _openAttachment(Map<String, Object?> attachment) async {
    final path = attachment['file_path'] as String?;
    if (path == null || path.isEmpty) {
      message('مسیر فایل پیوست موجود نیست');
      return;
    }
    try {
      await const MethodChannel('darma/attachments')
          .invokeMethod<bool>('open', {
        'path': path,
      });
    } on PlatformException catch (e) {
      message(e.message ?? 'بازکردن فایل پیوست ممکن نشد');
    } catch (e) {
      message('بازکردن فایل پیوست ممکن نشد: $e');
    }
  }

  Future<String?> _persistAttachment(PlatformFile file) async {
    if (file.path == null) return null;
    final root = await getDatabasesPath();
    final folder = Directory(p.join(root, 'loan_attachments'));
    await folder.create(recursive: true);
    final safeName =
        p.basename(file.name).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final target = p.join(
        folder.path, '${DateTime.now().microsecondsSinceEpoch}_$safeName');
    await File(file.path!).copy(target);
    return target;
  }

  Future<void> pay(Map<String, Object?> i) async {
    final accounts = (await DarmaDatabase.instance
            .getTransactionAccounts('asset'))
        .where((account) =>
            account['child_count'] == 0 &&
            ((account['account_kind'] != null) ||
                account['name'] == 'کیف پول نقدی'))
        .toList();
    if (!mounted) return;
    if (accounts.isEmpty) {
      message('حساب بانکی یا نقدی برای پرداخت پیدا نشد.');
      return;
    }

    final files = <PlatformFile>[];
    final initialAccountId = accounts.first['id'] as int;
    final payment = await DarmaPaymentForm.show(
      context: context,
      title: 'پرداخت قسط ${i['installment_no']}',
      accounts: accounts,
      initialAccountId: initialAccountId,
      initialDate: DateTime.now(),
      datePicker: showDarmaJalaliDatePicker,
      loanPayment: true,
      initialPrincipal: (i['remaining_principal'] as num?)?.toInt() ?? 0,
      initialInterest: (i['remaining_interest'] as num?)?.toInt() ?? 0,
      extraContent: (setSheet) => OutlinedButton.icon(
        onPressed: () async {
          final result = await FilePicker.pickFiles();
          if (result.isNotEmpty) {
            setSheet(() => files.addAll(result));
          }
        },
        icon: const Icon(Icons.attach_file),
        label: Text('پیوست رسیدها (${fa(files.length.toString())})'),
      ),
    );
    if (payment == null) return;

    try {
      final paymentId = await DarmaDatabase.instance.payLoanInstallment(
        installmentId: i['id'] as int,
        financialAccountId: payment.accountId,
        principalAmount: payment.principalAmount,
        interestAmount: payment.interestAmount,
        feeAmount: payment.feeAmount,
        paidAt: payment.paidAt,
      );
      await LoanNotificationService.instance.syncAllReminders();
      for (final file in files) {
        final path = await _persistAttachment(file);
        if (path != null) {
          await DarmaDatabase.instance.addLoanPaymentAttachment(
            paymentId: paymentId,
            fileName: file.name,
            filePath: path,
          );
        }
      }
      await refresh();
      message('پرداخت قسط ثبت شد');
    } catch (error) {
      message(error.toString().replaceFirst('Exception: ', ''));
    }
  }
}

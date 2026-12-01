import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'widgets/darma_formatters.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'credit_purchase_reports_section.dart';
import 'budget_reports_section.dart';

class FinancialReportsPage extends StatefulWidget {
  const FinancialReportsPage({super.key});
  @override
  State<FinancialReportsPage> createState() => _FinancialReportsPageState();
}

class _FinancialReportsPageState extends State<FinancialReportsPage> {
  static DateTime _jalaliMonthStart(int year, int month) {
    while (month < 1) {
      year--;
      month += 12;
    }
    while (month > 12) {
      year++;
      month -= 12;
    }
    return Jalali(year, month, 1).toDateTime();
  }

  DateTime start = _jalaliMonthStart(Jalali.now().year, Jalali.now().month);
  DateTime end = _jalaliMonthStart(Jalali.now().year, Jalali.now().month + 1);
  String period = 'month', level = 'total', kind = 'all', chart = 'bar';
  int? accountId;
  bool loading = true;
  String? error;
  Map<String, Object?> report = {};
  List<Map<String, Object?>> accounts = [];
  DateTime compareAStart =
      _jalaliMonthStart(Jalali.now().year, Jalali.now().month - 1);
  DateTime compareAEnd =
      _jalaliMonthStart(Jalali.now().year, Jalali.now().month);
  DateTime compareBStart =
      _jalaliMonthStart(Jalali.now().year, Jalali.now().month);
  DateTime compareBEnd =
      _jalaliMonthStart(Jalali.now().year, Jalali.now().month + 1);
  Map<String, Object?>? comparisonA;
  Map<String, Object?>? comparisonB;
  bool comparing = false;
  static const green = Color(0xFF36C982),
      red = Color(0xFFFF6577),
      blue = Color(0xFF6D9EFF);
  String fa(String s) {
    const a = '0123456789', b = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(a[i], b[i]);
    }
    return s;
  }

  String money(int n) => formatPersianNumber(n);
  String compact(double n) => n.abs() >= 1000000000
      ? '${fa((n / 1000000000).toStringAsFixed(1))} میلیارد'
      : n.abs() >= 1000000
          ? '${fa((n / 1000000).toStringAsFixed(1))} میلیون'
          : n.abs() >= 1000
              ? '${fa((n / 1000).toStringAsFixed(0))} هزار'
              : fa(n.toStringAsFixed(0));
  String jalali(DateTime d) {
    final j = Jalali.fromDateTime(d);
    return '${fa(j.year.toString())}/${fa(j.month.toString().padLeft(2, '0'))}/${fa(j.day.toString().padLeft(2, '0'))}';
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final a = await DarmaDatabase.instance.getAccountSummaries();
      final r = await DarmaDatabase.instance.getFinancialReport(
          startDate: start,
          endDate: end,
          level: level,
          filterType: kind,
          selectedAccountId: accountId);
      if (!mounted) return;
      setState(() {
        accounts = a
            .where((x) =>
                (x['type'] == 'income' || x['type'] == 'expense') &&
                x['parent_id'] != null)
            .toList();
        report = r;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          loading = false;
        });
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  void setPeriod(String p) {
    final n = Jalali.now();
    setState(() {
      period = p;
      accountId = null;
      if (p == 'month') {
        start = _jalaliMonthStart(n.year, n.month);
        end = _jalaliMonthStart(n.year, n.month + 1);
      } else if (p == 'quarter') {
        start = _jalaliMonthStart(n.year, n.month - 2);
        end = _jalaliMonthStart(n.year, n.month + 1);
      } else if (p == 'year') {
        start = Jalali(n.year, 1, 1).toDateTime();
        end = Jalali(n.year + 1, 1, 1).toDateTime();
      } else {
        start = Jalali(1300, 1, 1).toDateTime();
        end = Jalali(n.year, n.month, n.day)
            .toDateTime()
            .add(const Duration(days: 1));
      }
    });
    load();
  }

  Future<DateTime?> _pickJalaliDate(DateTime initialDate) {
    return showDarmaJalaliDatePicker(context, initialDate: initialDate);
  }

  Future<void> _chooseCompareDate(int periodIndex, bool isStart) async {
    final current = periodIndex == 1
        ? (isStart
            ? compareAStart
            : compareAEnd.subtract(const Duration(days: 1)))
        : (isStart
            ? compareBStart
            : compareBEnd.subtract(const Duration(days: 1)));
    final picked = await _pickJalaliDate(current);
    if (picked == null) return;
    setState(() {
      final value = DateTime(picked.year, picked.month, picked.day);
      if (periodIndex == 1) {
        if (isStart) {
          compareAStart = value;
        } else {
          compareAEnd = value.add(const Duration(days: 1));
        }
      } else {
        if (isStart) {
          compareBStart = value;
        } else {
          compareBEnd = value.add(const Duration(days: 1));
        }
      }
      comparisonA = null;
      comparisonB = null;
    });
  }

  Future<void> _runComparison() async {
    if (!compareAStart.isBefore(compareAEnd) ||
        !compareBStart.isBefore(compareBEnd)) {
      setState(() => error = 'تاریخ شروع هر بازه باید قبل از تاریخ پایان باشد');
      return;
    }
    setState(() => comparing = true);
    try {
      final a = await DarmaDatabase.instance.getFinancialReport(
          startDate: compareAStart,
          endDate: compareAEnd,
          level: level,
          filterType: kind,
          selectedAccountId: accountId);
      final b = await DarmaDatabase.instance.getFinancialReport(
          startDate: compareBStart,
          endDate: compareBEnd,
          level: level,
          filterType: kind,
          selectedAccountId: accountId);
      if (mounted) {
        setState(() {
          comparisonA = a;
          comparisonB = b;
          comparing = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          comparing = false;
          error = e.toString();
        });
      }
    }
  }

  int _value(Map<String, Object?>? data, String key) {
    if (key == 'net') return _value(data, 'income') - _value(data, 'expense');
    return (data?[key] as num?)?.toInt() ?? 0;
  }

  int _days(DateTime start, DateTime end) =>
      end.difference(start).inDays.clamp(1, 1000000).toInt();

  Widget _comparisonCard() {
    final a = comparisonA, b = comparisonB;
    Widget dateChoice(String label, int index, bool startDate, DateTime date) {
      return OutlinedButton.icon(
          onPressed: () => _chooseCompareDate(index, startDate),
          icon: const Icon(Icons.calendar_month, size: 16),
          label: Text(
              '$label: ${jalali(startDate ? date : date.subtract(const Duration(days: 1)))}',
              style: const TextStyle(fontSize: 11)));
    }

    Widget periodBox(String title, int index, DateTime from, DateTime to) {
      return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest
                  .withValues(alpha: .55),
              borderRadius: BorderRadius.circular(14)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            dateChoice('از', index, true, from),
            dateChoice('تا', index, false, to)
          ]));
    }

    Widget metricCompare(String title, String key) {
      final av = _value(a, key), bv = _value(b, key), delta = bv - av;
      final pct = av == 0 ? (bv == 0 ? 0.0 : null) : (delta / av.abs() * 100);
      final color = delta > 0
          ? green
          : delta < 0
              ? red
              : blue;
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600))),
            Expanded(
                child: Text(money(av),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11))),
            Expanded(
                child: Text(money(bv),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11))),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                  Text('${delta > 0 ? '+' : ''}${money(delta)}',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: color)),
                  Text(
                      pct == null
                          ? '—'
                          : '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(1)}٪',
                      style: TextStyle(fontSize: 9, color: color))
                ]))
          ]));
    }

    final aDays = _days(compareAStart, compareAEnd),
        bDays = _days(compareBStart, compareBEnd);
    return card(
        'مقایسه دوره‌ای',
        Icons.compare_arrows,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text(
              'دو بازه مستقل را انتخاب کن؛ دارما اختلاف مبلغ، درصد تغییر و میانگین روزانه را محاسبه می‌کند.',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 10),
          periodBox('دوره اول', 1, compareAStart, compareAEnd),
          const SizedBox(height: 8),
          periodBox('دوره دوم', 2, compareBStart, compareBEnd),
          const SizedBox(height: 10),
          FilledButton.icon(
              onPressed: comparing ? null : _runComparison,
              icon: comparing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.analytics_outlined),
              label: const Text('مقایسه دو دوره')),
          if (a != null && b != null) ...[
            const SizedBox(height: 12),
            const Row(children: [
              Expanded(
                  child: Text('شاخص',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 11))),
              Expanded(
                  child: Text('دوره اول',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 10))),
              Expanded(
                  child: Text('دوره دوم',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 10))),
              Expanded(
                  child: Text('اختلاف / تغییر',
                      textAlign: TextAlign.end,
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 10)))
            ]),
            const Divider(),
            metricCompare('درآمد', 'income'),
            metricCompare('هزینه', 'expense'),
            metricCompare('خالص جریان نقدی', 'net'),
            metricCompare('تعداد تراکنش', 'transaction_count'),
            const Divider(),
            Text(
                'میانگین روزانه دوره اول: درآمد ${money((_value(a, 'income') / aDays).round())} ریال • هزینه ${money((_value(a, 'expense') / aDays).round())} ریال',
                style: const TextStyle(fontSize: 10)),
            const SizedBox(height: 4),
            Text(
                'میانگین روزانه دوره دوم: درآمد ${money((_value(b, 'income') / bDays).round())} ریال • هزینه ${money((_value(b, 'expense') / bDays).round())} ریال',
                style: const TextStyle(fontSize: 10)),
            const SizedBox(height: 8),
            Text(
                'مبنای مقایسه: سطح $level • نوع $kind • ${accountId == null ? 'همه حساب‌ها' : 'حساب انتخاب‌شده'}',
                style: const TextStyle(fontSize: 10, color: Colors.grey)),
          ]
        ]));
  }

  int get income => (report['income'] as num?)?.toInt() ?? 0;
  int get expense => (report['expense'] as num?)?.toInt() ?? 0;
  int get count => (report['transaction_count'] as num?)?.toInt() ?? 0;
  List<Map<String, Object?>> get rows => ((report['breakdown'] as List?) ?? [])
      .whereType<Map<String, Object?>>()
      .toList();
  List<Map<String, Object?>> get trends => ((report['trend'] as List?) ?? [])
      .whereType<Map<String, Object?>>()
      .toList();

  @override
  Widget build(BuildContext context) {
    final net = income - expense;
    return RefreshIndicator(
        onRefresh: load,
        child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 110),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context).colorScheme.secondary,
                      Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .82),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .18),
                      blurRadius: 22,
                      offset: const Offset(0, 9),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: .18)),
                          ),
                          child: const Icon(Icons.query_stats_rounded,
                              color: Colors.white, size: 27),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('مرکز تحلیل مالی دارما',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900)),
                              SizedBox(height: 4),
                              Text(
                                  'تصویر دقیق‌تری از عملکرد مالی خود داشته باشید',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 10)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'به‌روزرسانی گزارش',
                          onPressed: load,
                          icon: const Icon(Icons.refresh_rounded,
                              color: Colors.white),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        _reportHeroValue('درآمد', money(income), green),
                        const SizedBox(width: 8),
                        _reportHeroValue('هزینه', money(expense), red),
                        const SizedBox(width: 8),
                        _reportHeroValue(
                            'تراکنش', fa(count.toString()), Colors.white),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              card(
                  'بازه گزارش',
                  Icons.calendar_month,
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          chip('این ماه', 'month'),
                          chip('سه ماه اخیر', 'quarter'),
                          chip('امسال', 'year'),
                          chip('کل دوره', 'all'),
                          ActionChip(
                              label: const Text('بازه دلخواه'),
                              avatar: const Icon(Icons.date_range, size: 17),
                              onPressed: () async {
                                final pickedStart =
                                    await showDarmaJalaliDatePicker(context,
                                        initialDate: start);
                                if (pickedStart == null || !context.mounted)
                                  return;
                                final pickedEnd =
                                    await showDarmaJalaliDatePicker(context,
                                        initialDate: end
                                            .subtract(const Duration(days: 1)));
                                if (pickedEnd != null &&
                                    !pickedEnd.isBefore(pickedStart)) {
                                  setState(() {
                                    start = DateTime(pickedStart.year,
                                        pickedStart.month, pickedStart.day);
                                    end = DateTime(pickedEnd.year,
                                            pickedEnd.month, pickedEnd.day)
                                        .add(const Duration(days: 1));
                                    period = 'custom';
                                  });
                                  load();
                                }
                              })
                        ]),
                        const SizedBox(height: 8),
                        Text(
                            '${jalali(start)} تا ${jalali(end.subtract(const Duration(days: 1)))}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold))
                      ])),
              const SizedBox(height: 10),
              _comparisonCard(),
              const SizedBox(height: 10),
              const CreditPurchaseReportsSection(),
              const SizedBox(height: 10),
              const BudgetReportsSection(),
              const SizedBox(height: 10),
              card(
                  'تنظیمات تحلیل',
                  Icons.tune,
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('سطح گزارش',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        SegmentedButton<String>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: 'total', label: Text('کل')),
                              ButtonSegment(value: 'main', label: Text('معین')),
                              ButtonSegment(
                                  value: 'detail', label: Text('تفصیلی'))
                            ],
                            selected: {level},
                            onSelectionChanged: (v) {
                              setState(() => level = v.first);
                              load();
                            }),
                        const SizedBox(height: 12),
                        const Text('نوع گردش',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        SegmentedButton<String>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: 'all', label: Text('همه')),
                              ButtonSegment(
                                  value: 'income', label: Text('درآمد')),
                              ButtonSegment(
                                  value: 'expense', label: Text('هزینه'))
                            ],
                            selected: {kind},
                            onSelectionChanged: (v) {
                              setState(() => kind = v.first);
                              load();
                            }),
                        const SizedBox(height: 12),
                        const Text('فیلتر حساب',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int?>(
                            value: accountId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8)),
                            items: [
                              const DropdownMenuItem<int?>(
                                  value: null, child: Text('همه حساب‌ها')),
                              ...accounts.map((a) => DropdownMenuItem<int?>(
                                  value: a['id'] as int,
                                  child: Text(a['name'] as String)))
                            ],
                            onChanged: (v) {
                              setState(() => accountId = v);
                              load();
                            })
                      ])),
              const SizedBox(height: 14),
              if (loading)
                const Padding(
                    padding: EdgeInsets.all(35),
                    child: Center(child: CircularProgressIndicator()))
              else if (error != null)
                card(
                    'خطا',
                    Icons.error_outline,
                    Column(children: [
                      Text(error!),
                      FilledButton.tonal(
                          onPressed: load, child: const Text('تلاش مجدد'))
                    ]))
              else ...[
                Text('خلاصه عملکرد',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.55,
                    children: [
                      metric('مجموع درآمد', income, green, Icons.south_west),
                      metric('مجموع هزینه', expense, red, Icons.north_east),
                      metric('خالص جریان نقدی', net, net >= 0 ? green : red,
                          Icons.account_balance_wallet),
                      metric('تعداد تراکنش‌ها', count, blue, Icons.receipt_long)
                    ]),
                const SizedBox(height: 12),
                card(
                    'ترکیب درآمد و هزینه',
                    Icons.donut_large,
                    Column(children: [
                      Align(
                          alignment: Alignment.centerLeft,
                          child: chartPicker()),
                      const SizedBox(height: 12),
                      SizedBox(height: 210, child: mainChart()),
                      Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 14,
                          children: [
                            legend('درآمد', green, '${money(income)} ریال'),
                            legend('هزینه', red, '${money(expense)} ریال')
                          ])
                    ])),
                const SizedBox(height: 12),
                card(
                    level == 'total'
                        ? 'سهم درآمد و هزینه'
                        : level == 'main'
                            ? 'تفکیک حساب‌های معین'
                            : 'تفکیک حساب‌های تفصیلی',
                    Icons.pie_chart,
                    rows.isEmpty
                        ? empty('در این بازه گردش مالی وجود ندارد')
                        : Column(children: [
                            SizedBox(height: 225, child: breakdownChart()),
                            ...rows.take(8).map((r) => legend(
                                r['label'] as String,
                                r['kind'] == 'income' ? green : red,
                                '${money((r['amount'] as num).toInt())} ریال'))
                          ])),
                const SizedBox(height: 12),
                card(
                    'روند ماهانه',
                    Icons.show_chart,
                    trends.isEmpty
                        ? empty('داده‌ای برای نمایش روند وجود ندارد')
                        : SizedBox(height: 230, child: trendChart())),
                const SizedBox(height: 12),
                card(
                    'جزئیات حساب‌ها',
                    Icons.table_chart,
                    rows.isEmpty
                        ? empty('موردی برای نمایش وجود ندارد')
                        : Column(
                            children: rows.map((r) {
                            final inc = r['kind'] == 'income';
                            final amount = (r['amount'] as num).toInt();
                            final c =
                                (r['transaction_count'] as num?)?.toInt() ?? 0;
                            return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Row(children: [
                                  Container(
                                      width: 8,
                                      height: 34,
                                      decoration: BoxDecoration(
                                          color: inc ? green : red,
                                          borderRadius:
                                              BorderRadius.circular(5))),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(r['label'] as String,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold)),
                                        Text('${fa(c.toString())} تراکنش',
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.grey))
                                      ])),
                                  Text('${money(amount)} ریال',
                                      style: TextStyle(
                                          color: inc ? green : red,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold))
                                ]));
                          }).toList()))
              ]
            ]));
  }

  Widget chip(String label, String p) => ChoiceChip(
      label: Text(label),
      selected: period == p,
      onSelected: (_) => setPeriod(p));
  Widget card(String title, IconData icon, Widget child) => Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon,
                      color: Theme.of(context).colorScheme.primary, size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 14))),
              ]),
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      );
  Widget _reportHeroValue(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: .16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(color: Colors.white70, fontSize: 9)),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(value,
                    style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        decoration: TextDecoration.none)),
              ),
            ],
          ),
        ),
      );
  Widget metric(String title, int value, Color color, IconData icon) =>
      Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(colors: [
                color.withValues(alpha: .18),
                color.withValues(alpha: .05)
              ]),
              border: Border.all(color: color.withValues(alpha: .2))),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(children: [
                  Icon(icon, color: color, size: 18),
                  const SizedBox(width: 5),
                  Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.none)))
                ]),
                FittedBox(
                    child: Text(money(value),
                        style: TextStyle(
                            color: color,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            decoration: TextDecoration.none))),
                Text(title == 'تعداد تراکنش‌ها' ? 'مورد' : 'ریال',
                    style: TextStyle(
                        color: color,
                        fontSize: 10,
                        decoration: TextDecoration.none))
              ]));
  Widget chartPicker() => SegmentedButton<String>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: 'bar', icon: Icon(Icons.bar_chart, size: 18)),
        ButtonSegment(value: 'line', icon: Icon(Icons.show_chart, size: 18)),
        ButtonSegment(value: 'pie', icon: Icon(Icons.pie_chart, size: 18))
      ],
      selected: {chart},
      onSelectionChanged: (v) => setState(() => chart = v.first));
  Widget legend(String label, Color color, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 11)),
        if (value.isNotEmpty) ...[
          const SizedBox(width: 5),
          Text(value,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold))
        ]
      ]));
  Widget empty(String s) => Padding(
      padding: const EdgeInsets.all(25),
      child: Center(
          child: Text(s,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey))));

  Widget mainChart() {
    if (chart == 'pie') {
      final vals = [
        if (kind != 'expense' && income > 0) (income.toDouble(), green),
        if (kind != 'income' && expense > 0) (expense.toDouble(), red)
      ];
      if (vals.isEmpty) return empty('داده‌ای برای نمودار وجود ندارد');
      return PieChart(PieChartData(
          centerSpaceRadius: 42,
          sectionsSpace: 4,
          sections: vals
              .map((v) => PieChartSectionData(
                  value: v.$1, color: v.$2, title: '', radius: 55))
              .toList()));
    }
    final max = math.max(income, expense).toDouble();
    if (chart == 'line')
      return LineChart(LineChartData(
          minY: 0,
          maxY: max <= 0 ? 10 : max * 1.2,
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
              topTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (v, _) => Text(compact(v),
                          style: const TextStyle(fontSize: 9)))),
              bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, _) => Text(
                          v == 0 ? 'درآمد' : 'هزینه',
                          style: const TextStyle(fontSize: 10))))),
          lineBarsData: [
            if (kind != 'expense')
              LineChartBarData(
                  spots: [FlSpot(0, income.toDouble())],
                  color: green,
                  barWidth: 4,
                  dotData: const FlDotData(show: true)),
            if (kind != 'income')
              LineChartBarData(
                  spots: [FlSpot(1, expense.toDouble())],
                  color: red,
                  barWidth: 4,
                  dotData: const FlDotData(show: true))
          ]));
    return BarChart(BarChartData(
        maxY: max <= 0 ? 10 : max * 1.2,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    getTitlesWidget: (v, _) =>
                        Text(compact(v), style: const TextStyle(fontSize: 9)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) => Text(v == 0 ? 'درآمد' : 'هزینه',
                        style: const TextStyle(fontSize: 10))))),
        barGroups: [
          if (kind != 'expense')
            BarChartGroupData(x: 0, barRods: [
              BarChartRodData(
                  toY: income.toDouble(),
                  color: green,
                  width: 28,
                  borderRadius: BorderRadius.circular(6))
            ]),
          if (kind != 'income')
            BarChartGroupData(x: 1, barRods: [
              BarChartRodData(
                  toY: expense.toDouble(),
                  color: red,
                  width: 28,
                  borderRadius: BorderRadius.circular(6))
            ])
        ]));
  }

  Widget breakdownChart() {
    final list = rows.take(8).toList();
    if (chart == 'pie')
      return PieChart(PieChartData(
          centerSpaceRadius: 35,
          sectionsSpace: 3,
          sections: List.generate(list.length, (i) {
            final r = list[i];
            return PieChartSectionData(
                value: (r['amount'] as num).toDouble(),
                color: r['kind'] == 'income'
                    ? green
                    : Colors.primaries[i % Colors.primaries.length],
                title: '',
                radius: 57);
          })));
    final max = list.fold<double>(
        0, (m, r) => math.max(m, (r['amount'] as num).toDouble()));
    return BarChart(BarChartData(
        maxY: max <= 0 ? 10 : max * 1.2,
        alignment: BarChartAlignment.spaceAround,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    getTitlesWidget: (v, _) =>
                        Text(compact(v), style: const TextStyle(fontSize: 9)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= list.length)
                        return const SizedBox.shrink();
                      return SizedBox(
                          width: 60,
                          child: Text(list[i]['label'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 9)));
                    }))),
        barGroups: List.generate(
            list.length,
            (i) => BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                      toY: (list[i]['amount'] as num).toDouble(),
                      color: list[i]['kind'] == 'income'
                          ? green
                          : Colors.primaries[i % Colors.primaries.length],
                      width: 18,
                      borderRadius: BorderRadius.circular(5))
                ]))));
  }

  Widget trendChart() {
    final list = trends;
    final max = list.fold<double>(
        0,
        (m, r) => math.max(
            m,
            math.max((r['income'] as num).toDouble(),
                (r['expense'] as num).toDouble())));
    return BarChart(BarChartData(
        maxY: max <= 0 ? 10 : max * 1.2,
        barGroups: List.generate(
            list.length,
            (i) => BarChartGroupData(x: i, barsSpace: 3, barRods: [
                  BarChartRodData(
                      toY: (list[i]['income'] as num).toDouble(),
                      color: green,
                      width: 8,
                      borderRadius: BorderRadius.circular(4)),
                  BarChartRodData(
                      toY: (list[i]['expense'] as num).toDouble(),
                      color: red,
                      width: 8,
                      borderRadius: BorderRadius.circular(4))
                ])),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    getTitlesWidget: (v, _) =>
                        Text(compact(v), style: const TextStyle(fontSize: 9)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= list.length)
                        return const SizedBox.shrink();
                      final k = list[i]['month_key'] as String;
                      final d = DateTime.tryParse('$k-01');
                      return Text(
                          d == null
                              ? ''
                              : fa(Jalali.fromDateTime(d).month.toString()),
                          style: const TextStyle(fontSize: 9));
                    })))));
  }
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final entries = <(String, String, IconData, Widget)>[
      (
        'گزارش مالی',
        'درآمد، هزینه و جریان نقدی',
        Icons.account_balance_wallet_outlined,
        const FinancialReportsPage()
      ),
      (
        'گزارش وام‌ها',
        'بدهی، اقساط، سود و تعهدات آینده',
        Icons.account_balance_outlined,
        const LoanReportsPage()
      ),
      (
        'گزارش اشخاص',
        'مطالبات، بدهی‌ها و مانده افراد',
        Icons.people_outline,
        const PeopleReportsPage()
      ),
      (
        'گزارش حساب‌ها',
        'موجودی و وضعیت دارایی و بدهی',
        Icons.account_tree_outlined,
        const AccountsReportsPage()
      ),
    ];
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Text('مرکز گزارش‌ها',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          const Text('گزارش‌های دارما را بر اساس موضوع انتخاب کنید.',
              style: TextStyle(color: Colors.grey, fontSize: 11)),
          const SizedBox(height: 14),
          ...entries.map((e) => Card(
                  child: ListTile(
                leading: CircleAvatar(child: Icon(e.$3)),
                title: Text(e.$1,
                    style: const TextStyle(fontWeight: FontWeight.w900)),
                subtitle: Text(e.$2),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => e.$4)),
              ))),
        ]);
  }
}

Widget _reportSummaryCard(
    BuildContext context, String title, String value, String unit) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    decoration: BoxDecoration(
      gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: .16),
            scheme.surface,
            scheme.secondary.withValues(alpha: .07)
          ]),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: scheme.primary.withValues(alpha: .20)),
    ),
    child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none)),
          const SizedBox(height: 5),
          SizedBox(
              width: double.infinity,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(value,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          color: scheme.onSurface,
                          decoration: TextDecoration.none)))),
          Text(unit,
              style: TextStyle(
                  fontSize: 9,
                  color: scheme.onSurfaceVariant,
                  decoration: TextDecoration.none)),
        ]),
  );
}

typedef PeriodMetricsLoader = Future<Map<String, int>> Function(
    DateTime start, DateTime end);

class PeriodComparisonPanel extends StatefulWidget {
  final String title;
  final List<(String, String)> metrics;
  final PeriodMetricsLoader loadMetrics;
  const PeriodComparisonPanel(
      {super.key,
      required this.title,
      required this.metrics,
      required this.loadMetrics});
  @override
  State<PeriodComparisonPanel> createState() => _PeriodComparisonPanelState();
}

class _PeriodComparisonPanelState extends State<PeriodComparisonPanel> {
  late DateTime aStart, aEnd, bStart, bEnd;
  Map<String, int>? a, b;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    final j = Jalali.now();
    DateTime month(int y, int m) {
      while (m < 1) {
        y--;
        m += 12;
      }
      while (m > 12) {
        y++;
        m -= 12;
      }
      return Jalali(y, m, 1).toDateTime();
    }

    aStart = month(j.year, j.month - 1);
    aEnd = month(j.year, j.month);
    bStart = month(j.year, j.month);
    bEnd = month(j.year, j.month + 1);
  }

  String date(DateTime d) {
    final j = Jalali.fromDateTime(d);
    return '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}';
  }

  String money(int n) => formatPersianNumber(n);
  Future<void> pick(int which, bool start) async {
    final old = which == 0
        ? (start ? aStart : aEnd.subtract(const Duration(days: 1)))
        : (start ? bStart : bEnd.subtract(const Duration(days: 1)));
    final value = await showDarmaJalaliDatePicker(context, initialDate: old);
    if (value == null) return;
    final d = DateTime(value.year, value.month, value.day);
    setState(() {
      if (which == 0) {
        if (start)
          aStart = d;
        else
          aEnd = d.add(const Duration(days: 1));
      } else {
        if (start)
          bStart = d;
        else
          bEnd = d.add(const Duration(days: 1));
      }
      a = null;
      b = null;
    });
  }

  Future<void> compare() async {
    if (!aStart.isBefore(aEnd) || !bStart.isBefore(bEnd)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('بازه‌های انتخاب‌شده معتبر نیستند')));
      return;
    }
    setState(() => busy = true);
    try {
      final x = await widget.loadMetrics(
          aStart, aEnd.subtract(const Duration(days: 1)));
      final y = await widget.loadMetrics(
          bStart, bEnd.subtract(const Duration(days: 1)));
      if (mounted)
        setState(() {
          a = x;
          b = y;
          busy = false;
        });
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Widget dateButton(String label, int which, bool start, DateTime value) =>
      OutlinedButton(
          onPressed: () => pick(which, start),
          child: Text(
              '$label: ${date(start ? value : value.subtract(const Duration(days: 1)))}',
              style: const TextStyle(fontSize: 10)));
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title,
                style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: Column(children: [
                const Text('دوره اول',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                dateButton('از', 0, true, aStart),
                dateButton('تا', 0, false, aEnd)
              ])),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(children: [
                const Text('دوره دوم',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                dateButton('از', 1, true, bStart),
                dateButton('تا', 1, false, bEnd)
              ]))
            ]),
            const SizedBox(height: 8),
            FilledButton.icon(
                onPressed: busy ? null : compare,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.compare_arrows),
                label: const Text('مقایسه بازه‌ها')),
            if (a != null && b != null) ...[
              const Divider(),
              const Row(children: [
                Expanded(
                    flex: 2,
                    child: Text('شاخص',
                        style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.bold))),
                Expanded(
                    child: Text('دوره اول',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.bold))),
                Expanded(
                    child: Text('دوره دوم',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.bold))),
                Expanded(
                    child: Text('تغییر',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.bold)))
              ]),
              for (final item in widget.metrics)
                Builder(builder: (context) {
                  final x = a![item.$2] ?? 0, y = b![item.$2] ?? 0, d = y - x;
                  final pct = x == 0 ? null : d / x.abs() * 100;
                  return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        Expanded(
                            flex: 2,
                            child: Text(item.$1,
                                style: const TextStyle(fontSize: 11))),
                        Expanded(
                            child: Text(money(x),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 10))),
                        Expanded(
                            child: Text(money(y),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 10))),
                        Expanded(
                            child: Text(
                                '${d > 0 ? '+' : ''}${money(d)}\\n${pct == null ? '—' : '${pct.toStringAsFixed(1)}٪'}',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: d > 0
                                        ? Colors.green
                                        : d < 0
                                            ? Colors.red
                                            : Colors.grey))),
                      ]));
                }),
              const Text('ترتیب ارقام: دوره اول، دوره دوم، اختلاف و درصد تغییر',
                  style: TextStyle(fontSize: 9, color: Colors.grey)),
            ],
          ])));
}

class LoanReportsPage extends StatefulWidget {
  const LoanReportsPage({super.key});
  @override
  State<LoanReportsPage> createState() => _LoanReportsPageState();
}

class _LoanReportsPageState extends State<LoanReportsPage> {
  bool loading = true;
  List<Map<String, Object?>> loans = [], upcoming = [];
  Map<String, Object?> analytics = {};
  int paidPrincipal = 0, paidInterest = 0, fees = 0;
  late DateTime reportStart, reportEnd;
  @override
  void initState() {
    super.initState();
    final j = Jalali.now();
    reportStart = Jalali(j.year, 1, 1).toDateTime();
    reportEnd = Jalali(j.year + 1, 1, 1).toDateTime();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final all = await DarmaDatabase.instance.getLoans();
      final schedule = await DarmaDatabase.instance
          .getLoanInstallmentsOverview(status: 'all');
      final data = await DarmaDatabase.instance.getLoanAnalytics(
          startDate: reportStart,
          endDate: reportEnd.subtract(const Duration(days: 1)));
      var principal = 0, interest = 0, fee = 0;
      for (final loan in all) {
        final payments =
            await DarmaDatabase.instance.getLoanPayments(loan['id'] as int);
        for (final p in payments) {
          principal += (p['principal_amount'] as num).toInt();
          interest += (p['interest_amount'] as num).toInt();
          fee += (p['fee_amount'] as num).toInt();
        }
      }
      if (mounted)
        setState(() {
          loans = all;
          upcoming = schedule;
          paidPrincipal = principal;
          paidInterest = interest;
          fees = fee;
          analytics = data;
          loading = false;
        });
    } catch (e) {
      if (mounted) setState(() => loading = false);
    }
  }

  String fa(String s) {
    const a = '0123456789', b = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(a[i], b[i]);
    }
    return s;
  }

  String money(int n) => formatPersianNumber(n);
  String date(Object? raw) {
    if (raw is! String) return '—';
    final d = DateTime.tryParse(raw);
    if (d == null) return '—';
    final j = Jalali.fromDateTime(d);
    return fa(j.year.toString()) +
        '/' +
        fa(j.month.toString().padLeft(2, '0')) +
        '/' +
        fa(j.day.toString().padLeft(2, '0'));
  }

  Future<Map<String, int>> _loanMetrics(DateTime start, DateTime end) async {
    final r = await DarmaDatabase.instance
        .getLoanAnalytics(startDate: start, endDate: end);
    return {
      'principal': (r['principal_paid'] as num).toInt(),
      'interest': (r['interest_paid'] as num).toInt(),
      'fees': (r['fees_paid'] as num).toInt(),
      'payments': (r['payment_count'] as num).toInt()
    };
  }

  @override
  Widget build(BuildContext context) {
    final remaining = loans.fold<int>(
        0, (a, l) => a + ((l['remaining_amount'] as num?)?.toInt() ?? 0));
    final scheduled = upcoming.fold<int>(
        0, (a, i) => a + ((i['remaining_amount'] as num?)?.toInt() ?? 0));
    final trend = ((analytics['trend'] as List?) ?? [])
        .whereType<Map<String, Object?>>()
        .toList();
    final maxValue = trend.fold<double>(
        0,
        (m, r) => math.max(
            m,
            ((r['principal'] as num?)?.toDouble() ?? 0) +
                ((r['interest'] as num?)?.toDouble() ?? 0)));
    return Scaffold(
        appBar: AppBar(title: const Text('گزارش وام‌ها'), actions: [
          IconButton(onPressed: load, icon: const Icon(Icons.refresh))
        ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 2,
                      childAspectRatio: 2.05,
                      mainAxisSpacing: 7,
                      crossAxisSpacing: 7,
                      children: [
                        _reportSummaryCard(context, 'بدهی باقی‌مانده',
                            money(remaining), 'ریال'),
                        _reportSummaryCard(context, 'اصل پرداخت‌شده',
                            money(paidPrincipal), 'ریال'),
                        _reportSummaryCard(context, 'سود پرداخت‌شده',
                            money(paidInterest), 'ریال'),
                        _reportSummaryCard(
                            context, 'کارمزد پرداخت‌شده', money(fees), 'ریال'),
                      ]),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('تحلیل روند پرداخت اقساط',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900)),
                                const SizedBox(height: 10),
                                if (trend.isEmpty)
                                  const Text(
                                      'در این بازه پرداختی ثبت نشده است.')
                                else
                                  SizedBox(
                                      height: 220,
                                      child: BarChart(BarChartData(
                                        maxY:
                                            maxValue <= 0 ? 10 : maxValue * 1.2,
                                        gridData: const FlGridData(
                                            show: true,
                                            drawVerticalLine: false),
                                        borderData: FlBorderData(show: false),
                                        titlesData: FlTitlesData(
                                            topTitles: const AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false)),
                                            rightTitles: const AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false)),
                                            bottomTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: true,
                                                    getTitlesWidget: (v, _) {
                                                      final i = v.toInt();
                                                      if (i < 0 ||
                                                          i >= trend.length)
                                                        return const SizedBox
                                                            .shrink();
                                                      final d = DateTime.tryParse(
                                                          '${trend[i]['month_key']}-01');
                                                      return Text(
                                                          d == null
                                                              ? ''
                                                              : fa(Jalali
                                                                      .fromDateTime(
                                                                          d)
                                                                  .month
                                                                  .toString()),
                                                          style:
                                                              const TextStyle(
                                                                  fontSize: 9));
                                                    }))),
                                        barGroups: List.generate(
                                            trend.length,
                                            (i) => BarChartGroupData(
                                                    x: i,
                                                    barsSpace: 3,
                                                    barRods: [
                                                      BarChartRodData(
                                                          toY: (trend[i][
                                                                      'principal']
                                                                  as num)
                                                              .toDouble(),
                                                          width: 9,
                                                          color: Colors.blue,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(3)),
                                                      BarChartRodData(
                                                          toY: (trend[i][
                                                                      'interest']
                                                                  as num)
                                                              .toDouble(),
                                                          width: 9,
                                                          color: Colors.orange,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(3)),
                                                      BarChartRodData(
                                                          toY: (trend[i]['fees']
                                                                  as num)
                                                              .toDouble(),
                                                          width: 9,
                                                          color: Colors.red,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(3)),
                                                    ])),
                                      ))),
                                const Text(
                                    'آبی: اصل • نارنجی: سود • قرمز: کارمزد',
                                    style: TextStyle(
                                        fontSize: 9, color: Colors.grey)),
                              ]))),
                  PeriodComparisonPanel(
                      title: 'مقایسه پرداخت وام‌ها در دو بازه',
                      metrics: const [
                        ('اصل پرداختی', 'principal'),
                        ('سود پرداختی', 'interest'),
                        ('کارمزد', 'fees'),
                        ('تعداد پرداخت', 'payments')
                      ],
                      loadMetrics: _loanMetrics),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('مقایسه وام‌ها و پیشرفت بازپرداخت',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900)),
                                const SizedBox(height: 8),
                                if (loans.isEmpty)
                                  const Text('اطلاعاتی برای گزارش وجود ندارد.')
                                else
                                  ...loans.map((l) {
                                    final principal =
                                        (l['principal_amount'] as num).toInt();
                                    final left =
                                        (l['remaining_principal'] as num)
                                            .toInt();
                                    final progress = principal <= 0
                                        ? 0.0
                                        : (1 - left / principal)
                                            .clamp(0.0, 1.0)
                                            .toDouble();
                                    return Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 5),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(children: [
                                                Expanded(
                                                    child: Text(
                                                        l['title'] as String,
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold))),
                                                Text(money(
                                                        (l['remaining_amount']
                                                                as num)
                                                            .toInt()) +
                                                    ' ریال')
                                              ]),
                                              const SizedBox(height: 4),
                                              SizedBox(
                                                  height: 5,
                                                  child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                      child:
                                                          LinearProgressIndicator(
                                                              value:
                                                                  progress))),
                                              Text(
                                                  'اصل پرداخت‌شده ' +
                                                      money(principal - left) +
                                                      ' • اقساط مانده ' +
                                                      fa(l['remaining_installments']
                                                          .toString()) +
                                                      ' • پایان ' +
                                                      date(l['final_due_date']),
                                                  style: const TextStyle(
                                                      fontSize: 10,
                                                      color: Colors.grey)),
                                            ]));
                                  }),
                              ]))),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('تعهدات اقساط باقی‌مانده',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13)),
                                const SizedBox(height: 4),
                                Text(
                                    'مجموع تعهدات: ' +
                                        money(scheduled) +
                                        ' ریال • ' +
                                        fa(upcoming.length.toString()) +
                                        ' قسط در ' +
                                        fa(loans.length.toString()) +
                                        ' وام',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant)),
                                if (upcoming.isEmpty)
                                  const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: Text(
                                          'تعهد پرداخت‌نشده‌ای وجود ندارد.'))
                                else
                                  ...loans.map((loan) {
                                    final rows = upcoming
                                        .where(
                                            (i) => i['loan_id'] == loan['id'])
                                        .toList()
                                      ..sort((a, b) => (a['due_date'] as String)
                                          .compareTo(b['due_date'] as String));
                                    if (rows.isEmpty)
                                      return const SizedBox.shrink();
                                    final total = rows.fold<int>(
                                        0,
                                        (sum, i) =>
                                            sum +
                                            ((i['remaining_amount'] as num?)
                                                    ?.toInt() ??
                                                0));
                                    return Theme(
                                      data: Theme.of(context).copyWith(
                                          dividerColor: Colors.transparent),
                                      child: ExpansionTile(
                                        tilePadding: EdgeInsets.zero,
                                        childrenPadding:
                                            const EdgeInsets.only(bottom: 6),
                                        dense: true,
                                        visualDensity:
                                            const VisualDensity(vertical: -2),
                                        title: Text(loan['title'] as String,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(
                                            fa(rows.length.toString()) +
                                                ' قسط • سررسید بعدی ' +
                                                date(rows.first['due_date']),
                                            style:
                                                const TextStyle(fontSize: 9)),
                                        trailing: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(money(total) + ' ریال',
                                                  style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800)),
                                              const Icon(Icons.expand_more,
                                                  size: 17),
                                            ]),
                                        children: rows
                                            .map((i) => ListTile(
                                                  dense: true,
                                                  visualDensity:
                                                      const VisualDensity(
                                                          vertical: -3),
                                                  contentPadding:
                                                      const EdgeInsets.only(
                                                          right: 12, left: 4),
                                                  title: Text(
                                                      'قسط ' +
                                                          fa(i['installment_no']
                                                              .toString()),
                                                      style: const TextStyle(
                                                          fontSize: 10)),
                                                  subtitle: Text(
                                                      date(i['due_date']),
                                                      style: const TextStyle(
                                                          fontSize: 9)),
                                                  trailing: Text(
                                                      money((i['remaining_amount']
                                                                  as num)
                                                              .toInt()) +
                                                          ' ریال',
                                                      style: const TextStyle(
                                                          fontSize: 10)),
                                                ))
                                            .toList(),
                                      ),
                                    );
                                  }),
                              ]))),
                ])));
  }
}

class PeopleReportsPage extends StatelessWidget {
  const PeopleReportsPage({super.key});
  Future<Map<String, int>> _metrics(DateTime start, DateTime end) async =>
      DarmaDatabase.instance.getPeopleBalancesAt(end);
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('گزارش اشخاص')),
      body: FutureBuilder<List<Map<String, Object?>>>(
          future: DarmaDatabase.instance.getPeople(includeInactive: true),
          builder: (context, s) {
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            final rows = s.data!;
            final receivable = rows.fold<int>(
                0,
                (a, p) =>
                    a + ((p['receivable_balance'] as num?)?.toInt() ?? 0));
            final payable = rows.fold<int>(0,
                (a, p) => a + ((p['payable_balance'] as num?)?.toInt() ?? 0));
            return ListView(padding: const EdgeInsets.all(14), children: [
              PeriodComparisonPanel(
                  title: 'مقایسه مانده اشخاص در پایان دو بازه',
                  metrics: const [
                    ('طلب از اشخاص', 'receivable'),
                    ('بدهی به اشخاص', 'payable'),
                    ('خالص اشخاص', 'net')
                  ],
                  loadMetrics: _metrics),
              _reportSummaryCard(context, 'طلب از اشخاص',
                  formatPersianNumber(receivable), 'ریال'),
              _reportSummaryCard(context, 'بدهی به اشخاص',
                  formatPersianNumber(payable), 'ریال'),
              _reportSummaryCard(context, 'تعداد اشخاص',
                  faDigits(rows.length.toString()), 'نفر'),
              ...rows.map((p) => Card(
                  child: ListTile(
                      title: Text(p['full_name'] as String),
                      subtitle: Text('طلب: ' +
                          formatPersianNumber(
                              (p['receivable_balance'] as num?)?.toInt() ?? 0) +
                          ' • بدهی: ' +
                          formatPersianNumber(
                              (p['payable_balance'] as num?)?.toInt() ?? 0)),
                      trailing: Text(formatPersianNumber(
                          (p['net_balance'] as num?)?.toInt() ?? 0))))),
            ]);
          }));
}

class AccountsReportsPage extends StatefulWidget {
  const AccountsReportsPage({super.key});
  @override
  State<AccountsReportsPage> createState() => _AccountsReportsPageState();
}

class _AccountsReportsPageState extends State<AccountsReportsPage> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  Future<Map<String, int>> _metrics(DateTime start, DateTime end) async =>
      DarmaDatabase.instance.getAccountBalancesAt(end);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('گزارش حساب‌ها')),
        body: FutureBuilder<List<Map<String, Object?>>>(
          future: DarmaDatabase.instance.getAccountSummaries(),
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (s.hasError)
              return Center(
                  child: Text('خطا در دریافت گزارش حساب‌ها: ${s.error}'));
            final rows = s.data ?? [];
            int total(String type) =>
                rows.where((r) => r['type'] == type).fold<int>(
                    0, (a, r) => a + ((r['balance'] as num?)?.toInt() ?? 0));
            const types = <String, String>{
              'asset': 'دارایی‌ها',
              'liability': 'بدهی‌ها',
              'income': 'درآمدها',
              'expense': 'هزینه‌ها'
            };
            final q = _query.trim().toLowerCase();
            final matches = rows
                .where((r) => (r['name'] as String).toLowerCase().contains(q))
                .toList();
            final matchedIds = matches.map((r) => r['id']).toSet();
            final ancestorIds = matches
                .map((r) => r['parent_id'])
                .where((id) => id != null)
                .toSet();
            final visible = q.isEmpty
                ? rows
                : rows
                    .where((r) =>
                        matchedIds.contains(r['id']) ||
                        ancestorIds.contains(r['id']))
                    .toList();
            final grouped = <String, List<Map<String, Object?>>>{};
            for (final row in visible) {
              final type = row['type'] as String? ?? '';
              (grouped[type] ??= []).add(row);
            }
            final scheme = Theme.of(context).colorScheme;
            return ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
              children: [
                PeriodComparisonPanel(
                  title: 'مقایسه مانده حساب‌ها در پایان دو بازه',
                  metrics: const [
                    ('دارایی‌ها', 'asset'),
                    ('بدهی‌ها', 'liability'),
                    ('خالص دارایی', 'net_asset')
                  ],
                  loadMetrics: _metrics,
                ),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  childAspectRatio: 2.15,
                  mainAxisSpacing: 7,
                  crossAxisSpacing: 7,
                  children: [
                    _reportSummaryCard(context, 'دارایی‌ها',
                        formatPersianNumber(total('asset')), 'ریال'),
                    _reportSummaryCard(context, 'بدهی‌ها',
                        formatPersianNumber(total('liability')), 'ریال'),
                    _reportSummaryCard(
                        context,
                        'خالص دارایی',
                        formatPersianNumber(
                            total('asset') - total('liability')),
                        'ریال'),
                    _reportSummaryCard(context, 'تعداد حساب‌ها',
                        faDigits(rows.length.toString()), 'حساب'),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'جست‌وجوی نام حساب...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            }),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 8),
                ...types.entries.map((entry) {
                  final type = entry.key;
                  final typeRows = grouped[type] ?? [];
                  final allTypeRows =
                      rows.where((r) => r['type'] == type).toList();
                  if (typeRows.isEmpty && q.isNotEmpty)
                    return const SizedBox.shrink();
                  final typeBalance = allTypeRows.fold<int>(
                      0, (a, r) => a + ((r['balance'] as num?)?.toInt() ?? 0));
                  final parents = typeRows
                      .where((r) => r['parent_id'] == r['root_id'])
                      .toList();
                  return Card(
                    margin: const EdgeInsets.only(bottom: 7),
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      initiallyExpanded: q.isNotEmpty,
                      tilePadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 1),
                      childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: scheme.primary.withValues(alpha: .12),
                        child: Icon(
                          type == 'asset'
                              ? Icons.account_balance_wallet_outlined
                              : type == 'liability'
                                  ? Icons.credit_card_outlined
                                  : type == 'income'
                                      ? Icons.trending_up
                                      : Icons.trending_down,
                          size: 17,
                          color: scheme.primary,
                        ),
                      ),
                      title: Text(entry.value,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w900)),
                      subtitle: Text(
                          '${faDigits(allTypeRows.length.toString())} حساب',
                          style: const TextStyle(fontSize: 10)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(formatPersianNumber(typeBalance),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w800)),
                          const Text('ریال',
                              style:
                                  TextStyle(fontSize: 9, color: Colors.grey)),
                        ],
                      ),
                      children: parents.map((parent) {
                        final parentId = parent['id'];
                        final children = typeRows
                            .where((r) => r['parent_id'] == parentId)
                            .toList();
                        final parentBalance =
                            (parent['balance'] as num?)?.toInt() ?? 0;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 5),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: .42),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ExpansionTile(
                            initiallyExpanded: q.isNotEmpty &&
                                (parent['name'] as String)
                                    .toLowerCase()
                                    .contains(q),
                            tilePadding:
                                const EdgeInsets.symmetric(horizontal: 10),
                            childrenPadding:
                                const EdgeInsets.fromLTRB(8, 0, 8, 6),
                            dense: true,
                            title: Text(parent['name'] as String,
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                            subtitle: Text(
                                '${faDigits(children.length.toString())} تفصیلی',
                                style: const TextStyle(fontSize: 9)),
                            trailing: Text(
                                formatPersianNumber(parentBalance) + ' ریال',
                                style: const TextStyle(
                                    fontSize: 10, fontWeight: FontWeight.w700)),
                            children: [
                              if (children.isEmpty)
                                const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Text('حساب تفصیلی ثبت نشده است.',
                                        style: TextStyle(
                                            fontSize: 10, color: Colors.grey)))
                              else
                                ...children.map((child) => ListTile(
                                      dense: true,
                                      visualDensity:
                                          const VisualDensity(vertical: -3),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 8),
                                      leading: const Icon(
                                          Icons.subdirectory_arrow_left,
                                          size: 16,
                                          color: Colors.grey),
                                      title: Text(child['name'] as String,
                                          style: const TextStyle(fontSize: 11)),
                                      trailing: Text(
                                          formatPersianNumber(
                                                  (child['balance'] as num?)
                                                          ?.toInt() ??
                                                      0) +
                                              ' ریال',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700)),
                                    )),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  );
                }),
                if (q.isNotEmpty && matches.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('حسابی با این نام پیدا نشد.'))),
              ],
            );
          },
        ),
      );
}

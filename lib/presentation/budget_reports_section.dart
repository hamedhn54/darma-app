import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';

class BudgetReportsSection extends StatefulWidget {
  const BudgetReportsSection({super.key});

  @override
  State<BudgetReportsSection> createState() => _BudgetReportsSectionState();
}

class _BudgetReportsSectionState extends State<BudgetReportsSection> {
  DateTime _start = _monthStart(Jalali.now().year, Jalali.now().month - 5);
  DateTime _end = _monthStart(Jalali.now().year, Jalali.now().month + 1);
  String _type = 'expense';
  int _level = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _trend = [];
  List<Map<String, Object?>> _accounts = [];
  int _budget = 0, _actual = 0, _variance = 0;

  static DateTime _monthStart(int year, int month) {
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

  static String _monthKey(DateTime date) {
    final j = Jalali.fromDateTime(date);
    return '${j.year.toString().padLeft(4, '0')}-${j.month.toString().padLeft(2, '0')}';
  }

  String _fa(String value) {
    const en = '0123456789', fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < en.length; i++) {
      value = value.replaceAll(en[i], fa[i]);
    }
    return value;
  }

  String _money(int value) => formatPersianNumber(value);
  String _monthLabel(DateTime value) {
    final j = Jalali.fromDateTime(value);
    const names = [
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
    return '${names[j.month - 1]} ${_fa(j.year.toString())}';
  }

  int _int(Object? value) => (value as num?)?.toInt() ?? 0;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final allAccounts = await DarmaDatabase.instance.getBudgetAccounts(_type);
      final levelById = <int, int>{
        for (final account in allAccounts)
          account['id'] as int: _int(account['level']),
      };
      final accountTotals = <int, Map<String, Object?>>{};
      final trend = <Map<String, Object?>>[];
      var totalBudget = 0, totalActual = 0;
      var cursor = _monthStart(
          Jalali.fromDateTime(_start).year, Jalali.fromDateTime(_start).month);
      final finish = _monthStart(
          Jalali.fromDateTime(_end).year, Jalali.fromDateTime(_end).month);
      var guard = 0;
      while (cursor.isBefore(finish) && guard++ < 36) {
        final rows =
            await DarmaDatabase.instance.getMonthlyBudgets(_monthKey(cursor));
        var monthBudget = 0, monthActual = 0;
        for (final row in rows) {
          if (row['account_type'] != _type) continue;
          final id = _int(row['account_id']);
          if (levelById[id] != _level) continue;
          final amount = _int(row['amount']);
          final actual = _int(row['actual']);
          monthBudget += amount;
          monthActual += actual;
          final item = accountTotals.putIfAbsent(
              id,
              () => {
                    'id': id,
                    'name': row['account_name']?.toString() ?? 'بدون عنوان',
                    'budget': 0,
                    'actual': 0,
                  });
          item['budget'] = _int(item['budget']) + amount;
          item['actual'] = _int(item['actual']) + actual;
        }
        totalBudget += monthBudget;
        totalActual += monthActual;
        trend.add({
          'month': _monthLabel(cursor),
          'budget': monthBudget,
          'actual': monthActual,
        });
        cursor = _monthStart(Jalali.fromDateTime(cursor).year,
            Jalali.fromDateTime(cursor).month + 1);
      }
      final resultAccounts = accountTotals.values.map((item) {
        final budget = _int(item['budget']);
        final actual = _int(item['actual']);
        return <String, Object?>{
          ...item,
          // Positive variance is always an unfavorable deviation.
          'variance': _type == 'expense' ? actual - budget : budget - actual,
          'rate': budget == 0 ? 0.0 : actual * 100 / budget,
          'varianceRate': budget == 0
              ? 0.0
              : (_type == 'expense' ? actual - budget : budget - actual) *
                  100 /
                  budget,
        };
      }).toList()
        ..sort((a, b) => _int(b['variance']).compareTo(_int(a['variance'])));
      if (!mounted) return;
      setState(() {
        _budget = totalBudget;
        _actual = totalActual;
        _variance = _type == 'expense'
            ? totalActual - totalBudget
            : totalBudget - totalActual;
        _trend = trend;
        _accounts = resultAccounts;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _pickRange() async {
    final from = await showDarmaJalaliDatePicker(context, initialDate: _start);
    if (from == null || !mounted) return;
    final to = await showDarmaJalaliDatePicker(context,
        initialDate: _end.subtract(const Duration(days: 1)));
    if (to == null || to.isBefore(from)) return;
    setState(() {
      _start = _monthStart(from.year, from.month);
      _end = _monthStart(to.year, to.month + 1);
    });
    _load();
  }

  Widget _metric(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: .5),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(height: 8),
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ]),
    );
  }

  Widget _legend(Color color, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10)),
      ]);

  @override
  Widget build(BuildContext context) {
    final color = _variance > 0 ? Colors.red : Colors.green;
    final rate = _budget == 0 ? 0.0 : _actual * 100 / _budget;
    final typeLabel = _type == 'expense' ? 'هزینه' : 'هدف درآمد';
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: .5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_outlined),
            const SizedBox(width: 9),
            const Expanded(
                child: Text('گزارش تحلیلی بودجه',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            IconButton(
                onPressed: _load,
                tooltip: 'به‌روزرسانی',
                icon: const Icon(Icons.refresh_rounded)),
          ]),
          const Text('مقایسه مصوب و عملکرد واقعی، انحراف و روند ماهانه',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'expense', label: Text('بودجه هزینه')),
              ButtonSegment(value: 'income', label: Text('هدف درآمد')),
            ],
            selected: {_type},
            onSelectionChanged: (v) {
              setState(() => _type = v.first);
              _load();
            },
          ),
          const SizedBox(height: 9),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('کل')),
              ButtonSegment(value: 1, label: Text('معین')),
              ButtonSegment(value: 2, label: Text('تفصیلی')),
            ],
            selected: {_level},
            onSelectionChanged: (v) {
              setState(() => _level = v.first);
              _load();
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range),
            label: Text(
                '${_monthLabel(_start)} تا ${_monthLabel(_end.subtract(const Duration(days: 1)))}'),
          ),
          if (_loading)
            const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Column(children: [
              Text(_error!,
                  style: const TextStyle(color: Colors.red, fontSize: 11)),
              TextButton(onPressed: _load, child: const Text('تلاش مجدد')),
            ])
          else ...[
            const SizedBox(height: 10),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.65,
              children: [
                _metric('بودجه مصوب (ریال)', _money(_budget),
                    Icons.flag_outlined, Theme.of(context).colorScheme.primary),
                _metric('عملکرد واقعی (ریال)', _money(_actual),
                    Icons.query_stats, Colors.blue),
                _metric('انحراف نامطلوب (ریال)', _money(_variance),
                    Icons.trending_up, color),
                _metric('درصد تحقق / مصرف', '${_fa(rate.toStringAsFixed(1))}٪',
                    Icons.speed, rate > 100 ? Colors.red : Colors.green),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                _budget == 0
                    ? 'در این بازه برای سطح انتخاب‌شده بودجه‌ای ثبت نشده است.'
                    : _variance > 0
                        ? (_type == 'expense'
                            ? 'هشدار: عملکرد هزینه از بودجه مصوب بیشتر است.'
                            : 'هشدار: هدف درآمد به‌طور کامل محقق نشده است.')
                        : (_type == 'expense'
                            ? 'عملکرد هزینه در محدوده بودجه مصوب قرار دارد.'
                            : 'هدف درآمد محقق شده یا از آن عبور کرده‌اید.'),
                style: TextStyle(
                    fontSize: 11, color: color, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 14),
            const Text('روند ماهانه بودجه و عملکرد',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (_trend
                .every((e) => _int(e['budget']) == 0 && _int(e['actual']) == 0))
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('داده‌ای برای نمایش روند وجود ندارد',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)))
            else
              SizedBox(
                height: 205,
                child: BarChart(BarChartData(
                  barGroups: _trend
                      .asMap()
                      .entries
                      .map((entry) => BarChartGroupData(
                            x: entry.key,
                            barsSpace: 4,
                            barRods: [
                              BarChartRodData(
                                  toY: _int(entry.value['budget']).toDouble(),
                                  width: 9,
                                  borderRadius: BorderRadius.circular(3),
                                  color: Theme.of(context).colorScheme.primary),
                              BarChartRodData(
                                  toY: _int(entry.value['actual']).toDouble(),
                                  width: 9,
                                  borderRadius: BorderRadius.circular(3),
                                  color: Colors.orange),
                            ],
                          ))
                      .toList(),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    leftTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index < 0 || index >= _trend.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                    _trend[index]['month']
                                        .toString()
                                        .split(' ')
                                        .first,
                                    style: const TextStyle(fontSize: 8)),
                              );
                            })),
                  ),
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                )),
              ),
            Wrap(alignment: WrapAlignment.center, spacing: 15, children: [
              _legend(Theme.of(context).colorScheme.primary, 'بودجه مصوب'),
              _legend(Colors.orange, 'عملکرد واقعی'),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              const Expanded(
                  child: Text('تحلیل انحراف سرفصل‌ها',
                      style: TextStyle(fontWeight: FontWeight.bold))),
              Text('سطح $typeLabel',
                  style: const TextStyle(fontSize: 10, color: Colors.grey)),
            ]),
            if (_accounts.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                      'در این بازه تخصیص بودجه‌ای در این سطح وجود ندارد',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)))
            else
              ..._accounts.take(10).map((item) {
                final variance = _int(item['variance']);
                final itemColor = variance > 0 ? Colors.red : Colors.green;
                final itemRate = (item['rate'] as num?)?.toDouble() ?? 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(item['name'].toString(),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700))),
                          Text('${variance > 0 ? '+' : ''}${_money(variance)}',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: itemColor)),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                            'مصوب ${_money(_int(item['budget']))} • عملکرد ${_money(_int(item['actual']))} ریال • مصرف/تحقق ${_fa(itemRate.toStringAsFixed(1))}٪ • انحراف ${_fa(((item['varianceRate'] as num?)?.toDouble() ?? 0).toStringAsFixed(1))}٪',
                            style: const TextStyle(
                                fontSize: 10, color: Colors.grey)),
                        const Divider(height: 12),
                      ]),
                );
              }),
            const SizedBox(height: 6),
            Text(
              'انحراف مثبت یعنی بیش‌مصرفی در هزینه یا کسری تحقق هدف درآمد. داده عملکرد از دفتر کل خوانده می‌شود و این گزارش هیچ سند حسابداری ایجاد نمی‌کند.',
              style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ]),
      ),
    );
  }
}

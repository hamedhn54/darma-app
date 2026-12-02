import 'package:material_ui/material_ui.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';

class CreditPurchaseReportsSection extends StatefulWidget {
  const CreditPurchaseReportsSection({super.key});

  @override
  State<CreditPurchaseReportsSection> createState() =>
      _CreditPurchaseReportsSectionState();
}

class _CreditPurchaseReportsSectionState
    extends State<CreditPurchaseReportsSection> {
  DateTime _start = DateTime(Jalali.now().year, Jalali.now().month, 1);
  late DateTime _end = DateTime(Jalali.now().year, Jalali.now().month + 1, 1);
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _purchases = [];
  List<Map<String, Object?>> _installments = [];
  List<Map<String, Object?>> _platforms = [];
  int _payments = 0, _fees = 0, _overdue = 0, _dueSoon = 0;
  int _previousPurchases = 0, _previousPayments = 0;
  List<Map<String, Object?>> _trend = [];

  int _int(Object? value) => (value as num?)?.toInt() ?? 0;
  String _money(int value) => formatPersianNumber(value);
  String _fa(String value) {
    const en = '0123456789', fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < en.length; i++) {
      value = value.replaceAll(en[i], fa[i]);
    }
    return value;
  }

  String _date(DateTime value) {
    final j = Jalali.fromDateTime(value);
    return '${_fa(j.year.toString())}/${_fa(j.month.toString().padLeft(2, '0'))}/${_fa(j.day.toString().padLeft(2, '0'))}';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = await DarmaDatabase.instance.database;
      final allPurchases = await DarmaDatabase.instance.getCreditPurchases();
      final allInstallments =
          await DarmaDatabase.instance.getCreditPurchaseInstallments();
      final start = DateTime(_start.year, _start.month, _start.day);
      final end = DateTime(_end.year, _end.month, _end.day);
      bool inRange(Object? raw) {
        final d = DateTime.tryParse(raw?.toString() ?? '');
        return d != null && !d.isBefore(start) && d.isBefore(end);
      }

      final purchases =
          allPurchases.where((p) => inRange(p['purchased_at'])).toList();
      final installments = allInstallments;
      final payments = await db.rawQuery(
          "SELECT COALESCE(SUM(amount),0) AS amount, COALESCE(SUM(fee_amount),0) AS fees FROM credit_purchase_payments WHERE date(paid_at)>=date(?) AND date(paid_at)<date(?)",
          [start.toIso8601String(), end.toIso8601String()]);
      final paymentTotal = _int(payments.first['amount']);
      final feeTotal = _int(payments.first['fees']);
      final overdue = installments
          .where((i) =>
              _int(i['remaining_amount']) > 0 &&
              DateTime.tryParse(i['due_date']?.toString() ?? '')?.isBefore(
                      DateTime.now().subtract(
                          Duration(days: DateTime.now().hour == 0 ? 0 : 1))) ==
                  true)
          .length;
      final dueSoon = installments.where((i) {
        final d = DateTime.tryParse(i['due_date']?.toString() ?? '');
        return _int(i['remaining_amount']) > 0 &&
            d != null &&
            !d.isBefore(DateTime.now()) &&
            d.isBefore(DateTime.now().add(const Duration(days: 8)));
      }).length;
      final byPlatform = <String, Map<String, int>>{};
      for (final p in purchases) {
        final name = p['platform_name']?.toString() ?? 'نامشخص';
        final item = byPlatform.putIfAbsent(
            name, () => {'purchase': 0, 'paid': 0, 'remaining': 0});
        item['purchase'] = item['purchase']! + _int(p['purchase_amount']);
        item['paid'] = item['paid']! + _int(p['paid_amount']);
        item['remaining'] = item['remaining']! + _int(p['remaining_amount']);
      }
      final purchaseTrend = await db.rawQuery(
          "SELECT substr(purchased_at,1,7) AS month, SUM(purchase_amount) AS total FROM credit_purchases WHERE date(purchased_at)>=date(?) AND date(purchased_at)<date(?) GROUP BY substr(purchased_at,1,7) ORDER BY month",
          [start.toIso8601String(), end.toIso8601String()]);
      final paymentTrend = await db.rawQuery(
          "SELECT substr(paid_at,1,7) AS month, SUM(amount) AS total FROM credit_purchase_payments WHERE date(paid_at)>=date(?) AND date(paid_at)<date(?) GROUP BY substr(paid_at,1,7) ORDER BY month",
          [start.toIso8601String(), end.toIso8601String()]);
      final trendMap = <String, Map<String, int>>{};
      for (final row in purchaseTrend) {
        trendMap[row['month'].toString()] = {
          'purchase': _int(row['total']),
          'payment': 0
        };
      }
      for (final row in paymentTrend) {
        trendMap.putIfAbsent(row['month'].toString(),
                () => {'purchase': 0, 'payment': 0})['payment'] =
            _int(row['total']);
      }
      final trend = trendMap.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final prevStart = start.subtract(end.difference(start));
      final prev = await db.rawQuery(
          "SELECT COALESCE(SUM(purchase_amount),0) AS total FROM credit_purchases WHERE date(purchased_at)>=date(?) AND date(purchased_at)<date(?)",
          [prevStart.toIso8601String(), start.toIso8601String()]);
      final prevPay = await db.rawQuery(
          "SELECT COALESCE(SUM(amount),0) AS total FROM credit_purchase_payments WHERE date(paid_at)>=date(?) AND date(paid_at)<date(?)",
          [prevStart.toIso8601String(), start.toIso8601String()]);
      if (!mounted) return;
      setState(() {
        _purchases = purchases;
        _installments = installments;
        _platforms = byPlatform.entries
            .map((e) => {'name': e.key, ...e.value})
            .toList()
          ..sort(
              (a, b) => _int(b['remaining']).compareTo(_int(a['remaining'])));
        _payments = paymentTotal;
        _fees = feeTotal;
        _overdue = overdue;
        _dueSoon = dueSoon;
        _previousPurchases = _int(prev.first['total']);
        _previousPayments = _int(prevPay.first['total']);
        _trend = trend.map((e) => {'month': e.key, ...e.value}).toList();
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
      _start = DateTime(from.year, from.month, from.day);
      _end = DateTime(to.year, to.month, to.day).add(const Duration(days: 1));
    });
    _load();
  }

  Widget _metric(String label, int value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: .55),
            borderRadius: BorderRadius.circular(15)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(height: 8),
          Text(_money(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final total =
        _purchases.fold<int>(0, (s, p) => s + _int(p['purchase_amount']));
    final remaining =
        _purchases.fold<int>(0, (s, p) => s + _int(p['remaining_amount']));
    final deltaPurchase = total - _previousPurchases;
    final deltaPayment = _payments - _previousPayments;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
              color: Theme.of(context).dividerColor.withValues(alpha: .5))),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.credit_score_rounded),
            const SizedBox(width: 9),
            const Expanded(
                child: Text('گزارش خریدهای اعتباری',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            IconButton(
                onPressed: _load,
                tooltip: 'به‌روزرسانی',
                icon: const Icon(Icons.refresh_rounded)),
          ]),
          const Text('تحلیل خرید، پرداخت، مانده تعهدات و عملکرد پلتفرم‌ها',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range),
              label: Text(
                  '${_date(_start)} تا ${_date(_end.subtract(const Duration(days: 1)))}')),
          if (_loading)
            const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Column(children: [
              Text(_error!, style: const TextStyle(color: Colors.red)),
              TextButton(onPressed: _load, child: const Text('تلاش مجدد'))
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
                  _metric(
                      'مجموع خرید در بازه (ریال)',
                      total,
                      Icons.shopping_bag_outlined,
                      Theme.of(context).colorScheme.primary),
                  _metric('پرداخت در بازه (ریال)', _payments,
                      Icons.payments_outlined, Colors.green),
                  _metric('مانده خریدهای این بازه (ریال)', remaining,
                      Icons.account_balance_wallet_outlined, Colors.orange),
                  _metric('کارمزد پرداخت در بازه (ریال)', _fees,
                      Icons.receipt_long_outlined, Colors.blue),
                ]),
            const SizedBox(height: 12),
            Wrap(spacing: 7, runSpacing: 7, children: [
              Chip(
                  avatar: const Icon(Icons.warning_amber_rounded, size: 17),
                  label: Text('اقساط معوق: ${_fa(_overdue.toString())}')),
              Chip(
                  avatar: const Icon(Icons.event_available, size: 17),
                  label: Text('سررسید ۷ روز: ${_fa(_dueSoon.toString())}')),
              Chip(
                  label:
                      Text('تعداد خرید: ${_fa(_purchases.length.toString())}')),
            ]),
            if (_trend.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text('روند ماهانه خرید و پرداخت',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              SizedBox(
                  height: 190,
                  child: BarChart(BarChartData(
                    barGroups: _trend
                        .asMap()
                        .entries
                        .map((entry) => BarChartGroupData(
                              x: entry.key,
                              barsSpace: 4,
                              barRods: [
                                BarChartRodData(
                                    toY: _int(entry.value['purchase'])
                                        .toDouble(),
                                    width: 9,
                                    borderRadius: BorderRadius.circular(3),
                                    color:
                                        Theme.of(context).colorScheme.primary),
                                BarChartRodData(
                                    toY:
                                        _int(entry.value['payment']).toDouble(),
                                    width: 9,
                                    borderRadius: BorderRadius.circular(3),
                                    color: Colors.green),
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
                                final month = _trend[index]['month']
                                    .toString()
                                    .split('-')
                                    .last;
                                return Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(_fa(month),
                                        style: const TextStyle(fontSize: 9)));
                              })),
                    ),
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                  ))),
              const Wrap(
                  spacing: 14,
                  alignment: WrapAlignment.center,
                  children: [
                    _TrendLegend(color: Color(0xFF5278C8), label: 'خرید'),
                    _TrendLegend(color: Colors.green, label: 'پرداخت'),
                  ]),
            ],
            const SizedBox(height: 12),
            const Text('مقایسه با دوره قبل',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            _comparisonLine(
                'مبلغ خرید', total, _previousPurchases, deltaPurchase),
            _comparisonLine(
                'مبلغ پرداخت', _payments, _previousPayments, deltaPayment),
            const SizedBox(height: 12),
            const Text('تفکیک پلتفرم‌ها',
                style: TextStyle(fontWeight: FontWeight.bold)),
            if (_platforms.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('در این بازه خریدی ثبت نشده است',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)))
            else
              ..._platforms.map((p) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    Row(children: [
                      Expanded(
                          child: Text(p['name'].toString(),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      Text('مانده: ${_money(_int(p['remaining']))} ریال',
                          style: const TextStyle(fontSize: 11))
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(
                          child: Text('خرید ${_money(_int(p['purchase']))}',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.grey))),
                      Expanded(
                          child: Text('پرداخت ${_money(_int(p['paid']))}',
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.grey)))
                    ]),
                    const Divider(height: 12),
                  ]))),
            const SizedBox(height: 4),
            const Text('وضعیت اقساط',
                style: TextStyle(fontWeight: FontWeight.bold)),
            _installmentStatus(),
            const SizedBox(height: 8),
            const Text('جزئیات خریدهای ثبت‌شده در بازه',
                style: TextStyle(fontWeight: FontWeight.bold)),
            if (_purchases.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('خریدی برای نمایش وجود ندارد',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)))
            else
              ..._purchases.map((p) => ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(p['title']?.toString() ?? 'خرید اعتباری',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                    subtitle: Text(
                        '${p['platform_name']} • ${_date(DateTime.tryParse(p['purchased_at']?.toString() ?? '') ?? DateTime.now())}',
                        style: const TextStyle(fontSize: 10)),
                    trailing: Text('${_money(_int(p['purchase_amount']))} ریال',
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.bold)),
                    children: [
                      _detailRow('پرداخت‌شده', _int(p['paid_amount'])),
                      _detailRow('مانده بدهی', _int(p['remaining_amount'])),
                      _detailRow('تعداد اقساط باقی‌مانده',
                          _int(p['remaining_installments'])),
                      ..._installments
                          .where((i) => i['purchase_id'] == p['id'])
                          .map((i) => _detailRow(
                              'قسط ${i['installment_no']} • ${i['due_date']} • ${i['status']}',
                              _int(i['remaining_amount']))),
                    ],
                  )),
            const SizedBox(height: 8),
            Text(
                'مبالغ بر حسب ریال هستند. پرداخت اقساط در گزارش هزینه دوباره‌شماری نمی‌شود؛ کارمزد جداگانه نمایش داده شده است.',
                style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ]),
      ),
    );
  }

  Widget _comparisonLine(String label, int current, int previous, int delta) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          Text(_money(previous),
              style: const TextStyle(fontSize: 11, color: Colors.grey)),
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.arrow_forward, size: 13)),
          Text(_money(current),
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Text('${delta > 0 ? '+' : ''}${_money(delta)}',
              style: TextStyle(
                  fontSize: 10,
                  color: delta > 0 ? Colors.orange : Colors.green)),
        ]),
      );

  Widget _detailRow(String label, int amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 11))),
          Text('${_money(amount)} ریال',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))
        ]),
      );

  Widget _installmentStatus() {
    final now = DateTime.now();
    final pending =
        _installments.where((i) => _int(i['remaining_amount']) > 0).toList();
    final overdueAmount = pending.where((i) {
      final d = DateTime.tryParse(i['due_date']?.toString() ?? '');
      return d != null &&
          DateTime(d.year, d.month, d.day)
              .isBefore(DateTime(now.year, now.month, now.day));
    }).fold<int>(0, (s, i) => s + _int(i['remaining_amount']));
    final upcomingAmount = pending.where((i) {
      final d = DateTime.tryParse(i['due_date']?.toString() ?? '');
      return d != null &&
          !DateTime(d.year, d.month, d.day)
              .isBefore(DateTime(now.year, now.month, now.day)) &&
          d.isBefore(now.add(const Duration(days: 31)));
    }).fold<int>(0, (s, i) => s + _int(i['remaining_amount']));
    return Column(children: [
      _detailRow('مبلغ اقساط معوق', overdueAmount),
      _detailRow('تعهدات ۳۰ روز آینده', upcomingAmount),
      _detailRow('کل مانده اقساط (تمام دوره‌ها)',
          pending.fold<int>(0, (s, i) => s + _int(i['remaining_amount']))),
    ]);
  }
}

class _TrendLegend extends StatelessWidget {
  const _TrendLegend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10)),
      ]);
}

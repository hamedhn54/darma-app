import 'package:flutter/material.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../services/accounting_ledger_service.dart';
import 'widgets/darma_formatters.dart';

class AccountingLedgerPage extends StatefulWidget {
  const AccountingLedgerPage({super.key});
  @override
  State<AccountingLedgerPage> createState() => _AccountingLedgerPageState();
}

class _AccountingLedgerPageState extends State<AccountingLedgerPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late DateTime _start;
  late DateTime _end;
  List<Map<String, Object?>> _accounts = [];
  List<Map<String, Object?>> _people = [];
  int? _accountId;
  int? _personId;
  bool _loading = true;
  String? _error;
  Map<String, Object?>? _journal;
  Map<String, Object?>? _ledger;
  Map<String, Object?>? _subsidiary;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final now = Jalali.now();
    _start = Jalali(now.year, 1, 1).toDateTime();
    _end = Jalali(now.year + 1, 1, 1).toDateTime();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final service = AccountingLedgerService.instance;
      final accounts = await service.getLedgerAccounts();
      final people = await service.getPeople();
      final accountId = _accountId ?? (accounts.isEmpty ? null : accounts.first['id'] as int);
      final personId = _personId ?? (people.isEmpty ? null : people.first['id'] as int);
      final journal = await service.getJournal(startDate: _start, endDate: _end);
      final ledger = accountId == null ? null : await service.getGeneralLedger(
        accountId: accountId, startDate: _start, endDate: _end);
      final subsidiary = personId == null ? null : await service.getSubsidiaryLedger(
        personId: personId, startDate: _start, endDate: _end);
      if (!mounted) return;
      setState(() {
        _accounts = accounts; _people = people;
        _accountId = accountId; _personId = personId;
        _journal = journal.isEmpty ? <String,Object?>{'rows': journal} : <String,Object?>{'rows': journal};
        _ledger = ledger; _subsidiary = subsidiary; _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _pickDate(bool isStart) async {
    final current = isStart ? _start : _end.subtract(const Duration(days: 1));
    final picked = await showDarmaJalaliDatePicker(context, initialDate: current);
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _start = DateTime(picked.year, picked.month, picked.day);
      } else {
        _end = DateTime(picked.year, picked.month, picked.day).add(const Duration(days: 1));
      }
    });
    if (!_start.isBefore(_end)) {
      setState(() { _error = 'تاریخ شروع باید قبل از تاریخ پایان باشد'; });
      return;
    }
    await _load();
  }

  String _date(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '—';
    final j = Jalali.fromDateTime(parsed.toLocal());
    return '${faDigits(j.year.toString())}/${faDigits(j.month.toString().padLeft(2,'0'))}/${faDigits(j.day.toString().padLeft(2,'0'))}';
  }

  String _money(Object? value) => '${formatPersianNumber(value ?? 0)} ریال';

  Widget _period() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: () => _pickDate(true),
          icon: const Icon(Icons.calendar_month, size: 17),
          label: Text('از ${_date(_start.toIso8601String())}'))),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(
          onPressed: () => _pickDate(false),
          icon: const Icon(Icons.event, size: 17),
          label: Text('تا ${_date(_end.subtract(const Duration(days:1)).toIso8601String())}'))),
      ]),
    ),
  );

  Widget _entryRows(List<Map<String,Object?>> rows, {bool showBalance = false}) {
    if (rows.isEmpty) return const Center(child: Padding(
      padding: EdgeInsets.all(28), child: Text('در این بازه گردش ثبت‌شده‌ای وجود ندارد.')));
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final row = rows[index];
        final debit = (row['debit'] as num? ?? 0).toInt();
        final credit = (row['credit'] as num? ?? 0).toInt();
        return ListTile(
          dense: true,
          title: Text((row['title'] ?? row['account_name'] ?? 'سند') as String,
            style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${_date(row['created_at'])} • ${row['account_name'] ?? row['person_name'] ?? ''}'),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('بدهکار: ${_money(debit)}', style: const TextStyle(fontSize: 10)),
              Text('بستانکار: ${_money(credit)}', style: const TextStyle(fontSize: 10)),
              if (showBalance) Text('مانده: ${_money(row['running_balance'])}',
                style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold)),
            ],
          ),
        );
      },
    );
  }

  Widget _journalTab() {
    final rows = (_journal?['rows'] as List?)?.whereType<Map<String,Object?>>().toList() ?? [];
    return Column(children: [
      const Padding(padding: EdgeInsets.fromLTRB(12,8,12,4), child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('دفتر روزنامه • همه اسناد به ترتیب تاریخ', style: TextStyle(fontWeight: FontWeight.bold)))),
      Expanded(child: _entryRows(rows)),
    ]);
  }

  Widget _ledgerTab() {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12,8,12,4), child: DropdownButtonFormField<int>(
        value: _accountId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'انتخاب حساب'),
        items: _accounts.map((a) => DropdownMenuItem<int>(
          value: a['id'] as int, child: Text(a['name'] as String))).toList(),
        onChanged: (v) async { setState(() => _accountId = v); await _load(); },
      )),
      if (_ledger != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('مانده ابتدای دوره: ${_money(_ledger!['opening_balance'])}'),
          Text('مانده پایان دوره: ${_money(_ledger!['closing_balance'])}',
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
        ])),
      Expanded(child: _entryRows((_ledger?['rows'] as List?)?.whereType<Map<String,Object?>>().toList() ?? const [], showBalance: true)),
    ]);
  }

  Widget _subsidiaryTab() {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12,8,12,4), child: DropdownButtonFormField<int>(
        value: _personId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'انتخاب شخص'),
        items: _people.map((p) => DropdownMenuItem<int>(
          value: p['id'] as int, child: Text(p['full_name'] as String))).toList(),
        onChanged: (v) async { setState(() => _personId = v); await _load(); },
      )),
      if (_subsidiary != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('مانده ابتدای دوره: ${_money(_subsidiary!['opening_balance'])}'),
          Text('مانده پایان دوره: ${_money(_subsidiary!['closing_balance'])}',
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
        ])),
      Expanded(child: _entryRows((_subsidiary?['rows'] as List?)?.whereType<Map<String,Object?>>().toList() ?? const [], showBalance: true)),
    ]);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        title: const Text('دفاتر حسابداری'),
        bottom: TabBar(
          controller: _tabs,
          labelColor: Theme.of(context).colorScheme.primary,
          unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
          indicatorColor: Theme.of(context).colorScheme.primary,
          tabs: const [
            Tab(text: 'روزنامه'), Tab(text: 'کل'), Tab(text: 'معین'),
          ],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: Column(children: [
        _period(),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_loading) const LinearProgressIndicator(),
        Expanded(child: TabBarView(controller: _tabs, children: [
          _journalTab(), _ledgerTab(), _subsidiaryTab(),
        ])),
      ]),
    ),
  );
}

class TransactionDetailPage extends StatefulWidget {
  const TransactionDetailPage({super.key, required this.transactionId});
  final int transactionId;
  @override
  State<TransactionDetailPage> createState() => _TransactionDetailPageState();
}

class _TransactionDetailPageState extends State<TransactionDetailPage> {
  late Future<Map<String,Object?>> _future;
  @override
  void initState() {
    super.initState();
    _future = AccountingLedgerService.instance.getTransactionDetail(widget.transactionId);
  }
  String _money(Object? value) => '${formatPersianNumber(value ?? 0)} ریال';
  String _date(Object? value) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    if (d == null) return '—';
    final j = Jalali.fromDateTime(d.toLocal());
    return '${faDigits(j.year.toString())}/${faDigits(j.month.toString().padLeft(2,'0'))}/${faDigits(j.day.toString().padLeft(2,'0'))}';
  }
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        title: const Text('جزئیات سند'),
      ),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: FutureBuilder<Map<String,Object?>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
          final data = snapshot.data!;
          final t = data['transaction'] as Map<String,Object?>;
          final entries = data['entries'] as List<Map<String,Object?>>;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t['title'] as String, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Text('تاریخ: ${_date(t['created_at'])}'),
                Text('مبلغ: ${_money(t['amount'])}'),
                if ((t['fee'] as num? ?? 0) > 0) Text('کارمزد: ${_money(t['fee'])}'),
                if ((t['note'] as String? ?? '').trim().isNotEmpty) Text('یادداشت: ${t['note']}'),
              ],
            ))),
            const SizedBox(height: 10),
            const Text('آرتیکل‌های سند', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 6),
            for (final row in entries) Card(child: ListTile(
              title: Text(row['account_name'] as String),
              subtitle: Text(row['person_name'] as String? ?? 'بدون تفصیلی'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('بدهکار: ${_money(row['debit'])}', style: const TextStyle(fontSize: 10)),
                  Text('بستانکار: ${_money(row['credit'])}', style: const TextStyle(fontSize: 10)),
                ]),
            )),
            Card(child: ListTile(
              title: Text('جمع بدهکار: ${_money(data['debit_total'])}'),
              subtitle: Text('جمع بستانکار: ${_money(data['credit_total'])}'),
              trailing: Icon((data['is_balanced'] as bool) ? Icons.verified : Icons.error_outline,
                color: (data['is_balanced'] as bool) ? Colors.green : Colors.red),
            )),
          ]);
        },
      ),
    ),
  );
}

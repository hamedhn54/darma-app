import 'package:material_ui/material_ui.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';
import '../services/bank_sms_service.dart';

class BankSmsInboxPage extends StatefulWidget {
  const BankSmsInboxPage({super.key});

  @override
  State<BankSmsInboxPage> createState() => _BankSmsInboxPageState();
}

class _BankSmsInboxPageState extends State<BankSmsInboxPage> {
  List<Map<String, Object?>> _messages = [];
  List<Map<String, Object?>> _accounts = [];
  List<Map<String, Object?>> _incomeCategories = [];
  List<Map<String, Object?>> _expenseCategories = [];
  bool _hasPermission = false;
  bool _loading = true;
  bool _syncing = false;
  String _filter = 'pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final db = await DarmaDatabase.instance.database;
      final permission = await BankSmsService.instance.hasPermission();
      if (permission) {
        final incoming = await BankSmsService.instance.drainNewMessages();
        await DarmaDatabase.instance.saveBankSmsMessages(
          incoming.map((message) => message.toMap()).toList(),
        );
        await BankSmsService.instance.acknowledgeReceivedMessages();
      }
      final rows =
          await DarmaDatabase.instance.getBankSmsInbox(status: _filter);
      final accounts = await db.rawQuery("""
        SELECT a.id, a.name, a.bank_name FROM accounts a
        WHERE a.type='asset' AND a.parent_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id=a.id)
        ORDER BY a.id
      """);
      final income = await db.rawQuery("""
        SELECT a.id,a.name FROM accounts a
        WHERE a.type='income' AND a.parent_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id=a.id)
        ORDER BY a.name
      """);
      final expense = await db.rawQuery("""
        SELECT a.id,a.name FROM accounts a
        WHERE a.type='expense' AND a.parent_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM accounts c WHERE c.parent_id=a.id)
        ORDER BY a.name
      """);
      if (!mounted) return;
      setState(() {
        _hasPermission = permission;
        _messages = rows;
        _accounts = accounts;
        _incomeCategories = income;
        _expenseCategories = expense;
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() => _loading = false);
      _showError(error);
    }
  }

  Future<void> _enableAndSync() async {
    setState(() => _syncing = true);
    try {
      final granted = await BankSmsService.instance.requestPermission();
      if (!granted) {
        _showMessage(
            'مجوز دریافت پیامک داده نشد. برای فعال‌سازی باید مجوز را تأیید کنید.');
      } else {
        _showMessage('دریافت پیامک بانکی فعال شد.');
        await _syncMessages();
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _syncing = false);
      await _load();
    }
  }

  Future<void> _syncMessages() async {
    if (!_hasPermission && !await BankSmsService.instance.hasPermission()) {
      _showMessage('ابتدا دریافت پیامک را با اجازه خود فعال کنید.');
      return;
    }
    final messages = await BankSmsService.instance.drainNewMessages();
    await DarmaDatabase.instance.saveBankSmsMessages(
      messages.map((message) => message.toMap()).toList(),
    );
    await BankSmsService.instance.acknowledgeReceivedMessages();
    _showMessage(messages.isEmpty
        ? 'پیامک مالی جدیدی در صف دریافت وجود ندارد.'
        : 'پیامک‌های جدید بررسی و به صندوق اضافه شدند.');
    await _load();
  }

  Future<void> _record(Map<String, Object?> sms) async {
    final kind = sms['direction'] as String;
    final categories =
        kind == 'income' ? _incomeCategories : _expenseCategories;
    if (_accounts.isEmpty || categories.isEmpty) {
      _showMessage(
          'برای ثبت، ابتدا حساب بانکی/نقدی و سرفصل درآمد یا هزینه تعریف کنید.');
      return;
    }
    final title = TextEditingController(
      text: (sms['bank_name'] ?? 'تراکنش بانکی').toString() +
          (kind == 'income' ? ' - واریز' : ' - برداشت'),
    );
    final amount =
        TextEditingController(text: formatPersianNumber(sms['amount']));
    final cash = _accounts.where((a) => a['name'] == 'کیف پول نقدی');
    int? accountId = (cash.isEmpty ? _accounts.first : cash.first)['id'] as int;
    int? categoryId = categories.first['id'] as int;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              18, 8, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('تأیید ثبت تراکنش',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                const Text(
                    'اطلاعات پیامک پیشنهاد اولیه است؛ سند فقط پس از تأیید شما ثبت می‌شود.',
                    style: TextStyle(fontSize: 11)),
                const SizedBox(height: 14),
                TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'شرح تراکنش')),
                const SizedBox(height: 10),
                DarmaNumericField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: [PersianAmountInputFormatter()],
                    decoration:
                        const InputDecoration(labelText: 'مبلغ به ریال')),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: accountId,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'حساب بانکی / نقدی'),
                  items: _accounts
                      .map((a) => DropdownMenuItem<int>(
                            value: a['id'] as int,
                            child: Text(a['name'].toString() +
                                (a['bank_name'] == null
                                    ? ''
                                    : ' • ${a['bank_name']}')),
                          ))
                      .toList(),
                  onChanged: (value) => setSheet(() => accountId = value),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: categoryId,
                  isExpanded: true,
                  decoration: InputDecoration(
                      labelText:
                          kind == 'income' ? 'سرفصل درآمد' : 'سرفصل هزینه'),
                  items: categories
                      .map((a) => DropdownMenuItem<int>(
                            value: a['id'] as int,
                            child: Text(a['name'] as String),
                          ))
                      .toList(),
                  onChanged: (value) => setSheet(() => categoryId = value),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    final parsed = parseLocalizedInteger(amount.text);
                    if (title.text.trim().isEmpty ||
                        parsed <= 0 ||
                        accountId == null ||
                        categoryId == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'شرح، مبلغ و حساب‌های معتبر را وارد کنید.')));
                      return;
                    }
                    try {
                      await DarmaDatabase.instance.recordBankSms(
                        inboxId: sms['id'] as int,
                        title: title.text.trim(),
                        amount: parsed,
                        kind: kind,
                        categoryAccountId: categoryId!,
                        financialAccountId: accountId!,
                        transactionDate:
                            DateTime.tryParse(sms['received_at'] as String) ??
                                DateTime.now(),
                      );
                      if (sheetContext.mounted) {
                        Navigator.pop(sheetContext, true);
                      }
                    } catch (error) {
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(
                                content: Text(error
                                    .toString()
                                    .replaceFirst('Exception: ', ''))));
                      }
                    }
                  },
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('تأیید و ثبت سند حسابداری'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    title.dispose();
    amount.dispose();
    if (accepted == true) {
      _showMessage('تراکنش ثبت شد و پیامک از فهرست در انتظار خارج شد.');
      await _load();
    }
  }

  Future<void> _deleteMessage(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف پیامک از دارما'),
        content: const Text(
            'این پیامک فقط از صندوق داخلی دارما حذف می‌شود و پیامک اصلی گوشی دست‌نخورده باقی می‌ماند.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed == true) {
      await DarmaDatabase.instance.deleteBankSms(id);
      await _load();
    }
  }

  Future<void> _setStatus(int id, String status) async {
    await DarmaDatabase.instance.setBankSmsStatus(id, status);
    await _load();
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showError(Object error) =>
      _showMessage(error.toString().replaceFirst('Exception: ', ''));

  String _money(Object? value) {
    final digits = (value as num?)?.toInt() ?? 0;
    return digits.toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (match) => ',',
        );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('صندوق پیامک‌های بانکی'),
          actions: [
            IconButton(
                onPressed: _loading || _syncing ? null : _load,
                icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _syncMessages,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Icon(Icons.sms_outlined,
                                  color: scheme.primary, size: 25),
                              const SizedBox(width: 9),
                              const Expanded(
                                  child: Text('دریافت پیامک بانکی',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900))),
                              Chip(
                                  label: Text(
                                      _hasPermission ? 'فعال' : 'غیرفعال')),
                            ]),
                            const SizedBox(height: 7),
                            const Text(
                                'دارما فقط پیامک‌های جدید پس از فعال‌سازی را دریافت می‌کند؛ صندوق پیامک گوشی خوانده یا تغییر داده نمی‌شود.',
                                style: TextStyle(fontSize: 11, height: 1.6)),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _syncing
                                  ? null
                                  : (_hasPermission
                                      ? _syncMessages
                                      : _enableAndSync),
                              icon: _syncing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : Icon(_hasPermission
                                      ? Icons.sync
                                      : Icons.lock_open_rounded),
                              label: Text(_syncing
                                  ? 'در حال بررسی...'
                                  : _hasPermission
                                      ? 'دریافت پیامک‌های جدید'
                                      : 'فعال‌سازی با اجازه شما'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: 'pending', label: Text('در انتظار')),
                        ButtonSegment(
                            value: 'recorded', label: Text('ثبت‌شده')),
                        ButtonSegment(
                            value: 'ignored', label: Text('نادیده‌گرفته')),
                        ButtonSegment(value: 'all', label: Text('همه')),
                      ],
                      selected: {_filter},
                      onSelectionChanged: (values) async {
                        setState(() => _filter = values.first);
                        await _load();
                      },
                    ),
                    const SizedBox(height: 10),
                    if (_messages.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 55),
                        child: Center(
                            child: Text('پیامکی در این فهرست وجود ندارد.')),
                      ),
                    ..._messages.map((sms) {
                      final kind = sms['direction'] as String;
                      final pending = sms['status'] == 'pending';
                      final income = kind == 'income';
                      final color = income
                          ? const Color(0xFF35A77E)
                          : const Color(0xFFD96A70);
                      final date =
                          DateTime.tryParse(sms['received_at'] as String)
                              ?.toLocal();
                      final dateLabel = date == null
                          ? ''
                          : '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 9),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                CircleAvatar(
                                    backgroundColor:
                                        color.withValues(alpha: .13),
                                    child: Icon(
                                        income
                                            ? Icons.south_west
                                            : Icons.north_east,
                                        color: color)),
                                const SizedBox(width: 9),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text(
                                          (sms['bank_name'] ?? sms['sender'])
                                              .toString(),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900)),
                                      Text(income ? 'واریز' : 'برداشت',
                                          style: TextStyle(
                                              color: color, fontSize: 11)),
                                    ])),
                                Text('${_money(sms['amount'])} ریال',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900)),
                              ]),
                              const SizedBox(height: 8),
                              Text(
                                  dateLabel +
                                      (sms['account_suffix'] == null
                                          ? ''
                                          : ' • کارت ****${sms['account_suffix']}'),
                                  style: TextStyle(
                                      fontSize: 10,
                                      color: scheme.onSurfaceVariant)),
                              ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                childrenPadding:
                                    const EdgeInsets.only(bottom: 6),
                                title: const Text('متن پیامک',
                                    style: TextStyle(fontSize: 11)),
                                children: [
                                  Align(
                                      alignment: Alignment.centerRight,
                                      child: Text(sms['body'] as String,
                                          style: const TextStyle(fontSize: 11)))
                                ],
                              ),
                              if (pending)
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 8,
                                  children: [
                                    IconButton(
                                      tooltip: 'حذف پیامک از صندوق دارما',
                                      onPressed: () =>
                                          _deleteMessage(sms['id'] as int),
                                      icon: const Icon(
                                          Icons.delete_outline_rounded),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _setStatus(
                                          sms['id'] as int, 'ignored'),
                                      icon: const Icon(
                                          Icons.visibility_off_outlined,
                                          size: 17),
                                      label: const Text('نادیده گرفتن'),
                                    ),
                                    FilledButton.icon(
                                      onPressed: () => _record(sms),
                                      icon: const Icon(Icons.post_add_rounded,
                                          size: 17),
                                      label: const Text('ثبت تراکنش'),
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  children: [
                                    Expanded(
                                        child: Text(
                                      sms['status'] == 'recorded'
                                          ? 'سند حسابداری ثبت شده'
                                          : 'نادیده گرفته شده',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: scheme.onSurfaceVariant),
                                    )),
                                    IconButton(
                                      tooltip: 'حذف پیامک از صندوق دارما',
                                      onPressed: () =>
                                          _deleteMessage(sms['id'] as int),
                                      icon: const Icon(
                                          Icons.delete_outline_rounded),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
      ),
    );
  }
}

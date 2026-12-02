import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import '../services/loan_notification_service.dart';
import 'widgets/darma_formatters.dart';

class CreditPurchasesPage extends StatefulWidget {
  const CreditPurchasesPage({super.key});
  @override
  State<CreditPurchasesPage> createState() => _CreditPurchasesPageState();
}

class _CreditPurchasesPageState extends State<CreditPurchasesPage> {
  final _db = DarmaDatabase.instance;
  bool _busy = true;
  Map<String, Object?> _summary = {};
  List<Map<String, Object?>> _purchases = [];
  List<Map<String, Object?>> _installments = [];
  List<Map<String, Object?>> _platforms = [];
  String _filter = 'all';
  final Set<int> _selectedInstallmentIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final v = await Future.wait([
        _db.getCreditPurchaseSummary(),
        _db.getCreditPurchases(),
        _db.getCreditPurchaseInstallments(),
        _db.getCreditPlatforms(),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = v[0] as Map<String, Object?>;
        _purchases = (v[1] as List).cast<Map<String, Object?>>()
          ..sort((a, b) {
            final ad = DateTime.tryParse(a['purchased_at']?.toString() ?? '') ??
                DateTime(1970);
            final bd = DateTime.tryParse(b['purchased_at']?.toString() ?? '') ??
                DateTime(1970);
            final byDate = bd.compareTo(ad);
            return byDate != 0
                ? byDate
                : (b['id'] as int).compareTo(a['id'] as int);
          });
        _installments = (v[2] as List).cast<Map<String, Object?>>();
        final payableIds = _installments
            .where(
                (row) => (row['paid_amount'] as int) < (row['amount'] as int))
            .map((row) => row['id'] as int)
            .toSet();
        _selectedInstallmentIds.removeWhere((id) => !payableIds.contains(id));
        _platforms = (v[3] as List).cast<Map<String, Object?>>();
        _busy = false;
      });
      await LoanNotificationService.instance.syncAllReminders();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _notice('خطا در بارگذاری: $e');
      }
    }
  }

  void _notice(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  String _money(Object? v) => '${formatPersianNumber(v ?? 0)} ریال';
  bool _isPastDue(Object? value) {
    final due = DateTime.tryParse(value?.toString() ?? '');
    if (due == null) return false;
    final now = DateTime.now();
    return DateTime(due.year, due.month, due.day)
        .isBefore(DateTime(now.year, now.month, now.day));
  }

  Future<void> _openAttachment(Map<String, Object?> attachment) async {
    final path = attachment['file_path'] as String?;
    if (path == null || path.isEmpty) {
      _notice('مسیر فایل پیوست موجود نیست');
      return;
    }
    try {
      await const MethodChannel('darma/attachments')
          .invokeMethod<bool>('open', {'path': path});
    } on PlatformException catch (e) {
      _notice(e.message ?? 'بازکردن فایل پیوست ممکن نشد');
    } catch (e) {
      _notice('بازکردن فایل پیوست ممکن نشد: $e');
    }
  }

  String _date(Object? v) {
    final d = DateTime.tryParse(v?.toString() ?? '');
    if (d == null) return '—';
    final j = Jalali.fromDateTime(d);
    return '${faDigits(j.day.toString().padLeft(2, '0'))}/${faDigits(j.month.toString().padLeft(2, '0'))}/${faDigits(j.year.toString())}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
              title: const Text('خریدهای اعتباری'),
              bottom: const TabBar(tabs: [
                Tab(text: 'خریدها', icon: Icon(Icons.shopping_bag_outlined)),
                Tab(text: 'اقساط', icon: Icon(Icons.event_repeat_outlined)),
                Tab(text: 'پلتفرم‌ها', icon: Icon(Icons.credit_card_outlined)),
              ])),
          floatingActionButton: Builder(
              builder: (ctx) => FloatingActionButton.extended(
                    onPressed: () {
                      final i = DefaultTabController.of(ctx).index;
                      if (i == 0) {
                        _purchaseForm();
                      } else if (i == 2) {
                        _platformForm();
                      } else {
                        _notice(
                            'برای پرداخت، اقساط موردنظر را در زبانه اقساط انتخاب کنید.');
                      }
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('ثبت جدید'),
                  )),
          body: _busy
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  _summaryPanel(scheme),
                  Expanded(
                      child: TabBarView(children: [
                    _purchasesTab(),
                    _installmentsTab(),
                    _platformsTab()
                  ])),
                ]),
        ),
      ),
    );
  }

  Widget _summaryPanel(ColorScheme c) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Card(
            elevation: 0,
            color: c.surfaceContainerHighest.withValues(alpha: .55),
            child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('خلاصه تعهدات اعتباری',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                            child: _metric(
                                'مانده بدهی',
                                _money(_summary['remaining_amount']),
                                c.primary)),
                        Expanded(
                            child: _metric('پرداخت‌شده',
                                _money(_summary['paid_amount']), c.tertiary)),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                            child: _metric(
                                'اقساط معوق',
                                faDigits((_summary['overdue_count'] ?? 0)
                                    .toString()),
                                c.error)),
                        Expanded(
                            child: _metric(
                                'سررسید ۷ روز',
                                faDigits((_summary['due_soon_count'] ?? 0)
                                    .toString()),
                                c.secondary)),
                      ]),
                    ]))),
      );

  Widget _metric(String label, String value, Color color) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        const SizedBox(height: 3),
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w900, color: color)),
      ]);

  Widget _purchasesTab() {
    if (_purchases.isEmpty) {
      return _empty('هنوز خرید اعتباری ثبت نشده است',
          'برای شروع، یک خرید از پلتفرم دلخواه ثبت کنید.');
    }
    return RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
          itemCount: _purchases.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final p = _purchases[i];
            final remaining = p['remaining_amount'] as int? ?? 0;
            final paid = p['paid_amount'] as int? ?? 0;
            final total = p['purchase_amount'] as int? ?? 0;
            final settled = remaining == 0;
            return Card(
                elevation: 0,
                child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            const CircleAvatar(
                                child: Icon(Icons.shopping_bag_outlined)),
                            const SizedBox(width: 9),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(p['title'].toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900)),
                                  Text(
                                      '${p['platform_name']} • ${_date(p['purchased_at'])}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey)),
                                ])),
                            Chip(
                                label: Text(
                                    settled
                                        ? 'تسویه‌شده'
                                        : (paid > 0 ? 'در حال پرداخت' : 'باز'),
                                    style: const TextStyle(fontSize: 10))),
                          ]),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(
                                child: _metric('مبلغ خرید', _money(total),
                                    Theme.of(ctx).colorScheme.onSurface)),
                            Expanded(
                                child: _metric('پرداخت‌شده', _money(paid),
                                    Theme.of(ctx).colorScheme.tertiary)),
                            Expanded(
                                child: _metric(
                                    'مانده',
                                    _money(remaining),
                                    remaining > 0
                                        ? Theme.of(ctx).colorScheme.error
                                        : Theme.of(ctx).colorScheme.primary)),
                          ]),
                          const SizedBox(height: 9),
                          LinearProgressIndicator(
                              value: total == 0
                                  ? 0
                                  : (paid / total).clamp(0.0, 1.0),
                              minHeight: 6),
                          const SizedBox(height: 7),
                          Text(
                              '${faDigits((p['remaining_installments'] ?? 0).toString())} قسط باقی‌مانده • ${faDigits((p['installment_count'] ?? 0).toString())} قسط قراردادی',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.grey)),
                          const Divider(height: 18),
                          Wrap(spacing: 5, children: [
                            TextButton.icon(
                                onPressed: () => _paymentHistory(p),
                                icon: const Icon(Icons.history),
                                label: const Text('سوابق')),
                            if (paid == 0)
                              IconButton(
                                  tooltip: 'ویرایش',
                                  onPressed: () => _purchaseForm(item: p),
                                  icon: const Icon(Icons.edit_outlined)),
                            if (paid == 0)
                              IconButton(
                                  tooltip: 'حذف',
                                  onPressed: () => _deletePurchase(p),
                                  icon: const Icon(Icons.delete_outline)),
                          ]),
                        ])));
          },
        ));
  }

  Widget _installmentsTab() {
    final list = _installments.where((p) {
      final paid = p['paid_amount'] as int? ?? 0;
      final amount = p['amount'] as int? ?? 0;
      final overdue = _isPastDue(p['due_date']) && paid < amount;
      if (_filter == 'pending') return paid == 0 && !overdue;
      if (_filter == 'partial') return paid > 0 && paid < amount;
      if (_filter == 'paid') return paid >= amount;
      if (_filter == 'overdue') return overdue;
      return true;
    }).toList();
    final selectedRows = _installments
        .where((row) => _selectedInstallmentIds.contains(row['id']))
        .toList();
    final selectedPlatformId =
        selectedRows.isEmpty ? null : selectedRows.first['platform_id'] as int;
    final selectedTotal = _installments
        .where((row) => _selectedInstallmentIds.contains(row['id']))
        .fold<int>(0, (sum, row) {
      return sum + (row['amount'] as int) - (row['paid_amount'] as int);
    });
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          ...[
            ['all', 'همه'],
            ['overdue', 'معوق'],
            ['pending', 'پرداخت‌نشده'],
            ['partial', 'جزئی'],
            ['paid', 'پرداخت‌شده'],
          ].map((x) => Padding(
                padding: const EdgeInsets.only(left: 5),
                child: ChoiceChip(
                  label: Text(x[1]),
                  selected: _filter == x[0],
                  onSelected: (_) => setState(() => _filter = x[0]),
                ),
              )),
        ]),
      ),
      if (_selectedInstallmentIds.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () =>
                      _payInstallments(_selectedInstallmentIds.toList()),
                  icon: const Icon(Icons.payments_outlined),
                  label: Text(
                    'پرداخت ${faDigits(_selectedInstallmentIds.length.toString())} قسط • ${_money(selectedTotal)}',
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'پرداخت گروهی فقط برای اقساط یک پلتفرم مجاز است.',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      Expanded(
        child: list.isEmpty
            ? _empty(
                'قسطی در این فیلتر وجود ندارد', 'فیلتر دیگری را انتخاب کنید.')
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 100),
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final p = list[i];
                    final amount = p['amount'] as int;
                    final paid = p['paid_amount'] as int;
                    final left = amount - paid;
                    final overdue = _isPastDue(p['due_date']) && left > 0;
                    final id = p['id'] as int;
                    final canPay = left > 0;
                    final selected = _selectedInstallmentIds.contains(id);
                    return Card(
                      elevation: 0,
                      child: ListTile(
                        leading: canPay
                            ? Checkbox(
                                value: selected,
                                onChanged: (value) => setState(() {
                                  if (value == true) {
                                    final rowPlatformId =
                                        p['platform_id'] as int;
                                    if (selectedPlatformId != null &&
                                        selectedPlatformId != rowPlatformId) {
                                      _notice(
                                          'برای پرداخت گروهی، فقط اقساط یک پلتفرم را انتخاب کنید.');
                                      return;
                                    }
                                    _selectedInstallmentIds.add(id);
                                  } else {
                                    _selectedInstallmentIds.remove(id);
                                  }
                                }),
                              )
                            : CircleAvatar(
                                child: Text(
                                    faDigits(p['installment_no'].toString())),
                              ),
                        title: Text(
                          p['purchase_title'].toString(),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          'قسط ${faDigits(p['installment_no'].toString())} • ${p['platform_name']} • ${_date(p['due_date'])}\nپرداخت‌شده: ${_money(paid)}',
                          style: const TextStyle(fontSize: 11, height: 1.6),
                        ),
                        isThreeLine: true,
                        trailing: SizedBox(
                          width: 118,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      _money(left),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: overdue
                                            ? Theme.of(ctx).colorScheme.error
                                            : null,
                                      ),
                                    ),
                                    Text(
                                      left == 0
                                          ? 'تسویه'
                                          : (overdue ? 'معوق' : 'مانده'),
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  ],
                                ),
                              ),
                              if (canPay)
                                IconButton(
                                  tooltip: 'پرداخت این قسط',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _payInstallments([id]),
                                  icon: const Icon(Icons.payments_outlined,
                                      size: 19),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    ]);
  }

  Widget _platformsTab() {
    if (_platforms.isEmpty) {
      return _empty(
          'پلتفرمی تعریف نشده است', 'ابتدا پلتفرم اعتباری خود را اضافه کنید.');
    }
    return RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          itemCount: _platforms.length,
          itemBuilder: (ctx, i) {
            final p = _platforms[i];
            final active = p['is_active'] == 1;
            return Card(
                elevation: 0,
                child: ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.credit_card_outlined)),
                  title: Text(p['name'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                      'مانده بدهی: ${_money(p['remaining_amount'])} • ${active ? 'فعال' : 'غیرفعال'}'),
                  trailing: IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _platformForm(item: p)),
                ));
          },
        ));
  }

  Widget _empty(String title, String subtitle) => Center(
      child: Padding(
          padding: const EdgeInsets.all(26),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.credit_card_off_outlined,
                size: 42, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12, height: 1.7, color: Colors.grey)),
          ])));

  Future<void> _platformForm({Map<String, Object?>? item}) async {
    final name = TextEditingController(text: item?['name']?.toString() ?? '');
    var active = item == null ? true : item['is_active'] == 1;
    final save = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (s) => StatefulBuilder(
            builder: (s, setS) => Padding(
                  padding: EdgeInsets.fromLTRB(
                      18, 12, 18, MediaQuery.of(s).viewInsets.bottom + 22),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(item == null ? 'افزودن پلتفرم' : 'ویرایش پلتفرم',
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w900)),
                        TextField(
                            controller: name,
                            decoration:
                                const InputDecoration(labelText: 'نام پلتفرم')),
                        if (item != null)
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: active,
                              title: const Text('فعال باشد'),
                              onChanged: (v) => setS(() => active = v)),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: () => Navigator.pop(s, true),
                            child: const Text('ذخیره')),
                      ]),
                )));
    if (save != true) return;
    try {
      if (item == null) {
        await _db.createCreditPlatform(name: name.text);
      } else {
        await _db.updateCreditPlatform(
            platformId: item['id'] as int, name: name.text, isActive: active);
      }
      await _load();
    } catch (e) {
      _notice(e.toString());
    }
  }

  Future<int?> _chooseExpenseCategory(
    List<Map<String, Object?>> accounts,
    int selectedId,
  ) async {
    final search = TextEditingController();
    final mains = accounts
        .where((account) => accounts.any(
              (child) => child['parent_id'] == account['id'],
            ))
        .toList();
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final query = search.text.trim().toLowerCase();
          return Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * .68,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('انتخاب دسته هزینه',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: search,
                      onChanged: (_) => setSheet(() {}),
                      decoration: const InputDecoration(
                        hintText: 'جست‌وجوی معین یا تفصیلی هزینه',
                        prefixIcon: Icon(Icons.search_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final main in mains)
                            Builder(builder: (context) {
                              final allChildren = accounts
                                  .where(
                                    (a) => a['parent_id'] == main['id'],
                                  )
                                  .toList();
                              final mainMatches = main['name']
                                  .toString()
                                  .toLowerCase()
                                  .contains(query);
                              final children = query.isEmpty || mainMatches
                                  ? allChildren
                                  : allChildren
                                      .where((a) => a['name']
                                          .toString()
                                          .toLowerCase()
                                          .contains(query))
                                      .toList();
                              if (children.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return Card(
                                elevation: 0,
                                child: ExpansionTile(
                                  key: ValueKey(
                                      'expense-main-${main['id']}-$query'),
                                  initiallyExpanded: query.isNotEmpty,
                                  title: Text(main['name'].toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  children: children
                                      .map((detail) => ListTile(
                                            dense: true,
                                            selected:
                                                detail['id'] == selectedId,
                                            title:
                                                Text(detail['name'].toString()),
                                            trailing: detail['id'] == selectedId
                                                ? const Icon(Icons.check_circle,
                                                    color: Colors.green)
                                                : null,
                                            onTap: () => Navigator.pop(
                                              sheetContext,
                                              detail['id'] as int,
                                            ),
                                          ))
                                      .toList(),
                                ),
                              );
                            }),
                          if (mains.every((main) {
                            final children = accounts.where(
                              (a) => a['parent_id'] == main['id'],
                            );
                            return !children.any((a) =>
                                query.isEmpty ||
                                main['name']
                                    .toString()
                                    .toLowerCase()
                                    .contains(query) ||
                                a['name']
                                    .toString()
                                    .toLowerCase()
                                    .contains(query));
                          }))
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('موردی پیدا نشد')),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
    return result;
  }

  Future<void> _purchaseForm({Map<String, Object?>? item}) async {
    final platforms = await _db.getCreditPlatforms(activeOnly: item == null);
    final expenseAccounts = await _db.getTransactionAccounts('expense');
    final categories = expenseAccounts
        .where((a) => (a['child_count'] as int? ?? 0) == 0)
        .toList();
    if (!mounted) return;
    if (platforms.isEmpty) {
      _notice('ابتدا یک پلتفرم اعتباری تعریف کنید.');
      return;
    }
    if (categories.isEmpty) {
      _notice('ابتدا حساب تفصیلی هزینه تعریف کنید.');
      return;
    }
    final title = TextEditingController(text: item?['title']?.toString() ?? '');
    final amount = TextEditingController(
        text: item == null ? '' : formatPersianNumber(item['purchase_amount']));
    final count = TextEditingController(
        text: item == null
            ? '۰'
            : formatPersianNumber(item['installment_count']));
    int platformId =
        item?['platform_id'] as int? ?? platforms.first['id'] as int;
    int categoryId =
        item?['category_account_id'] as int? ?? categories.first['id'] as int;
    String period = item?['period']?.toString() ?? 'monthly';
    DateTime purchased =
        DateTime.tryParse(item?['purchased_at']?.toString() ?? '') ??
            DateTime.now();
    DateTime firstDue =
        DateTime.tryParse(item?['first_due_date']?.toString() ?? '') ??
            DateTime.now().add(const Duration(days: 30));
    final existingPlan = item == null
        ? <Map<String, Object?>>[]
        : (await _db.getCreditPurchaseInstallments(
                purchaseId: item['id'] as int))
            .map((e) => <String, Object?>{
                  'amount': e['amount'],
                  'due_date': DateTime.parse(e['due_date'].toString())
                })
            .toList();
    var planCount = parseLocalizedInteger(count.text);
    List<int> planAmounts = existingPlan.isNotEmpty
        ? existingPlan.map((e) => (e['amount'] as num).toInt()).toList()
        : _equalPlan(parseLocalizedInteger(amount.text), planCount);
    List<DateTime> planDates = existingPlan.isNotEmpty
        ? existingPlan.map((e) => e['due_date'] as DateTime).toList()
        : _planDates(firstDue, planCount, period);
    final planControllers = <TextEditingController>[];
    void syncPlanControllers() {
      while (planControllers.length < planCount) {
        final index = planControllers.length;
        planControllers.add(TextEditingController(
          text: index < planAmounts.length
              ? formatPersianNumber(planAmounts[index])
              : '۰',
        ));
      }
      // Keep controllers for hidden rows alive until the sheet closes.
      for (var i = 0; i < planCount; i++) {
        final formatted = formatPersianNumber(planAmounts[i]);
        if (planControllers[i].text != formatted) {
          planControllers[i].value = TextEditingValue(
            text: formatted,
            selection: TextSelection.collapsed(offset: formatted.length),
          );
        }
      }
    }

    syncPlanControllers();
    if (!mounted) return;
    final save = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (s) => StatefulBuilder(
            builder: (s, setS) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        18, 12, 18, MediaQuery.of(s).viewInsets.bottom + 22),
                    child: SingleChildScrollView(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                          Text(
                              item == null
                                  ? 'ثبت خرید اعتباری'
                                  : 'ویرایش خرید اعتباری',
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w900)),
                          TextField(
                              controller: title,
                              decoration:
                                  const InputDecoration(labelText: 'شرح خرید')),
                          DarmaNumericField(
                              controller: amount,
                              keyboardType: TextInputType.number,
                              inputFormatters: [PersianAmountInputFormatter()],
                              decoration: const InputDecoration(
                                  labelText: 'مبلغ خرید (ریال)'),
                              onChanged: (_) => setS(() {
                                    planAmounts = _equalPlan(
                                        parseLocalizedInteger(amount.text),
                                        planCount);
                                    syncPlanControllers();
                                  })),
                          DropdownButtonFormField<int>(
                              initialValue: platformId,
                              decoration:
                                  const InputDecoration(labelText: 'پلتفرم'),
                              items: platforms
                                  .map((p) => DropdownMenuItem(
                                      value: p['id'] as int,
                                      child: Text(p['name'].toString())))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setS(() => platformId = v);
                              }),
                          Builder(builder: (context) {
                            final selectedCategory = expenseAccounts.firstWhere(
                              (a) => a['id'] == categoryId,
                              orElse: () => categories.first,
                            );
                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                final selected = await _chooseExpenseCategory(
                                    expenseAccounts, categoryId);
                                if (selected != null) {
                                  setS(() => categoryId = selected);
                                }
                              },
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'دسته هزینه',
                                  border: OutlineInputBorder(),
                                  suffixIcon: Icon(Icons.search_rounded),
                                ),
                                child:
                                    Text(selectedCategory['name'].toString()),
                              ),
                            );
                          }),
                          DarmaNumericField(
                              controller: count,
                              keyboardType: TextInputType.number,
                              inputFormatters: [PersianDigitsInputFormatter()],
                              formatAsAmount: false,
                              decoration: const InputDecoration(
                                  labelText: 'تعداد اقساط'),
                              onChanged: (v) => setS(() {
                                    final n = parseLocalizedInteger(v);
                                    if (n >= 0 && n <= 60 && n != planCount) {
                                      planCount = n;
                                      planAmounts = _equalPlan(
                                          parseLocalizedInteger(amount.text),
                                          n);
                                      planDates =
                                          _planDates(firstDue, n, period);
                                      syncPlanControllers();
                                    }
                                  })),
                          DropdownButtonFormField<String>(
                              initialValue: period,
                              decoration: const InputDecoration(
                                  labelText: 'فاصله اقساط'),
                              items: const [
                                DropdownMenuItem(
                                    value: 'monthly', child: Text('ماهانه')),
                                DropdownMenuItem(
                                    value: 'weekly', child: Text('هفتگی')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setS(() {
                                    period = v;
                                    if (item == null) {
                                      planDates = _planDates(
                                          firstDue, planCount, period);
                                    }
                                  });
                                }
                              }),
                          _dateTile('تاریخ خرید', purchased, s,
                              (d) => setS(() => purchased = d)),
                          _dateTile(
                              'اولین سررسید',
                              firstDue,
                              s,
                              (d) => setS(() {
                                    firstDue = d;
                                    if (item == null) {
                                      planDates =
                                          _planDates(d, planCount, period);
                                    }
                                  })),
                          const SizedBox(height: 8),
                          Row(children: [
                            const Expanded(
                                child: Text('برنامه اقساط قابل ویرایش',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800))),
                            TextButton.icon(
                                onPressed: () => setS(() {
                                      planAmounts = _equalPlan(
                                          parseLocalizedInteger(amount.text),
                                          planCount);
                                      planDates = _planDates(
                                          firstDue, planCount, period);
                                      syncPlanControllers();
                                    }),
                                icon: const Icon(Icons.restart_alt, size: 17),
                                label: const Text('تقسیم مساوی')),
                          ]),
                          Text(
                              'مجموع اقساط: ${formatPersianNumber(planAmounts.fold<int>(0, (a, b) => a + b))} از ${formatPersianNumber(parseLocalizedInteger(amount.text))} ریال',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: planAmounts.fold<int>(
                                              0, (a, b) => a + b) ==
                                          parseLocalizedInteger(amount.text)
                                      ? Colors.green
                                      : Theme.of(s).colorScheme.error)),
                          ...List.generate(
                              planCount,
                              (i) => Card(
                                    elevation: 0,
                                    color: Theme.of(s)
                                        .colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: .45),
                                    child: Padding(
                                        padding: const EdgeInsets.all(9),
                                        child: Column(children: [
                                          Row(children: [
                                            Expanded(
                                                child: Text('قسط ${i + 1}',
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700))),
                                            SizedBox(
                                                width: 130,
                                                child: DarmaNumericField(
                                                  key: ValueKey(
                                                      'credit-plan-amount-$i-$planCount'),
                                                  controller:
                                                      planControllers[i],
                                                  keyboardType:
                                                      TextInputType.number,
                                                  inputFormatters: [
                                                    PersianAmountInputFormatter()
                                                  ],
                                                  decoration:
                                                      const InputDecoration(
                                                          labelText:
                                                              'مبلغ (ریال)',
                                                          isDense: true),
                                                  onChanged: (v) {
                                                    final parsed =
                                                        parseLocalizedInteger(
                                                            v);
                                                    setS(() {
                                                      planAmounts[i] = parsed;
                                                      if (i < planCount - 1) {
                                                        final remainder =
                                                            parseLocalizedInteger(
                                                                    amount
                                                                        .text) -
                                                                planAmounts
                                                                    .take(
                                                                        planCount -
                                                                            1)
                                                                    .fold<int>(
                                                                        0,
                                                                        (a, b) =>
                                                                            a +
                                                                            b);
                                                        planAmounts[planCount -
                                                            1] = remainder;
                                                        final lastController =
                                                            planControllers[
                                                                planCount - 1];
                                                        final formatted =
                                                            formatPersianNumber(
                                                                remainder);
                                                        if (lastController
                                                                .text !=
                                                            formatted) {
                                                          lastController.value =
                                                              TextEditingValue(
                                                            text: formatted,
                                                            selection: TextSelection
                                                                .collapsed(
                                                                    offset: formatted
                                                                        .length),
                                                          );
                                                        }
                                                      }
                                                    });
                                                  },
                                                )),
                                          ]),
                                          _dateTile(
                                              'سررسید قسط ${i + 1}',
                                              planDates[i],
                                              s,
                                              (d) =>
                                                  setS(() => planDates[i] = d)),
                                        ])),
                                  )),
                          const SizedBox(height: 10),
                          FilledButton(
                              onPressed: () => Navigator.pop(s, true),
                              child: const Text('ذخیره و ایجاد اقساط')),
                        ])),
                  ),
                )));
    if (save != true) {
      title.dispose();
      amount.dispose();
      count.dispose();
      for (final controller in planControllers) {
        controller.dispose();
      }
      return;
    }
    try {
      final value = parseLocalizedInteger(amount.text);
      final n = parseLocalizedInteger(count.text);
      if (title.text.trim().isEmpty || value <= 0 || n <= 0) {
        throw ArgumentError('شرح، مبلغ و تعداد اقساط را وارد کنید.');
      }
      if (planAmounts.length != n ||
          planDates.length != n ||
          planAmounts.any((v) => v <= 0) ||
          planAmounts.fold<int>(0, (a, b) => a + b) != value) {
        throw ArgumentError(
            'مجموع مبالغ اقساط باید دقیقاً برابر مبلغ خرید باشد و همه اقساط مبلغ مثبت داشته باشند.');
      }
      final installmentPlan = List.generate(
          n,
          (i) => <String, Object?>{
                'amount': planAmounts[i],
                'due_date': planDates[i]
              });
      if (item == null) {
        await _db.createCreditPurchase(
            platformId: platformId,
            title: title.text,
            purchaseAmount: value,
            categoryAccountId: categoryId,
            installmentCount: n,
            period: period,
            purchasedAt: purchased,
            firstDueDate: firstDue,
            installmentPlan: installmentPlan);
      } else {
        await _db.updateCreditPurchase(
            purchaseId: item['id'] as int,
            platformId: platformId,
            title: title.text,
            purchaseAmount: value,
            categoryAccountId: categoryId,
            installmentCount: n,
            period: period,
            purchasedAt: purchased,
            firstDueDate: firstDue,
            installmentPlan: installmentPlan);
      }
      await _load();
    } catch (e) {
      _notice(e.toString());
    } finally {
      title.dispose();
      amount.dispose();
      count.dispose();
      for (final controller in planControllers) {
        controller.dispose();
      }
    }
  }

  List<int> _equalPlan(int total, int count) {
    if (count <= 0) return [];
    final base = total ~/ count;
    return List.generate(
        count, (i) => i == count - 1 ? total - base * (count - 1) : base);
  }

  List<DateTime> _planDates(DateTime first, int count, String period) {
    var date = first;
    return List.generate(count, (i) {
      final current = date;
      if (period == 'weekly') {
        date = date.add(const Duration(days: 7));
      } else {
        final month = date.month == 12
            ? DateTime(date.year + 1, 1, 1)
            : DateTime(date.year, date.month + 1, 1);
        final last = month.subtract(const Duration(days: 1)).day;
        date = DateTime(
            month.year, month.month, date.day > last ? last : date.day);
      }
      return current;
    });
  }

  Widget _dateTile(String label, DateTime value, BuildContext sheet,
          ValueChanged<DateTime> onChanged) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(_date(value)),
        trailing: const Icon(Icons.calendar_month_outlined),
        onTap: () async {
          final v = await showDarmaJalaliDatePicker(sheet, initialDate: value);
          if (v != null) onChanged(v);
        },
      );

  Future<void> _payInstallments(List<int> installmentIds) async {
    final selected = _installments
        .where(
          (row) => installmentIds.contains(row['id']),
        )
        .toList();
    if (selected.isEmpty) {
      _notice('قسط قابل پرداختی انتخاب نشده است.');
      return;
    }
    final platformIds =
        selected.map((row) => row['platform_id'] as int).toSet();
    if (platformIds.length != 1) {
      _notice('پرداخت گروهی فقط برای اقساط یک پلتفرم مجاز است.');
      return;
    }
    final payable = selected
        .where(
          (row) => (row['amount'] as int) > (row['paid_amount'] as int),
        )
        .toList();
    if (payable.length != installmentIds.toSet().length) {
      _notice('وضعیت یکی از اقساط تغییر کرده است؛ فهرست را تازه‌سازی کنید.');
      await _load();
      return;
    }
    final total = payable.fold<int>(
      0,
      (sum, row) => sum + (row['amount'] as int) - (row['paid_amount'] as int),
    );
    final accounts = (await _db.getTransactionAccounts('asset'))
        .where((a) =>
            (a['child_count'] as int? ?? 0) == 0 &&
            ((a['account_kind'] != null) || a['name'] == 'کیف پول نقدی'))
        .toList();
    if (!mounted) return;
    if (accounts.isEmpty) {
      _notice('حساب بانکی یا نقدی برای پرداخت پیدا نشد.');
      return;
    }
    int account = accounts.first['id'] as int;
    DateTime date = DateTime.now();
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.of(sheet).viewInsets.bottom + 22,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'پرداخت اقساط انتخاب‌شده',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                Text('تعداد اقساط: ${faDigits(payable.length.toString())}'),
                Text('مبلغ کل پرداخت: ${_money(total)}'),
                DropdownButtonFormField<int>(
                  initialValue: account,
                  decoration:
                      const InputDecoration(labelText: 'پرداخت از حساب'),
                  items: accounts
                      .map((a) => DropdownMenuItem(
                            value: a['id'] as int,
                            child: Text(a['name'].toString()),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setSheet(() => account = value);
                  },
                ),
                _dateTile('تاریخ پرداخت', date, sheet,
                    (value) => setSheet(() => date = value)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(sheet, true),
                  child: const Text('ثبت پرداخت'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (save != true) return;
    try {
      final paymentCount = await _db.payCreditPurchaseInstallments(
        installmentIds: installmentIds,
        financialAccountId: account,
        paidAt: date,
      );
      _selectedInstallmentIds.removeAll(installmentIds);
      await _load();
      _notice(
        'پرداخت اقساط ثبت شد؛ ${faDigits(paymentCount.toString())} سند پرداخت ایجاد شد.',
      );
    } catch (error) {
      _notice(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _paymentHistory(Map<String, Object?> purchase) async {
    final list = await _db.getCreditPurchasePayments(purchase['id'] as int);
    final attachmentMap = <int, List<Map<String, Object?>>>{};
    for (final payment in list) {
      final id = payment['id'] as int;
      attachmentMap[id] = await _db.getCreditPurchasePaymentAttachments(id);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (s) => Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('سوابق پرداخت • ${purchase['title']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 16)),
                        if (list.isEmpty)
                          const Text('هنوز پرداختی ثبت نشده است.'),
                        for (final p in list) ...[
                          ListTile(
                            leading: const Icon(Icons.payments_outlined),
                            title: Text(_money(p['amount'])),
                            subtitle: Text(
                                '${_date(p['paid_at'])} • کارمزد ${_money(p['fee_amount'])}'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${p['allocated_installment_count']} قسط'),
                                IconButton(
                                  tooltip: 'حذف پرداخت',
                                  icon:
                                      const Icon(Icons.delete_outline_rounded),
                                  onPressed: () => _deleteCreditPayment(
                                    p,
                                    attachmentMap[p['id'] as int] ?? [],
                                    s,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if ((attachmentMap[p['id'] as int] ?? []).isNotEmpty)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Wrap(
                                    spacing: 6,
                                    children: (attachmentMap[p['id'] as int] ??
                                            [])
                                        .map((a) => ActionChip(
                                              avatar: const Icon(
                                                  Icons.attach_file,
                                                  size: 16),
                                              label: Text(
                                                  a['file_name'].toString()),
                                              onPressed: () =>
                                                  _openAttachment(a),
                                            ))
                                        .toList())),
                        ],
                      ])),
            )));
  }

  Future<void> _deleteCreditPayment(
    Map<String, Object?> payment,
    List<Map<String, Object?>> attachments,
    BuildContext sheetContext,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف پرداخت'),
        content: Text(
          'پرداخت به مبلغ ${_money(payment['amount'])} حذف شود؟ مبلغ آن به مانده اقساط برمی‌گردد و سند حسابداری نیز برگشت داده می‌شود.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف پرداخت'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await _db.deleteCreditPurchasePayment(payment['id'] as int);
      for (final attachment in attachments) {
        final file = File(attachment['file_path'] as String);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {
            // The accounting deletion is already committed; an inaccessible
            // attachment file must not make the payment appear undeleted.
          }
        }
      }
      if (sheetContext.mounted) Navigator.pop(sheetContext);
      await _load();
      _notice('پرداخت حذف شد و مانده اقساط به‌روزرسانی شد.');
    } catch (error) {
      _notice(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _deletePurchase(Map<String, Object?> p) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (s) => AlertDialog(
              title: const Text('حذف خرید اعتباری'),
              content: Text(
                  'خرید «${p['title']}» و سند اولیه آن حذف شود؟ فقط خرید بدون سابقه پرداخت قابل حذف است.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(s, false),
                    child: const Text('انصراف')),
                FilledButton.tonal(
                    onPressed: () => Navigator.pop(s, true),
                    child: const Text('حذف'))
              ],
            ));
    if (yes != true) return;
    try {
      await _db.deleteCreditPurchase(p['id'] as int);
      await _load();
    } catch (e) {
      _notice(e.toString());
    }
  }
}

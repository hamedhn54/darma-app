import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';
import 'widgets/amount_calculator.dart';

class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key});
  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends State<BudgetsPage> {
  DateTime month = DateTime.now();
  String type = 'expense';
  bool loading = true;
  bool onlyBudgeted = false;
  List<Map<String, Object?>> accounts = [];
  List<Map<String, Object?>> budgets = [];
  Map<int, int> previousAmounts = {};
  final expanded = <int>{};
  final search = TextEditingController();
  final scrollController = ScrollController();
  final money = NumberFormat('#,###', 'en_US');

  String get key {
    final j = Jalali.fromDateTime(month);
    return '${j.year.toString().padLeft(4, '0')}-${j.month.toString().padLeft(2, '0')}';
  }

  String get previousKey {
    final j = Jalali.fromDateTime(month);
    final previous = j.month == 1
        ? Jalali(j.year - 1, 12, 1)
        : Jalali(j.year, j.month - 1, 1);
    return '${previous.year.toString().padLeft(4, '0')}-${previous.month.toString().padLeft(2, '0')}';
  }

  String get monthLabel {
    final j = Jalali.fromDateTime(month);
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
    return '${names[j.month - 1]} ${j.year}';
  }

  String get previousMonthLabel {
    final j = Jalali.fromDateTime(month);
    final p = j.month == 1
        ? Jalali(j.year - 1, 12, 1)
        : Jalali(j.year, j.month - 1, 1);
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
    return '${names[p.month - 1]} ${p.year}';
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    scrollController.dispose();
    super.dispose();
  }

  int parse(String value) => parseLocalizedInteger(value);
  void message(String value) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(value)));

  Future<void> load() async {
    if (mounted) setState(() => loading = true);
    final db = DarmaDatabase.instance;
    final a = await db.getBudgetAccounts(type);
    final currentRows = (await db.getMonthlyBudgets(key))
        .where((x) => x['account_type'] == type)
        .toList();
    // Exact previous Jalali month only; no fallback to the oldest/most recent record.
    final previousRows = (await db.getMonthlyBudgets(previousKey))
        .where((x) => x['account_type'] == type);
    final previous = <int, int>{
      for (final row in previousRows)
        row['account_id'] as int: (row['amount'] as num).toInt(),
    };
    if (!mounted) return;
    setState(() {
      accounts = a;
      budgets = currentRows;
      previousAmounts = previous;
      loading = false;
    });
  }

  void shiftMonth(int delta) {
    final j = Jalali.fromDateTime(month);
    var year = j.year;
    var monthNumber = j.month + delta;
    while (monthNumber < 1) {
      monthNumber += 12;
      year--;
    }
    while (monthNumber > 12) {
      monthNumber -= 12;
      year++;
    }
    setState(() => month = Jalali(year, monthNumber, 1).toDateTime());
    load();
  }

  Map<int, Map<String, Object?>> get budgetByAccount => {
        for (final row in budgets) row['account_id'] as int: row,
      };

  String level(Map<String, Object?> account) {
    final value = account['level'] as int? ?? 0;
    return value == 0
        ? 'کل'
        : value == 1
            ? 'معین'
            : 'تفصیلی';
  }

  Future<void> editBudget(Map<String, Object?> account) async {
    final id = account['id'] as int;
    final existing = budgetByAccount[id];
    final controller = TextEditingController(
      text: existing == null ? '' : formatPersianNumber(existing['amount']),
    );
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existing == null ? 'تخصیص بودجه' : 'اصلاح بودجه'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(account['name'] as String,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            AmountCalculatorField(
              controller: controller,
              label: 'مبلغ به ریال',
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
          FilledButton(
            onPressed: () {
              final amount = parse(controller.text);
              if (amount <= 0) return;
              Navigator.pop(dialogContext, amount);
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    try {
      await DarmaDatabase.instance.saveMonthlyBudget(
        monthKey: key,
        accountId: id,
        amount: value,
      );
      // Keep the current branch expanded and the edited account selected in place.
      setState(() {
        expanded.addAll(_ancestorIds(id));
      });
      await load();
      if (mounted) message('بودجه «${account['name']}» ثبت شد');
    } catch (e) {
      if (mounted) message(e.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Set<int> _ancestorIds(int id) {
    final result = <int>{};
    int? current = id;
    while (current != null) {
      Map<String, Object?>? row;
      for (final account in accounts) {
        if (account['id'] == current) {
          row = account;
          break;
        }
      }
      if (row == null) break;
      final parent = row['parent_id'] as int?;
      if (parent != null) result.add(parent);
      current = parent;
    }
    return result;
  }

  Future<void> deleteBudget(Map<String, Object?> row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف بودجه'),
        content: Text(
            'بودجه «${row['account_name']}» حذف شود؟ سابقه تغییر حفظ می‌شود.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) {
      await DarmaDatabase.instance.deleteMonthlyBudget(row['id'] as int);
      await load();
      if (mounted) message('بودجه حذف شد');
    }
  }

  String _accountPath(int id) {
    final byId = {for (final row in accounts) row['id'] as int: row};
    final names = <String>[];
    int? current = id;
    while (current != null) {
      final row = byId[current];
      if (row == null) break;
      names.insert(0, row['name'] as String);
      current = row['parent_id'] as int?;
    }
    return names.join('  ‹  ');
  }

  bool _accountsShareHierarchy(int firstId, int secondId) {
    final byId = {for (final row in accounts) row['id'] as int: row};
    bool isAncestorOf(int ancestor, int child) {
      int? current = byId[child]?['parent_id'] as int?;
      while (current != null) {
        if (current == ancestor) return true;
        current = byId[current]?['parent_id'] as int?;
      }
      return false;
    }

    return isAncestorOf(firstId, secondId) ||
        isAncestorOf(secondId, firstId);
  }

  Future<int?> _chooseBudgetAccount({
    required String title,
    required Set<int> selectableIds,
    int? selectedId,
  }) async {
    if (selectableIds.isEmpty) return null;
    final searchController = TextEditingController();
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final query = searchController.text.trim().toLowerCase();
          final visible = accounts.where((account) {
            final id = account['id'] as int;
            return selectableIds.contains(id) &&
                (query.isEmpty ||
                    _accountPath(id).toLowerCase().contains(query));
          }).toList();
          final children = <int, List<Map<String, Object?>>>{};
          for (final account in accounts) {
            final parentId = account['parent_id'] as int?;
            if (parentId != null) {
              children.putIfAbsent(parentId, () => []).add(account);
            }
          }

          bool hasSelectableDescendant(Map<String, Object?> account) {
            final id = account['id'] as int;
            for (final child in children[id] ?? const <Map<String, Object?>>[]) {
              if (selectableIds.contains(child['id']) ||
                  hasSelectableDescendant(child)) {
                return true;
              }
            }
            return false;
          }

          Widget node(Map<String, Object?> account) {
            final id = account['id'] as int;
            final childRows = (children[id] ?? [])
                .where((row) =>
                    selectableIds.contains(row['id']) ||
                    hasSelectableDescendant(row))
                .toList();
            final canSelect = selectableIds.contains(id);
            if (query.isNotEmpty) {
              return const SizedBox.shrink();
            }
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ExpansionTile(
                initiallyExpanded: selectedId == id,
                title: Text(
                  account['name'] as String,
                  style: TextStyle(
                    fontWeight:
                        selectedId == id ? FontWeight.w900 : FontWeight.w600,
                  ),
                ),
                trailing: canSelect
                    ? IconButton(
                        tooltip: 'انتخاب این سرفصل',
                        onPressed: () => Navigator.pop(sheetContext, id),
                        icon: Icon(
                          selectedId == id
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: selectedId == id
                              ? Theme.of(sheetContext).colorScheme.primary
                              : null,
                        ),
                      )
                    : const Icon(Icons.account_tree_outlined),
                children: [
                  for (final child in childRows) node(child),
                  if (childRows.isEmpty && canSelect)
                    ListTile(
                      dense: true,
                      title: const Text('انتخاب سرفصل'),
                      trailing: const Icon(Icons.arrow_back_rounded),
                      onTap: () => Navigator.pop(sheetContext, id),
                    ),
                ],
              ),
            );
          }

          final rootRows = accounts
              .where((row) => row['parent_id'] == null)
              .toList();
          return Directionality(
            textDirection: ui.TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: SizedBox(
                  height: MediaQuery.of(sheetContext).size.height * .72,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: searchController,
                        onChanged: (_) => setSheet(() {}),
                        decoration: InputDecoration(
                          hintText: 'جستجوی سرفصل',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    searchController.clear();
                                    setSheet(() {});
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: query.isNotEmpty
                            ? ListView(
                                children: [
                                  for (final account in visible)
                                    ListTile(
                                      leading: const Icon(
                                          Icons.account_tree_outlined),
                                      title: Text(
                                          account['name'] as String),
                                      subtitle: Text(_accountPath(
                                          account['id'] as int)),
                                      trailing: const Icon(
                                          Icons.check_circle_outline),
                                      onTap: () => Navigator.pop(
                                          sheetContext,
                                          account['id'] as int),
                                    ),
                                ],
                              )
                            : ListView(
                                children: [
                                  for (final root in rootRows)
                                    if (selectableIds.contains(
                                            root['id'] as int) ||
                                        hasSelectableDescendant(root))
                                      node(root),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    searchController.dispose();
    return selected;
  }

  Future<void> transfer() async {
    final budgetedIds = budgets.map((row) => row['account_id'] as int).toSet();
    if (budgetedIds.isEmpty || accounts.length < 2) {
      message('ابتدا برای یک سرفصل بودجه تعریف کنید');
      return;
    }
    final amountController = TextEditingController();
    var from = budgets.first['account_id'] as int;
    int? to;
    final targets = accounts
        .where((account) {
          final id = account['id'] as int;
          return id != from && !_accountsShareHierarchy(from, id);
        })
        .toList();
    if (targets.isNotEmpty) to = targets.first['id'] as int;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: const Text('انتقال بودجه'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('از سرفصل بودجه‌دار'),
                  subtitle: Text(_accountPath(from)),
                  trailing: const Icon(Icons.unfold_more_rounded),
                  onTap: () async {
                    final value = await _chooseBudgetAccount(
                      title: 'انتخاب سرفصل مبدأ',
                      selectableIds: budgetedIds,
                      selectedId: from,
                    );
                    if (value == null) return;
                    setDialog(() {
                      from = value;
                      final available = accounts.where((account) {
                        final id = account['id'] as int;
                        return id != from &&
                            !_accountsShareHierarchy(from, id);
                      }).toList();
                      to = available.isEmpty
                          ? null
                          : available.first['id'] as int;
                    });
                  },
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('به سرفصل مقصد'),
                  subtitle: Text(
                    to == null ? 'مقصدی در دسترس نیست' : _accountPath(to!),
                  ),
                  trailing: const Icon(Icons.unfold_more_rounded),
                  onTap: () async {
                    final validIds = accounts
                        .map((account) => account['id'] as int)
                        .where((id) =>
                            id != from && !_accountsShareHierarchy(from, id))
                        .toSet();
                    final value = await _chooseBudgetAccount(
                      title: 'انتخاب سرفصل مقصد',
                      selectableIds: validIds,
                      selectedId: to,
                    );
                    if (value != null) setDialog(() => to = value);
                  },
                ),
                const SizedBox(height: 10),
                AmountCalculatorField(
                  controller: amountController,
                  label: 'مبلغ انتقال (ریال)',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: to == null
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('انتقال'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && to != null) {
      try {
        await DarmaDatabase.instance.transferMonthlyBudget(
          monthKey: key,
          fromAccountId: from,
          toAccountId: to!,
          amount: parse(amountController.text),
        );
        await load();
        if (mounted) message('انتقال بودجه انجام شد');
      } catch (error) {
        if (mounted) {
          message(error.toString().replaceFirst('Bad state: ', ''));
        }
      }
    }
    amountController.dispose();
  }


  Future<void> history() async {
    final rows = await DarmaDatabase.instance.getBudgetHistory(key);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: 430,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('تاریخچه تغییرات بودجه',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('سابقه‌ای ثبت نشده است'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (c, i) {
                          final row = rows[i];
                          const labels = {
                            'create': 'ثبت بودجه',
                            'update': 'اصلاح بودجه',
                            'delete': 'حذف بودجه',
                            'transfer_in': 'دریافت انتقال',
                            'transfer_out': 'انتقال به سرفصل دیگر',
                          };
                          return ListTile(
                            title:
                                Text(row['account_name'] as String? ?? 'سرفصل'),
                            subtitle:
                                Text(labels[row['action'] as String] ?? ''),
                            trailing:
                                Text('${money.format(row['amount'])} ریال'),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _hasBudgetInSubtree(
    int id,
    Map<int, List<Map<String, Object?>>> children,
    Set<int> budgetIds,
  ) {
    if (budgetIds.contains(id)) return true;
    for (final child in children[id] ?? const <Map<String, Object?>>[]) {
      if (_hasBudgetInSubtree(child['id'] as int, children, budgetIds)) {
        return true;
      }
    }
    return false;
  }

  bool _treeHasBudget(
    Map<String, Object?> account,
    Map<int, List<Map<String, Object?>>> children,
    Map<int, Map<String, Object?>> budgetMap,
  ) {
    final id = account['id'] as int;
    return budgetMap.containsKey(id) ||
        (children[id] ?? const <Map<String, Object?>>[]).any(
          (child) => _treeHasBudget(child, children, budgetMap),
        );
  }

  bool _treeMatchesQuery(
    Map<String, Object?> account,
    Map<int, List<Map<String, Object?>>> children,
    String query,
  ) {
    if (query.isEmpty ||
        (account['name'] as String).toLowerCase().contains(query)) {
      return true;
    }
    return (children[account['id'] as int] ?? const <Map<String, Object?>>[])
        .any(
      (child) => _treeMatchesQuery(child, children, query),
    );
  }

  bool _matchesTree(
    Map<String, Object?> account,
    Map<int, List<Map<String, Object?>>> children,
    Map<int, Map<String, Object?>> budgetMap,
    String query,
  ) {
    final budgetMatch =
        !onlyBudgeted || _treeHasBudget(account, children, budgetMap);
    return budgetMatch && _treeMatchesQuery(account, children, query);
  }

  Widget _buildAccountNode({
    required Map<String, Object?> account,
    required int depth,
    required Map<int, List<Map<String, Object?>>> children,
    required Map<int, Map<String, Object?>> budgetMap,
    required Set<int> budgetIds,
    required String query,
    required ColorScheme scheme,
  }) {
    final id = account['id'] as int;
    final childRows = children[id] ?? const <Map<String, Object?>>[];
    final hasChildren = childRows.isNotEmpty;
    final ownBudget = budgetMap[id];
    final previous = previousAmounts[id] ?? 0;
    final isExpanded = query.isNotEmpty || expanded.contains(id);
    final hasDescendantBudget = childRows.any(
      (child) => _hasBudgetInSubtree(child['id'] as int, children, budgetIds),
    );
    final hasAncestorBudget = _ancestorIds(id).any(budgetIds.contains);
    final blockedByHierarchy =
        ownBudget == null && (hasAncestorBudget || hasDescendantBudget);
    final actual = (ownBudget?['actual'] as num?)?.toInt() ?? 0;
    final currentAmount = (ownBudget?['amount'] as num?)?.toInt() ?? 0;
    final remaining = currentAmount - actual;
    final ratio = currentAmount == 0 ? 0.0 : actual / currentAmount;

    final visibleChildren = childRows
        .where(
          (child) => _matchesTree(child, children, budgetMap, query),
        )
        .toList();

    return Column(
      children: [
        Card(
          margin: EdgeInsets.only(top: 6, right: depth * 13.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (hasChildren)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip:
                            isExpanded ? 'بستن زیرمجموعه' : 'نمایش زیرمجموعه',
                        onPressed: () => setState(() {
                          if (expanded.contains(id)) {
                            expanded.remove(id);
                          } else {
                            expanded.add(id);
                          }
                        }),
                        icon: Icon(isExpanded
                            ? Icons.expand_more
                            : Icons.chevron_left),
                      )
                    else
                      const SizedBox(width: 40),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            account['name'] as String,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${level(account)}  •  بودجه $previousMonthLabel: ${money.format(previous)} ریال',
                            style: TextStyle(
                                fontSize: 10, color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (ownBudget != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'حذف بودجه',
                        onPressed: () => deleteBudget(ownBudget),
                        icon: Icon(Icons.delete_outline,
                            color: scheme.error, size: 20),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip:
                          ownBudget == null ? 'تخصیص بودجه' : 'اصلاح بودجه',
                      onPressed:
                          blockedByHierarchy ? null : () => editBudget(account),
                      icon: Icon(
                        ownBudget == null
                            ? Icons.add_circle_outline
                            : Icons.edit_outlined,
                        color: blockedByHierarchy
                            ? scheme.onSurface.withValues(alpha: 0.3)
                            : scheme.primary,
                      ),
                    ),
                  ],
                ),
                if (ownBudget != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 44, left: 6, top: 4),
                    child: Row(
                      children: [
                        Expanded(
                            child: Text('مصوب: ${money.format(currentAmount)}',
                                style: const TextStyle(fontSize: 11))),
                        Expanded(
                            child: Text('عملکرد: ${money.format(actual)}',
                                style: const TextStyle(fontSize: 11))),
                        Expanded(
                          child: Text(
                            (remaining >= 0 ? 'مانده: ' : 'اضافه: ') +
                                money.format(remaining.abs()),
                            style: TextStyle(
                                fontSize: 11,
                                color: remaining < 0
                                    ? scheme.error
                                    : scheme.onSurface),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 44, left: 8, top: 6),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0).toDouble(),
                      color: ratio > 1 ? scheme.error : scheme.primary,
                      minHeight: 5,
                    ),
                  ),
                ],
                if (blockedByHierarchy)
                  Padding(
                    padding: const EdgeInsets.only(right: 44, top: 4),
                    child: Text(
                      hasAncestorBudget
                          ? 'بودجه سرفصل والد فعال است'
                          : 'برای یکی از زیرمجموعه‌ها بودجه ثبت شده است',
                      style: TextStyle(
                          fontSize: 10, color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (hasChildren && isExpanded)
          ...visibleChildren.map((child) => _buildAccountNode(
                account: child,
                depth: depth + 1,
                children: children,
                budgetMap: budgetMap,
                budgetIds: budgetIds,
                query: query,
                scheme: scheme,
              )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalBudget = budgets.fold<int>(
        0, (sum, row) => sum + (row['amount'] as num).toInt());
    final totalActual = budgets.fold<int>(
        0, (sum, row) => sum + ((row['actual'] as num?)?.toInt() ?? 0));
    final ratio = totalBudget == 0 ? 0.0 : totalActual / totalBudget;
    final remaining = totalBudget - totalActual;
    final budgetMap = budgetByAccount;
    final budgetIds = budgetMap.keys.toSet();
    final children = <int, List<Map<String, Object?>>>{};
    final roots = <Map<String, Object?>>[];
    for (final account in accounts) {
      final parentId = account['parent_id'] as int?;
      if (parentId == null) {
        roots.add(account);
      } else {
        (children[parentId] ??= []).add(account);
      }
    }
    final query = search.text.trim().toLowerCase();
    final visibleRoots = roots
        .where(
          (root) => _matchesTree(root, children, budgetMap, query),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('بودجه‌بندی ماهانه',
            style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
              onPressed: history,
              tooltip: 'تاریخچه',
              icon: const Icon(Icons.history)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Row(
                children: [
                  IconButton(
                      onPressed: () => shiftMonth(-1),
                      icon: const Icon(Icons.chevron_right)),
                  Expanded(
                      child: Center(
                          child: Text(monthLabel,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 17)))),
                  IconButton(
                      onPressed: () => shiftMonth(1),
                      icon: const Icon(Icons.chevron_left)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('هزینه')),
                ButtonSegment(value: 'income', label: Text('هدف درآمد')),
              ],
              selected: {type},
              onSelectionChanged: (value) {
                setState(() {
                  type = value.first;
                  expanded.clear();
                  search.clear();
                });
                load();
              },
            ),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('خلاصه عملکرد ماه',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                            child: Text(
                                'بودجه مصوب\n${money.format(totalBudget)} ریال',
                                style: const TextStyle(height: 1.8))),
                        Expanded(
                            child: Text(
                                '${type == 'expense' ? 'عملکرد واقعی\n' : 'درآمد واقعی\n'}${money.format(totalActual)} ریال',
                                style: const TextStyle(height: 1.8))),
                      ],
                    ),
                    LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0).toDouble(),
                      minHeight: 7,
                      color: ratio > 1 ? scheme.error : scheme.primary,
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '${remaining >= 0 ? 'مانده: ' : 'انحراف: '}${money.format(remaining.abs())} ریال  •  ${(ratio * 100).round()}٪',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color:
                              remaining < 0 ? scheme.error : scheme.onSurface),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                    child: Text('سرفصل‌ها و تخصیص بودجه',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15))),
                TextButton.icon(
                  onPressed: transfer,
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('انتقال'),
                ),
              ],
            ),
            TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'جست‌وجوی سرفصل',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close)),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('فقط سرفصل‌های دارای بودجه',
                  style: TextStyle(fontSize: 12)),
              value: onlyBudgeted,
              onChanged: (value) => setState(() => onlyBudgeted = value),
            ),
            Row(
              children: [
                Expanded(
                    child: Text('بودجه ماه قبل: $previousMonthLabel',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant))),
                TextButton(
                  onPressed: () => setState(() {
                    if (expanded.isEmpty) {
                      expanded.addAll(roots
                          .where((r) =>
                              children[(r['id'] as int)]?.isNotEmpty ?? false)
                          .map((r) => r['id'] as int));
                    } else {
                      expanded.clear();
                    }
                  }),
                  child: Text(
                      expanded.isEmpty ? 'بازکردن گروه‌ها' : 'بستن گروه‌ها'),
                ),
              ],
            ),
            if (loading)
              const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()))
            else if (visibleRoots.isEmpty)
              const Card(
                  child: Padding(
                      padding: EdgeInsets.all(22),
                      child:
                          Center(child: Text('سرفصلی برای نمایش وجود ندارد'))))
            else
              ...visibleRoots.map((root) => _buildAccountNode(
                    account: root,
                    depth: 0,
                    children: children,
                    budgetMap: budgetMap,
                    budgetIds: budgetIds,
                    query: query,
                    scheme: scheme,
                  )),
            const SizedBox(height: 12),
            Text(
              'بودجه ماه قبل فقط برای مقایسه نمایش داده می‌شود. بودجه‌گذاری هم‌زمان روی سرفصل والد و زیرمجموعه مجاز نیست و عبور از سقف بودجه مانع ثبت تراکنش نمی‌شود.',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

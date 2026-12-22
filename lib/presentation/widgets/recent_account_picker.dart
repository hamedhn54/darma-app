import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'darma_formatters.dart';

/// Searchable, grouped financial-account picker with persistent recent choices.
class RecentAccountPicker extends StatefulWidget {
  const RecentAccountPicker({
    super.key,
    required this.accounts,
    required this.selectedId,
    required this.label,
    required this.onChanged,
    this.allowAll = false,
    this.onAllSelected,
    this.allLabel = 'همه حساب‌ها',
  });

  final List<Map<String, Object?>> accounts;
  final int? selectedId;
  final String label;
  final ValueChanged<int> onChanged;
  final bool allowAll;
  final VoidCallback? onAllSelected;
  final String allLabel;

  @override
  State<RecentAccountPicker> createState() => _RecentAccountPickerState();
}

class _RecentAccountPickerState extends State<RecentAccountPicker> {
  static const _recentKey = 'recent_financial_account_ids_v1';

  Future<List<int>> _recentIds() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs
            .getStringList(_recentKey)
            ?.map(int.tryParse)
            .whereType<int>()
            .toList() ??
        [];
  }

  Future<void> _remember(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_recentKey) ?? [];
    ids.remove(id.toString());
    ids.insert(0, id.toString());
    await prefs.setStringList(_recentKey, ids.take(10).toList());
  }

  String _balance(Object? value) =>
      formatPersianNumber((value as num?)?.toInt() ?? 0);

  Future<void> _openPicker() async {
    final recent = await _recentIds();
    if (!mounted) return;
    final search = TextEditingController();
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final query = search.text.trim().toLowerCase();
          final filtered = widget.accounts.where((account) {
            if (query.isEmpty) return true;
            final fields = [
              account['name'],
              account['bank_name'],
              account['parent_name'],
            ].whereType<Object>().join(' ').toLowerCase();
            return fields.contains(query);
          }).toList();
          final byId = {
            for (final account in widget.accounts)
              account['id'] as int: account,
          };
          final recentAccounts = recent
              .where((id) => byId.containsKey(id))
              .map((id) => byId[id]!)
              .where((account) {
            if (query.isEmpty) return true;
            final fields = [
              account['name'],
              account['bank_name'],
              account['parent_name'],
            ].whereType<Object>().join(' ').toLowerCase();
            return fields.contains(query);
          }).take(4).toList();
          final groups = <String, List<Map<String, Object?>>>{};
          for (final account in filtered) {
            final group = account['parent_name'] as String? ?? 'سایر حساب‌ها';
            groups.putIfAbsent(group, () => []).add(account);
          }
          final groupNames = groups.keys.toList()..sort();
          return Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: SizedBox(
                  height: MediaQuery.of(sheetContext).size.height * .76,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(widget.label,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: search,
                        autofocus: false,
                        onChanged: (_) => setSheet(() {}),
                        decoration: InputDecoration(
                          hintText: 'جستجوی نام حساب، بانک یا معین',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    search.clear();
                                    setSheet(() {});
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView(
                          children: [
                            if (widget.allowAll)
                              ListTile(
                                leading: const Icon(Icons.all_inclusive_rounded),
                                title: Text(widget.allLabel,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                trailing: widget.selectedId == null
                                    ? Icon(Icons.check_circle,
                                        color: Theme.of(sheetContext)
                                            .colorScheme
                                            .primary)
                                    : null,
                                onTap: () => Navigator.pop(sheetContext, -1),
                              ),
                            if (recentAccounts.isNotEmpty) ...[
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 7),
                                child: Text('انتخاب‌های اخیر',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900)),
                              ),
                              SizedBox(
                                height: 68,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (var index = 0;
                                          index < recentAccounts.length;
                                          index++)
                                        Padding(
                                          padding: EdgeInsets.only(
                                            left: index == 0 ? 0 : 8,
                                          ),
                                          child: SizedBox(
                                            width: 154,
                                            child: Builder(
                                              builder: (context) {
                                                final account = recentAccounts[index];
                                                final selected = account['id'] == widget.selectedId;
                                                final bank = (account['bank_name'] as String?)?.trim();
                                                return Card(
                                                  margin: EdgeInsets.zero,
                                                  child: InkWell(
                                                    borderRadius: BorderRadius.circular(16),
                                                    onTap: () => Navigator.pop(sheetContext, account['id'] as int),
                                                    child: Padding(
                                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                                                      child: Row(
                                                        children: [
                                                          Icon(Icons.history_rounded, size: 17,
                                                              color: selected ? Theme.of(sheetContext).colorScheme.primary : null),
                                                          const SizedBox(width: 8),
                                                          Expanded(
                                                            child: Column(
                                                              mainAxisAlignment: MainAxisAlignment.center,
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              children: [
                                                                Text(account['name'] as String,
                                                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 10)),
                                                                if (bank != null && bank.isNotEmpty)
                                                                  Text(bank,
                                                                      maxLines: 1, overflow: TextOverflow.ellipsis,
                                                                      style: TextStyle(fontSize: 9, color: Theme.of(sheetContext).colorScheme.onSurfaceVariant)),
                                                                Text('مانده ${_balance(account['balance'])} ریال',
                                                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                                                    style: const TextStyle(fontSize: 8)),
                                                              ],
                                                            ),
                                                          ),
                                                          if (selected)
                                                            Icon(Icons.check_circle, size: 17,
                                                                color: Theme.of(sheetContext).colorScheme.primary),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(height: 20),
                            ],
                            if (groupNames.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: Text('حسابی پیدا نشد')),
                              ),
                            for (final group in groupNames)
                              Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: ExpansionTile(
                                  key: PageStorageKey(
                                      'financial-account-group-$group'),
                                  initiallyExpanded: query.isNotEmpty ||
                                      groups[group]!.any(
                                          (a) => a['id'] == widget.selectedId),
                                  title: Text(group,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  subtitle:
                                      Text('${groups[group]!.length} حساب'),
                                  children: [
                                    for (final account in groups[group]!)
                                      _accountTile(account, sheetContext),
                                  ],
                                ),
                              ),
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
    search.dispose();
    if (selected == null || !mounted) return;
    if (selected == -1) {
      widget.onAllSelected?.call();
      return;
    }
    await _remember(selected);
    if (mounted) widget.onChanged(selected);
  }

  Widget _accountTile(
    Map<String, Object?> account,
    BuildContext sheetContext, {
    bool recent = false,
  }) {
    final id = account['id'] as int;
    final bank = (account['bank_name'] as String?)?.trim();
    final balance = _balance(account['balance']);
    final selected = id == widget.selectedId;
    return ListTile(
      dense: true,
      leading: Icon(
        recent ? Icons.history_rounded : Icons.account_balance_wallet_outlined,
        color: selected ? Theme.of(sheetContext).colorScheme.primary : null,
      ),
      title: Text(account['name'] as String,
          style: TextStyle(
              fontWeight: selected ? FontWeight.w900 : FontWeight.w600)),
      subtitle: Text([
        if (bank != null && bank.isNotEmpty) bank,
        'مانده $balance ریال',
      ].join(' • ')),
      trailing: selected
          ? Icon(Icons.check_circle,
              color: Theme.of(sheetContext).colorScheme.primary)
          : null,
      onTap: () => Navigator.pop(sheetContext, id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.accounts.firstWhere(
      (a) => a['id'] == widget.selectedId,
      orElse: () => const <String, Object?>{},
    );
    final bank = account['bank_name'] as String?;
    final balance = _balance(account['balance']);
    final hasAccount = account.isNotEmpty;
    final selectingAll = widget.allowAll && widget.selectedId == null;
    final displayName = selectingAll
        ? widget.allLabel
        : account['name'] as String? ?? 'انتخاب حساب';
    final accountDetails = selectingAll
        ? 'شامل همه حساب‌ها'
        : hasAccount
            ? [
                if (bank != null && bank.isNotEmpty) bank,
                'مانده $balance ریال',
              ].join(' • ')
            : 'برای ادامه حسابی انتخاب کنید';
    return InkWell(
      onTap: _openPicker,
      borderRadius: BorderRadius.circular(15),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: widget.label,
          suffixIcon: const Icon(Icons.unfold_more_rounded),
        ),
        child: Row(
          children: [
            const Icon(Icons.account_balance_wallet_outlined, size: 19),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(displayName,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(
                    accountDetails,
                    style: TextStyle(
                      fontSize: 10,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

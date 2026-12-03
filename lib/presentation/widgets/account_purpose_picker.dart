import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountPurposePicker extends StatefulWidget {
  const AccountPurposePicker({
    super.key,
    required this.accounts,
    required this.selectedId,
    required this.label,
    required this.onChanged,
  });

  final List<Map<String, Object?>> accounts;
  final int? selectedId;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  State<AccountPurposePicker> createState() => AccountPurposePickerState();
}

class AccountPurposePickerState extends State<AccountPurposePicker> {
  static const _recentKey = 'darma_recent_purpose_account_ids_v1';

  Future<void> _openPicker() async {
    final prefs = await SharedPreferences.getInstance();
    final recentIds = prefs
            .getStringList(_recentKey)
            ?.map(int.tryParse)
            .whereType<int>()
            .toList() ??
        [];
    if (!mounted) return;
    final search = TextEditingController();
    final byId = {
      for (final account in widget.accounts)
        account['id'] as int: account,
    };
    final mains = widget.accounts
        .where((a) => a['parent_id'] == a['root_id'])
        .toList()
      ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    final detailsByMain = <int, List<Map<String, Object?>>>{};
    for (final account in widget.accounts) {
      final parentId = account['parent_id'] as int?;
      if (parentId != null && parentId != account['root_id']) {
        detailsByMain.putIfAbsent(parentId, () => []).add(account);
      }
    }
    for (final items in detailsByMain.values) {
      items.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    }

    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final query = search.text.trim().toLowerCase();
          bool matches(Map<String, Object?> account) =>
              (account['name'] as String? ?? '').toLowerCase().contains(query);
          final recent = recentIds
              .where(byId.containsKey)
              .map((id) => byId[id]!)
              .where(matches)
              .toList();
          final visibleMains = mains.where((main) {
            if (query.isEmpty || matches(main)) return true;
            return (detailsByMain[main['id']] ?? []).any(matches);
          }).toList();

          Widget accountTile(Map<String, Object?> account, {bool detail = false}) {
            final id = account['id'] as int;
            final isSelected = widget.selectedId == id;
            return ListTile(
              dense: true,
              contentPadding: EdgeInsetsDirectional.only(
                start: detail ? 34 : 12,
                end: 12,
              ),
              leading: Icon(
                detail ? Icons.subdirectory_arrow_left_rounded : Icons.folder_outlined,
                size: 19,
              ),
              title: Text(account['name'] as String),
              trailing: isSelected
                  ? Icon(Icons.check_circle, color: Theme.of(sheetContext).colorScheme.primary)
                  : null,
              onTap: () => Navigator.pop(sheetContext, id),
            );
          }

          return Directionality(
            textDirection: ui.TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16, 8, 16, MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: SizedBox(
                  height: MediaQuery.of(sheetContext).size.height * .76,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(widget.label,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: search,
                        autofocus: true,
                        onChanged: (_) => setSheet(() {}),
                        decoration: InputDecoration(
                          hintText: 'جستجوی معین یا تفصیلی',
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
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView(
                          children: [
                            if (recent.isNotEmpty) ...[
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 7),
                                child: Text('انتخاب‌های اخیر',
                                    style: TextStyle(fontWeight: FontWeight.w900)),
                              ),
                              for (final account in recent)
                                accountTile(
                                  account,
                                  detail: account['parent_id'] != account['root_id'],
                                ),
                              const Divider(height: 20),
                            ],
                            if (visibleMains.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: Text('حسابی پیدا نشد')),
                              ),
                            for (final main in visibleMains)
                              Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: ExpansionTile(
                                  initiallyExpanded: query.isNotEmpty ||
                                      widget.selectedId == main['id'],
                                  title: Text(main['name'] as String,
                                      style: const TextStyle(fontWeight: FontWeight.w800)),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'انتخاب این معین',
                                        onPressed: () => Navigator.pop(
                                            sheetContext, main['id'] as int),
                                        icon: const Icon(Icons.check_circle_outline),
                                      ),
                                      const Icon(Icons.expand_more),
                                    ],
                                  ),
                                  children: [
                                    for (final detail in (detailsByMain[main['id']] ?? [])
                                        .where((a) => query.isEmpty || matches(a)))
                                      accountTile(detail, detail: true),
                                    if ((detailsByMain[main['id']] ?? []).isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.all(10),
                                        child: Text('زیرحساب تفصیلی تعریف نشده است',
                                            style: TextStyle(fontSize: 11, color: Colors.grey)),
                                      ),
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
    recentIds.remove(selected);
    recentIds.insert(0, selected);
    await prefs.setStringList(_recentKey, recentIds.take(8).map((id) => id.toString()).toList());
    widget.onChanged(selected);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.accounts.where((a) => a['id'] == widget.selectedId);
    final account = selected.isEmpty ? null : selected.first;
    final parent = widget.accounts.where(
      (a) => account != null && a['id'] == account['parent_id'],
    );
    final label = account == null
        ? 'انتخاب سرفصل'
        : [
            if (account['parent_id'] != account['root_id'] && parent.isNotEmpty)
              parent.first['name'] as String,
            account['name'] as String,
          ].join('  /  ');
    return InkWell(
      onTap: _openPicker,
      borderRadius: BorderRadius.circular(15),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: widget.label,
          suffixIcon: const Icon(Icons.account_tree_outlined),
        ),
        child: Row(
          children: [
            const Icon(Icons.folder_open_outlined, size: 19),
            const SizedBox(width: 9),
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}


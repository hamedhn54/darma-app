import 'package:flutter/material.dart';
import 'widgets/darma_formatters.dart';
import '../data/darma_database.dart';
import 'bank_reconciliation_page.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  static const _types = <String, String>{
    'asset': 'دارایی‌ها',
    'liability': 'بدهی‌ها',
    'income': 'درآمدها',
    'expense': 'هزینه‌ها',
  };

  static const _icons = <String, IconData>{
    'asset': Icons.account_balance_wallet_outlined,
    'liability': Icons.credit_card_outlined,
    'income': Icons.trending_up_rounded,
    'expense': Icons.trending_down_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('تعاریف و حساب‌ها')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(
                colors: [
                  scheme.primary,
                  scheme.secondary,
                  scheme.primary.withValues(alpha: .82),
                ],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: .18),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.account_tree_rounded, color: Colors.white, size: 30),
                SizedBox(height: 18),
                Text('ساختار مالی شما',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                SizedBox(height: 5),
                Text('مدیریت حساب‌ها و سرفصل‌ها',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900)),
                SizedBox(height: 8),
                Text(
                    'حساب‌های کل، معین و تفصیلی را از این بخش سازمان‌دهی کنید.',
                    style: TextStyle(color: Colors.white70, height: 1.6)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text('سرفصل‌های اصلی',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          for (final entry in _types.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: Material(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(21),
                child: InkWell(
                  borderRadius: BorderRadius.circular(21),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          AccountGroupPage(type: entry.key, title: entry.value),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 17, vertical: 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(
                          color: scheme.outline.withValues(alpha: .55)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          alignment: Alignment.center,
                          child: Icon(_icons[entry.key],
                              color: scheme.primary, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(entry.value,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15)),
                              const SizedBox(height: 4),
                              Text('مدیریت حساب‌های معین و تفصیلی',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                          color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_back_ios_new_rounded,
                            size: 16, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AccountGroupPage extends StatefulWidget {
  const AccountGroupPage({super.key, required this.type, required this.title});
  final String type;
  final String title;

  @override
  State<AccountGroupPage> createState() => _AccountGroupPageState();
}

class _AccountGroupPageState extends State<AccountGroupPage> {
  List<Map<String, Object?>> _accounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await DarmaDatabase.instance.getAccountSummaries();
    if (!mounted) return;
    setState(() {
      _accounts = rows.where((a) => a['type'] == widget.type).toList();
      _loading = false;
    });
  }

  List<Map<String, Object?>> get _mainAccounts {
    return _accounts.where((a) => a['parent_id'] == a['root_id']).toList();
  }

  List<Map<String, Object?>> _detailsOf(int id) {
    return _accounts.where((a) => a['parent_id'] == id).toList();
  }

  String _errorText(Object error) => error
      .toString()
      .replaceFirst('Bad state: ', '')
      .replaceFirst('Exception: ', '');

  int? _parseInteger(String raw) => int.tryParse(normalizeDigits(raw).replaceAll(RegExp(r'[^0-9-]'), ''));

  void _message(String message) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _nameDialog({String? initial, required String title}) async {
    final controller = TextEditingController(text: initial ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(labelText: 'نام حساب'),
          onSubmitted: (_) =>
              Navigator.pop(dialogContext, controller.text.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.trim().isEmpty) return null;
    return result.trim();
  }

  Future<void> _addMain() async {
    final name = await _nameDialog(title: 'معین جدید');
    if (name == null) return;
    try {
      await DarmaDatabase.instance.createAccount(name: name, type: widget.type);
      await _load();
    } catch (error) {
      _message(_errorText(error));
    }
  }

  Future<void> _addDetail(int parentId) async {
    if (widget.type != 'asset') {
      final name = await _nameDialog(title: 'تفصیلی جدید');
      if (name == null) return;
      try {
        await DarmaDatabase.instance.createAccount(
          name: name,
          type: widget.type,
          parentId: parentId,
        );
        await _load();
      } catch (error) {
        _message(_errorText(error));
      }
      return;
    }

    final name = TextEditingController();
    final bank = TextEditingController();
    final card = TextEditingController();
    final opening = TextEditingController(text: '0');
    String kind = 'bank';
    final formKey = GlobalKey<FormState>();
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 8, 20, MediaQuery.of(sheetContext).viewInsets.bottom + 24),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('حساب مالی جدید',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: kind,
                      decoration: const InputDecoration(
                          labelText: 'نوع حساب مالی',
                          border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(
                            value: 'bank', child: Text('حساب بانکی')),
                        DropdownMenuItem(
                            value: 'cash', child: Text('صندوق / وجه نقد')),
                        DropdownMenuItem(
                            value: 'wallet', child: Text('کیف پول الکترونیکی')),
                        DropdownMenuItem(
                            value: 'other', child: Text('سایر دارایی نقدی')),
                      ],
                      onChanged: (value) =>
                          setSheet(() => kind = value ?? 'bank'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                          labelText: 'نام حساب (مثلاً حساب ملت اصلی)',
                          border: OutlineInputBorder()),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'نام حساب را وارد کنید'
                              : null,
                    ),
                    if (kind == 'bank') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: bank,
                        decoration: const InputDecoration(
                            labelText: 'نام بانک',
                            border: OutlineInputBorder()),
                        validator: (value) => kind == 'bank' &&
                                (value == null || value.trim().isEmpty)
                            ? 'نام بانک را وارد کنید'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: card,
                        keyboardType: TextInputType.number,
                      inputFormatters: [PersianDigitsInputFormatter()],
                        decoration: const InputDecoration(
                            labelText: 'شماره کارت (اختیاری)',
                            border: OutlineInputBorder()),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: opening,
                      keyboardType: TextInputType.number,
                      inputFormatters: [PersianAmountInputFormatter()],
                      decoration: const InputDecoration(
                          labelText: 'موجودی اولیه به ریال',
                          helperText:
                              'در صورت نداشتن موجودی اولیه، صفر وارد کنید.',
                          border: OutlineInputBorder()),
                      validator: (value) {
                        final parsed = _parseInteger(value ?? '');
                        return parsed == null || parsed < 0
                            ? 'موجودی اولیه معتبر وارد کنید'
                            : null;
                      },
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () async {
                        if (!formKey.currentState!.validate()) return;
                        try {
                          final openingValue = _parseInteger(opening.text)!;
                          await DarmaDatabase.instance.createAccount(
                            name: name.text.trim(),
                            type: widget.type,
                            parentId: parentId,
                            accountKind: kind,
                            bankName: kind == 'bank' ? bank.text.trim() : null,
                            cardNumber:
                                kind == 'bank' && card.text.trim().isNotEmpty
                                    ? card.text.trim()
                                    : null,
                            openingBalance: openingValue,
                          );
                          if (sheetContext.mounted)
                            Navigator.pop(sheetContext, true);
                        } catch (error) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              SnackBar(content: Text(_errorText(error))),
                            );
                          }
                        }
                      },
                      child: const Text('ثبت حساب مالی'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    name.dispose();
    bank.dispose();
    card.dispose();
    opening.dispose();
    if (result == true) await _load();
  }

  Future<void> _editFinancialAccount(Map<String, Object?> account) async {
    final name = TextEditingController(text: account['name'] as String? ?? '');
    final bank =
        TextEditingController(text: account['bank_name'] as String? ?? '');
    final card =
        TextEditingController(text: account['card_number'] as String? ?? '');
    final opening = TextEditingController(
      text: formatPersianNumber((account['opening_balance'] as num?)?.toInt() ?? 0),
    );
    String kind = account['account_kind'] as String? ?? 'bank';
    final hasEntries = ((account['entry_count'] as num?)?.toInt() ?? 0) > 0;
    final formKey = GlobalKey<FormState>();
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 8, 20, MediaQuery.of(sheetContext).viewInsets.bottom + 24),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('ویرایش حساب مالی',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: kind,
                      decoration: const InputDecoration(
                          labelText: 'نوع حساب مالی',
                          border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(
                            value: 'bank', child: Text('حساب بانکی')),
                        DropdownMenuItem(
                            value: 'cash', child: Text('صندوق / وجه نقد')),
                        DropdownMenuItem(
                            value: 'wallet', child: Text('کیف پول الکترونیکی')),
                        DropdownMenuItem(
                            value: 'other', child: Text('سایر دارایی نقدی')),
                      ],
                      onChanged: (value) =>
                          setSheet(() => kind = value ?? 'bank'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                          labelText: 'نام حساب', border: OutlineInputBorder()),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'نام حساب را وارد کنید'
                              : null,
                    ),
                    if (kind == 'bank') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: bank,
                        decoration: const InputDecoration(
                            labelText: 'نام بانک',
                            border: OutlineInputBorder()),
                        validator: (value) => kind == 'bank' &&
                                (value == null || value.trim().isEmpty)
                            ? 'نام بانک را وارد کنید'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: card,
                        keyboardType: TextInputType.number,
                      inputFormatters: [PersianDigitsInputFormatter()],
                        decoration: const InputDecoration(
                            labelText: 'شماره کارت (اختیاری)',
                            border: OutlineInputBorder()),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: opening,
                      enabled: !hasEntries,
                      keyboardType: TextInputType.number,
                      inputFormatters: [PersianAmountInputFormatter()],
                      decoration: InputDecoration(
                          labelText: 'موجودی اولیه به ریال',
                          helperText: hasEntries
                              ? 'به‌دلیل وجود گردش مالی، موجودی اولیه قفل است. اصلاح مانده از مسیر مغایرت بانکی انجام می‌شود.'
                              : 'مانده افتتاحیه مستقل از گردش‌های ثبت‌شده است و در محاسبه مانده نهایی لحاظ می‌شود.',
                          border: const OutlineInputBorder()),
                      validator: (value) {
                        final parsed = _parseInteger(value ?? '');
                        return parsed == null || parsed < 0
                            ? 'موجودی اولیه معتبر وارد کنید'
                            : null;
                      },
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () async {
                        if (!formKey.currentState!.validate()) return;
                        try {
                          await DarmaDatabase.instance.updateFinancialAccount(
                            id: account['id'] as int,
                            name: name.text.trim(),
                            accountKind: kind,
                            bankName: kind == 'bank' ? bank.text.trim() : null,
                            cardNumber:
                                kind == 'bank' && card.text.trim().isNotEmpty
                                    ? card.text.trim()
                                    : null,
                            openingBalance: _parseInteger(opening.text)!,
                          );
                          if (sheetContext.mounted)
                            Navigator.pop(sheetContext, true);
                        } catch (error) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              SnackBar(content: Text(_errorText(error))),
                            );
                          }
                        }
                      },
                      child: const Text('ذخیره تغییرات'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    name.dispose();
    bank.dispose();
    card.dispose();
    opening.dispose();
    if (result == true) await _load();
  }

  Future<void> _rename(Map<String, Object?> account) async {
    final name = await _nameDialog(
      initial: account['name'] as String,
      title: account['parent_id'] == account['root_id']
          ? 'ویرایش معین'
          : 'ویرایش تفصیلی',
    );
    if (name == null) return;
    try {
      await DarmaDatabase.instance
          .renameAccount(id: account['id'] as int, name: name);
      await _load();
    } catch (error) {
      _message(_errorText(error));
    }
  }

  Future<void> _delete(Map<String, Object?> account) async {
    final isMain = account['parent_id'] == account['root_id'];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isMain ? 'حذف حساب معین' : 'حذف حساب تفصیلی'),
        content: Text(
            '«${account['name']}» حذف شود؟ اگر حساب گردش مالی یا زیرحساب داشته باشد، حذف نخواهد شد.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await DarmaDatabase.instance.deleteAccount(account['id'] as int);
      await _load();
    } catch (error) {
      _message(_errorText(error));
    }
  }

  Widget? _detailSubtitle(Map<String, Object?> account) {
    if (widget.type != 'asset') return null;
    final kind = account['account_kind'] as String?;
    final bank = account['bank_name'] as String?;
    final card = account['card_number'] as String?;
    final balance = (account['balance'] as num?)?.toInt() ?? 0;
    final parts = <String>[];
    if (kind == 'bank' && bank != null && bank.isNotEmpty) parts.add(bank);
    if (kind == 'cash') parts.add('صندوق');
    if (kind == 'wallet') parts.add('کیف پول');
    if (card != null && card.isNotEmpty) {
      parts.add(
          'کارت **** ${card.length > 4 ? card.substring(card.length - 4) : card}');
    }
    parts.add('مانده: ${formatPersianNumber(balance)} ریال');
    return Text(parts.join(' • '));
  }

  Widget _menu(Map<String, Object?> account) {
    final locked = account['is_system'] == 1;
    return PopupMenuButton<String>(
      tooltip: 'مدیریت حساب',
      onSelected: (value) {
        if (value == 'edit_financial') _editFinancialAccount(account);
        if (value == 'bank_reconciliation') {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => BankReconciliationPage(
              accountId: account['id'] as int,
              accountName: account['name'] as String,
            ),
          )).then((_) => _load());
        }
        if (value == 'rename') _rename(account);
        if (value == 'delete') _delete(account);
      },
      itemBuilder: (_) => [
        if (widget.type == 'asset' &&
            account['parent_id'] != account['root_id'] &&
            (account['account_kind'] != null ||
                account['name'] == 'کیف پول نقدی' ||
                account['name'] == 'حساب بانکی' ||
                account['name'] == 'کیف پول الکترونیکی'))
          const PopupMenuItem(
            value: 'edit_financial',
            child: Text('ویرایش اطلاعات حساب'),
          ),
        if (widget.type == 'asset' && account['account_kind'] == 'bank')
          const PopupMenuItem(
            value: 'bank_reconciliation',
            child: Text('مغایرت بانکی'),
          ),
        const PopupMenuItem(value: 'rename', child: Text('ویرایش نام')),
        PopupMenuItem(
          value: 'delete',
          enabled: !locked,
          child: const Text('حذف'),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(locked ? Icons.lock_outline : Icons.more_vert),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mains = _mainAccounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addMain,
        icon: const Icon(Icons.add),
        label: const Text('معین جدید'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .16),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.account_tree_rounded,
                            color: Theme.of(context).colorScheme.primary,
                            size: 25),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('حساب‌های معین',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w900)),
                              const SizedBox(height: 3),
                              Text('${mains.length} سرفصل معین تعریف‌شده',
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (mains.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child:
                          Center(child: Text('هنوز حساب معینی ثبت نشده است.')),
                    ),
                  for (final main in mains)
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ExpansionTile(
                        key: PageStorageKey('account-${main['id']}'),
                        leading: const CircleAvatar(
                            child: Icon(Icons.account_tree_outlined)),
                        title: Text(main['name'] as String,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            '${_detailsOf(main['id'] as int).length} تفصیلی'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'افزودن تفصیلی',
                              onPressed: () => _addDetail(main['id'] as int),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                            _menu(main),
                            const Icon(Icons.expand_more),
                          ],
                        ),
                        children: [
                          for (final detail in _detailsOf(main['id'] as int))
                            ListTile(
                              contentPadding: const EdgeInsetsDirectional.only(
                                  start: 54, end: 12),
                              leading: const Icon(
                                  Icons.subdirectory_arrow_left_rounded,
                                  size: 20),
                              title: Text(detail['name'] as String),
                              subtitle: _detailSubtitle(detail),
                              trailing: _menu(detail),
                            ),
                          if (_detailsOf(main['id'] as int).isEmpty)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                              child: Text(
                                  'برای این معین هنوز تفصیلی ثبت نشده است.'),
                            ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              onPressed: () => _addDetail(main['id'] as int),
                              icon: const Icon(Icons.add),
                              label: const Text('افزودن تفصیلی'),
                            ),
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

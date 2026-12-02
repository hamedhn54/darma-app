import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'widgets/darma_formatters.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import '../services/loan_notification_service.dart';

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key});

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  final _money = NumberFormat('#,###', 'en_US');
  final _search = TextEditingController();
  List<Map<String, Object?>> _people = [];
  bool _loading = true;
  bool _includeInactive = false;

  @override
  void initState() {
    super.initState();
    _load();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await DarmaDatabase.instance
        .getPeople(includeInactive: _includeInactive);
    await LoanNotificationService.instance.syncAllReminders();
    if (!mounted) return;
    setState(() {
      _people = rows;
      _loading = false;
    });
  }

  String _digits(String value) => value
      .replaceAll('0', '۰')
      .replaceAll('1', '۱')
      .replaceAll('2', '۲')
      .replaceAll('3', '۳')
      .replaceAll('4', '۴')
      .replaceAll('5', '۵')
      .replaceAll('6', '۶')
      .replaceAll('7', '۷')
      .replaceAll('8', '۸')
      .replaceAll('9', '۹');

  String _amount(Object? value) =>
      _digits(_money.format((value as num?)?.toInt() ?? 0));

  String _dateLabel(DateTime? value) {
    if (value == null) return 'بدون سررسید';
    final date = Jalali.fromDateTime(value);
    return '${_digits(date.year.toString())}/'
        '${_digits(date.month.toString().padLeft(2, '0'))}/'
        '${_digits(date.day.toString().padLeft(2, '0'))}';
  }

  String _dateTimeLabel(Object? value) {
    if (value == null) return 'تاریخ نامشخص';
    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return 'تاریخ نامشخص';
    final date = Jalali.fromDateTime(parsed.toLocal());
    final dateText = _dateLabel(date.toDateTime());
    final timeText = '${_digits(date.hour.toString().padLeft(2, '0'))}:'
        '${_digits(date.minute.toString().padLeft(2, '0'))}';
    return '$dateText • $timeText';
  }

  Future<DateTime?> _pickDate(
    BuildContext context, {
    required DateTime initialDate,
  }) {
    return showDarmaJalaliDatePicker(context, initialDate: initialDate);
  }

  Widget _dateField({
    required String label,
    required DateTime? value,
    required VoidCallback onTap,
    required IconData icon,
    bool optional = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: scheme.primary),
          suffixIcon: optional
              ? Icon(Icons.expand_more_rounded, color: scheme.onSurfaceVariant)
              : const Icon(Icons.calendar_month_rounded),
        ),
        child: Text(
          value == null ? 'انتخاب نشده' : _dateLabel(value),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: value == null ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _formIntro({
    required IconData icon,
    required String title,
    required String subtitle,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: .22)),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            accent.withValues(alpha: .13),
            scheme.surfaceContainerHighest.withValues(alpha: .48),
          ],
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: accent, size: 23),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    )),
                const SizedBox(height: 3),
                Text(subtitle,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                      height: 1.5,
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editPerson({Map<String, Object?>? person}) async {
    final name =
        TextEditingController(text: person?['full_name'] as String? ?? '');
    final phone =
        TextEditingController(text: person?['phone'] as String? ?? '');
    final note = TextEditingController(text: person?['note'] as String? ?? '');
    final openingAmount = TextEditingController();
    var openingDirection = 'receivable';
    final key = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
          contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
          actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          title: Row(children: [
            Icon(Icons.person_add_alt_1_rounded,
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 10),
            Text(person == null ? 'افزودن شخص' : 'ویرایش اطلاعات شخص'),
          ]),
          content: SizedBox(
            width: 440,
            child: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _formIntro(
                    icon: Icons.contacts_rounded,
                    title: 'اطلاعات طرف‌حساب',
                    subtitle: 'اطلاعات تماس و مشخصات شخص را ثبت کنید.',
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: name,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'نام و نام خانوادگی',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'نام شخص را وارد کنید'
                        : null,
                  ),
                  const SizedBox(height: 13),
                  TextFormField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [PersianDigitsInputFormatter()],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'شماره تماس',
                      hintText: 'اختیاری',
                      prefixIcon: Icon(Icons.phone_rounded),
                    ),
                  ),
                  const SizedBox(height: 13),
                  if (person == null) ...[
                    const SizedBox(height: 13),
                    DropdownButtonFormField<String>(
                      initialValue: openingDirection,
                      decoration: const InputDecoration(
                        labelText: 'وضعیت مانده افتتاحیه',
                        prefixIcon: Icon(Icons.swap_horiz_rounded),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'receivable',
                          child: Text('مانده طلب از شخص'),
                        ),
                        DropdownMenuItem(
                          value: 'payable',
                          child: Text('مانده بدهی به شخص'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) openingDirection = value;
                      },
                    ),
                    const SizedBox(height: 13),
                    DarmaNumericField(
                      controller: openingAmount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [PersianAmountInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'مبلغ مانده افتتاحیه (ریال)',
                        hintText: 'اختیاری؛ صفر یعنی بدون مانده',
                        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                      ),
                      validator: (value) {
                        final digits = (value ?? '')
                            .replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'), '');
                        if (digits.isEmpty) return null;
                        final normalized = digits
                            .replaceAll('۰', '0')
                            .replaceAll('۱', '1')
                            .replaceAll('۲', '2')
                            .replaceAll('۳', '3')
                            .replaceAll('۴', '4')
                            .replaceAll('۵', '5')
                            .replaceAll('۶', '6')
                            .replaceAll('۷', '7')
                            .replaceAll('۸', '8')
                            .replaceAll('۹', '9')
                            .replaceAll('٠', '0')
                            .replaceAll('١', '1')
                            .replaceAll('٢', '2')
                            .replaceAll('٣', '3')
                            .replaceAll('٤', '4')
                            .replaceAll('٥', '5')
                            .replaceAll('٦', '6')
                            .replaceAll('٧', '7')
                            .replaceAll('٨', '8')
                            .replaceAll('٩', '9');
                        if (int.tryParse(normalized) == null) {
                          return 'مبلغ معتبر وارد کنید';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 13),
                  TextFormField(
                    controller: note,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'یادداشت',
                      hintText: 'توضیحات تکمیلی (اختیاری)',
                      alignLabelWithHint: true,
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton.icon(
              onPressed: () async {
                if (!key.currentState!.validate()) return;
                try {
                  if (person == null) {
                    final normalizedOpening = openingAmount.text
                        .replaceAll(',', '')
                        .replaceAll('٬', '')
                        .replaceAll('۰', '0')
                        .replaceAll('۱', '1')
                        .replaceAll('۲', '2')
                        .replaceAll('۳', '3')
                        .replaceAll('۴', '4')
                        .replaceAll('۵', '5')
                        .replaceAll('۶', '6')
                        .replaceAll('۷', '7')
                        .replaceAll('۸', '8')
                        .replaceAll('۹', '9')
                        .replaceAll('٠', '0')
                        .replaceAll('١', '1')
                        .replaceAll('٢', '2')
                        .replaceAll('٣', '3')
                        .replaceAll('٤', '4')
                        .replaceAll('٥', '5')
                        .replaceAll('٦', '6')
                        .replaceAll('٧', '7')
                        .replaceAll('٨', '8')
                        .replaceAll('٩', '9');
                    await DarmaDatabase.instance.createPerson(
                      fullName: name.text,
                      phone: phone.text,
                      note: note.text,
                      openingBalance: int.tryParse(normalizedOpening) ?? 0,
                      openingDirection: openingDirection,
                    );
                  } else {
                    await DarmaDatabase.instance.updatePerson(
                      personId: person['id'] as int,
                      fullName: name.text,
                      phone: phone.text,
                      note: note.text,
                    );
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text(error.toString())),
                    );
                  }
                }
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('ذخیره اطلاعات'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    phone.dispose();
    note.dispose();
    openingAmount.dispose();
    if (result == true) await _load();
  }

  Future<void> _toggleActive(Map<String, Object?> person) async {
    final active = (person['is_active'] as num).toInt() == 1;
    await DarmaDatabase.instance.setPersonActive(
      personId: person['id'] as int,
      isActive: !active,
    );
    await _load();
  }

  Future<void> _deletePerson(Map<String, Object?> person) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف شخص'),
          content: Text(
              '«${person['full_name']}» حذف شود؟ این عملیات فقط برای اشخاص بدون سابقه مالی مجاز است.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await DarmaDatabase.instance.deletePerson(person['id'] as int);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', ''))),
      );
    }
  }

  Future<void> _settleCounterpartyItem(Map<String, Object?> item) async {
    final rows = await DarmaDatabase.instance.getTransactionAccounts('asset');
    final accounts =
        rows.where((a) => (a['child_count'] as num?)?.toInt() == 0).toList();
    if (accounts.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('حساب نقدی یا بانکی تعریف نشده است.'),
        ));
      }
      return;
    }

    final isReceivable = item['direction'] == 'receivable';
    final amount = TextEditingController(
      text: formatPersianNumber((item['remaining_amount'] as num).toInt()),
    );
    final note = TextEditingController();
    int selected = accounts.first['id'] as int;
    DateTime settlementDate = DateTime.now();
    final key = GlobalKey<FormState>();
    final accent = isReceivable ? Colors.teal : Colors.deepOrange;
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: ui.TextDirection.rtl,
          child: AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
            contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
            actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            title: Row(children: [
              Icon(
                  isReceivable
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  color: accent),
              const SizedBox(width: 10),
              Text(isReceivable ? 'ثبت دریافت طلب' : 'ثبت پرداخت بدهی'),
            ]),
            content: SizedBox(
              width: 460,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _formIntro(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'ثبت عملیات تسویه',
                      subtitle: 'مبلغ را تا سقف مانده پرونده وارد کنید.',
                      color: accent,
                    ),
                    const SizedBox(height: 15),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(16),
                        border:
                            Border.all(color: accent.withValues(alpha: .22)),
                      ),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('مانده قابل تسویه',
                                style: TextStyle(
                                    color: accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 5),
                            Text(
                                '${_amount((item['remaining_amount'] as num).toInt())} ریال',
                                style: const TextStyle(
                                    fontSize: 20, fontWeight: FontWeight.w900)),
                          ]),
                    ),
                    const SizedBox(height: 14),
                    DarmaNumericField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [PersianAmountInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'مبلغ این تسویه',
                        suffixText: 'ریال',
                        prefixIcon: Icon(Icons.payments_outlined),
                      ),
                      validator: (v) {
                        final n = parseLocalizedInteger(v ?? '');
                        final left = (item['remaining_amount'] as num).toInt();
                        return n <= 0 || n > left
                            ? 'مبلغ باید بین ۱ تا مانده پرونده باشد'
                            : null;
                      },
                    ),
                    const SizedBox(height: 13),
                    DropdownButtonFormField<int>(
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'حساب بانکی یا نقدی',
                        prefixIcon: Icon(Icons.account_balance_outlined),
                      ),
                      items: accounts
                          .map((a) => DropdownMenuItem<int>(
                                value: a['id'] as int,
                                child: Text(a['name'] as String,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selected = v);
                      },
                    ),
                    const SizedBox(height: 13),
                    _dateField(
                      label: 'تاریخ تسویه',
                      value: settlementDate,
                      icon: Icons.event_available_rounded,
                      onTap: () async {
                        final picked =
                            await _pickDate(ctx, initialDate: settlementDate);
                        if (picked != null) {
                          setDialogState(() => settlementDate = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 13),
                    TextFormField(
                      controller: note,
                      decoration: const InputDecoration(
                        labelText: 'توضیحات',
                        hintText: 'اختیاری',
                        prefixIcon: Icon(Icons.notes_rounded),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  try {
                    await DarmaDatabase.instance.settleCounterpartyItem(
                      itemId: item['id'] as int,
                      amount: parseLocalizedInteger(amount.text),
                      financialAccountId: selected,
                      settlementDate: settlementDate,
                      note: note.text,
                    );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx)
                          .showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('ثبت تسویه'),
              ),
            ],
          ),
        ),
      ),
    );
    amount.dispose();
    note.dispose();
    if (saved == true) await _load();
  }

  Future<void> _showCounterpartyItems(Map<String, Object?> person) async {
    final rows =
        await DarmaDatabase.instance.getCounterpartyItems(person['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheet).size.height * .72,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('پرونده‌های مالی ${person['full_name'] as String}',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 10),
                    if (rows.isEmpty)
                      const Expanded(
                          child: Center(
                              child: Text('هنوز طلب یا بدهی ثبت نشده است.')))
                    else
                      Expanded(
                          child: ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (ctx, index) {
                          final item = rows[index];
                          final settled = item['status'] == 'settled';
                          final label = item['direction'] == 'receivable'
                              ? 'طلب'
                              : 'بدهی';
                          final status = item['status'] == 'open'
                              ? 'باز'
                              : item['status'] == 'partial'
                                  ? 'تسویه جزئی'
                                  : 'تسویه‌شده';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['title'] as String),
                            subtitle: Text('$label • $status'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                        '${_amount((item['remaining_amount'] as num).toInt())} ریال',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    if (!settled)
                                      TextButton(
                                        onPressed: () {
                                          Navigator.pop(sheet);
                                          _settleCounterpartyItem(item);
                                        },
                                        child: Text(
                                            item['direction'] == 'receivable'
                                                ? 'ثبت دریافت'
                                                : 'ثبت پرداخت'),
                                      ),
                                  ],
                                ),
                                if ((item['settled_amount'] as num?)?.toInt() ==
                                    0)
                                  IconButton(
                                    tooltip: 'حذف پرونده',
                                    icon: const Icon(
                                        Icons.delete_outline_rounded),
                                    onPressed: () => _deleteCounterpartyItem(
                                        item, person, sheet),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'تاریخچه تسویه‌ها',
                                    icon: const Icon(Icons.history_rounded),
                                    onPressed: () =>
                                        _showCounterpartySettlementHistory(
                                            item, person, sheet),
                                  ),
                              ],
                            ),
                            onTap:
                                (item['settled_amount'] as num?)?.toInt() == 0
                                    ? null
                                    : () => _showCounterpartySettlementHistory(
                                        item, person, sheet),
                          );
                        },
                      )),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteCounterpartyItem(
    Map<String, Object?> item,
    Map<String, Object?> person,
    BuildContext parentSheet,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف پرونده طلب/بدهی'),
        content: Text('پرونده «${item['title']}» و سند اولیه آن حذف شود؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('انصراف')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('حذف پرونده')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await DarmaDatabase.instance.deleteCounterpartyItem(item['id'] as int);
      if (parentSheet.mounted) Navigator.pop(parentSheet);
      await _load();
      await _showCounterpartyItems(person);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _showCounterpartySettlementHistory(
    Map<String, Object?> item,
    Map<String, Object?> person,
    BuildContext parentSheet,
  ) async {
    final settlements = await DarmaDatabase.instance
        .getCounterpartySettlements(item['id'] as int);
    if (!mounted) return;
    if (settlements.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('برای این پرونده سابقه تسویه‌ای ثبت نشده است.')),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (historySheet) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              Text('تاریخچه تسویه • ${item['title']}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 16)),
              for (final settlement in settlements)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${_amount(settlement['amount'])} ریال'),
                  subtitle: Text(_dateTimeLabel(settlement['settled_at'])),
                  trailing: IconButton(
                    tooltip: 'حذف تسویه',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: const Text('حذف تسویه'),
                          content: Text(
                              'تسویه به مبلغ ${_amount(settlement['amount'])} ریال حذف شود؟ مبلغ به مانده پرونده بازمی‌گردد.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(dialog, false),
                                child: const Text('انصراف')),
                            FilledButton.tonal(
                                onPressed: () => Navigator.pop(dialog, true),
                                child: const Text('حذف تسویه')),
                          ],
                        ),
                      );
                      if (yes != true) return;
                      try {
                        await DarmaDatabase.instance
                            .deleteCounterpartySettlement(
                                settlement['id'] as int);
                        if (historySheet.mounted) Navigator.pop(historySheet);
                        if (parentSheet.mounted) Navigator.pop(parentSheet);
                        await _load();
                        await _showCounterpartyItems(person);
                      } catch (error) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(error
                                  .toString()
                                  .replaceFirst('Exception: ', ''))),
                        );
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLedger(Map<String, Object?> person) async {
    final rows =
        await DarmaDatabase.instance.getPersonLedger(person['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * .72,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('گردش حساب ${person['full_name']}',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    const Expanded(
                      child: Center(
                        child:
                            Text('هنوز گردش مالی برای این شخص ثبت نشده است.'),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final debit = (row['debit'] as num).toInt();
                          final credit = (row['credit'] as num).toInt();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(row['title'] as String? ?? ''),
                            subtitle: Text(
                              '${row['account_name']}\n${_dateTimeLabel(row['created_at'])}',
                              style: const TextStyle(fontSize: 11, height: 1.6),
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  debit > 0
                                      ? 'بدهکار: ${_amount(debit)}'
                                      : 'بستانکار: ${_amount(credit)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: debit > 0
                                        ? Colors.teal
                                        : Colors.deepOrange,
                                  ),
                                ),
                                const Text('ریال',
                                    style: TextStyle(fontSize: 10)),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _people.where((person) {
      final name = (person['full_name'] as String).toLowerCase();
      final phone = (person['phone'] as String? ?? '').toLowerCase();
      return name.contains(query) || phone.contains(query);
    }).toList();
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('اشخاص و طرف‌حساب‌ها'),
          actions: [
            IconButton(
              tooltip: 'افزودن شخص',
              onPressed: () => _editPerson(),
              icon: const Icon(Icons.person_add_alt_1_rounded),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: LinearGradient(
                    colors: [
                      scheme.primary.withValues(alpha: .18),
                      scheme.surfaceContainerHighest,
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مدیریت اشخاص حقیقی',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text(
                      'اطلاعات تماس و مانده حساب هر شخص در یک فهرست مستقل نگهداری می‌شود.',
                      style: TextStyle(
                          color: scheme.onSurfaceVariant, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'جست‌وجوی نام یا شماره تماس',
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: const Text('نمایش اشخاص غیرفعال'),
                value: _includeInactive,
                onChanged: (value) async {
                  setState(() {
                    _includeInactive = value;
                    _loading = true;
                  });
                  await _load();
                },
              ),
              const SizedBox(height: 4),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    children: [
                      Icon(Icons.people_outline_rounded,
                          size: 46, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      const Text('شخصی ثبت نشده است'),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _editPerson(),
                        icon: const Icon(Icons.add),
                        label: const Text('افزودن اولین شخص'),
                      ),
                    ],
                  ),
                )
              else
                for (final person in visible) _personCard(person),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editPerson(),
          icon: const Icon(Icons.add),
          label: const Text('شخص جدید'),
        ),
      ),
    );
  }

  Widget _personCard(Map<String, Object?> person) {
    final scheme = Theme.of(context).colorScheme;
    final active = (person['is_active'] as num).toInt() == 1;
    final net = (person['net_balance'] as num?)?.toInt() ?? 0;
    final totalReceived = (person['total_received'] as num?)?.toInt() ?? 0;
    final totalPaid = (person['total_paid'] as num?)?.toInt() ?? 0;
    final receivable = (person['receivable_balance'] as num?)?.toInt() ?? 0;
    final payable = (person['payable_balance'] as num?)?.toInt() ?? 0;
    final color = net > 0
        ? Colors.teal
        : net < 0
            ? Colors.deepOrange
            : scheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _showLedger(person),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.primary.withValues(alpha: .12),
                    child: Icon(Icons.person_outline_rounded,
                        color: scheme.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(person['full_name'] as String,
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14)),
                        if ((person['phone'] as String? ?? '').isNotEmpty)
                          Text(person['phone'] as String,
                              style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 11)),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') _editPerson(person: person);
                      if (value == 'toggle') _toggleActive(person);
                      if (value == 'delete') _deletePerson(person);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('ویرایش')),
                      PopupMenuItem(
                        value: 'toggle',
                        child: Text(active ? 'غیرفعال‌سازی' : 'فعال‌سازی'),
                      ),
                      if (receivable == 0 && payable == 0)
                        const PopupMenuItem(
                            value: 'delete', child: Text('حذف')),
                    ],
                  ),
                ],
              ),
              const Divider(height: 22),
              Row(
                children: [
                  const Text('مانده حساب',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text(
                    net > 0
                        ? 'طلب از شخص'
                        : net < 0
                            ? 'بدهی به شخص'
                            : 'بدون مانده',
                    style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 8),
                  Text('${_amount(net.abs())} ریال',
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.w900)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: Text(
                          'کل دریافتی از شخص: ${_amount(totalReceived)} ریال',
                          style: const TextStyle(fontSize: 11))),
                  Expanded(
                      child: Text(
                          'کل پرداختی به شخص: ${_amount(totalPaid)} ریال',
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 11))),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => _showCounterpartyItems(person),
                    icon: const Icon(Icons.receipt_long_rounded, size: 16),
                    label: const Text('سوابق پرونده‌های قدیمی'),
                  ),
                ],
              ),
              if (!active)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Text('غیرفعال',
                        style: TextStyle(fontSize: 10, color: Colors.grey)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

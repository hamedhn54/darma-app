import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';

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

  Future<DateTime?> _pickDate(
    BuildContext context, {
    required DateTime initialDate,
  }) async {
    final initial = Jalali.fromDateTime(initialDate);
    return showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        var month = initial.month;
        var year = initial.year;
        return StatefulBuilder(
          builder: (sheetContext, setSheet) {
            const monthNames = [
              'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
              'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
            ];
            final firstDay = Jalali(year, month, 1).toDateTime();
            final leading = (firstDay.weekday + 1) % 7;
            final monthLength = Jalali(year, month, 1).monthLength;
            final cells = <int?>[
              ...List<int?>.filled(leading, null),
              ...List<int>.generate(monthLength, (i) => i + 1),
            ];
            while (cells.length % 7 != 0) {
              cells.add(null);
            }
            final selected = Jalali.fromDateTime(initialDate);
            final today = Jalali.now();
            return Directionality(
              textDirection: ui.TextDirection.rtl,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            onPressed: () => setSheet(() {
                              if (month == 1) { month = 12; year--; } else { month--; }
                            }),
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                          Text(
                            '${monthNames[month - 1]} ${_digits(year.toString())}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                          ),
                          IconButton(
                            onPressed: () => setSheet(() {
                              if (month == 12) { month = 1; year++; } else { month++; }
                            }),
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']
                            .map((day) => Expanded(
                              child: Center(
                                child: Text(day, style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                )),
                              ),
                            )).toList(),
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cells.length,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 5,
                          crossAxisSpacing: 5,
                        ),
                        itemBuilder: (context, index) {
                          final day = cells[index];
                          if (day == null) return const SizedBox.shrink();
                          final isSelected = selected.year == year &&
                              selected.month == month && selected.day == day;
                          final isToday = today.year == year &&
                              today.month == month && today.day == day;
                          final accent = Theme.of(context).colorScheme.primary;
                          return InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => Navigator.pop(
                              sheetContext, Jalali(year, month, day).toDateTime(),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isSelected ? accent.withValues(alpha: .2) : null,
                                shape: BoxShape.circle,
                                border: isToday ? Border.all(color: accent) : null,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _digits(day.toString()),
                                style: TextStyle(
                                  fontWeight: isSelected || isToday ? FontWeight.w900 : FontWeight.w500,
                                  color: isSelected ? accent : null,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            child: const Text('انصراف'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: () => Navigator.pop(sheetContext, today.toDateTime()),
                            icon: const Icon(Icons.today_rounded, size: 17),
                            label: const Text('امروز'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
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
                Text(title, style: const TextStyle(
                  fontWeight: FontWeight.w900, fontSize: 14,
                )),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(
                  color: scheme.onSurfaceVariant, fontSize: 11, height: 1.5,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editPerson({Map<String, Object?>? person}) async {
    final name = TextEditingController(text: person?['full_name'] as String? ?? '');
    final phone = TextEditingController(text: person?['phone'] as String? ?? '');
    final note = TextEditingController(text: person?['note'] as String? ?? '');
    final openingAmount = TextEditingController();
    var openingDirection = 'receivable';
    final key = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
          contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
          actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          title: Row(children: [
            Icon(Icons.person_add_alt_1_rounded, color: Theme.of(context).colorScheme.primary),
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
                        ? 'نام شخص را وارد کنید' : null,
                  ),
                  const SizedBox(height: 13),
                  TextFormField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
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
                      value: openingDirection,
                      decoration: const InputDecoration(
                        labelText: 'وضعیت مانده افتتاحیه',
                        prefixIcon: Icon(Icons.swap_horiz_rounded),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'receivable',
                          child: Text('شخص به ما بدهکار است'),
                        ),
                        DropdownMenuItem(
                          value: 'payable',
                          child: Text('ما به شخص بدهکاریم'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) openingDirection = value;
                      },
                    ),
                    const SizedBox(height: 13),
                    TextFormField(
                      controller: openingAmount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'مبلغ مانده افتتاحیه (ریال)',
                        hintText: 'اختیاری؛ صفر یعنی بدون مانده',
                        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                      ),
                      validator: (value) {
                        final digits = (value ?? '').replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'), '');
                        if (digits.isEmpty) return null;
                        final normalized = digits
                            .replaceAll('۰','0').replaceAll('۱','1')
                            .replaceAll('۲','2').replaceAll('۳','3')
                            .replaceAll('۴','4').replaceAll('۵','5')
                            .replaceAll('۶','6').replaceAll('۷','7')
                            .replaceAll('۸','8').replaceAll('۹','9')
                            .replaceAll('٠','0').replaceAll('١','1')
                            .replaceAll('٢','2').replaceAll('٣','3')
                            .replaceAll('٤','4').replaceAll('٥','5')
                            .replaceAll('٦','6').replaceAll('٧','7')
                            .replaceAll('٨','8').replaceAll('٩','9');
                        if (int.tryParse(normalized) == null) return 'مبلغ معتبر وارد کنید';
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
                        .replaceAll('۰','0').replaceAll('۱','1')
                        .replaceAll('۲','2').replaceAll('۳','3')
                        .replaceAll('۴','4').replaceAll('۵','5')
                        .replaceAll('۶','6').replaceAll('۷','7')
                        .replaceAll('۸','8').replaceAll('۹','9')
                        .replaceAll('٠','0').replaceAll('١','1')
                        .replaceAll('٢','2').replaceAll('٣','3')
                        .replaceAll('٤','4').replaceAll('٥','5')
                        .replaceAll('٦','6').replaceAll('٧','7')
                        .replaceAll('٨','8').replaceAll('٩','9');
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
                      fullName: name.text, phone: phone.text, note: note.text,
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
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
      );
    }
  }

  Future<void> _createCounterpartyItem(
    Map<String, Object?> person,
    String direction,
  ) async {
    final isReceivable = direction == 'receivable';
    final type = isReceivable ? 'income' : 'expense';
    final rows = await DarmaDatabase.instance.getTransactionAccounts(type);
    final accounts = rows
        .where((a) => (a['child_count'] as num?)?.toInt() == 0)
        .toList();
    if (accounts.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('ابتدا حساب تفصیلی مرتبط را تعریف کنید.'),
        ));
      }
      return;
    }

    final title = TextEditingController();
    final amount = TextEditingController();
    int? selected = accounts.first['id'] as int;
    DateTime transactionDate = DateTime.now();
    DateTime? dueDate;
    final key = GlobalKey<FormState>();
    final accent = isReceivable ? Colors.teal : Colors.deepOrange;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: ui.TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
            contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
            actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            title: Row(children: [
              Icon(isReceivable ? Icons.call_received_rounded : Icons.call_made_rounded, color: accent),
              const SizedBox(width: 10),
              Text(isReceivable ? 'ثبت طلب از شخص' : 'ثبت بدهی به شخص'),
            ]),
            content: SizedBox(
              width: 460,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _formIntro(
                      icon: isReceivable ? Icons.south_west_rounded : Icons.north_east_rounded,
                      title: isReceivable ? 'پرونده مطالبات' : 'پرونده بدهی‌ها',
                      subtitle: 'طرف‌حساب: ${person['full_name']}\nمبلغ و تاریخ‌های پرونده را مشخص کنید.',
                      color: accent,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: title,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'شرح پرونده',
                        hintText: 'مثلاً بابت فروش کالا یا قرض',
                        prefixIcon: Icon(Icons.description_outlined),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'شرح را وارد کنید' : null,
                    ),
                    const SizedBox(height: 13),
                    TextFormField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'مبلغ اولیه',
                        suffixText: 'ریال',
                        prefixIcon: Icon(Icons.payments_outlined),
                      ),
                      validator: (v) {
                        final n = int.tryParse((v ?? '').replaceAll(',', '').replaceAll('٬', '').trim());
                        return n == null || n <= 0 ? 'مبلغ معتبر وارد کنید' : null;
                      },
                    ),
                    const SizedBox(height: 13),
                    DropdownButtonFormField<int>(
                      value: selected,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: isReceivable ? 'سرفصل درآمد مرتبط' : 'سرفصل هزینه مرتبط',
                        prefixIcon: const Icon(Icons.account_tree_outlined),
                      ),
                      items: accounts.map((a) => DropdownMenuItem<int>(
                        value: a['id'] as int,
                        child: Text(a['name'] as String, overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: (v) => setDialogState(() => selected = v),
                    ),
                    const SizedBox(height: 13),
                    _dateField(
                      label: 'تاریخ ثبت',
                      value: transactionDate,
                      icon: Icons.event_available_rounded,
                      onTap: () async {
                        final picked = await _pickDate(ctx, initialDate: transactionDate);
                        if (picked != null) setDialogState(() => transactionDate = picked);
                      },
                    ),
                    const SizedBox(height: 13),
                    _dateField(
                      label: 'سررسید (اختیاری)',
                      value: dueDate,
                      icon: Icons.event_busy_rounded,
                      optional: true,
                      onTap: () async {
                        final picked = await _pickDate(ctx, initialDate: dueDate ?? transactionDate);
                        if (picked != null) setDialogState(() => dueDate = picked);
                      },
                    ),
                    if (dueDate != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setDialogState(() => dueDate = null),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('حذف سررسید'),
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
                  if (!key.currentState!.validate() || selected == null) return;
                  try {
                    await DarmaDatabase.instance.createCounterpartyItem(
                      personId: person['id'] as int,
                      direction: direction,
                      title: title.text,
                      amount: int.parse(amount.text.replaceAll(',', '').replaceAll('٬', '').trim()),
                      categoryAccountId: selected!,
                      transactionDate: transactionDate,
                      dueDate: dueDate,
                    );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('ثبت پرونده'),
              ),
            ],
          ),
        ),
      ),
    );
    title.dispose();
    amount.dispose();
    if (saved == true) await _load();
  }

  Future<void> _settleCounterpartyItem(Map<String, Object?> item) async {
    final rows = await DarmaDatabase.instance.getTransactionAccounts('asset');
    final accounts = rows
        .where((a) => (a['child_count'] as num?)?.toInt() == 0)
        .toList();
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
      text: (item['remaining_amount'] as num).toInt().toString(),
    );
    final note = TextEditingController();
    int? selected = accounts.first['id'] as int;
    DateTime settlementDate = DateTime.now();
    final key = GlobalKey<FormState>();
    final accent = isReceivable ? Colors.teal : Colors.deepOrange;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: ui.TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
            contentPadding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
            actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            title: Row(children: [
              Icon(isReceivable ? Icons.south_west_rounded : Icons.north_east_rounded, color: accent),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: accent.withValues(alpha: .22)),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('مانده قابل تسویه', style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 5),
                        Text('${_amount((item['remaining_amount'] as num).toInt())} ریال',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'مبلغ این تسویه',
                        suffixText: 'ریال',
                        prefixIcon: Icon(Icons.payments_outlined),
                      ),
                      validator: (v) {
                        final n = int.tryParse((v ?? '').replaceAll(',', '').replaceAll('٬', '').trim());
                        final left = (item['remaining_amount'] as num).toInt();
                        return n == null || n <= 0 || n > left
                            ? 'مبلغ باید بین ۱ تا مانده پرونده باشد' : null;
                      },
                    ),
                    const SizedBox(height: 13),
                    DropdownButtonFormField<int>(
                      value: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'حساب بانکی یا نقدی',
                        prefixIcon: Icon(Icons.account_balance_outlined),
                      ),
                      items: accounts.map((a) => DropdownMenuItem<int>(
                        value: a['id'] as int,
                        child: Text(a['name'] as String, overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: (v) => setDialogState(() => selected = v),
                    ),
                    const SizedBox(height: 13),
                    _dateField(
                      label: 'تاریخ تسویه',
                      value: settlementDate,
                      icon: Icons.event_available_rounded,
                      onTap: () async {
                        final picked = await _pickDate(ctx, initialDate: settlementDate);
                        if (picked != null) setDialogState(() => settlementDate = picked);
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
                  if (!key.currentState!.validate() || selected == null) return;
                  try {
                    await DarmaDatabase.instance.settleCounterpartyItem(
                      itemId: item['id'] as int,
                      amount: int.parse(amount.text.replaceAll(',', '').replaceAll('٬', '').trim()),
                      financialAccountId: selected!,
                      settlementDate: settlementDate,
                      note: note.text,
                    );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.toString())));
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
    final rows = await DarmaDatabase.instance.getCounterpartyItems(person['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheet) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheet).size.height * .72,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('پرونده‌های مالی ' + (person['full_name'] as String), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                if (rows.isEmpty)
                  const Expanded(child: Center(child: Text('هنوز طلب یا بدهی ثبت نشده است.')))
                else
                  Expanded(child: ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, index) {
                      final item = rows[index];
                      final settled = item['status'] == 'settled';
                      final label = item['direction'] == 'receivable' ? 'طلب' : 'بدهی';
                      final status = item['status'] == 'open' ? 'باز' : item['status'] == 'partial' ? 'تسویه جزئی' : 'تسویه‌شده';
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item['title'] as String),
                        subtitle: Text(label + ' • ' + status),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(_amount((item['remaining_amount'] as num).toInt()) + ' ریال', style: const TextStyle(fontWeight: FontWeight.w800)),
                          if (!settled) TextButton(
                            onPressed: () { Navigator.pop(sheet); _settleCounterpartyItem(item); },
                            child: Text(item['direction'] == 'receivable' ? 'ثبت دریافت' : 'ثبت پرداخت'),
                          ),
                        ]),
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

  Future<void> _showLedger(Map<String, Object?> person) async {
    final rows = await DarmaDatabase.instance
        .getPersonLedger(person['id'] as int);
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
                        child: Text('هنوز گردش مالی برای این شخص ثبت نشده است.'),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final debit = (row['debit'] as num).toInt();
                          final credit = (row['credit'] as num).toInt();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(row['title'] as String? ?? ''),
                            subtitle: Text(
                                '${row['account_name']} • ${row['created_at']}'),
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
                      const PopupMenuItem(
                          value: 'edit', child: Text('ویرایش')),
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
                        color: color, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 8),
                  Text('${_amount(net.abs())} ریال',
                      style: TextStyle(
                          color: color, fontWeight: FontWeight.w900)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('طلب‌های باز: ' + _amount(receivable) + ' ریال', style: const TextStyle(fontSize: 11))),
                  Expanded(child: Text('بدهی‌های باز: ' + _amount(payable) + ' ریال', textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))),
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

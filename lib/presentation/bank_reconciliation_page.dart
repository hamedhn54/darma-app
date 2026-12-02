import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../data/darma_database.dart';
import 'widgets/darma_formatters.dart';

class BankReconciliationPage extends StatefulWidget {
  const BankReconciliationPage({
    super.key,
    required this.accountId,
    required this.accountName,
  });

  final int accountId;
  final String accountName;

  @override
  State<BankReconciliationPage> createState() => _BankReconciliationPageState();
}

class _BankReconciliationPageState extends State<BankReconciliationPage> {
  final _formKey = GlobalKey<FormState>();
  final _actualBalance = TextEditingController();
  final _note = TextEditingController();
  int _bookBalance = 0;
  DateTime _reconciliationDate = DateTime.now();
  List<Map<String, Object?>> _history = [];
  bool _loading = true;
  bool _saving = false;

  int _parseAmount(String value) {
    final normalized =
        normalizeDigits(value).replaceAll(',', '').replaceAll('٬', '').trim();
    return int.tryParse(normalized) ?? -1;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _actualBalance.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final balance =
        await DarmaDatabase.instance.getBankAccountBalance(widget.accountId);
    final history =
        await DarmaDatabase.instance.getBankReconciliations(widget.accountId);
    if (!mounted) return;
    setState(() {
      _bookBalance = balance;
      _history = history;
      _loading = false;
    });
  }

  String _money(int value) => '${formatPersianNumber(value)} ریال';
  String _jalaliDate(String raw) {
    final date = Jalali.fromDateTime(DateTime.parse(raw).toLocal());
    return '${faDigits(date.year.toString())}/${faDigits(date.month.toString().padLeft(2, '0'))}/${faDigits(date.day.toString().padLeft(2, '0'))}';
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final actual = _parseAmount(_actualBalance.text);
    final difference = actual - _bookBalance;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأیید تعدیل موجودی'),
        content: Text(difference == 0
            ? 'موجودی واقعی و موجودی دارما برابر است. هیچ سند تعدیلی صادر نمی‌شود.'
            : 'موجودی دارما از ${_money(_bookBalance)} به ${_money(actual)} تغییر می‌کند. سند حسابداری تعدیل صادر شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('بازگشت'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأیید و ثبت'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final result = await DarmaDatabase.instance.reconcileBankBalance(
        accountId: widget.accountId,
        actualBalance: actual,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        reconciledAt: _reconciliationDate,
      );
      _actualBalance.clear();
      _note.clear();
      _reconciliationDate = DateTime.now();
      await _load();
      if (!mounted) return;
      final message = result == 0
          ? 'موجودی‌ها برابر بودند؛ سابقه بررسی ثبت شد و سندی صادر نشد.'
          : 'مغایرت ثبت شد و سند حسابداری صادر شد.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actual = _parseAmount(_actualBalance.text);
    final difference = actual < 0 ? null : actual - _bookBalance;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('مغایرت بانکی')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.account_balance_rounded,
                                  color: scheme.primary),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(widget.accountName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          const Text('موجودی فعلی در دارما'),
                          const SizedBox(height: 5),
                          Text(_money(_bookBalance),
                              style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                  color: scheme.primary)),
                          const SizedBox(height: 18),
                          Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Card(
                                  margin: EdgeInsets.zero,
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    leading: const Icon(
                                        Icons.calendar_month_rounded),
                                    title: const Text('تاریخ مغایرت'),
                                    subtitle: Text(_jalaliDate(
                                        _reconciliationDate.toIso8601String())),
                                    trailing: const Icon(
                                        Icons.edit_calendar_outlined),
                                    onTap: _saving
                                        ? null
                                        : () async {
                                            final picked =
                                                await showDarmaJalaliDatePicker(
                                              context,
                                              initialDate: _reconciliationDate,
                                            );
                                            if (picked != null && mounted) {
                                              setState(() {
                                                _reconciliationDate = DateTime(
                                                  picked.year,
                                                  picked.month,
                                                  picked.day,
                                                  12,
                                                );
                                              });
                                            }
                                          },
                                  ),
                                ),
                                const SizedBox(height: 12),
                                DarmaNumericField(
                                  controller: _actualBalance,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    PersianAmountInputFormatter()
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'موجودی واقعی بانک (ریال)',
                                    helperText:
                                        'موجودی قابل مشاهده در اپلیکیشن یا صورتحساب بانک را وارد کنید.',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                  validator: (value) {
                                    final parsed = _parseAmount(value ?? '');
                                    return parsed < 0
                                        ? 'موجودی معتبر وارد کنید'
                                        : null;
                                  },
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _note,
                                  maxLines: 2,
                                  decoration: const InputDecoration(
                                    labelText: 'شرح یا علت اختلاف (اختیاری)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (difference != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: .55),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  const Expanded(child: Text('اختلاف موجودی')),
                                  Text(
                                    '${difference > 0 ? '+' : ''}${_money(difference)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: difference == 0
                                          ? scheme.primary
                                          : difference > 0
                                              ? Colors.green
                                              : scheme.error,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            'اختلاف در حساب واسط «تعدیلات بانکی» ثبت می‌شود و به‌عنوان درآمد یا هزینه عادی محاسبه نخواهد شد.',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      height: 1.5,
                                    ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _saving ? null : _submit,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.check_circle_outline),
                            label: Text(_saving
                                ? 'در حال ثبت...'
                                : 'ثبت مغایرت و تعدیل موجودی'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text('تاریخچه مغایرت‌ها',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  if (_history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                          child:
                              Text('برای این حساب هنوز مغایرتی ثبت نشده است.')),
                    ),
                  for (final item in _history)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon((item['difference'] as int) == 0
                              ? Icons.check_rounded
                              : Icons.compare_arrows_rounded),
                        ),
                        title: Text(
                            'اختلاف: ${_money(item['difference'] as int)}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(
                          'قبل: ${_money(item['book_balance_before'] as int)} • واقعی: ${_money(item['actual_balance'] as int)}\n'
                          '${_jalaliDate(item['created_at'] as String)}'
                          '${(item['note'] as String?)?.isNotEmpty == true ? '\n${item['note']}' : ''}',
                        ),
                        isThreeLine: true,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

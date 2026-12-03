import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

import 'amount_calculator.dart';
import 'darma_formatters.dart';
import 'recent_account_picker.dart';

class DarmaPaymentFormResult {
  const DarmaPaymentFormResult({
    required this.accountId,
    required this.paidAt,
    this.principalAmount = 0,
    this.interestAmount = 0,
    this.feeAmount = 0,
  });

  final int accountId;
  final DateTime paidAt;
  final int principalAmount;
  final int interestAmount;
  final int feeAmount;
}

/// Shared premium payment surface for loan and credit-installment payments.
/// Accounting persistence remains in the feature-specific database methods.
class DarmaPaymentForm {
  static Future<DarmaPaymentFormResult?> show({
    required BuildContext context,
    required String title,
    required List<Map<String, Object?>> accounts,
    required int initialAccountId,
    required DateTime initialDate,
    required Future<DateTime?> Function(
      BuildContext context, {
      required DateTime initialDate,
    }) datePicker,
    bool loanPayment = false,
    int initialPrincipal = 0,
    int initialInterest = 0,
    int initialFee = 0,
    int creditInstallmentCount = 0,
    int creditTotal = 0,
    Widget Function(StateSetter setSheet)? extraContent,
  }) async {
    if (accounts.isEmpty) return null;
    final principal = TextEditingController(
      text: formatPersianNumber(initialPrincipal),
    );
    final interest = TextEditingController(
      text: formatPersianNumber(initialInterest),
    );
    final fee = TextEditingController(text: formatPersianNumber(initialFee));
    var accountId = accounts.any((account) => account['id'] == initialAccountId)
        ? initialAccountId
        : accounts.first['id'] as int;
    var paidAt = initialDate;

    final result = await showModalBottomSheet<DarmaPaymentFormResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final principalValue = parseLocalizedInteger(principal.text);
          final interestValue = parseLocalizedInteger(interest.text);
          final feeValue = parseLocalizedInteger(fee.text);
          final total = loanPayment
              ? principalValue + interestValue + feeValue
              : creditTotal;
          final accountExists =
              accounts.any((account) => account['id'] == accountId);
          final amountsAreValid = !loanPayment ||
              (principalValue >= 0 &&
                  interestValue >= 0 &&
                  feeValue >= 0 &&
                  principalValue + interestValue > 0);
          return Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  12,
                  18,
                  MediaQuery.of(sheetContext).viewInsets.bottom + 20,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        title,
                        style: Theme.of(sheetContext)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      if (loanPayment) ...[
                        AmountCalculatorField(
                          controller: principal,
                          label: 'اصل پرداختی (ریال)',
                          validator: (_) => principalValue < 0
                              ? 'مبلغ معتبر وارد کنید'
                              : null,
                          onChanged: (_) => setSheet(() {}),
                        ),
                        const SizedBox(height: 10),
                        AmountCalculatorField(
                          controller: interest,
                          label: 'سود پرداختی (ریال)',
                          validator: (_) => interestValue < 0
                              ? 'مبلغ معتبر وارد کنید'
                              : null,
                          onChanged: (_) => setSheet(() {}),
                        ),
                        const SizedBox(height: 10),
                        AmountCalculatorField(
                          controller: fee,
                          label: 'کارمزد (ریال)',
                          validator: (_) => feeValue < 0
                              ? 'مبلغ معتبر وارد کنید'
                              : null,
                          onChanged: (_) => setSheet(() {}),
                        ),
                      ] else ...[
                        Card(
                          elevation: 0,
                          color: Theme.of(sheetContext)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'تعداد اقساط: ${faDigits(creditInstallmentCount.toString())}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 5),
                                const Text('مبلغ کل پرداخت'),
                                Text(
                                  '${formatPersianNumber(creditTotal)} ریال',
                                  style: Theme.of(sheetContext)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      RecentAccountPicker(
                        accounts: accounts,
                        selectedId: accountId,
                        label: 'پرداخت از حساب',
                        onChanged: (value) =>
                            setSheet(() => accountId = value),
                      ),
                      const SizedBox(height: 4),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_month_rounded),
                        title: const Text('تاریخ پرداخت'),
                        subtitle: Text(_jalaliDate(paidAt)),
                        trailing:
                            const Icon(Icons.edit_calendar_outlined),
                        onTap: () async {
                          final selected = await datePicker(
                            sheetContext,
                            initialDate: paidAt,
                          );
                          if (selected != null) {
                            setSheet(() => paidAt = selected);
                          }
                        },
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(sheetContext)
                              .colorScheme
                              .primaryContainer
                              .withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'جمع پرداخت',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '${formatPersianNumber(total)} ریال',
                              style: Theme.of(sheetContext)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                      ),
                      if (extraContent != null) ...[
                        const SizedBox(height: 8),
                        extraContent(setSheet),
                      ],
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: !accountExists ||
                                (loanPayment
                                    ? !amountsAreValid
                                    : creditTotal <= 0)
                            ? null
                            : () => Navigator.pop(
                                  sheetContext,
                                  DarmaPaymentFormResult(
                                    accountId: accountId,
                                    paidAt: paidAt,
                                    principalAmount: principalValue,
                                    interestAmount: interestValue,
                                    feeAmount: feeValue,
                                  ),
                                ),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: const Text('تأیید و ثبت پرداخت'),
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

    principal.dispose();
    interest.dispose();
    fee.dispose();
    return result;
  }

  static String _jalaliDate(DateTime value) {
    final date = Jalali.fromDateTime(value);
    return '${faDigits(date.year.toString())}/${faDigits(date.month.toString().padLeft(2, '0'))}/${faDigits(date.day.toString().padLeft(2, '0'))}';
  }
}

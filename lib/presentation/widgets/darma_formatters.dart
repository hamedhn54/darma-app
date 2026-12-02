import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shamsi_date/shamsi_date.dart';

String faDigits(String value) {
  const en = '0123456789';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(en[i], fa[i]);
  }
  return value;
}

String normalizeDigits(String value) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
  }
  return value;
}

int parseLocalizedInteger(String value) {
  final normalized = normalizeDigits(value).replaceAll(RegExp(r'[^0-9-]'), '');
  return int.tryParse(normalized) ?? 0;
}

String formatPersianNumber(Object? value) {
  final raw = normalizeDigits(value?.toString() ?? '');
  final match = RegExp(r'^(-?\d+)(.*)$').firstMatch(raw);
  if (match == null) return faDigits(raw);
  final digits = match.group(1)!;
  final suffix = match.group(2)!;
  final negative = digits.startsWith('-');
  final source = negative ? digits.substring(1) : digits;
  final grouped = source.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return faDigits('${negative ? '-' : ''}$grouped$suffix');
}

class PersianDigitsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits =
        normalizeDigits(newValue.text).replaceAll(RegExp(r'[^0-9]'), '');
    final formatted = faDigits(digits);
    final cursor = normalizeDigits(newValue.text.substring(
      0,
      newValue.selection.extentOffset.clamp(0, newValue.text.length).toInt(),
    )).replaceAll(RegExp(r'[^0-9]'), '').length;
    return TextEditingValue(
      text: formatted,
      selection:
          TextSelection.collapsed(offset: cursor.clamp(0, formatted.length)),
      composing: TextRange.empty,
    );
  }
}

class PersianAmountInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final source = normalizeDigits(newValue.text);
    final raw = source.replaceAll(RegExp(r'[^0-9]'), '');
    if (raw.isEmpty) return const TextEditingValue();
    final formatted = raw.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final before = source.substring(
      0,
      newValue.selection.extentOffset.clamp(0, source.length).toInt(),
    );
    final digitsBefore = before.replaceAll(RegExp(r'[^0-9]'), '').length;
    final cursor =
        digitsBefore == 0 ? 0 : digitsBefore + ((digitsBefore - 1) ~/ 3);
    return TextEditingValue(
      text: faDigits(formatted),
      selection:
          TextSelection.collapsed(offset: cursor.clamp(0, formatted.length)),
      composing: TextRange.empty,
    );
  }
}

/// ورودی عددی یکپارچه با صفر پیش‌فرض و پاک‌شدن صفر نمایشی هنگام فوکوس.
class DarmaNumericField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final bool autofocus;
  final bool formatAsAmount;
  final TextInputType keyboardType;
  final TextDirection textDirection;
  final bool readOnly;
  final VoidCallback? onTap;

  const DarmaNumericField({
    super.key,
    required this.controller,
    required this.decoration,
    this.inputFormatters,
    this.validator,
    this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.formatAsAmount = true,
    this.keyboardType = TextInputType.number,
    this.textDirection = TextDirection.ltr,
    this.readOnly = false,
    this.onTap,
  });

  @override
  State<DarmaNumericField> createState() => _DarmaNumericFieldState();
}

class _DarmaNumericFieldState extends State<DarmaNumericField> {
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode()..addListener(_handleFocusChange);
    _restoreZeroIfEmpty();
  }

  void _restoreZeroIfEmpty() {
    if (widget.controller.text.trim().isEmpty) {
      widget.controller.value = const TextEditingValue(
        text: '۰',
        selection: TextSelection.collapsed(offset: 1),
      );
    }
  }

  void _handleFocusChange() {
    if (_focusNode.hasFocus) {
      if (parseLocalizedInteger(widget.controller.text) == 0) {
        widget.controller.clear();
      }
    } else {
      _restoreZeroIfEmpty();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        readOnly: widget.readOnly,
        onTap: widget.onTap,
        focusNode: _focusNode,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        keyboardType: widget.keyboardType,
        textDirection: widget.textDirection,
        decoration: widget.decoration,
        inputFormatters: widget.inputFormatters ??
            (widget.formatAsAmount
                ? [PersianAmountInputFormatter()]
                : [PersianDigitsInputFormatter()]),
        validator: widget.validator,
        onChanged: widget.onChanged,
      );
}

Future<DateTime?> showDarmaJalaliDatePicker(
  BuildContext context, {
  required DateTime initialDate,
}) async {
  final initial = Jalali.fromDateTime(initialDate);
  var year = initial.year;
  var month = initial.month;
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheet) {
        const months = [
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
        final first = Jalali(year, month, 1).toDateTime();
        final leading = (first.weekday + 1) % 7;
        final length = Jalali(year, month, 1).monthLength;
        final cells = <int?>[
          ...List<int?>.filled(leading, null),
          ...List<int>.generate(length, (i) => i + 1),
        ];
        while (cells.length % 7 != 0) {
          cells.add(null);
        }
        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => setSheet(() {
                          if (month == 1) {
                            month = 12;
                            year--;
                          } else {
                            month--;
                          }
                        }),
                        icon: const Icon(Icons.chevron_right),
                      ),
                      Text('${months[month - 1]} ${faDigits(year.toString())}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 17)),
                      IconButton(
                        onPressed: () => setSheet(() {
                          if (month == 12) {
                            month = 1;
                            year++;
                          } else {
                            month++;
                          }
                        }),
                        icon: const Icon(Icons.chevron_left),
                      ),
                    ],
                  ),
                  Row(
                    children: ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']
                        .map((d) => Expanded(
                            child: Center(
                                child: Text(d,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)))))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  for (var row = 0; row < cells.length ~/ 7; row++)
                    Row(
                      children: [
                        for (var col = 0; col < 7; col++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: cells[row * 7 + col] == null
                                  ? const SizedBox(height: 42)
                                  : TextButton(
                                      onPressed: () {
                                        final day = cells[row * 7 + col]!;
                                        Navigator.pop(
                                            sheetContext,
                                            Jalali(year, month, day)
                                                .toDateTime());
                                      },
                                      child: Text(faDigits(
                                          cells[row * 7 + col]!.toString())),
                                    ),
                            ),
                          ),
                      ],
                    ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(sheetContext, Jalali.now().toDateTime()),
                    child: const Text('امروز'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:darma/presentation/widgets/darma_formatters.dart';

void main() {
  group('PersianAmountInputFormatter', () {
    final formatter = PersianAmountInputFormatter();

    test('adds thousand separators while typing and uses Persian digits', () {
      final result = formatter.formatEditUpdate(
        const TextEditingValue(text: ''),
        const TextEditingValue(
          text: '1234567',
          selection: TextSelection.collapsed(offset: 7),
        ),
      );

      expect(result.text, '۱,۲۳۴,۵۶۷');
      expect(result.selection.extentOffset, result.text.length);
    });

    test('keeps cursor at the corresponding digit when editing in the middle',
        () {
      final result = formatter.formatEditUpdate(
        const TextEditingValue(text: '۱۲۳۴۵۶'),
        const TextEditingValue(
          text: '۱۲۳۴۵۶۷',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );

      expect(result.text, '۱,۲۳۴,۵۶۷');
      expect(result.selection.extentOffset, 5);
    });

    test('accepts Persian and Arabic numerals and strips other characters', () {
      final result = formatter.formatEditUpdate(
        const TextEditingValue(text: ''),
        const TextEditingValue(
          text: '۱۲۳٤۵۶۷ ریال',
          selection: TextSelection.collapsed(offset: 11),
        ),
      );

      expect(result.text, '۱,۲۳۴,۵۶۷');
    });
  });

  test('parseLocalizedInteger reads formatted Persian amounts', () {
    expect(parseLocalizedInteger('۱,۲۳۴,۵۶۷ ریال'), 1234567);
    expect(parseLocalizedInteger('١٬٢٣٤٬٥٦٧'), 1234567);
  });

  test('formatPersianNumber formats existing values after loading', () {
    expect(formatPersianNumber(1234567), '۱,۲۳۴,۵۶۷');
  });
}

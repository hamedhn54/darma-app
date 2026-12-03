import 'package:flutter_test/flutter_test.dart';
import 'package:darma/services/bank_sms_service.dart';

void main() {
  group('BankSmsParser', () {
    test('parses Persian digits and an incoming transfer', () {
      final result = BankSmsParser.parse({
        'id': 'sms-1',
        'sender': '50001234',
        'body': 'واریز به حساب؛ مبلغ: ۱,۲۳۴,۵۰۰ ریال؛ کارت ۶۰۳۷****۱۲۳۴',
        'timestamp': 1796040000000,
      });

      expect(result, isNotNull);
      expect(result!.direction, BankSmsDirection.income);
      expect(result.amount, 1234500);
      expect(result.accountSuffix, '1234');
    });

    test('parses Arabic digits and an outgoing payment', () {
      final result = BankSmsParser.parse({
        'id': 'sms-2',
        'sender': 'Bank',
        'body': 'برداشت از کارت مبلغ ٢٥٠٠٠٠ ریال',
        'timestamp': 1796040000000,
      });

      expect(result, isNotNull);
      expect(result!.direction, BankSmsDirection.expense);
      expect(result.amount, 250000);
    });

    test('rejects OTP and ambiguous messages', () {
      expect(
        BankSmsParser.parse({
          'id': 'otp',
          'sender': 'Bank',
          'body': 'رمز پویا: 123456',
          'timestamp': 1796040000000,
        }),
        isNull,
      );
      expect(
        BankSmsParser.parse({
          'id': 'unknown',
          'sender': 'Bank',
          'body': 'موجودی حساب شما 500000 ریال است',
          'timestamp': 1796040000000,
        }),
        isNull,
      );
    });
  });
}

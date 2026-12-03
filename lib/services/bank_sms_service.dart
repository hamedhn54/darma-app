import 'package:flutter/services.dart';

enum BankSmsDirection { income, expense }

class ParsedBankSms {
  const ParsedBankSms({
    required this.messageKey,
    required this.sender,
    required this.body,
    required this.receivedAt,
    required this.direction,
    required this.amount,
    this.accountSuffix,
    this.bankName,
  });

  final String messageKey;
  final String sender;
  final String body;
  final DateTime receivedAt;
  final BankSmsDirection direction;
  final int amount;
  final String? accountSuffix;
  final String? bankName;

  Map<String, Object?> toMap() => {
        'message_key': messageKey,
        'sender': sender,
        'body': body,
        'received_at': receivedAt.toIso8601String(),
        'direction': direction.name,
        'amount': amount,
        'account_suffix': accountSuffix,
        'bank_name': bankName,
      };
}

/// Receives only new SMS broadcasts. It never queries the device SMS inbox.
class BankSmsService {
  BankSmsService._();
  static final instance = BankSmsService._();
  static const _channel = MethodChannel('darma/bank_sms');
  List<String> _lastDrainedKeys = const [];

  Future<bool> requestPermission() async {
    return await _channel.invokeMethod<bool>('requestReceivePermission') ??
        false;
  }

  Future<bool> hasPermission() async {
    return await _channel.invokeMethod<bool>('hasReceivePermission') ?? false;
  }

  Future<List<ParsedBankSms>> drainNewMessages() async {
    final raw =
        await _channel.invokeMethod<List<dynamic>>('drainReceivedSms') ??
            const [];
    _lastDrainedKeys = raw
        .whereType<Map>()
        .map((item) => (item['id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    final parsed = <ParsedBankSms>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final message = Map<String, Object?>.from(item);
      final result = BankSmsParser.parse(message);
      if (result != null) parsed.add(result);
    }
    return parsed;
  }

  Future<void> clearPendingMessages() async {
    await _channel.invokeMethod<void>('clearReceivedSmsQueue');
    _lastDrainedKeys = const [];
  }

  Future<void> acknowledgeReceivedMessages() async {
    await _channel.invokeMethod<void>(
        'acknowledgeReceivedSms', {'ids': _lastDrainedKeys});
    _lastDrainedKeys = const [];
  }
}

class BankSmsParser {
  static const _incomeWords = [
    'واریز',
    'دریافت',
    'افزایش موجودی',
    'واریز به',
  ];
  static const _expenseWords = [
    'برداشت',
    'خرید',
    'پرداخت',
    'کسر از',
    'انتقال از',
  ];

  static ParsedBankSms? parse(Map<String, Object?> message) {
    final sender = (message['sender'] ?? '').toString().trim();
    final body = (message['body'] ?? '').toString().trim();
    final timestamp = (message['timestamp'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    if (sender.isEmpty || body.isEmpty || _isNonFinancial(body)) return null;

    final normalized = _normalize(body);
    final lower = normalized.toLowerCase();
    final income = _incomeWords.any(lower.contains);
    final expense = _expenseWords.any(lower.contains);
    if (income == expense) return null;

    final amount = _extractAmount(normalized);
    if (amount == null || amount <= 0) return null;

    // Supports "کارت ****1234" and masked PANs such as "6037****1234".
    final suffix = RegExp(
      r'(?:کارت|حساب)\s*(?:\d{4,6}\s*[*xX]{2,}\s*)?(\d{4})',
    ).firstMatch(normalized)?.group(1);
    final key = (message['id'] ?? '$sender|$timestamp|$body').toString();
    return ParsedBankSms(
      messageKey: key,
      sender: sender,
      body: body,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(timestamp),
      direction: income ? BankSmsDirection.income : BankSmsDirection.expense,
      amount: amount,
      accountSuffix: suffix,
      bankName: _bankName(sender, body),
    );
  }

  static bool _isNonFinancial(String body) {
    final text = _normalize(body).toLowerCase();
    const rejected = [
      'رمز پویا',
      'رمز یکبار',
      'رمز یک بار',
      'کد تایید',
      'کد تأیید',
      'otp',
      'تبریک',
      'جایزه',
      'شارژ رایگان',
      'همراه اول',
      'ایرانسل',
    ];
    return rejected.any(text.contains);
  }

  static int? _extractAmount(String text) {
    final normalized = _normalize(text);
    final patterns = [
      RegExp(r'(?:مبلغ|برداشت|واریز|خرید|پرداخت)\s*[:：]?\s*([\d,٬]+)'),
      RegExp(r'([\d,٬]+)\s*(?:ریال|تومان)'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match == null) continue;
      final digits = match.group(1)!.replaceAll(RegExp(r'[,٬]'), '');
      final value = int.tryParse(digits);
      if (value != null && value > 0) {
        final suffix = normalized.substring(match.end);
        if (suffix.trimLeft().startsWith('تومان')) return value * 10;
        return value;
      }
    }
    return null;
  }

  static String _normalize(String value) {
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    var result = value.replaceAll('ي', 'ی').replaceAll('ك', 'ک');
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
    }
    return result;
  }

  static String? _bankName(String sender, String body) {
    final value = '$sender $body';
    const banks = {
      '۶۲۱۹۸۶': 'سامان',
      '۶۲۷۳۵۳': 'تجارت',
      '۶۰۳۷۹۹': 'ملی',
      '۶۱۰۴۳۳': 'ملت',
      '۶۲۲۱۰۶': 'پارسیان',
      '۶۰۳۷۶۹': 'صادرات',
      '۶۲۸۰۲۳': 'مسکن',
      '۶۰۳۷۷۰': 'کشاورزی',
    };
    for (final entry in banks.entries) {
      if (value.contains(entry.key)) return entry.value;
    }
    return null;
  }
}

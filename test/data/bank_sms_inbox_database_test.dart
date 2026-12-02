import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase db;
  late int cashId;
  late int incomeId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = DarmaDatabase.forTesting(
      databasePath: 'bank_sms_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    final raw = await db.database;
    cashId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE name='کیف پول نقدی' AND type='asset'",
    ))!;
    incomeId = Sqflite.firstIntValue(await raw.rawQuery(
      "SELECT id FROM accounts WHERE name='حقوق ماهیانه' AND type='income'",
    ))!;
  });

  tearDown(() async => db.close());

  test('inbox persists messages and ignores duplicate native message keys',
      () async {
    final message = <String, Object?>{
      'message_key': 'stable-sms-key',
      'sender': '50001234',
      'body': 'واریز؛ مبلغ ۱۰۰۰۰۰ ریال',
      'received_at': DateTime(2026, 12, 1, 10).toIso8601String(),
      'direction': 'income',
      'amount': 100000,
      'account_suffix': '1234',
      'bank_name': 'آزمایشی',
    };
    await db.saveBankSmsMessages([message]);
    await db.saveBankSmsMessages([message]);

    expect(await db.getPendingBankSmsCount(), 1);
    expect(
        (await db.getBankSmsInbox()).single['message_key'], 'stable-sms-key');
  });

  test(
      'confirming a pending SMS creates one balanced journal and archives inbox item',
      () async {
    final raw = await db.database;
    final messageId = await raw.insert('bank_sms_inbox', {
      'message_key': 'record-this-sms',
      'sender': 'Bank',
      'body': 'واریز ۲۵۰۰۰۰ ریال',
      'received_at': DateTime(2026, 12, 1, 9).toIso8601String(),
      'direction': 'income',
      'amount': 250000,
      'status': 'pending',
      'created_at': DateTime.now().toIso8601String(),
    });

    final transactionId = await db.recordBankSms(
      inboxId: messageId,
      title: 'واریز آزمایشی',
      amount: 250000,
      kind: 'income',
      categoryAccountId: incomeId,
      financialAccountId: cashId,
      transactionDate: DateTime(2026, 12, 1, 9),
    );

    final rows = await raw.query('journal_transactions',
        where: 'id = ?', whereArgs: [transactionId]);
    expect(rows.single['amount'], 250000);
    expect(await db.getPendingBankSmsCount(), 0);
    expect(
        (await db.getBankSmsInbox(status: 'recorded')).single['transaction_id'],
        transactionId);
    final entries = await raw.query('journal_entries',
        where: 'transaction_id = ?', whereArgs: [transactionId]);
    final debit =
        entries.fold<int>(0, (sum, row) => sum + (row['debit'] as int));
    final credit =
        entries.fold<int>(0, (sum, row) => sum + (row['credit'] as int));
    expect(debit, credit);

    await expectLater(
      db.recordBankSms(
        inboxId: messageId,
        title: 'تلاش برای ثبت مجدد',
        amount: 250000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: cashId,
        transactionDate: DateTime(2026, 12, 1, 9),
      ),
      throwsStateError,
    );
    expect(
        Sqflite.firstIntValue(await raw.rawQuery(
          'SELECT COUNT(*) FROM journal_transactions',
        )),
        1);
  });
}

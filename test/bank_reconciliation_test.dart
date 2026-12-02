import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase database;
  late int bankAccountId;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    database = DarmaDatabase.forTesting(databasePath: inMemoryDatabasePath);
    final db = await database.database;
    final bankGroupId = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE name = 'حساب بانکی' AND type = 'asset' AND parent_id IS NOT NULL LIMIT 1",
    ))!;
    bankAccountId = await database.createAccount(
      name: 'حساب بانکی آزمایشی',
      type: 'asset',
      parentId: bankGroupId,
      accountKind: 'bank',
      bankName: 'بانک آزمایشی',
      openingBalance: 100000,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('positive and negative differences post balanced adjustments', () async {
    final positive = await database.reconcileBankBalance(
      accountId: bankAccountId,
      actualBalance: 125000,
      note: 'واریزی ثبت‌نشده',
    );
    expect(positive, 25000);
    expect(await database.getBankAccountBalance(bankAccountId), 125000);
    final feed = await database.getTransactions();
    expect(feed.first['kind'], 'bank_reconciliation');
    expect(feed.first['bank_difference'], 25000);
    expect(feed.first['bank_actual_balance'], 125000);
    expect(feed.first['bank_account_name'], 'حساب بانکی آزمایشی');

    final negative = await database.reconcileBankBalance(
      accountId: bankAccountId,
      actualBalance: 118000,
      note: 'پرداخت ثبت‌نشده',
    );
    expect(negative, -7000);
    expect(await database.getBankAccountBalance(bankAccountId), 118000);

    final db = await database.database;
    final documents = await db.rawQuery(
      "SELECT id FROM journal_transactions WHERE transaction_type = 'bank_reconciliation' ORDER BY id",
    );
    expect(documents.length, 2);
    for (final document in documents) {
      final totals = (await db.rawQuery(
        'SELECT COALESCE(SUM(debit),0) AS debit, COALESCE(SUM(credit),0) AS credit FROM journal_entries WHERE transaction_id = ?',
        [document['id']],
      ))
          .single;
      expect(totals['debit'], totals['credit']);
      expect((totals['debit'] as num).toInt(), greaterThan(0));
    }
  });

  test(
      'selected reconciliation date is preserved in history and accounting document',
      () async {
    final selectedDate = DateTime(2026, 5, 12, 12);
    await database.reconcileBankBalance(
      accountId: bankAccountId,
      actualBalance: 125000,
      reconciledAt: selectedDate,
    );

    final history = await database.getBankReconciliations(bankAccountId);
    expect(history, hasLength(1));
    expect(history.single['created_at'], selectedDate.toIso8601String());

    final feed = await database.getTransactions();
    expect(feed.first['created_at'], selectedDate.toIso8601String());
    expect(feed.first['recorded_at'], isNot(selectedDate.toIso8601String()));
  });

  test('zero difference records a check without creating a journal document',
      () async {
    final difference = await database.reconcileBankBalance(
      accountId: bankAccountId,
      actualBalance: 100000,
    );
    expect(difference, 0);
    expect(await database.getBankAccountBalance(bankAccountId), 100000);

    final db = await database.database;
    final history = await database.getBankReconciliations(bankAccountId);
    expect(history, hasLength(1));
    expect(history.single['transaction_id'], isNull);
    final count = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT COUNT(*) FROM journal_transactions WHERE transaction_type = 'bank_reconciliation'",
    ));
    expect(count, 0);
    await expectLater(
      database.updateFinancialAccount(
        id: bankAccountId,
        name: 'حساب بانکی آزمایشی',
        accountKind: 'cash',
        openingBalance: 100000,
      ),
      throwsStateError,
    );
    await expectLater(database.deleteAccount(bankAccountId), throwsStateError);
  });

  test(
      'opening balance and account kind cannot be rewritten after ledger activity',
      () async {
    await database.reconcileBankBalance(
      accountId: bankAccountId,
      actualBalance: 110000,
    );

    await expectLater(
      database.updateFinancialAccount(
        id: bankAccountId,
        name: 'حساب بانکی آزمایشی',
        accountKind: 'bank',
        bankName: 'بانک آزمایشی',
        openingBalance: 100001,
      ),
      throwsStateError,
    );

    await expectLater(
      database.updateFinancialAccount(
        id: bankAccountId,
        name: 'حساب بانکی آزمایشی',
        accountKind: 'cash',
        openingBalance: 100000,
      ),
      throwsStateError,
    );
  });

  test('only bank accounts can be reconciled', () async {
    final db = await database.database;
    final cashGroupId = Sqflite.firstIntValue(await db.rawQuery(
      "SELECT id FROM accounts WHERE name = 'کیف پول نقدی' AND type = 'asset' AND parent_id IS NOT NULL LIMIT 1",
    ))!;
    final cashId = await database.createAccount(
      name: 'صندوق آزمایشی',
      type: 'asset',
      parentId: cashGroupId,
      accountKind: 'cash',
      openingBalance: 50000,
    );

    await expectLater(
      database.reconcileBankBalance(
        accountId: cashId,
        actualBalance: 50000,
      ),
      throwsStateError,
    );
  });
  test('version 6 database migrates through reconciliation and current schema',
      () async {
    final path =
        'bank_reconciliation_migration_${DateTime.now().microsecondsSinceEpoch}.db';
    final legacy = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE accounts (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              type TEXT NOT NULL,
              parent_id INTEGER,
              is_system INTEGER NOT NULL DEFAULT 0,
              account_kind TEXT,
              bank_name TEXT,
              card_number TEXT,
              opening_balance INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE journal_transactions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL,
              amount INTEGER NOT NULL,
              fee INTEGER NOT NULL DEFAULT 0,
              kind TEXT NOT NULL,
              note TEXT,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE journal_entries (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              transaction_id INTEGER NOT NULL,
              account_id INTEGER NOT NULL,
              debit INTEGER NOT NULL DEFAULT 0,
              credit INTEGER NOT NULL DEFAULT 0
            )
          ''');
          for (final root in [
            {'name': 'دارایی‌ها', 'type': 'asset'},
            {'name': 'بدهی‌ها', 'type': 'liability'},
            {'name': 'درآمدها', 'type': 'income'},
            {'name': 'هزینه‌ها', 'type': 'expense'},
          ]) {
            await db.insert('accounts', {
              ...root,
              'parent_id': null,
              'is_system': 1,
              'created_at': DateTime(2026, 1, 1).toIso8601String(),
            });
          }
        },
      ),
    );
    await legacy.close();

    final upgraded = DarmaDatabase.forTesting(databasePath: path);
    final migrated = await upgraded.database;
    expect(await migrated.query('bank_reconciliations'), isEmpty);
    final adjustment = await migrated.query(
      'accounts',
      where: "name = 'تعدیلات بانکی' AND type = 'liability'",
    );
    expect(adjustment, hasLength(1));
    expect(adjustment.single['is_system'], 1);
    await upgraded.close();
  });
}

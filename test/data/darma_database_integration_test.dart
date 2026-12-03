import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:darma/data/darma_database.dart';

void main() {
  late DarmaDatabase database;
  late Database rawDatabase;
  late int bankOneId;
  late int bankTwoId;
  late int incomeId;
  late int expenseId;
  late int feeAccountId;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<int> findAccountId(String name, String type) async {
    final rows = await rawDatabase.query(
      'accounts',
      columns: ['id'],
      where: 'name = ? AND type = ?',
      whereArgs: [name, type],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Test account not found: $name');
    return rows.first['id'] as int;
  }

  Future<int> balanceOf(int accountId) async {
    final summaries = await database.getAccountSummaries();
    final row = summaries.singleWhere((item) => item['id'] == accountId);
    return (row['balance'] as num).toInt();
  }

  setUp(() async {
    final uniquePath =
        'darma_integration_${DateTime.now().microsecondsSinceEpoch}.db';
    database = DarmaDatabase.forTesting(databasePath: uniquePath);
    rawDatabase = await database.database;

    final bankGroupId = await findAccountId('حساب بانکی', 'asset');
    final incomeGroupId = await findAccountId('حقوق', 'income');
    final expenseGroupId = await findAccountId('اغذیه و خوراک', 'expense');

    bankOneId = await database.createAccount(
      name: 'بانک آزمایشی یک',
      type: 'asset',
      parentId: bankGroupId,
      accountKind: 'bank',
      bankName: 'بانک آزمایش',
      openingBalance: 1000000,
    );
    bankTwoId = await database.createAccount(
      name: 'بانک آزمایشی دو',
      type: 'asset',
      parentId: bankGroupId,
      accountKind: 'bank',
      bankName: 'بانک آزمایش',
      openingBalance: 250000,
    );
    incomeId = await database.createAccount(
      name: 'حقوق آزمایشی',
      type: 'income',
      parentId: incomeGroupId,
    );
    expenseId = await database.createAccount(
      name: 'هزینه آزمایشی',
      type: 'expense',
      parentId: expenseGroupId,
    );
    feeAccountId = await findAccountId('کارمزد بانکی', 'expense');
  });

  tearDown(() async {
    await database.close();
  });

  group('DarmaDatabase SQLite integration', () {
    test('seeds the agreed three-level default chart without a sales category',
        () async {
      final rows = await rawDatabase.rawQuery('''
        SELECT child.name AS main_name, detail.name AS detail_name
        FROM accounts root
        JOIN accounts child ON child.parent_id = root.id
        LEFT JOIN accounts detail ON detail.parent_id = child.id
        WHERE root.parent_id IS NULL
      ''');
      expect(
          rows.any((row) =>
              row['main_name'] == 'خودرو' && row['detail_name'] != null),
          isTrue);
      expect(
          rows.any((row) =>
              row['main_name'] == 'حمل‌ونقل' && row['detail_name'] != null),
          isTrue);
      expect(
          rows.any((row) =>
              row['main_name'] == 'فرهنگی و سرگرمی' &&
              row['detail_name'] == 'هدایا و کادو'),
          isTrue);
      expect(
          rows.any((row) =>
              row['main_name'] == 'سود سرمایه‌گذاری' &&
              row['detail_name'] == 'سود سهام'),
          isTrue);
      expect(rows.any((row) => row['main_name'] == 'فروش'), isFalse);
      expect(rows.any((row) => row['main_name'] == 'هزینه‌های شخصی'), isFalse);
      expect(
          rows.any((row) =>
              row['main_name'] == 'هزینه‌های اداری و کارمزدها' &&
              row['detail_name'] == 'کارمزد بانکی'),
          isTrue);
    });

    test('reset removes user data and recreates only built-in account defaults',
        () async {
      await database.createPerson(fullName: 'شخص برای ریست');
      await database.createAccount(
        name: 'حساب سفارشی برای ریست',
        type: 'expense',
      );
      await database.resetToDefaults();
      rawDatabase = await database.database;
      expect(await rawDatabase.query('people'), isEmpty);
      expect(await rawDatabase.query('journal_transactions'), isEmpty);
      expect(
          await rawDatabase.query('accounts',
              where: 'name = ?', whereArgs: ['حساب سفارشی برای ریست']),
          isEmpty);
      expect(
          await rawDatabase.query('accounts',
              where: 'name = ? AND type = ?',
              whereArgs: ['اغذیه و خوراک', 'expense']),
          hasLength(1));
      expect(
          await rawDatabase.query('accounts',
              where: 'name = ? AND type = ?', whereArgs: ['حقوق', 'income']),
          hasLength(1));
    });
    test('upgrades an existing v7 database without losing records', () async {
      final path =
          'darma_v7_migration_${DateTime.now().microsecondsSinceEpoch}.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 7,
          onCreate: (db, version) async {
            await db.execute(
                'CREATE TABLE accounts (id INTEGER PRIMARY KEY, name TEXT, type TEXT, parent_id INTEGER, is_system INTEGER NOT NULL DEFAULT 0, account_kind TEXT, bank_name TEXT, card_number TEXT, opening_balance INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL DEFAULT \'\')');
            await db.execute(
                'CREATE TABLE people (id INTEGER PRIMARY KEY, full_name TEXT NOT NULL, phone TEXT, note TEXT, is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)');
            await db.execute(
                'CREATE TABLE journal_transactions (id INTEGER PRIMARY KEY, title TEXT NOT NULL, amount INTEGER NOT NULL, fee INTEGER NOT NULL DEFAULT 0, kind TEXT NOT NULL, note TEXT, created_at TEXT NOT NULL)');
            await db.execute(
                'CREATE TABLE journal_entries (id INTEGER PRIMARY KEY, transaction_id INTEGER NOT NULL, account_id INTEGER NOT NULL, debit INTEGER NOT NULL DEFAULT 0, credit INTEGER NOT NULL DEFAULT 0, person_id INTEGER)');
            await db.insert('accounts', {
              'id': 10,
              'name': 'دارایی‌ها',
              'type': 'asset',
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 11,
              'name': 'درآمدها',
              'type': 'income',
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 12,
              'name': 'بدهی‌ها',
              'type': 'liability',
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 13,
              'name': 'هزینه‌ها',
              'type': 'expense',
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 1,
              'name': 'طلب از اشخاص',
              'type': 'asset',
              'parent_id': 10,
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 2,
              'name': 'حقوق',
              'type': 'income',
              'parent_id': 11,
              'created_at': '2026-01-01'
            });
            await db.insert('accounts', {
              'id': 3,
              'name': 'بدهی به اشخاص',
              'type': 'liability',
              'parent_id': 12,
              'is_system': 1,
              'created_at': '2026-01-01'
            });
            await db.insert('people', {
              'id': 5,
              'full_name': 'شخص قدیمی',
              'is_active': 1,
              'created_at': '2026-01-01',
              'updated_at': '2026-01-01'
            });
            await db.insert('journal_transactions', {
              'id': 9,
              'title': 'سند قدیمی',
              'amount': 5000,
              'fee': 0,
              'kind': 'income',
              'created_at': '2026-01-02'
            });
            await db.insert('journal_entries', {
              'id': 12,
              'transaction_id': 9,
              'account_id': 2,
              'debit': 0,
              'credit': 5000,
              'person_id': 5
            });
            await db.insert('journal_transactions', {
              'id': 10,
              'title': 'مانده دوطرفه شخص',
              'amount': 1000,
              'fee': 0,
              'kind': 'transfer',
              'created_at': '2026-01-03'
            });
            await db.insert('journal_entries', {
              'id': 13,
              'transaction_id': 10,
              'account_id': 1,
              'debit': 1000,
              'credit': 0,
              'person_id': 5
            });
            await db.insert('journal_entries', {
              'id': 14,
              'transaction_id': 10,
              'account_id': 3,
              'debit': 0,
              'credit': 1000,
              'person_id': 5
            });
          },
        ),
      );
      await legacy.close();

      final upgraded = DarmaDatabase.forTesting(databasePath: path);
      final db = await upgraded.database;
      final transaction = (await db
              .query('journal_transactions', where: 'id = ?', whereArgs: [9]))
          .single;
      expect(transaction['title'], 'سند قدیمی');
      expect(transaction['transaction_type'], 'standard');
      expect(await db.query('people', where: 'id = ?', whereArgs: [5]),
          hasLength(1));
      expect(
          await db.query('journal_entries', where: 'id = ?', whereArgs: [12]),
          hasLength(1));
      final personAccounts = await db.query(
        'accounts',
        where: 'person_id = ?',
        whereArgs: [5],
      );
      expect(personAccounts, hasLength(2));
      final migratedEntries = await db.query(
        'journal_entries',
        where: 'transaction_id = ?',
        whereArgs: [10],
      );
      expect(migratedEntries.map((row) => row['account_id']).toSet(),
          personAccounts.map((row) => row['id']).toSet());
      final migratedPerson = (await upgraded.getPeople()).single;
      expect(migratedPerson['receivable_balance'], 1000);
      expect(migratedPerson['payable_balance'], 1000);
      expect(migratedPerson['net_balance'], 0);
      expect(await db.query('counterparty_items'), isEmpty);
      expect(await db.query('counterparty_settlements'), isEmpty);
      await upgraded.close();
    });

    test('tracks actual registration time separately from transaction date',
        () async {
      final historicalDate = DateTime(2024, 3, 12, 10);
      await database.addSimpleTransaction(
        title: 'تراکنش با تاریخ گذشته',
        amount: 125000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
        transactionDate: historicalDate,
      );

      final transaction = (await database.getTransactions()).first;
      expect(
          DateTime.parse(transaction['created_at'] as String), historicalDate);
      final recordedAt =
          DateTime.parse(transaction['recorded_at'] as String).toLocal();
      expect(
          recordedAt.difference(DateTime.now()).inMinutes.abs(), lessThan(2));
    });

    test('manages people and calculates their signed ledger balance', () async {
      final personId = await database.createPerson(
        fullName: '  شخص آزمایشی  ',
        phone: '09120000000',
        note: 'یادداشت آزمایشی',
      );

      var people = await database.getPeople();
      expect(people, hasLength(1));
      expect(people.single['full_name'], 'شخص آزمایشی');
      expect(people.single['phone'], '09120000000');
      expect(people.single['net_balance'], 0);

      await database.updatePerson(
        personId: personId,
        fullName: 'شخص ویرایش‌شده',
        phone: '',
        note: 'یادداشت جدید',
      );
      final linkedAccounts = await rawDatabase.query(
        'accounts',
        where: 'person_id = ?',
        whereArgs: [personId],
      );
      expect(
          linkedAccounts.map((row) => row['name']).toSet(), {'شخص ویرایش‌شده'});
      await database.setPersonActive(personId: personId, isActive: false);
      expect(await database.getPeople(), isEmpty);
      people = await database.getPeople(includeInactive: true);
      expect(people.single['full_name'], 'شخص ویرایش‌شده');
      expect(people.single['phone'], isNull);
      expect(people.single['is_active'], 0);

      final transactionId = await rawDatabase.insert('journal_transactions', {
        'title': 'سند آزمایشی شخص',
        'amount': 40000,
        'fee': 0,
        'kind': 'expense',
        'created_at': DateTime.now().toIso8601String(),
      });
      await rawDatabase.insert('journal_entries', {
        'transaction_id': transactionId,
        'account_id': expenseId,
        'debit': 40000,
        'credit': 0,
        'person_id': personId,
      });
      await rawDatabase.insert('journal_entries', {
        'transaction_id': transactionId,
        'account_id': bankOneId,
        'debit': 0,
        'credit': 40000,
      });

      people = await database.getPeople(includeInactive: true);
      // Legacy journal links remain visible in the person ledger, but gross
      // receivable/payable balances are sourced only from open documents.
      expect(people.single['net_balance'], 0);
      expect(people.single['receivable_balance'], 0);
      expect(people.single['payable_balance'], 0);
      expect(await database.getPersonLedger(personId), hasLength(1));

      await expectLater(
        database.deletePerson(personId),
        throwsA(isA<StateError>()),
      );
    });

    test('records person opening balance and direct receipts/payments',
        () async {
      final personId = await database.createPerson(
        fullName: 'طرف حساب مستقیم',
        openingBalance: 50000,
        openingDirection: 'receivable',
      );

      var linkedAccounts = await rawDatabase.query(
        'accounts',
        where: 'person_id = ?',
        whereArgs: [personId],
      );
      expect(linkedAccounts, hasLength(2));
      expect(linkedAccounts.map((row) => row['person_balance_type']).toSet(),
          {'receivable', 'payable'});
      expect(linkedAccounts.map((row) => row['name']).toSet(),
          {'طرف حساب مستقیم'});
      for (final linked in linkedAccounts) {
        final parent = (await rawDatabase.query(
          'accounts',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [linked['parent_id']],
        ))
            .single;
        expect(
          parent['name'],
          linked['person_balance_type'] == 'receivable'
              ? 'طلب از اشخاص'
              : 'بدهی به اشخاص',
        );
      }
      final selectableAssets = await database.getTransactionAccounts('asset');
      expect(
        selectableAssets.any(
            (row) => linkedAccounts.any((linked) => linked['id'] == row['id'])),
        isFalse,
      );

      var person = (await database.getPeople()).single;
      expect(person['receivable_balance'], 50000);
      expect(person['payable_balance'], 0);
      expect(person['net_balance'], 50000);

      await database.addPersonCashTransaction(
        personId: personId,
        direction: 'receipt',
        amount: 20000,
        financialAccountId: bankOneId,
      );
      await database.addPersonCashTransaction(
        personId: personId,
        direction: 'payment',
        amount: 15000,
        financialAccountId: bankOneId,
      );

      person = (await database.getPeople()).single;
      expect(person['receivable_balance'], 65000);
      expect(person['payable_balance'], 20000);
      expect(person['net_balance'], 45000);
      expect(await balanceOf(bankOneId), 1005000);
      expect(await database.getPersonLedger(personId), hasLength(3));

      final documents = await rawDatabase.rawQuery('''
        SELECT t.id, SUM(e.debit) AS debits, SUM(e.credit) AS credits
        FROM journal_transactions t
        JOIN journal_entries e ON e.transaction_id = t.id
        WHERE t.transaction_type IN ('person_opening', 'person_receipt', 'person_payment')
        GROUP BY t.id
      ''');
      expect(documents, hasLength(3));
      for (final document in documents) {
        expect(document['debits'], document['credits']);
      }
      final types = await rawDatabase.query(
        'journal_transactions',
        columns: ['transaction_type'],
        where: "transaction_type LIKE 'person_%'",
      );
      expect(types.map((row) => row['transaction_type']).toSet(),
          {'person_opening', 'person_receipt', 'person_payment'});

      final creditorId = await database.createPerson(
        fullName: 'شخصی که به او بدهکاریم',
        openingBalance: 30000,
        openingDirection: 'payable',
      );
      final creditor = (await database.getPeople())
          .singleWhere((row) => row['id'] == creditorId);
      expect(creditor['receivable_balance'], 0);
      expect(creditor['payable_balance'], 30000);
      expect(creditor['net_balance'], -30000);
      expect(await database.getPersonLedger(creditorId), hasLength(1));
    });

    test('rejects blank person names and allows deleting unused people',
        () async {
      await expectLater(
        database.createPerson(fullName: '   '),
        throwsA(isA<ArgumentError>()),
      );
      final personId = await database.createPerson(fullName: 'شخص بدون سابقه');
      await database.deletePerson(personId);
      expect(await database.getPeople(), isEmpty);
      expect(
          await rawDatabase
              .query('accounts', where: 'person_id = ?', whereArgs: [personId]),
          isEmpty);
    });

    test('tracks receivables, payables and partial/full settlements', () async {
      final personId = await database.createPerson(fullName: 'طرف حساب');
      final receivableId = await database.createCounterpartyItem(
        personId: personId,
        direction: 'receivable',
        title: 'طلب فروش وسیله',
        amount: 120000,
        categoryAccountId: incomeId,
        dueDate: DateTime(2026, 12, 20),
      );
      var person = (await database.getPeople()).single;
      expect(person['receivable_balance'], 120000);
      expect(person['payable_balance'], 0);
      expect(person['net_balance'], 120000);
      await database.settleCounterpartyItem(
        itemId: receivableId,
        amount: 45000,
        financialAccountId: bankOneId,
      );
      person = (await database.getPeople()).single;
      expect(person['receivable_balance'], 75000);
      expect(person['net_balance'], 75000);
      var items = await database.getCounterpartyItems(personId);
      expect(items.single['status'], 'partial');
      expect(items.single['settled_amount'], 45000);
      await expectLater(
        database.settleCounterpartyItem(
          itemId: receivableId,
          amount: 80000,
          financialAccountId: bankOneId,
        ),
        throwsA(isA<StateError>()),
      );
      await database.settleCounterpartyItem(
        itemId: receivableId,
        amount: 75000,
        financialAccountId: bankOneId,
      );
      person = (await database.getPeople()).single;
      expect(person['receivable_balance'], 0);
      expect(person['net_balance'], 0);
      items = await database.getCounterpartyItems(personId);
      expect(items.single['status'], 'settled');

      final payableId = await database.createCounterpartyItem(
        personId: personId,
        direction: 'payable',
        title: 'بدهی خرید',
        amount: 90000,
        categoryAccountId: expenseId,
      );
      person = (await database.getPeople()).single;
      expect(person['payable_balance'], 90000);
      expect(person['net_balance'], -90000);
      await database.settleCounterpartyItem(
        itemId: payableId,
        amount: 90000,
        financialAccountId: bankOneId,
      );
      person = (await database.getPeople()).single;
      expect(person['payable_balance'], 0);
      expect(person['net_balance'], 0);

      final docs = await rawDatabase.rawQuery('''
        SELECT t.id, SUM(e.debit) AS debits, SUM(e.credit) AS credits
        FROM journal_transactions t
        JOIN journal_entries e ON e.transaction_id = t.id
        WHERE t.transaction_type != 'standard'
        GROUP BY t.id
      ''');
      expect(docs, hasLength(5));
      for (final doc in docs) {
        expect(doc['debits'], doc['credits']);
      }
      expect(await balanceOf(bankOneId), 1030000);
      await expectLater(
        database.deleteTransaction(docs.first['id'] as int),
        throwsA(isA<StateError>()),
      );
    });

    test('records income, expense fee and transfer with correct balances',
        () async {
      await database.addSimpleTransaction(
        title: 'حقوق ماهانه',
        amount: 100000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
      );
      await database.addSimpleTransaction(
        title: 'خرید روزانه',
        amount: 20000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankOneId,
        fee: 1000,
      );
      await database.addTransfer(
        title: 'انتقال بین حساب‌ها',
        amount: 300000,
        fromAccountId: bankOneId,
        toAccountId: bankTwoId,
        fee: 500,
      );

      expect(await balanceOf(bankOneId), 778500);
      expect(await balanceOf(bankTwoId), 550000);
      expect(await balanceOf(incomeId), 100000);
      expect(await balanceOf(expenseId), 20000);
      expect(await balanceOf(feeAccountId), 1500);
      expect((await database.getTransactions()).length, 3);

      final documents = await rawDatabase.rawQuery('''
        SELECT transaction_id, SUM(debit) AS debit_total,
          SUM(credit) AS credit_total
        FROM journal_entries
        GROUP BY transaction_id
      ''');
      expect(documents.length, 3);
      for (final document in documents) {
        expect(document['debit_total'], document['credit_total']);
      }
    });

    test('updates income, expense and transfer without leaving stale entries',
        () async {
      await database.addSimpleTransaction(
        title: 'حقوق اولیه',
        amount: 100000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
      );
      final incomeTransactionId =
          (await database.getTransactions()).first['id'] as int;
      await database.updateSimpleTransaction(
        transactionId: incomeTransactionId,
        title: 'حقوق اصلاح‌شده',
        amount: 150000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
      );

      await database.addSimpleTransaction(
        title: 'هزینه اولیه',
        amount: 20000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankOneId,
        fee: 1000,
      );
      final expenseTransactionId =
          (await database.getTransactions()).first['id'] as int;
      await database.updateSimpleTransaction(
        transactionId: expenseTransactionId,
        title: 'هزینه اصلاح‌شده',
        amount: 30000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankOneId,
        fee: 2000,
      );

      await database.addTransfer(
        title: 'انتقال اولیه',
        amount: 100000,
        fromAccountId: bankOneId,
        toAccountId: bankTwoId,
        fee: 500,
      );
      final transferTransactionId =
          (await database.getTransactions()).first['id'] as int;
      await database.updateTransfer(
        transactionId: transferTransactionId,
        title: 'انتقال اصلاح‌شده',
        amount: 80000,
        fromAccountId: bankOneId,
        toAccountId: bankTwoId,
        fee: 250,
      );

      expect(await balanceOf(bankOneId), 1037750);
      expect(await balanceOf(bankTwoId), 330000);
      expect(await balanceOf(incomeId), 150000);
      expect(await balanceOf(expenseId), 30000);
      expect(await balanceOf(feeAccountId), 2250);

      final entryCounts = await rawDatabase.rawQuery('''
        SELECT transaction_id, COUNT(*) AS row_count
        FROM journal_entries
        GROUP BY transaction_id
      ''');
      expect(entryCounts.length, 3);
      expect(entryCounts.map((row) => row['row_count']).toSet(), {2, 3});
    });

    test('deletes a transaction and all its journal entries', () async {
      await database.addSimpleTransaction(
        title: 'دریافتی قابل حذف',
        amount: 25000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
      );
      final transactionId =
          (await database.getTransactions()).single['id'] as int;

      await database.deleteTransaction(transactionId);

      expect(await database.getTransactions(), isEmpty);
      expect(
        await rawDatabase.rawQuery(
          'SELECT id FROM journal_entries WHERE transaction_id = ?',
          [transactionId],
        ),
        isEmpty,
      );
      expect(await balanceOf(bankOneId), 1000000);
      expect(await balanceOf(incomeId), 0);
    });

    test('rolls back an update when rebuilding journal entries fails',
        () async {
      await database.addSimpleTransaction(
        title: 'هزینه ثبت‌شده',
        amount: 10000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankOneId,
      );
      final transactionId =
          (await database.getTransactions()).single['id'] as int;

      await rawDatabase.delete(
        'accounts',
        where: 'id = ?',
        whereArgs: [feeAccountId],
      );

      await expectLater(
        database.updateSimpleTransaction(
          transactionId: transactionId,
          title: 'نباید ذخیره شود',
          amount: 50000,
          kind: 'expense',
          categoryAccountId: expenseId,
          financialAccountId: bankOneId,
          fee: 1000,
        ),
        throwsA(isA<StateError>()),
      );

      final transaction = (await database.getTransactions()).single;
      expect(transaction['title'], 'هزینه ثبت‌شده');
      expect(transaction['amount'], 10000);
      expect(await balanceOf(bankOneId), 990000);
      expect(
        await rawDatabase.rawQuery(
          'SELECT id FROM journal_entries WHERE transaction_id = ?',
          [transactionId],
        ),
        hasLength(2),
      );
    });

    test('rolls back a new transaction if journal creation fails', () async {
      await rawDatabase.delete(
        'accounts',
        where: 'id = ?',
        whereArgs: [feeAccountId],
      );

      await expectLater(
        database.addSimpleTransaction(
          title: 'تراکنش ناموفق',
          amount: 10000,
          kind: 'expense',
          categoryAccountId: expenseId,
          financialAccountId: bankOneId,
          fee: 500,
        ),
        throwsA(isA<StateError>()),
      );

      expect(await database.getTransactions(), isEmpty);
      expect(
        await rawDatabase.rawQuery('SELECT id FROM journal_entries'),
        isEmpty,
      );
      expect(await balanceOf(bankOneId), 1000000);
    });
    test(
        'tracks gross person cash totals and excludes them from income/expense reports',
        () async {
      final personId = await database.createPerson(fullName: 'شخص گزارش');
      await database.addPersonCashTransaction(
        personId: personId,
        direction: 'receipt',
        amount: 30000,
        financialAccountId: bankOneId,
        transactionDate: DateTime(2026, 11, 5),
      );
      await database.addPersonCashTransaction(
        personId: personId,
        direction: 'payment',
        amount: 10000,
        financialAccountId: bankOneId,
        transactionDate: DateTime(2026, 11, 6),
      );
      await database.createCounterpartyItem(
        personId: personId,
        direction: 'receivable',
        title: 'طلب ثبت‌شده',
        amount: 120000,
        categoryAccountId: incomeId,
        transactionDate: DateTime(2026, 11, 7),
      );
      await database.createCounterpartyItem(
        personId: personId,
        direction: 'payable',
        title: 'بدهی ثبت‌شده',
        amount: 40000,
        categoryAccountId: expenseId,
        transactionDate: DateTime(2026, 11, 8),
      );
      await database.addSimpleTransaction(
        title: 'درآمد مستقل',
        amount: 50000,
        kind: 'income',
        categoryAccountId: incomeId,
        financialAccountId: bankOneId,
        transactionDate: DateTime(2026, 11, 9),
      );
      await database.addSimpleTransaction(
        title: 'هزینه مستقل',
        amount: 15000,
        kind: 'expense',
        categoryAccountId: expenseId,
        financialAccountId: bankOneId,
        transactionDate: DateTime(2026, 11, 10),
      );

      final person = (await database.getPeople()).single;
      expect(person['total_received'], 30000);
      expect(person['total_paid'], 10000);

      final report = await database.getFinancialReport(
        startDate: DateTime(2026, 11, 1),
        endDate: DateTime(2026, 12, 1),
      );
      expect(report['income'], 170000);
      expect(report['expense'], 55000);
      expect(report['transaction_count'], 4);
    });
  });
  test(
      'deleting counterparty settlement restores the item and deleting the unpaid item reverses its source document',
      () async {
    final personId = await database.createPerson(fullName: 'طرف حساب برای حذف');
    final itemId = await database.createCounterpartyItem(
      personId: personId,
      direction: 'receivable',
      title: 'طلب آزمایشی',
      amount: 10000,
      categoryAccountId: incomeId,
      dueDate: DateTime(2026, 4, 1),
      transactionDate: DateTime(2026, 3, 1),
    );
    await database.settleCounterpartyItem(
      itemId: itemId,
      amount: 4000,
      financialAccountId: bankOneId,
      settlementDate: DateTime(2026, 3, 5),
    );
    var item = (await database.getCounterpartyItems(personId)).single;
    expect(item['remaining_amount'], 6000);
    expect(item['status'], 'partial');
    expect(await balanceOf(bankOneId), 1004000);

    final settlements = await database.getCounterpartySettlements(itemId);
    expect(settlements, hasLength(1));
    await database
        .deleteCounterpartySettlement(settlements.single['id'] as int);
    item = (await database.getCounterpartyItems(personId)).single;
    expect(item['remaining_amount'], 10000);
    expect(item['status'], 'open');
    expect(await balanceOf(bankOneId), 1000000);
    expect(await database.getCounterpartySettlements(itemId), isEmpty);

    await database.deleteCounterpartyItem(itemId);
    expect(await database.getCounterpartyItems(personId), isEmpty);
    final person = (await database.getPeople()).single;
    expect(person['receivable_balance'], 0);
    expect(person['net_balance'], 0);
  });
}
